import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../core/store.dart';
import 'ble.dart';
import 'clock_sync.dart';
import 'geo.dart';
import 'live_scanner.dart';
import 'scanner_engine.dart';
import 'selfie_capture.dart';

enum FlowState { loading, closed, notFound, enterNo, intro, scanning, ble, submitting, done, error }

/// Errors after which starting over cannot help.
const Set<String> terminalCodes = {'ALREADY_CHECKED_IN', 'DEVICE_ALREADY_USED', 'SESSION_NOT_OPEN', 'SESSION_NOT_FOUND'};

/// Scan-POST errors that end the attempt (anything else is retried as a network problem).
const Set<String> scanFatalCodes = {'ATTEMPT_EXPIRED', 'ATTEMPT_NOT_FOUND', 'RATE_LIMITED', 'VALIDATION_ERROR', 'SESSION_NOT_OPEN'};

const Duration _frameWait = Duration(seconds: 5);

/// Where the last used student number is remembered on this device (same key as the web client).
const String studentNoKey = 'yoklama_sno';

const String msgInvalidStudentNo = 'Geçersiz öğrenci numarası.';
const String msgGeneric = 'Bir hata oluştu.';

/// `GET /api/public/sessions/{code}`
class PublicSession {
  PublicSession(Json j)
      : code = j.str('code'),
        courseCode = j.str('courseCode'),
        courseName = j.str('courseName'),
        title = j.str('title'),
        status = j.str('status'),
        requiredScans = j.integer('requiredScans'),
        geoMode = j.str('geoMode', 'OFF'),
        bleMode = j.str('bleMode', 'OFF'),
        frameCapture = j.flag('frameCapture'),
        selfieCapture = j.flag('selfieCapture'),
        privacyNotice = j.strOrNull('privacyNotice'),
        studentNoPattern = j.str('studentNoPattern', r'^.+$');
  final String code, courseCode, courseName, title, status, geoMode, bleMode, studentNoPattern;
  final int requiredScans;
  final bool frameCapture, selfieCapture;
  final String? privacyNotice;
}

/// The public check-in calls (PublicSessionController, PublicCheckinController). A seam for tests.
class CheckinApi {
  const CheckinApi();

  Future<Json> getPublicSession(String code) => api.getMap('/api/public/sessions/${Uri.encodeComponent(code)}');

  Future<Json> start(String sessionCode, String studentNo, Json client) async =>
      Map<String, dynamic>.from(await api.post('/api/public/checkins', {'sessionCode': sessionCode, 'studentNo': studentNo, 'client': client}) as Map);

  Future<void> sync(String attemptId, int offsetMs, int rttMs) async {
    await api.post('/api/public/checkins/$attemptId/sync', {'offsetMs': offsetMs, 'rttMs': rttMs});
  }

  Future<Json> scan(String attemptId, Json data) async => Map<String, dynamic>.from(await api.post('/api/public/checkins/$attemptId/scans', data) as Map);

  Future<void> uploadFrame(String attemptId, Uint8List jpeg, int seq) async {
    await api.postMultipart('/api/public/checkins/$attemptId/frame', fields: {'seq': '$seq'}, files: {'frame': ('frame.jpg', jpeg, 'image/jpeg')});
  }

  Future<void> uploadSelfie(String attemptId, Uint8List jpeg) async {
    await api.postMultipart('/api/public/checkins/$attemptId/selfie', files: {'selfie': ('selfie.jpg', jpeg, 'image/jpeg')});
  }

  Future<Json> complete(String attemptId, Json data) async => Map<String, dynamic>.from(await api.post('/api/public/checkins/$attemptId/complete', data) as Map);
}

String _code(Object e) => e is ApiException ? e.code : '';
String _message(Object e) {
  final m = errorText(e);
  return m.isEmpty ? msgGeneric : m;
}

/// The student check-in flow (06 §6):
/// `loading → (closed | notFound) | enterNo → intro → scanning → [ble] → submitting → done | error`.
/// Holds no widgets; the page listens to it.
class CheckinFlow extends ChangeNotifier {
  CheckinFlow({
    required this.code,
    this.api = const CheckinApi(),
    ClockSync? clock,
    this.clientInfo,
    Future<bool> Function()? bleAvailable,
    String? Function(String key)? readStore,
    Future<void> Function(String key, String value)? writeStore,
    Future<Uint8List?> Function()? takeSelfie,
  })  : clock = clock ?? ClockSync.shared,
        _takeSelfie = takeSelfie ?? captureSelfie,
        _bleAvailable = bleAvailable ?? BleProof.available,
        _read = readStore ?? Store.get,
        _write = writeStore ?? Store.set;

  final String code;
  final CheckinApi api;
  final ClockSync clock;

  /// `{userAgent, platform, screenW, screenH}` sent when the attempt starts.
  final Json Function()? clientInfo;
  final Future<bool> Function() _bleAvailable;
  final String? Function(String key) _read;
  final Future<void> Function(String key, String value) _write;
  final Future<Uint8List?> Function() _takeSelfie;

  FlowState state = FlowState.loading;
  PublicSession? session;
  String flowError = '';
  bool canRetry = true;
  bool submitting = false;
  bool preparing = false;
  Json? result;
  String? bleName;
  bool bleBusy = false;

  /// Distinct scans the server accepted; drives the progress dots so they never run ahead of the server.
  int validCount = 0;
  String? studentName;
  String studentNo = '';
  LiveScanner? scanner;

  String _attemptId = '';
  final GeoWatch _geo = GeoWatch();
  final List<ScanEvent> _scanQueue = [];
  bool _scanSending = false;
  bool _scanComplete = false;
  String? _cameraIdHash;
  String _cameraLabel = '';
  Future<void>? _frameUpload;
  BleProof? _ble;
  bool _disposed = false;

  void _set(FlowState s) {
    state = s;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Loads the session again after a failed first load.
  Future<void> reload() {
    _set(FlowState.loading);
    return load();
  }

  Future<void> load() async {
    try {
      final s = PublicSession(await api.getPublicSession(code));
      session = s;
      if (s.status == 'CLOSED') return _set(FlowState.closed);
      studentNo = _read(studentNoKey) ?? '';
      _set(FlowState.enterNo);
    } catch (e) {
      if (_code(e) == 'SESSION_NOT_FOUND') {
        _set(FlowState.notFound);
      } else {
        _fail(_message(e), true);
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(scanner?.stop());
    _geo.stop();
    super.dispose();
  }

  Future<void> startCheckin() async {
    final s = session!;
    final no = studentNo.trim();
    bool ok;
    try {
      ok = RegExp(s.studentNoPattern).hasMatch(no);
    } on FormatException {
      ok = no.isNotEmpty; // a pattern Dart cannot compile: the server decides
    }
    if (!ok) {
      flowError = msgInvalidStudentNo;
      return _notify();
    }
    flowError = '';
    submitting = true;
    _notify();
    try {
      final res = await api.start(s.code, no, clientInfo?.call() ?? const {});
      _attemptId = res.str('attemptId');
      studentNo = no;
      studentName = res.strOrNull('studentName');
      unawaited(_write(studentNoKey, no).catchError((Object _) {}));
      state = FlowState.intro;
    } catch (e) {
      if (_code(e) == 'SESSION_NOT_OPEN') {
        state = FlowState.closed;
      } else {
        flowError = _message(e);
      }
    } finally {
      submitting = false;
      _notify();
    }
  }

  /// Tap handler: camera → location → clock sync → sync report → scanning (06 §6).
  Future<void> startScanning() async {
    final s = session!;
    _resetScanState();
    final scanner = LiveScanner(
      sessionCode: s.code,
      target: s.requiredScans,
      frameCapture: s.frameCapture,
      clock: clock,
      onNewToken: onScanEvent,
      onFrame: s.frameCapture ? (jpeg, seq) => _frameUpload = _uploadFrame(jpeg, seq) : null,
    );
    this.scanner = scanner;

    final cameraOpening = scanner.openCamera();
    final wantGeo = s.geoMode == 'FLAG';
    // In the browser the location prompt must come from the same tap; the apps show one system dialog at a time,
    // so there the location is asked for once the camera question is answered.
    if (wantGeo && kIsWeb) _geo.start();
    preparing = true;
    _set(FlowState.scanning);

    if (!await cameraOpening) {
      if (this.scanner != scanner) return;
      _geo.stop();
      return _fail(scanner.engine.error, true);
    }
    if (this.scanner != scanner) return; // cancelled meanwhile
    if (wantGeo && !kIsWeb) _geo.start();
    try {
      final sync = await clock.measure(8);
      try {
        await api.sync(_attemptId, wireMs(sync.offsetMs), wireMs(sync.rttMs));
      } catch (e) {
        if (scanFatalCodes.contains(_code(e))) rethrow;
      }
    } catch (e) {
      if (this.scanner == scanner) _abortScan(_message(e));
      return;
    }
    if (this.scanner != scanner) return;
    preparing = false;
    scanner.startDecoding();
    _notify();

    final cam = scanner.cameraInfo();
    if (cam != null) {
      _cameraLabel = cam.label;
      _cameraIdHash = cam.deviceId.isNotEmpty ? sha256.convert(utf8.encode(cam.deviceId)).toString() : null;
    }
  }

  void cancelScan() {
    unawaited(scanner?.stop());
    scanner = null;
    _geo.stop();
    _resetScanState();
    preparing = false;
    _set(FlowState.enterNo);
  }

  void changeStudentNo() {
    flowError = '';
    _set(FlowState.enterNo);
  }

  void _resetScanState() {
    validCount = 0;
    _scanQueue.clear();
    _scanSending = false;
    _scanComplete = false;
    _frameUpload = null;
    _ble = null;
    bleName = null;
  }

  @visibleForTesting
  set attemptId(String id) => _attemptId = id;

  /// A token seen for the first time: queued and reported to the server one at a time.
  void onScanEvent(ScanEvent event) {
    _scanQueue.add(event);
    unawaited(_processScanQueue());
  }

  Future<void> _processScanQueue() async {
    if (_scanSending || _scanComplete || _scanQueue.isEmpty) return;
    final event = _scanQueue.removeAt(0);
    _scanSending = true;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final res = await api.scan(_attemptId, event.toJson());
        final distinct = res.integer('distinctValid'), required = res.integer('required');
        validCount = distinct < required ? distinct : required;
        _notify();
        if (res.flag('complete') && !_scanComplete) {
          _scanComplete = true;
          unawaited(_afterScansDone());
        }
        break;
      } catch (e) {
        if (scanFatalCodes.contains(_code(e))) {
          _scanSending = false;
          return _abortScan(_message(e));
        }
        if (attempt < 2) await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
        if (_disposed || _scanComplete) break;
      }
    }
    _scanSending = false;
    if (_scanQueue.isNotEmpty && !_scanComplete) unawaited(_processScanQueue());
  }

  void _abortScan(String message) {
    _scanComplete = true;
    unawaited(scanner?.stop());
    _geo.stop();
    preparing = false;
    _fail(message, true);
  }

  Future<void> _uploadFrame(Uint8List jpeg, int seq) async {
    try {
      await api.uploadFrame(_attemptId, jpeg, seq);
    } catch (_) {
      // Best effort: the record is then marked as having no frame.
    }
  }

  Future<void> _afterScansDone() async {
    scanner?.markDone();
    _geo.stop();
    final attempt = _attemptId;
    if (session!.bleMode == 'OPTIONAL' && await _bleAvailable()) {
      if (_disposed || attempt != _attemptId || state != FlowState.scanning) return;
      final ble = _ble = BleProof(_attemptId);
      unawaited(ble.prefetch().then((name) {
        if (_ble == ble) {
          bleName = name;
          _notify();
        }
      }));
      _set(FlowState.ble);
    } else {
      if (_disposed || attempt != _attemptId || state != FlowState.scanning) return;
      await _doComplete();
    }
  }

  Future<void> doBle() async {
    final ble = _ble;
    if (ble == null || bleBusy) return;
    bleBusy = true;
    _notify();
    // BLE is optional: any failure just continues without it.
    await ble.verify();
    bleBusy = false;
    await _doComplete();
  }

  Future<void> skipBle() => _doComplete();

  void retry() {
    _resetScanState();
    flowError = '';
    _set(FlowState.enterNo);
  }

  Future<void> _doComplete() async {
    _set(FlowState.submitting);
    try {
      final upload = _frameUpload;
      if (upload != null) await Future.any([upload, Future<void>.delayed(_frameWait)]);
      if (session!.selfieCapture) await _selfie();
      final sync2 = await clock.measure(8);
      result = await api.complete(_attemptId, {
        'sync2': {'offsetMs': wireMs(sync2.offsetMs), 'rttMs': wireMs(sync2.rttMs)},
        'geo': _geo.result.toJson(),
        'camera': {'idHash': _cameraIdHash, 'label': _cameraLabel},
      });
      _set(FlowState.done);
    } catch (e) {
      _fail(_message(e), !terminalCodes.contains(_code(e)));
    }
  }

  /// Right before the success screen: front-camera photo, best effort (missing → NO_SELFIE flag).
  Future<void> _selfie() async {
    try {
      final jpeg = await _takeSelfie();
      if (jpeg == null) return;
      await Future.any([api.uploadSelfie(_attemptId, jpeg), Future<void>.delayed(_frameWait)]);
    } catch (_) {
      // The record is then marked as having no selfie.
    }
  }

  void _fail(String message, bool retryable) {
    flowError = message;
    canRetry = retryable;
    _set(FlowState.error);
  }
}

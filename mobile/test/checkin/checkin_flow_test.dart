import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/core/api.dart';
import 'package:sis_mobile/features/checkin/checkin_flow.dart';
import 'package:sis_mobile/features/checkin/home_page.dart';
import 'package:sis_mobile/features/checkin/scanner_engine.dart';

const Json sessionJson = {
  'code': 'ABC234', 'courseCode': 'CENG101', 'courseName': 'Giriş', 'title': 'Hafta 5', 'status': 'OPEN', //
  'refreshMs': 1000, 'requiredScans': 3, 'geoMode': 'OFF', 'bleMode': 'OFF', 'frameCapture': true,
  'privacyNotice': 'not', 'studentNoPattern': r'^[0-9]{5,12}$',
};

class FakeApi extends CheckinApi {
  Object session = sessionJson;
  Object? startError;
  List<String> started = [];
  List<Object> scanReplies = [];
  List<Json> scans = [];
  Json? completed;

  @override
  Future<Json> getPublicSession(String code) async => session is Json ? session as Json : throw session;

  @override
  Future<Json> start(String sessionCode, String studentNo, Json client) async {
    if (startError != null) throw startError!;
    started.add(studentNo);
    return {'attemptId': 'a1', 'expiresAt': '2026-10-20T09:03:00Z', 'studentName': 'Örnek Öğrenci'};
  }

  @override
  Future<Json> scan(String attemptId, Json data) async {
    scans.add(data);
    final reply = scanReplies.removeAt(0);
    return reply is Json ? reply : throw reply;
  }

  @override
  Future<Json> complete(String attemptId, Json data) async {
    completed = data;
    return {'result': 'OK', 'studentNo': '220201001', 'studentName': 'Örnek Öğrenci', 'recordedAt': '2026-10-20T09:01:00Z'};
  }
}

ScanEvent scan(int seq) => ScanEvent(
    token: 'Y1.ABC234.$seq.MGJ6K3CW.77B7SI2E54AA2', seq: seq, firstSeenServerMs: 0, frameTimeSource: 'callback', frameW: 640, frameH: 480, corners: null);

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeApi api;
  late Map<String, String> stored;

  setUp(() {
    api = FakeApi();
    stored = {};
  });

  Future<CheckinFlow> create() async {
    final flow = CheckinFlow(
      code: 'abc234',
      api: api,
      bleAvailable: () async => false,
      readStore: (k) => stored[k],
      writeStore: (k, v) async => stored[k] = v,
    );
    await flow.load();
    return flow;
  }

  test('loading → enterNo for an open session', () async {
    expect((await create()).state, FlowState.enterNo);
  });

  test('closed session', () async {
    api.session = {...sessionJson, 'status': 'CLOSED'};
    expect((await create()).state, FlowState.closed);
  });

  test('unknown code', () async {
    api.session = ApiException(404, 'SESSION_NOT_FOUND', 'Yoklama bulunamadı.');
    expect((await create()).state, FlowState.notFound);
  });

  test('a failed load can be retried', () async {
    api.session = ApiException(0, 'NETWORK', 'Sunucuya ulaşılamadı.');
    final c = await create();
    expect(c.state, FlowState.error);
    expect(c.canRetry, isTrue);
    expect(c.flowError, 'Sunucuya ulaşılamadı.');
    api.session = sessionJson;
    await c.reload();
    expect(c.state, FlowState.enterNo);
  });

  test('rejects a malformed student number locally', () async {
    final c = await create();
    c.studentNo = '12';
    await c.startCheckin();
    expect(c.state, FlowState.enterNo);
    expect(c.flowError, isNot(''));
    expect(api.started, isEmpty);
  });

  test('enterNo → intro after a successful start; the number is remembered on the device', () async {
    final c = await create();
    c.studentNo = ' 220201001 ';
    await c.startCheckin();
    expect(api.started, ['220201001']);
    expect(c.state, FlowState.intro);
    expect(stored[studentNoKey], '220201001');
    expect((await create()).studentNo, '220201001');
  });

  test('shows the server message on a start error', () async {
    api.startError = ApiException(409, 'NOT_IN_ROSTER', 'Bu öğrenci numarası dersin listesinde yok.');
    final c = await create();
    c.studentNo = '220201001';
    await c.startCheckin();
    expect(c.state, FlowState.enterNo);
    expect(c.flowError, 'Bu öğrenci numarası dersin listesinde yok.');
    expect(c.submitting, isFalse);
  });

  test('keeps the roster name from the start response', () async {
    final c = await create();
    c.studentNo = '220201001';
    await c.startCheckin();
    expect(c.studentName, 'Örnek Öğrenci');
  });

  test('progress follows the server-validated count, not local decodes', () async {
    api.scanReplies = [
      {'valid': true, 'distinctValid': 1, 'required': 3, 'complete': false},
      {'valid': false, 'distinctValid': 1, 'required': 3, 'complete': false}, // e.g. TOKEN_EXPIRED
    ];
    final c = await create();
    c.onScanEvent(scan(1));
    c.onScanEvent(scan(2));
    await flush();
    await flush();
    expect(c.validCount, 1);
    expect(api.scans.map((s) => s['token']), ['Y1.ABC234.1.MGJ6K3CW.77B7SI2E54AA2', 'Y1.ABC234.2.MGJ6K3CW.77B7SI2E54AA2']);
    expect(api.scans.first.keys, containsAll(['token', 'firstSeenServerMs', 'frameTimeSource', 'frameW', 'frameH', 'corners']));
  });

  test('a fatal scan error ends the attempt with a retry', () async {
    api.scanReplies = [ApiException(410, 'ATTEMPT_EXPIRED', 'Süre doldu, lütfen yeniden başlayın.')];
    final c = await create();
    c.onScanEvent(scan(1));
    c.onScanEvent(scan(2));
    await flush();
    await flush();
    expect(c.state, FlowState.error);
    expect(c.flowError, 'Süre doldu, lütfen yeniden başlayın.');
    expect(c.canRetry, isTrue);
    expect(api.scans, hasLength(1));
    c.retry();
    expect(c.state, FlowState.enterNo);
  });

  test('a session that closed meanwhile shows the closed screen', () async {
    api.startError = ApiException(409, 'SESSION_NOT_OPEN', 'Bu yoklama şu anda açık değil.');
    final c = await create();
    c.studentNo = '220201001';
    await c.startCheckin();
    expect(c.state, FlowState.closed);
  });

  group('codeFromQr (QR okut on the home screen, /q/ redirect)', () {
    test('rotating token as URL or bare', () {
      expect(codeFromQr('https://sis.example.org/q/Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA2'), 'ABC234');
      expect(codeFromQr('Y1.K7Q2ZP.ZZ.MGJ6K4IK.NNSGYSRVIIHIU'), 'K7Q2ZP');
    });
    test('join link', () => expect(codeFromQr('https://sis.example.org/c/ABC234'), 'ABC234'));
    test('anything else', () {
      expect(codeFromQr('https://example.org/'), isNull);
      expect(codeFromQr('https://sis.example.org/c/ABC10O'), isNull);
    });
  });
}

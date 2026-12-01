import 'package:flutter/foundation.dart';

import 'token_codec.dart';

const String hintQr = "QR'ı çerçevenin ortasında tutun; gerekirse biraz yaklaşın.";
const String hintOtherSession = 'Farklı bir yoklamanın QR kodu algılandı.';

/// One decoded camera frame as the camera layer reports it.
class DecodeResult {
  const DecodeResult({required this.text, required this.corners, required this.w, required this.h, required this.frameServerMs, required this.source});

  /// QR content, or null when nothing was decoded.
  final String? text;

  /// topLeft, topRight, bottomRight, bottomLeft in decode-image pixels; null when the platform gives none.
  final List<List<double>>? corners;

  /// Size of the decode image; 0 when unknown.
  final int w, h;

  /// Time of the frame in server epoch ms.
  final double frameServerMs;

  /// How the frame time was obtained: 'captureTime' | 'callback' | 'raf' (the values the server accepts).
  final String source;
}

/// A token seen for the first time; sent to the server as one scan (02 §6–§8).
class ScanEvent {
  const ScanEvent({
    required this.token,
    required this.seq,
    required this.firstSeenServerMs,
    required this.frameTimeSource,
    required this.frameW,
    required this.frameH,
    required this.corners,
  });
  final String token;
  final int seq;
  final double firstSeenServerMs;
  final String frameTimeSource;
  final int frameW, frameH;
  final List<List<double>>? corners;

  /// Request body of `POST …/scans` and of one calibration scan.
  Map<String, dynamic> toJson() => {
        'token': token,
        'firstSeenServerMs': firstSeenServerMs.round(),
        'frameTimeSource': frameTimeSource,
        'frameW': frameW,
        'frameH': frameH,
        'corners': corners,
      };
}

enum ScannerState { idle, starting, scanning, done, error }

/// The decisions of the scanner (06 §5.5), free of camera and network code: which decoded frames count as a new
/// token, when the evidence frame is taken, which hint is shown. The camera layer feeds [handleResult].
class ScannerEngine extends ChangeNotifier {
  ScannerEngine({
    required this.sessionCode,
    required this.target,
    required this.frameCapture,
    required this.onNewToken,
    this.onCaptureFrame,
    this.onFeedback,
    double Function()? monotonicMs,
  }) : _mono = monotonicMs;

  static const int hintAfterMs = 15000;

  final String sessionCode;

  /// Distinct tokens to collect (requiredScans for check-in, 5 for calibration).
  final int target;
  final bool frameCapture;
  final void Function(ScanEvent event) onNewToken;

  /// Called once, for the first new token, while the decoded frame is still at hand.
  final void Function(int seq, DecodeResult frame)? onCaptureFrame;

  /// Short haptic tick for a new token.
  final void Function()? onFeedback;
  final double Function()? _mono;

  ScannerState _state = ScannerState.idle;
  String _hint = '';
  String error = '';
  final Set<int> _seenSeqs = {};
  double _lastNewAt = 0;
  bool _frameTaken = false;

  ScannerState get state => _state;
  set state(ScannerState s) {
    if (_state == s) return;
    _state = s;
    notifyListeners();
  }

  int get distinct => _seenSeqs.length;
  String get lastHint => _hint;

  void _setHint(String h) {
    if (_hint == h) return;
    _hint = h;
    notifyListeners();
  }

  /// Decoding begins (the clock must already be synced).
  void startDecoding() {
    if (_state == ScannerState.error) return;
    _lastNewAt = _mono?.call() ?? 0;
    state = ScannerState.scanning;
  }

  /// Called periodically by the camera layer: after [hintAfterMs] without a new token a hint appears.
  void tick() {
    final now = _mono?.call();
    if (_state != ScannerState.scanning || now == null) return;
    if (now - _lastNewAt > hintAfterMs) _setHint(hintQr);
  }

  void fail(String message) {
    error = message;
    state = ScannerState.error;
  }

  void markDone() => state = ScannerState.done;

  /// Processes one decoder result.
  void handleResult(DecodeResult result) {
    final text = result.text;
    if (_state != ScannerState.scanning || text == null || text.isEmpty) return;

    final parsed = parseToken(text);
    if (parsed == null) return;
    if (parsed.code != sessionCode) {
      _setHint(hintOtherSession);
      return;
    }
    if (_seenSeqs.contains(parsed.seq)) return;

    _seenSeqs.add(parsed.seq);
    _lastNewAt = _mono?.call() ?? _lastNewAt;
    _hint = '';
    notifyListeners();
    onFeedback?.call();

    if (!_frameTaken && frameCapture && onCaptureFrame != null) {
      _frameTaken = true;
      onCaptureFrame!(parsed.seq, result);
    }

    onNewToken(ScanEvent(
      token: parsed.raw, // the QR text may be a /q/ URL; the server expects the bare token
      seq: parsed.seq,
      firstSeenServerMs: result.frameServerMs,
      frameTimeSource: result.source,
      frameW: result.w,
      frameH: result.h,
      corners: result.corners,
    ));
  }
}

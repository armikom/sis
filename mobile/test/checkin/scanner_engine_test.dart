import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/checkin/scanner_engine.dart';

const t1 = 'Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA2';
const t3 = 'Y1.ABC234.0.MGJ6K3CW.SGERQ6UXA4VUK';
const other = 'Y1.K7Q2ZP.ZZ.MGJ6K4IK.NNSGYSRVIIHIU';

DecodeResult result(String? text, [double frameServerMs = 1000]) => DecodeResult(
      text: text,
      corners: const [[1, 2], [3, 4], [5, 6], [7, 8]],
      w: 960,
      h: 540,
      frameServerMs: frameServerMs,
      source: 'captureTime',
    );

void main() {
  late List<ScanEvent> events;
  late List<int> frames;
  late ScannerEngine engine;
  late double now;

  setUp(() {
    events = [];
    frames = [];
    now = 0;
    engine = ScannerEngine(
      sessionCode: 'ABC234',
      target: 3,
      frameCapture: true,
      onNewToken: events.add,
      onCaptureFrame: (seq, _) => frames.add(seq),
      monotonicMs: () => now,
    )..startDecoding();
  });

  test('emits each new seq once with the frame time as firstSeenServerMs', () {
    engine.handleResult(result(t1, 1760000000187));
    engine.handleResult(result(t1, 1760000000300));
    engine.handleResult(result(t3, 1760000000400));
    expect(events.map((e) => e.seq), [7, 0]);
    expect(events[0].firstSeenServerMs, 1760000000187);
    expect(events[0].token, t1);
    expect(events[0].frameTimeSource, 'captureTime');
    expect([events[0].frameW, events[0].frameH], [960, 540]);
    expect(engine.distinct, 2);
  });

  test('emits the bare token when the QR holds a /q/ URL', () {
    engine.handleResult(result('https://yoklama.example.org/q/$t1'));
    expect(events, hasLength(1));
    expect(events[0].token, t1);
    expect(events[0].seq, 7);
  });

  test('ignores tokens of another session and shows a hint', () {
    engine.handleResult(result(other));
    expect(events, isEmpty);
    expect(engine.lastHint, isNot(''));
  });

  test('ignores empty or malformed results and results while not scanning', () {
    engine.handleResult(result(null));
    engine.handleResult(result('hello'));
    engine.markDone();
    engine.handleResult(result(t1));
    expect(events, isEmpty);
  });

  test('captures the frame only for the first new token', () {
    engine.handleResult(result(t1));
    engine.handleResult(result(t3));
    expect(frames, [7]);
  });

  test('takes no frame when frame capture is off', () {
    final plain = ScannerEngine(sessionCode: 'ABC234', target: 3, frameCapture: false, onNewToken: events.add, onCaptureFrame: (seq, _) => frames.add(seq))
      ..startDecoding();
    plain.handleResult(result(t1));
    expect(frames, isEmpty);
    expect(events, hasLength(1));
  });

  test('reaches the target count', () {
    for (final t in [t1, t3, 'Y1.ABC234.1.MGJ6K3CW.AAAAAAAAAAAAA']) {
      engine.handleResult(result(t));
    }
    expect(engine.distinct, 3);
  });

  test('hints after 15 s without a new token and clears the hint on the next one', () {
    now = 14000;
    engine.tick();
    expect(engine.lastHint, '');
    now = 15001;
    engine.tick();
    expect(engine.lastHint, hintQr);
    engine.handleResult(result(t1));
    expect(engine.lastHint, '');
    now = 30000;
    engine.tick();
    expect(engine.lastHint, '');
  });

  test('scan request body carries the fields of the protocol', () {
    engine.handleResult(result(t1, 1760000000187.4));
    expect(events[0].toJson(), {
      'token': t1,
      'firstSeenServerMs': 1760000000187,
      'frameTimeSource': 'captureTime',
      'frameW': 960,
      'frameH': 540,
      'corners': [[1, 2], [3, 4], [5, 6], [7, 8]],
    });
  });

  test('does not decode after a camera error', () {
    final e = ScannerEngine(sessionCode: 'ABC234', target: 3, frameCapture: false, onNewToken: events.add)..fail('x');
    e.startDecoding();
    e.handleResult(result(t1));
    expect(events, isEmpty);
    expect(e.state, ScannerState.error);
  });
}

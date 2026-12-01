import '../../core/api.dart';

/// One measurement of the server clock: `server = local + offsetMs`, taken at local time [at].
class ClockSample {
  const ClockSample({required this.offsetMs, required this.rttMs, required this.at});
  final double offsetMs;
  final double rttMs;
  final double at;
}

/// The local timeline of all measurements: a monotonic [Stopwatch] anchored once to the wall clock, the equivalent
/// of the browser's `performance.timeOrigin + performance.now()`. The wall clock is read exactly once (the
/// anchor); a clock change while the app runs therefore cannot move any measurement (02 §5).
class MonotonicClock {
  MonotonicClock._();
  static final MonotonicClock instance = MonotonicClock._();

  final Stopwatch _watch = Stopwatch()..start();
  final double _originMs = DateTime.now().microsecondsSinceEpoch / 1000;

  /// Milliseconds on the local timeline (fractional).
  double nowMs() => _originMs + _watch.elapsedMicroseconds / 1000;
}

/// Server clock estimate (02 §5): N consecutive samples of `/api/public/time`, the one with the lowest round trip
/// wins. Time sources are injectable for tests.
class ClockSync {
  ClockSync({double Function()? localNowMs, Future<num> Function()? fetchServerTime})
      : _now = localNowMs ?? MonotonicClock.instance.nowMs,
        _fetch = fetchServerTime ?? _serverTime;

  /// Shared by the screens of the app, like the Angular root service.
  static final ClockSync shared = ClockSync();

  final double Function() _now;
  final Future<num> Function() _fetch;
  ClockSample? _current;

  ClockSample? get sync => _current;

  static Future<num> _serverTime() async {
    final r = await api.get('/api/public/time');
    final t = r is Map ? r['serverTime'] : null;
    if (t is! num) throw ApiException(0, 'TIME', 'Sunucu saati alınamadı.');
    return t;
  }

  Future<ClockSample> measure([int samples = 8]) async {
    ClockSample? best;
    for (var i = 0; i < samples; i++) {
      final t0 = _now();
      final serverTime = await _fetch();
      final t1 = _now();
      final s = ClockSample(offsetMs: serverTime - (t0 + t1) / 2, rttMs: t1 - t0, at: t1);
      if (best == null || s.rttMs < best.rttMs) best = s;
    }
    _current = best;
    return best!;
  }

  /// Server-time "now" in epoch ms.
  double now() => toServer(_now());

  /// Converts a value on the local timeline (ms) to server epoch ms.
  double toServer(double localMs) {
    final s = _current;
    if (s == null) throw StateError('clock not synced');
    return localMs + s.offsetMs;
  }
}

/// Offsets and round trips travel as 32-bit integers.
int wireMs(double ms) => ms.round().clamp(-2147483648, 2147483647);

import '../../core/api.dart';

/// One measurement of the server clock: `server = local + offsetMs`, on the local monotonic timeline.
class ClockSample {
  const ClockSample(this.offsetMs, this.rttMs, this.at);
  final double offsetMs;
  final double rttMs;

  /// Local monotonic time of the measurement (ms).
  final double at;
}

/// Server clock estimate (docs/legacy-yoklama/02-PROTOCOL.md §5).
///
/// The local timeline is a monotonic [Stopwatch], never the device wall clock: a wrong or changing device time
/// cannot move the QR timeline. The offset of the sample with the smallest round trip is kept.
class ServerClock {
  ServerClock({Future<num> Function()? fetchServerTime, double Function()? monotonicMs})
      : _fetch = fetchServerTime ?? _fetchFromServer,
        _local = monotonicMs ?? _stopwatchMs;

  static final Stopwatch _watch = Stopwatch()..start();
  static double _stopwatchMs() => _watch.elapsedMicroseconds / 1000.0;

  static Future<num> _fetchFromServer() async {
    final r = await api.get('/api/public/time');
    final t = r is Map ? r['serverTime'] : null;
    if (t is! num) throw ApiException(0, 'TIME', 'Sunucu saati alınamadı.');
    return t;
  }

  final Future<num> Function() _fetch;
  final double Function() _local;
  ClockSample? _current;

  ClockSample? get sync => _current;
  bool get isSynced => _current != null;

  Future<ClockSample> measure([int samples = 8]) async {
    ClockSample? best;
    for (var i = 0; i < samples; i++) {
      final t0 = _local();
      final serverTime = await _fetch();
      final t1 = _local();
      final s = ClockSample(serverTime - (t0 + t1) / 2, t1 - t0, t1);
      if (best == null || s.rttMs < best.rttMs) best = s;
    }
    return _current = best!;
  }

  /// Server-time "now" in epoch ms.
  double now() => toServer(_local());

  /// Converts a value on the local monotonic timeline (ms) to server epoch ms.
  double toServer(double localMs) {
    final s = _current;
    if (s == null) throw StateError('clock not synced');
    return localMs + s.offsetMs;
  }
}

/// The clock shared by the dashboard and the projector view.
final ServerClock serverClock = ServerClock();

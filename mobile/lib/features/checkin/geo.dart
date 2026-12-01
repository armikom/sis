import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Location report of a check-in (06 §5.6): `OK` with the most accurate position seen, or why there is none.
class GeoResult {
  const GeoResult(this.state, {this.lat, this.lng, this.accuracyM});
  final String state; // SKIPPED | OK | DENIED | UNSUPPORTED | TIMEOUT
  final double? lat, lng, accuracyM;

  Map<String, dynamic> toJson() => {
        'state': state,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (accuracyM != null) 'accuracyM': accuracyM,
      };
}

/// Watches the position for at most [maxDuration] while the student scans; never blocks the flow.
class GeoWatch {
  static const Duration maxDuration = Duration(seconds: 10);

  GeoResult result = const GeoResult('SKIPPED');
  StreamSubscription<Position>? _sub;
  Timer? _timer;
  bool _stopped = false;
  bool _hasFix = false;

  void start() {
    stop();
    _stopped = false;
    _hasFix = false;
    // Until a position arrives, FLAG mode reports a timeout.
    result = const GeoResult('TIMEOUT');
    _timer = Timer(maxDuration, stop);
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (_stopped) return;
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        result = const GeoResult('DENIED');
        return;
      }
      _sub = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.best)).listen(
        (p) {
          final best = result.accuracyM;
          if (!_hasFix || best == null || p.accuracy < best) {
            _hasFix = true;
            result = GeoResult('OK', lat: p.latitude, lng: p.longitude, accuracyM: p.accuracy);
          }
        },
        onError: (Object e) {
          // A later error must not discard a position we already have.
          if (!_hasFix) result = GeoResult(e is PermissionDeniedException ? 'DENIED' : 'TIMEOUT');
        },
      );
      if (_stopped) await _cancel();
    } on PermissionDeniedException {
      if (!_hasFix) result = const GeoResult('DENIED');
    } on LocationServiceDisabledException {
      // Like the browser's "position unavailable": no position in time.
    } catch (_) {
      // No location plugin on this platform.
      if (!_hasFix) result = const GeoResult('UNSUPPORTED');
    }
  }

  Future<void> _cancel() async {
    final s = _sub;
    _sub = null;
    await s?.cancel();
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    unawaited(_cancel());
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/teacher/clock_sync.dart';

void main() {
  test('keeps the sample with the lowest round trip', () async {
    // Each request advances the monotonic clock by a different round trip; server time is local + 1000 at the midpoint.
    final rtts = [120.0, 40.0, 300.0, 80.0];
    var now = 10000.0;
    var i = 0;
    final clock = ServerClock(
      monotonicMs: () => now,
      fetchServerTime: () async {
        final rtt = rtts[i++];
        final mid = now + rtt / 2;
        now += rtt;
        return mid + 1000;
      },
    );

    final best = await clock.measure(rtts.length);

    expect(best.rttMs, 40);
    expect(best.offsetMs, closeTo(1000, 1e-6));
    expect(clock.sync, same(best));
    expect(clock.toServer(5000), closeTo(6000, 1e-6));
    expect(clock.now(), closeTo(now + 1000, 1e-6));
  });

  test('fails when the server time cannot be read', () async {
    final clock = ServerClock(monotonicMs: () => 0, fetchServerTime: () async => throw StateError('time 503'));
    await expectLater(clock.measure(2), throwsStateError);
    expect(clock.isSynced, isFalse);
  });

  test('refuses to convert before the first sync', () {
    expect(() => ServerClock(monotonicMs: () => 0, fetchServerTime: () async => 0).now(), throwsStateError);
  });
}

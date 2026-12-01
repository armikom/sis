import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/checkin/slot.dart';

void main() {
  const epoch = 1760000000000;

  group('slotAt', () {
    test('is -1 before the start', () {
      final s = slotAt(epoch - 1, epoch, 1000);
      expect([s.seq, s.ts, s.progress], [-1, epoch, 0]);
    });

    test('slot boundaries', () {
      final s0 = slotAt(epoch, epoch, 1000);
      expect([s0.seq, s0.ts, s0.progress], [0, epoch, 0]);
      expect(slotAt(epoch + 999, epoch, 1000).seq, 0);
      expect(slotAt(epoch + 1000, epoch, 1000).seq, 1);
      final s7 = slotAt(epoch + 7250, epoch, 1000);
      expect([s7.seq, s7.ts, s7.progress], [7, epoch + 7000, 0.25]);
    });

    test('honours refreshMs', () {
      final s = slotAt(epoch + 3 * 1500 + 750, epoch, 1500);
      expect(s.seq, 3);
      expect(s.ts, epoch + 4500);
      expect(s.progress, closeTo(0.5, 1e-9));
    });
  });

  group('formatRemaining', () {
    test('formats m:ss and rounds up', () {
      expect(formatRemaining(0, 125000), '2:05');
      expect(formatRemaining(0, 500), '0:01');
      expect(formatRemaining(1000, 1000), '');
    });
  });
}

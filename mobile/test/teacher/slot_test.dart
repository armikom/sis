import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/teacher/slot.dart';

void main() {
  const epoch = 1760000000000;

  group('slotAt', () {
    test('is -1 before the start', () {
      final s = slotAt(epoch - 1, epoch, 1000);
      expect([s.seq, s.ts, s.progress], [-1, epoch, 0]);
    });

    test('slot boundaries', () {
      final first = slotAt(epoch, epoch, 1000);
      expect([first.seq, first.ts, first.progress], [0, epoch, 0]);
      expect(slotAt(epoch + 999, epoch, 1000).seq, 0);
      expect(slotAt(epoch + 1000, epoch, 1000).seq, 1);
      final s = slotAt(epoch + 7250, epoch, 1000);
      expect([s.seq, s.ts, s.progress], [7, epoch + 7000, 0.25]);
    });

    test('honours refreshMs', () {
      final s = slotAt(epoch + 3 * 1500 + 750, epoch, 1500);
      expect(s.seq, 3);
      expect(s.ts, epoch + 4500);
      expect(s.progress, closeTo(0.5, 1e-9));
    });

    test('fractional server time stays in its slot', () {
      final s = slotAt(epoch + 1999.9, epoch, 1000);
      expect(s.seq, 1);
      expect(s.ts, epoch + 1000);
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

import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/teacher/course_student_logic.dart';

Map<String, dynamic> row(String state) => {'sessionId': 1, 'title': 'H', 'date': '2026-10-01T09:00:00Z', 'sessionStatus': 'CLOSED', 'state': state, 'flags': <String>[]};

void main() {
  group('attendanceSummary', () {
    test('counts states; pending is not presence', () {
      final s = attendanceSummary([row('PRESENT'), row('PRESENT'), row('PENDING'), row('REJECTED'), row('ABSENT')]);
      expect([s.total, s.present, s.pending, s.rejected, s.excused, s.absent], [5, 2, 1, 1, 0, 1]);
      expect(s.rate, 0.4);
    });
    test('excused sessions are neither absent nor part of the rate base', () {
      final s = attendanceSummary([row('PRESENT'), row('EXCUSED'), row('ABSENT')]);
      expect([s.total, s.present, s.pending, s.rejected, s.excused, s.absent], [3, 1, 0, 0, 1, 1]);
      expect(s.rate, 0.5);
    });
    test('null rate when every session is excused', () => expect(attendanceSummary([row('EXCUSED')]).rate, isNull));
    test('null rate without sessions', () => expect(attendanceSummary([]).rate, isNull));
  });

  group('examOverall', () {
    Map<String, dynamic> e(num total, num max) => {'examId': 1, 'title': 'V', 'totalPoints': total, 'maxPoints': max};
    test('weights by possible points', () => expect(examOverall([e(10, 20), e(30, 30)]), closeTo(0.8, 1e-9)));
    test('null without exams', () => expect(examOverall([]), isNull));
  });

  group('poolSummary', () {
    test('sums attempts across chapters and skips hidden comments', () {
      final p = poolSummary({
        'questions': [
          {'id': 1, 'chapter_number': 1, 'status': 'APPROVED'},
          {'id': 2, 'chapter_number': 2, 'status': 'NEEDS_REVISION'},
          {'id': 3, 'chapter_number': 2, 'status': 'REJECTED'},
        ],
        'attempts_by_chapter': [
          {'chapter_number': 1, 'attempts': 4, 'correct': 3},
          {'chapter_number': 2, 'attempts': 6, 'correct': 2},
        ],
        'comments': [
          {'id': 1, 'question_id': 1, 'deleted': false},
          {'id': 2, 'question_id': 1, 'deleted': true},
        ],
        'flags': <dynamic>[],
      });
      expect([p.written, p.approved, p.pending, p.attempts, p.correct, p.comments, p.flags], [3, 1, 1, 10, 5, 1, 0]);
      expect(p.rate, 0.5);
    });
  });

  group('rates', () {
    test('levels', () => expect([rateLevel(null), rateLevel(0.49), rateLevel(0.5), rateLevel(0.75)], ['none', 'danger', 'warning', 'success']));
    test('lowest first, missing last', () => expect(sortByRateAsc<double?>([0.9, null, 0.2], (x) => x), [0.2, 0.9, null]));
  });
}

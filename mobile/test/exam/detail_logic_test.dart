import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/exam/detail_logic.dart';
import 'package:sis_mobile/features/exam/models.dart';

ExamResult res(String no, double total, bool complete, [String name = 'X']) =>
    ExamResult(id: 1, studentNo: no, fullName: name, totalPoints: total, gradedCount: 1, complete: complete);

void main() {
  group('mergeRows', () {
    final rows = mergeRows(
      const [RosterEntry(studentNo: '20', fullName: 'Bora'), RosterEntry(studentNo: '3', fullName: 'Ada')],
      [res('3', 50, true, 'ignored'), res('100', 10, false, 'Dışarıdan')],
      100,
    );
    test('unions and sorts numerically', () => expect(rows.map((r) => r.studentNo), ['3', '20', '100']));
    test('computes status and percent', () {
      expect(rows[0].fullName, 'Ada');
      expect(rows[0].percent, 0.5);
      expect(rows[0].status, ResultStatus.complete);
      expect(rows[1].totalPoints, isNull);
      expect(rows[1].status, ResultStatus.missing);
      expect(rows[2].status, ResultStatus.partial);
      expect(rows[2].fullName, 'Dışarıdan');
    });
    test('percent is null when exam total is 0', () => expect(mergeRows(const [], [res('1', 0, true)], 0)[0].percent, isNull));
    test('counts and filters', () {
      expect(statusCounts(rows), {null: 3, ResultStatus.missing: 1, ResultStatus.partial: 1, ResultStatus.complete: 1});
      expect(filterRows(rows, ResultStatus.missing, '').map((r) => r.studentNo), ['20']);
      expect(filterRows(rows, null, 'ada').map((r) => r.studentNo), ['3']);
      expect(filterRows(rows, null, '10').map((r) => r.studentNo), ['100']);
    });
  });

  group('formatting', () {
    test('rate level thresholds', () {
      expect(rateLevel(null), RateLevel.none);
      expect(rateLevel(0.49), RateLevel.danger);
      expect(rateLevel(0.5), RateLevel.warning);
      expect(rateLevel(0.75), RateLevel.success);
    });
    test('percent and number', () {
      expect(formatPercent(0.666), '%67');
      expect(formatPercent(null), '—');
      expect(formatNumber(61.5), '61,5');
      expect(formatNumber(1 / 3), '0,33');
      expect(formatNumber(null), '—');
      expect(formatNumber(1234.5), '1.234,5');
      expect(formatNumber(40), '40');
    });
    test('barWidth clamps', () {
      expect(barWidth(1.4), 100);
      expect(barWidth(-1), 0);
      expect(barWidth(null), 0);
    });
    test('exam date', () {
      expect(formatExamDate(null), '—');
      expect(formatExamDate('2026-03-12'), '12 Mar 2026');
      expect(formatExamDate('soon'), 'soon');
    });
  });

  group('choiceBars', () {
    test('orders letters, blanks last, flags correct', () {
      final bars = choiceBars({'': 1, 'B': 3, 'A': 0}, 'B');
      expect(bars.map((b) => b.label), ['A', 'B', 'Boş']);
      expect(bars[1].correct, true);
      expect(bars[1].width, 75);
      expect(bars[2].correct, false);
    });
    test('follows the label order of the question', () {
      expect(choiceBars({'D': 1, 'Y': 1, 'X': 1, '': 0}, 'Y', ['Y', 'D']).map((b) => b.key), ['Y', 'D', 'X', '']);
    });
    test('null counts give no bars', () => expect(choiceBars(null, null), isEmpty));
  });

  group('sortByRateAsc', () {
    test('nulls last, no mutation', () {
      final src = <double?>[0.9, null, 0.1];
      expect(sortByRateAsc(src, (x) => x), [0.1, 0.9, null]);
      expect(src[0], 0.9);
    });
  });

  group('course learning', () {
    Json s(String no, String name, double? percent) => {'studentNo': no, 'fullName': name, 'examCount': 1, 'percent': percent, 'weakTopics': []};
    final list = [s('1', 'Ayşe', 0.9), s('2', 'IŞIK', null), s('3', 'Can', 0.2)];
    test('sorts ascending with nulls last', () => expect(filterLearningStudents(list, '').map((x) => x['studentNo']), ['3', '1', '2']));
    test('searches tr-TR case-insensitively', () {
      expect(filterLearningStudents(list, 'ışık').map((x) => x['studentNo']), ['2']);
      expect(filterLearningStudents(list, '3').map((x) => x['studentNo']), ['3']);
    });
    test('one number per line', () => expect(studentNumbersText(['1', '2']), '1\n2'));
  });
}

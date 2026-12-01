/// Pure logic of the exam detail and course learning screens (port of exam-detail.logic.ts / course-learning.logic.ts).
library;

import 'models.dart';

export 'models.dart' show formatNumber, formatPercent, formatExamDate;

enum ResultStatus { missing, partial, complete }

/// null filter = all.
const statusLabels = {ResultStatus.missing: 'Girilmedi', ResultStatus.partial: 'Eksik', ResultStatus.complete: 'Tamam'};

enum RateLevel { danger, warning, success, none }

class ResultRow {
  const ResultRow({required this.studentNo, required this.fullName, this.totalPoints, this.percent, required this.status});
  final String studentNo, fullName;

  /// null when no result has been entered.
  final double? totalPoints;
  final double? percent;
  final ResultStatus status;
}

/// Colour level for a success rate in 0..1 (<50% danger, 50-75% warning, >=75% success).
RateLevel rateLevel(num? rate) {
  if (rate == null || rate.isNaN) return RateLevel.none;
  if (rate < 0.5) return RateLevel.danger;
  if (rate < 0.75) return RateLevel.warning;
  return RateLevel.success;
}

/// Bar width in whole percent, clamped to 0..100.
int barWidth(num? rate) {
  if (rate == null || rate.isNaN) return 0;
  return (rate * 100).round().clamp(0, 100);
}

/// Roster union students with results, sorted by student number.
List<ResultRow> mergeRows(List<RosterEntry> roster, List<ExamResult> results, double examTotal) {
  final byNo = <String, ResultRow>{};
  for (final r in roster) {
    byNo[r.studentNo] = ResultRow(studentNo: r.studentNo, fullName: r.fullName, status: ResultStatus.missing);
  }
  for (final res in results) {
    final existing = byNo[res.studentNo];
    byNo[res.studentNo] = ResultRow(
      studentNo: res.studentNo,
      fullName: (existing?.fullName ?? '').isNotEmpty ? existing!.fullName : res.fullName,
      totalPoints: res.totalPoints,
      percent: examTotal > 0 ? res.totalPoints / examTotal : null,
      status: res.complete ? ResultStatus.complete : ResultStatus.partial,
    );
  }
  return byNo.values.toList()..sort((a, b) => compareStudentNo(a.studentNo, b.studentNo));
}

/// Counts per status; the key null holds the total.
Map<ResultStatus?, int> statusCounts(List<ResultRow> rows) {
  final c = <ResultStatus?, int>{null: rows.length, ResultStatus.missing: 0, ResultStatus.partial: 0, ResultStatus.complete: 0};
  for (final r in rows) {
    c[r.status] = c[r.status]! + 1;
  }
  return c;
}

List<ResultRow> filterRows(List<ResultRow> rows, ResultStatus? filter, String query) {
  final q = trLower(query.trim());
  return rows
      .where((r) => (filter == null || r.status == filter) && (q.isEmpty || trLower(r.studentNo).contains(q) || trLower(r.fullName).contains(q)))
      .toList();
}

class ChoiceBar {
  const ChoiceBar({required this.key, required this.label, required this.count, required this.width, required this.correct});
  final String key, label;
  final int count, width;
  final bool correct;
}

/// Per-choice distribution bars: in label order (then any stray letters sorted), blanks ("") last as "Boş".
List<ChoiceBar> choiceBars(Map<String, int>? counts, String? correct, [List<String> order = const []]) {
  if (counts == null) return const [];
  final total = counts.values.fold<int>(0, (a, b) => a + b);
  int rank(String k) {
    final i = order.indexOf(k);
    return i < 0 ? order.length : i;
  }

  final keys = counts.keys.toList()
    ..sort((a, b) {
      if (a == b) return 0;
      if (a.isEmpty) return 1;
      if (b.isEmpty) return -1;
      final r = rank(a) - rank(b);
      return r != 0 ? r : a.compareTo(b);
    });
  return [
    for (final k in keys)
      ChoiceBar(
        key: k,
        label: k.isEmpty ? 'Boş' : k,
        count: counts[k]!,
        width: total > 0 ? (counts[k]! / total * 100).round() : 0,
        correct: k.isNotEmpty && k == correct,
      ),
  ];
}

/// Ascending by success rate, null rates last. Does not mutate; equal rates keep their order.
List<T> sortByRateAsc<T>(List<T> items, num? Function(T) rate) {
  final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
  indexed.sort((a, b) {
    final x = rate(a.$2), y = rate(b.$2);
    int c;
    if (x == null && y == null) {
      c = 0;
    } else if (x == null) {
      c = 1;
    } else if (y == null) {
      c = -1;
    } else {
      c = x.compareTo(y);
    }
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/* ---------- course learning ---------- */

/// Student search on number or name, plus percent ascending with nulls last. Rows are CourseStudentDto maps.
List<Json> filterLearningStudents(List<Json> students, String query) {
  final q = trLower(query.trim());
  final list = q.isEmpty
      ? students
      : students.where((s) => trLower('${s['studentNo'] ?? ''}').contains(q) || trLower('${s['fullName'] ?? ''}').contains(q)).toList();
  return sortByRateAsc(list, (s) => s['percent'] is num ? s['percent'] as num : null);
}

/// One student number per line, for pasting into attendance/remedial lists.
String studentNumbersText(Iterable<String> studentNos) => studentNos.join('\n');

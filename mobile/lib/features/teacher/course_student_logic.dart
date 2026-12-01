import '../../core/json.dart';

/// Pure logic of the staff's student page (attendance / exam / pool summaries).
class AttendanceSummary {
  const AttendanceSummary({required this.total, required this.present, required this.pending, required this.rejected, required this.excused, required this.absent, required this.rate});
  final int total, present, pending, rejected, excused, absent;

  /// present / (total - excused), or null without such sessions. Pending records do not count until a decision
  /// is made; excused (izinli) sessions are left out of the base.
  final double? rate;
}

/// [rows]: `attendance` of GET /api/courses/{id}/students/{personId} (each with a `state`).
AttendanceSummary attendanceSummary(List<Map<String, dynamic>> rows) {
  int count(String s) => rows.where((r) => r['state'] == s).length;
  final present = count('PRESENT');
  final excused = count('EXCUSED');
  final base = rows.length - excused;
  return AttendanceSummary(
    total: rows.length,
    present: present,
    pending: count('PENDING'),
    rejected: count('REJECTED'),
    excused: excused,
    absent: count('ABSENT'),
    rate: base > 0 ? present / base : null,
  );
}

/// Overall exam success = earned / possible over all exams with a result, or null without any.
double? examOverall(List<Map<String, dynamic>> exams) {
  final max = exams.fold<double>(0, (s, e) => s + e.number('maxPoints'));
  if (max == 0) return null;
  return exams.fold<double>(0, (s, e) => s + e.number('totalPoints')) / max;
}

class PoolSummary {
  const PoolSummary({required this.written, required this.approved, required this.pending, required this.attempts, required this.correct, required this.rate, required this.comments, required this.flags});
  final int written, approved, pending, attempts, correct, comments, flags;

  /// correct first answers / answered, or null when nothing was answered.
  final double? rate;
}

/// [d]: GET /api/pool/courses/{id}/staff/students/{personId} (snake_case).
PoolSummary poolSummary(Map<String, dynamic> d) {
  final questions = d.list('questions');
  int byStatus(String s) => questions.where((q) => q['status'] == s).length;
  final chapters = d.list('attempts_by_chapter');
  final attempts = chapters.fold<int>(0, (s, a) => s + a.integer('attempts'));
  final correct = chapters.fold<int>(0, (s, a) => s + a.integer('correct'));
  return PoolSummary(
    written: questions.length,
    approved: byStatus('APPROVED'),
    pending: byStatus('PENDING') + byStatus('NEEDS_REVISION'),
    attempts: attempts,
    correct: correct,
    rate: attempts > 0 ? correct / attempts : null,
    comments: d.list('comments').where((c) => !c.flag('deleted')).length,
    flags: d.list('flags').length,
  );
}

/// 'none' | 'danger' (< 50 %) | 'warning' (< 75 %) | 'success'.
String rateLevel(double? rate) {
  if (rate == null || rate.isNaN) return 'none';
  if (rate < 0.5) return 'danger';
  if (rate < 0.75) return 'warning';
  return 'success';
}

/// Lowest rate first; items without a rate last.
List<T> sortByRateAsc<T>(List<T> items, double? Function(T) rate) {
  final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
  indexed.sort((a, b) {
    final x = rate(a.$2), y = rate(b.$2);
    if (x == null && y == null) return a.$1.compareTo(b.$1);
    if (x == null) return 1;
    if (y == null) return -1;
    final c = x.compareTo(y);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

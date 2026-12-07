// Roster search for the manual-attendance form (mirrors frontend teacher/manual-pick.logic.ts).
import '../exam/models.dart' show compareStudentNo, foldTr;

class RosterPick {
  const RosterPick(this.studentNo, this.fullName, {required this.present});
  final String studentNo, fullName;
  final bool present;
}

/// The query matches the student number (substring) or every word of it matches the name (Turkish-folded).
/// Absent students first, then numbers starting with the query, then by number.
List<RosterPick> rosterMatches(List<Map<String, dynamic>> roster, String query, Set<String> present, {int limit = 8}) {
  final q = foldTr(query.trim());
  if (q.isEmpty) return const [];
  final words = q.split(RegExp(r'\s+'));
  final hits = <RosterPick>[];
  for (final r in roster) {
    final no = '${r['studentNo'] ?? ''}', name = '${r['fullName'] ?? ''}';
    final fn = foldTr(name);
    if (no.contains(q) || words.every(fn.contains)) hits.add(RosterPick(no, name, present: present.contains(no)));
  }
  int rank(RosterPick p) => (p.present ? 2 : 0) + (p.studentNo.startsWith(q) ? 0 : 1);
  hits.sort((a, b) {
    final c = rank(a) - rank(b);
    return c != 0 ? c : compareStudentNo(a.studentNo, b.studentNo);
  });
  return hits.take(limit).toList();
}

/// Number to submit: an exact roster number, the only match, or a bare number outside the roster; null otherwise.
String? resolveManualNo(List<Map<String, dynamic>> roster, String query, Set<String> present) {
  final q = query.trim();
  if (q.isEmpty) return null;
  if (roster.any((r) => r['studentNo'] == q)) return q;
  final hits = rosterMatches(roster, q, present, limit: 2);
  if (hits.length == 1) return hits.first.studentNo;
  return RegExp(r'^\d+$').hasMatch(q) && hits.isEmpty ? q : null;
}

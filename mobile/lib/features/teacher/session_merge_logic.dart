// Which attendance sessions can be merged (mirrors frontend teacher/session-merge.logic.ts).
import '../../core/json.dart';

/// Sessions of one lecture opened again within this time are suggested for merging.
const nearSessions = Duration(hours: 3);

DateTime _start(Map<String, dynamic> s) => s.date('openedAt') ?? s.date('createdAt') ?? DateTime.fromMillisecondsSinceEpoch(0);

/// Only closed sessions that are not a merge result themselves can be merged (server rule); newest first.
List<Map<String, dynamic>> mergeable(List<Map<String, dynamic>> sessions) =>
    sessions.where((s) => s.str('status') == 'CLOSED' && s.integer('mergedCount') == 0).toList()..sort((a, b) => _start(b).compareTo(_start(a)));

/// Ids of the most recent sessions that follow each other within [nearSessions]; empty when there are none.
List<int> suggestMerge(List<Map<String, dynamic>> sessions) {
  final list = mergeable(sessions);
  for (var i = 0; i + 1 < list.length; i++) {
    var end = i;
    while (end + 1 < list.length && _start(list[end]).difference(_start(list[end + 1])) <= nearSessions) {
      end++;
    }
    if (end > i) return [for (final s in list.sublist(i, end + 1)) s.integer('id')];
  }
  return const [];
}

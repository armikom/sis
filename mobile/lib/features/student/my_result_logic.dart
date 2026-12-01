/// View model of the student's exam review (GET /api/courses/{id}/my-results/{examId}).
/// Plain Dart port of the web client's `student/my-result.logic.ts`: same rules, same edge cases.
library;

import '../../core/api.dart' show Json;
import '../../core/json.dart';
import '../../core/question_labels.dart';
import '../../ui/topics.dart';

class ReviewTopicRow {
  const ReviewTopicRow({required this.topic, required this.missed, required this.total});
  final Topic topic;
  final int missed, total;
}

/// One answer option as the review page shows it: letter, text, class bar, markers, rationale.
class OptionRow {
  const OptionRow({required this.letter, this.text, this.rationale, required this.correct, required this.mine, this.count, this.share});
  final String letter;
  final String? text, rationale;
  final bool correct, mine;

  /// Class answers with this letter; null without statistics.
  final int? count;

  /// 0..1 of all class answers (blank included); null without statistics.
  final double? share;
}

class QuestionStatsView {
  const QuestionStatsView({required this.answered, this.correctShare, this.averagePoints, this.blank, this.blankShare});
  final int answered;
  final double? correctShare, averagePoints;

  /// Blank answers of a CHOICE question (null when not reported).
  final int? blank;
  final double? blankShare;
}

enum QuestionStatus { right, wrong, partial, none }

class ResultQuestion {
  ResultQuestion({
    required this.raw,
    required this.printed,
    required this.groupHead,
    required this.topicList,
    required this.missed,
    required this.status,
    required this.optionRows,
    required this.statsView,
  });

  /// The question as the server sent it.
  final Json raw;

  /// Number printed on the paper ("4", "3a").
  final String printed;

  /// The group whose header is shown right before this question (its first question), if any.
  final Json? groupHead;
  final List<Topic> topicList;
  final bool missed;
  final QuestionStatus status;

  /// Empty: show the letter-only answer line (no option texts and no class bars).
  final List<OptionRow> optionRows;
  final QuestionStatsView? statsView;

  int get position => raw.integer('position');
  String get type => raw.str('type');
  String? get text => raw.strOrNull('text');
  String? get html => raw.strOrNull('html');
  String? get myAnswer => raw.strOrNull('myAnswer');
  String? get correctChoice => raw.strOrNull('correctChoice');

  /// null: not a choice question (or not graded as right/wrong).
  bool? get correct => raw['correct'] is bool ? raw['correct'] as bool : null;
  double? get points => raw.numOrNull('points');
  double get maxPoints => raw.number('maxPoints');
  String? get explanation => raw.strOrNull('explanation');
  int? get groupId => raw.intOrNull('groupId');

  /// Option texts or rationales were recorded for this question.
  bool get hasOptionTexts => optionRows.any((r) => r.text != null || r.rationale != null);
}

class ResultView {
  const ResultView({this.reviewTopics = const [], this.questions = const [], this.hasTopics = false, this.missedCount = 0, this.hasQuestionStats = false});
  final List<ReviewTopicRow> reviewTopics;
  final List<ResultQuestion> questions;
  final bool hasTopics;
  final int missedCount;

  /// At least one question has a class correct share (the "most missed" order makes sense).
  final bool hasQuestionStats;
}

/// Missed (as the server counts it for `reviewTopics`): graded and below full points. Ungraded questions are not missed.
bool isMissed(num? points, num maxPoints) => points != null && points < maxPoints;

QuestionStatus questionStatus({bool? correct, num? points, required num maxPoints}) {
  if (correct == true) return QuestionStatus.right;
  if (correct == false) return QuestionStatus.wrong;
  if (points == null) return QuestionStatus.none;
  if (points >= maxPoints) return QuestionStatus.right;
  return points > 0 ? QuestionStatus.partial : QuestionStatus.wrong;
}

const _blank = 'blank';

/// A nested object of a server answer, or null. (`JsonRead.map` cannot be called: `Map.map` hides it.)
Json? jsonObject(Json j, String key) {
  final v = j[key];
  return v is Map ? Map<String, dynamic>.from(v) : null;
}

num _num(dynamic v) => v is num ? v : (v is String ? num.tryParse(v) ?? 0 : 0);
num _sum(Map<String, dynamic> counts) => counts.values.fold<num>(0, (a, n) => a + _num(n));

Map<String, dynamic> _counts(Json? stats) => stats == null ? const {} : (jsonObject(stats, 'choiceCounts') ?? const {});
Map<String, dynamic> _choiceCounts(Json q) => _counts(jsonObject(q, 'stats'));

/// Class statistics of a question, or null when the server sent none.
QuestionStatsView? questionStats(Json q) {
  final s = jsonObject(q, 'stats');
  if (s == null) return null;
  final counts = _counts(s);
  final total = _sum(counts);
  final blank = counts.containsKey(_blank) ? _num(counts[_blank]).toInt() : null;
  final share = s['correctShare'];
  return QuestionStatsView(
    answered: s.integer('answered'),
    correctShare: share is num ? share.toDouble().clamp(0.0, 1.0) : null,
    averagePoints: s.numOrNull('averagePoints'),
    blank: blank,
    blankShare: blank != null && total > 0 ? blank / total : null,
  );
}

/// Option rows: every recorded option, plus letters that only appear in the class counts, the key or my answer, so
/// each letter is shown once, in the question's label order. Empty for questions with neither option texts nor class
/// counts (they keep the letter-only line).
List<OptionRow> optionRows(Json q) {
  final options = q.list('options').where((o) => isLabel(o.strOrNull('letter')?.toUpperCase())).toList();
  final counts = _choiceCounts(q);
  final countLetters = counts.keys.map((k) => k.toUpperCase()).where(isLabel).toList();
  if (options.isEmpty && countLetters.isEmpty) return const [];
  final total = _sum(counts);
  final hasCounts = countLetters.isNotEmpty;
  final mine = q.strOrNull('myAnswer')?.trim().toUpperCase();
  final key = q.strOrNull('correctChoice')?.toUpperCase();
  final letters = <String>{...options.map((o) => o.str('letter').toUpperCase()), ...countLetters};
  if (isLabel(key)) letters.add(key!);
  if (isLabel(mine)) letters.add(mine!);
  int countOf(String l) => _num(counts[l] ?? counts[l.toLowerCase()]).toInt();
  final order = reviewLabels(
    type: q.str('type'),
    choiceLabels: q.strOrNull('choiceLabels'),
    optionLetters: q.list('options').map((o) => o.str('letter')),
    countKeys: counts.keys,
  );
  int rank(String l) {
    final i = order.indexOf(l);
    return i < 0 ? order.length : i;
  }

  final sorted = letters.toList()
    ..sort((a, b) {
      final r = rank(a) - rank(b);
      return r != 0 ? r : a.compareTo(b);
    });
  String? filled(String? s) => s != null && s.trim().isNotEmpty ? s : null;
  return [
    for (final l in sorted)
      () {
        Json? o;
        for (final x in options) {
          if (x.str('letter').toUpperCase() == l) {
            o = x;
            break;
          }
        }
        final count = hasCounts ? countOf(l) : null;
        return OptionRow(
          letter: l,
          text: filled(o?.strOrNull('text')),
          rationale: filled(o?.strOrNull('rationale')),
          correct: l == key,
          mine: l == mine,
          count: count,
          share: count != null && total > 0 ? count / total : null,
        );
      }(),
  ];
}

/// The page's view model: review topics as delivered (server order), questions by position.
ResultView resultView(Json d) {
  final reviewTopics = [
    for (final r in d.list('reviewTopics'))
      if (jsonObject(r, 'topic') case final topic?) ReviewTopicRow(topic: Topic.fromApi(topic), missed: r.integer('missed'), total: r.integer('total')),
  ];
  final groups = {for (final g in d.list('groups')) g.integer('id'): g};
  final raw = d.list('questions');
  // Stable sort by position (List.sort gives no stability guarantee).
  final indexed = [for (var i = 0; i < raw.length; i++) (i, raw[i])]
    ..sort((a, b) {
      final p = a.$2.integer('position') - b.$2.integer('position');
      return p != 0 ? p : a.$1 - b.$1;
    });
  int? prevGroup;
  final questions = <ResultQuestion>[];
  for (final (_, q) in indexed) {
    final gid = q.intOrNull('groupId');
    final groupHead = gid != null && gid != prevGroup ? groups[gid] : null;
    prevGroup = gid;
    final correct = q['correct'] is bool ? q['correct'] as bool : null;
    questions.add(ResultQuestion(
      raw: q,
      printed: questionLabel(q),
      groupHead: groupHead,
      topicList: Topic.listFromApi(q['topics']),
      missed: isMissed(q.numOrNull('points'), q.number('maxPoints')),
      status: questionStatus(correct: correct, points: q.numOrNull('points'), maxPoints: q.number('maxPoints')),
      optionRows: optionRows(q),
      statsView: questionStats(q),
    ));
  }
  return ResultView(
    reviewTopics: reviewTopics,
    questions: questions,
    hasTopics: reviewTopics.isNotEmpty || questions.any((q) => q.topicList.isNotEmpty),
    missedCount: questions.where((q) => q.missed).length,
    hasQuestionStats: questions.any((q) => q.statsView?.correctShare != null),
  );
}

/// "En çok yanlış yapılanlar": lowest class correct share first; questions without a share last; then by position.
List<T> sortByMostMissed<T>(List<T> list, {required int Function(T) position, required double? Function(T) correctShare}) {
  double share(T q) => correctShare(q) ?? double.infinity;
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])]
    ..sort((a, b) {
      final sa = share(a.$2), sb = share(b.$2);
      if (sa != sb) return sa < sb ? -1 : 1;
      final p = position(a.$2) - position(b.$2);
      return p != 0 ? p : a.$1 - b.$1;
    });
  return [for (final (_, q) in indexed) q];
}

List<ResultQuestion> mostMissedFirst(List<ResultQuestion> list) =>
    sortByMostMissed(list, position: (q) => q.position, correctShare: (q) => q.statsView?.correctShare);

/// 0..1 → whole percent (null stays null).
int? percent(num? share) => share == null || !share.isFinite ? null : (share * 100).round();

/// Turkish third-person possessive after a number written with digits: "%72'si", "%60'ı", "%100'ü" (vowel harmony of
/// the number as read aloud).
String possessiveSuffix(int n) {
  final v = n.abs();
  const units = ['', 'i', 'si', 'ü', 'ü', 'i', 'sı', 'si', 'i', 'u'];
  const tens = ['', 'u', 'si', 'u', 'ı', 'si', 'ı', 'i', 'i', 'ı'];
  if (v == 0) return 'ı';
  if (v % 10 != 0) return units[v % 10];
  if (v % 100 != 0) return tens[(v % 100) ~/ 10];
  return v % 1000 != 0 ? 'ü' : 'i';
}

/// "Sınıfın %72'si doğru yanıtladı" (null without a share).
String? correctShareText(num? share) {
  final p = percent(share);
  return p == null ? null : "Sınıfın %$p'${possessiveSuffix(p)} doğru yanıtladı";
}

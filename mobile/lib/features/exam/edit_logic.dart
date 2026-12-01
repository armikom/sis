/// Pure logic of the exam editor (port of exam-edit.logic.ts, docs/11-EXAMS.md §3.3).
library;

import '../../core/question_labels.dart';
import '../../ui/topics.dart' show Topic;
import 'models.dart';

class OptionDraft {
  const OptionDraft({required this.letter, this.text = '', this.rationale = ''});
  final String letter, text, rationale;

  OptionDraft copyWith({String? letter, String? text, String? rationale}) =>
      OptionDraft(letter: letter ?? this.letter, text: text ?? this.text, rationale: rationale ?? this.rationale);

  bool get hasText => text.trim().isNotEmpty || rationale.trim().isNotEmpty;

  @override
  bool operator ==(Object other) => other is OptionDraft && other.letter == letter && other.text == text && other.rationale == rationale;
  @override
  int get hashCode => Object.hash(letter, text, rationale);
  @override
  String toString() => '$letter:$text:$rationale';
}

const _keep = Object();

/// Editable question row. [key] is a stable client-side id.
class QuestionDraft {
  QuestionDraft({
    required this.key,
    this.id,
    this.type = 'CHOICE',
    this.topic = '',
    this.text = '',
    this.html = '',
    this.maxPoints = 4,
    this.labels = defaultRowLabels,
    this.correctChoice,
    this.topicIds = const [],
    this.effectiveTopics = const [],
    this.options = const [],
    this.explanation = '',
    this.groupKey,
    this.subLabel = '',
    this.contentEdited = false,
  });

  final int key;
  final int? id;
  final String type;
  final String topic;
  final String text;

  /// Rich content (sanitized HTML); '' = none.
  final String html;
  final double? maxPoints;

  /// Option labels, one character each ("ABCD", "DY", "10"), as typed; meaningful for CHOICE only.
  final String labels;
  final String? correctChoice;

  /// Explicitly linked chapter topics (sent as `topicIds`).
  final List<int> topicIds;

  /// Effective topics as last loaded (explicit + the linked pool question's); read-only.
  final List<Topic> effectiveTopics;

  /// Option texts/rationales by letter (letters beyond the labels are kept while editing but not sent).
  final List<OptionDraft> options;
  final String explanation;

  /// Key of the group this row belongs to; null = ungrouped.
  final String? groupKey;

  /// Label inside the group ('a'…); '' = by order.
  final String subLabel;

  /// Send `options` / `explanation` / `html`: the content editor was opened, or the question already had content.
  final bool contentEdited;

  QuestionDraft copyWith({
    String? type,
    String? topic,
    String? text,
    String? html,
    Object? maxPoints = _keep,
    String? labels,
    Object? correctChoice = _keep,
    List<int>? topicIds,
    List<OptionDraft>? options,
    String? explanation,
    Object? groupKey = _keep,
    String? subLabel,
    bool? contentEdited,
  }) =>
      QuestionDraft(
        key: key,
        id: id,
        type: type ?? this.type,
        topic: topic ?? this.topic,
        text: text ?? this.text,
        html: html ?? this.html,
        maxPoints: identical(maxPoints, _keep) ? this.maxPoints : (maxPoints as num?)?.toDouble(),
        labels: labels ?? this.labels,
        correctChoice: identical(correctChoice, _keep) ? this.correctChoice : correctChoice as String?,
        topicIds: topicIds ?? this.topicIds,
        effectiveTopics: effectiveTopics,
        options: options ?? this.options,
        explanation: explanation ?? this.explanation,
        groupKey: identical(groupKey, _keep) ? this.groupKey : groupKey as String?,
        subLabel: subLabel ?? this.subLabel,
        contentEdited: contentEdited ?? this.contentEdited,
      );
}

/// A group of sub-questions (shared stem). [key] is the client-side id and the request's `ref`.
class GroupDraft {
  const GroupDraft({required this.key, this.id, this.text = '', this.html = ''});
  final String key;
  final int? id;
  final String text, html;

  GroupDraft copyWith({String? text, String? html}) => GroupDraft(key: key, id: id, text: text ?? this.text, html: html ?? this.html);

  @override
  bool operator ==(Object other) => other is GroupDraft && other.key == key && other.id == id && other.text == text && other.html == html;
  @override
  int get hashCode => Object.hash(key, id, text, html);
}

const maxQuestions = 200;
const maxPointsLimit = 1000;
const maxText = 20000;
const maxHtml = 500000;
const maxOptionText = 2000;
const maxRationale = 4000;
const maxExplanation = 20000;
const maxSubLabel = 8;
const defaultRowLabels = 'ABCD';

int _nextKey = 1;
int newKey() => _nextKey++;
int _nextGroupKey = 1;
String newGroupKey() => 'n${_nextGroupKey++}';

QuestionDraft newRow({
  int? id,
  String type = 'CHOICE',
  String topic = '',
  String text = '',
  String html = '',
  double? maxPoints = 4,
  String labels = defaultRowLabels,
  String? correctChoice,
  List<int> topicIds = const [],
  List<OptionDraft> options = const [],
  String explanation = '',
  String? groupKey,
  String subLabel = '',
  bool contentEdited = false,
}) =>
    QuestionDraft(
      key: newKey(),
      id: id,
      type: type,
      topic: topic,
      text: text,
      html: html,
      maxPoints: maxPoints,
      labels: labels,
      correctChoice: correctChoice,
      topicIds: topicIds,
      options: options,
      explanation: explanation,
      groupKey: groupKey,
      subLabel: subLabel,
      contentEdited: contentEdited,
    );

String? groupKeyOf(int? groupId) => groupId == null ? null : 'g$groupId';

QuestionDraft fromDto(ExamQuestion q) {
  final options = [
    for (final o in q.options)
      if (o.letter.isNotEmpty) OptionDraft(letter: o.letter.toUpperCase(), text: o.text ?? '', rationale: o.rationale ?? ''),
  ];
  final explanation = q.explanation ?? '';
  final html = q.html ?? '';
  final own = q.isChoice ? q.letters.join() : '';
  return QuestionDraft(
    key: newKey(),
    id: q.id,
    type: q.type,
    topic: q.topic ?? '',
    text: q.text ?? '',
    html: html,
    maxPoints: q.maxPoints,
    labels: own.isNotEmpty ? own : defaultRowLabels,
    correctChoice: q.isChoice ? q.correctChoice : null,
    topicIds: [...q.topicIds],
    effectiveTopics: q.topics,
    options: options,
    explanation: explanation,
    groupKey: groupKeyOf(q.groupId),
    subLabel: q.subLabel ?? '',
    contentEdited: explanation.trim().isNotEmpty || html.trim().isNotEmpty || options.any((o) => o.hasText),
  );
}

List<GroupDraft> groupsFromDto(List<ExamGroup> groups) =>
    [for (final g in groups) GroupDraft(key: 'g${g.id}', id: g.id, text: g.text ?? '', html: g.html ?? '')];

/// A usable label set: the normalised input, else the default A–D.
String validLabels(String raw) => normalizeLabels(raw) ?? defaultRowLabels;

/// Whether the typed label set is acceptable as is.
bool labelsOk(String raw) => normalizeLabels(raw) != null;

/// The option letters of a row (one character each).
List<String> lettersOf(QuestionDraft r) => validLabels(r.labels).split('');

/// The option rows shown for a CHOICE question: one per label, empty where nothing is recorded.
List<OptionDraft> optionRows(QuestionDraft r) => [
      for (final l in lettersOf(r)) r.options.firstWhere((o) => o.letter == l, orElse: () => OptionDraft(letter: l)),
    ];

/// A copy of [options] with one letter's fields changed (added when missing), ordered by letter.
List<OptionDraft> setOption(List<OptionDraft> options, String letter, {String? text, String? rationale}) {
  final cur = options.firstWhere((o) => o.letter == letter, orElse: () => OptionDraft(letter: letter));
  return [...options.where((o) => o.letter != letter), cur.copyWith(text: text, rationale: rationale)]..sort((a, b) => a.letter.compareTo(b.letter));
}

/// Whether a question has recorded content beyond the one-line row (text, html, option texts/rationales, explanation).
bool hasContent(QuestionDraft r) {
  if (r.text.trim().isNotEmpty || r.html.trim().isNotEmpty || r.explanation.trim().isNotEmpty) return true;
  return r.type == 'CHOICE' && optionRows(r).any((o) => o.hasText);
}

/// The options sent for a row: CHOICE only, letters within the labels, rows with some content.
List<Json> requestOptions(QuestionDraft r) {
  if (r.type != 'CHOICE') return [];
  return [
    for (final o in optionRows(r))
      if (o.hasText) {'letter': o.letter, 'text': o.text.trim().isNotEmpty ? o.text : null, 'rationale': o.rationale.trim().isNotEmpty ? o.rationale : null},
  ];
}

/// The same position in a new label set of equal size ("B" with AB → TF gives "F"); otherwise the value stays.
String? relabel(String? value, String oldLabels, String newLabels) {
  if (value == null || value.isEmpty || oldLabels.length != newLabels.length) return value;
  final i = oldLabels.indexOf(value);
  return i < 0 ? value : newLabels[i];
}

/// A row with a new label set: with the same number of labels the key and the option texts move with their position
/// (the server renames stored answers the same way); otherwise a key outside the new set is cleared.
QuestionDraft withLabels(QuestionDraft r, String raw) {
  final oldLabels = validLabels(r.labels);
  final next = normalizeLabels(raw);
  if (next == null || next == oldLabels) {
    final ok = r.correctChoice != null && (next ?? '').contains(r.correctChoice!);
    return r.copyWith(labels: raw, correctChoice: ok ? r.correctChoice : null);
  }
  if (next.length == oldLabels.length) {
    final options = [for (final o in r.options) o.copyWith(letter: relabel(o.letter, oldLabels, next) ?? o.letter)];
    return r.copyWith(labels: raw, correctChoice: relabel(r.correctChoice, oldLabels, next), options: options);
  }
  final ok = r.correctChoice != null && next.contains(r.correctChoice!);
  return r.copyWith(labels: raw, correctChoice: ok ? r.correctChoice : null);
}

/// Generate [count] rows (clamped to 0..[maxQuestions]).
List<QuestionDraft> bulkRows({required num count, required String type, required String labels, required double points, required String topic}) {
  final n = count.isFinite ? count.truncate().clamp(0, maxQuestions) : 0;
  return [for (var i = 0; i < n; i++) newRow(type: type, topic: topic.trim(), maxPoints: points, labels: validLabels(labels))];
}

/// Keep only letters and digits (upper-cased); whitespace and punctuation are ignored.
String parseKey(String input) => input.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

class KeyResult {
  const KeyResult({required this.rows, required this.applied, required this.choiceTotal, required this.letters, required this.outOfRange, required this.extra});
  final List<QuestionDraft> rows;

  /// Letters that were set on a question.
  final int applied;

  /// Number of CHOICE questions.
  final int choiceTotal;

  /// Letters parsed from the input.
  final int letters;

  /// 1-based question numbers whose letter is not one of the question's labels (their key is left empty).
  final List<int> outOfRange;

  /// Letters left over after all CHOICE questions were used.
  final int extra;
}

/// Apply a letter string in order to the CHOICE questions; questions beyond the string are left untouched.
KeyResult applyKey(List<QuestionDraft> rows, String input) {
  final letters = parseKey(input);
  var li = 0, applied = 0, choiceTotal = 0;
  final outOfRange = <int>[];
  final out = <QuestionDraft>[];
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    if (r.type != 'CHOICE') {
      out.add(r);
      continue;
    }
    choiceTotal++;
    if (li >= letters.length) {
      out.add(r);
      continue;
    }
    final letter = letters[li++];
    if (lettersOf(r).contains(letter)) {
      applied++;
      out.add(r.copyWith(correctChoice: letter));
    } else {
      outOfRange.add(i + 1);
      out.add(r.copyWith(correctChoice: null));
    }
  }
  final extra = letters.length - choiceTotal;
  return KeyResult(rows: out, applied: applied, choiceTotal: choiceTotal, letters: letters.length, outOfRange: outOfRange, extra: extra < 0 ? 0 : extra);
}

/// Current key as a string for review: one char per CHOICE question, "·" where unset.
String keyString(List<QuestionDraft> rows) => rows.where((r) => r.type == 'CHOICE').map((r) => r.correctChoice ?? '·').join();

double totalPoints(List<QuestionDraft> rows) =>
    roundTo2(rows.fold<double>(0, (s, r) => s + (r.maxPoints != null && r.maxPoints! > 0 ? r.maxPoints! : 0)));

/// Printed label of each row ("1", "2", "3a", …) in the current order.
List<String> rowLabels(List<QuestionDraft> rows) => printedLabels(rows.map((r) => (r.groupKey, r.subLabel))).labels;

/// Group keys in the order of their first row.
List<String> groupOrder(List<QuestionDraft> rows) {
  final seen = <String>[];
  for (final r in rows) {
    if (r.groupKey != null && !seen.contains(r.groupKey)) seen.add(r.groupKey!);
  }
  return seen;
}

/// Index of the first row of each group (where its header is shown).
Map<String, int> groupStarts(List<QuestionDraft> rows) {
  final m = <String, int>{};
  for (var i = 0; i < rows.length; i++) {
    final k = rows[i].groupKey;
    if (k != null) m.putIfAbsent(k, () => i);
  }
  return m;
}

/// Group keys whose rows are not consecutive (the server rejects these).
List<String> splitGroups(List<QuestionDraft> rows) {
  final closed = <String>{};
  final bad = <String>{};
  String? open;
  for (final r in rows) {
    if (r.groupKey != open) {
      if (open != null) closed.add(open);
      open = r.groupKey;
      if (open != null && closed.contains(open)) bad.add(open);
    }
  }
  return bad.toList();
}

/// Groups still referenced by a row; others are dropped (the server removes them anyway).
List<GroupDraft> pruneGroups(List<QuestionDraft> rows, List<GroupDraft> groups) {
  final used = {for (final r in rows) r.groupKey};
  return groups.where((g) => used.contains(g.key)).toList();
}

/// Moves the group's rows together so they are consecutive, in their current relative order, at the first row's place.
List<QuestionDraft> gatherGroup(List<QuestionDraft> rows, String groupKey) {
  final first = rows.indexWhere((r) => r.groupKey == groupKey);
  if (first < 0) return rows;
  final members = rows.where((r) => r.groupKey == groupKey).toList();
  final rest = rows.where((r) => r.groupKey != groupKey).toList();
  return [...rest.sublist(0, first), ...members, ...rest.sublist(first)];
}

/// Validation errors (Turkish), mirroring spec §3.3.
List<String> validate(String title, List<QuestionDraft> rows, [List<GroupDraft> groups = const []]) {
  final errs = <String>[];
  final t = title.trim();
  if (t.isEmpty) {
    errs.add('Başlık boş olamaz.');
  } else if (t.length > 200) {
    errs.add('Başlık en fazla 200 karakter olabilir.');
  }
  if (rows.length > maxQuestions) errs.add('En fazla $maxQuestions soru eklenebilir.');
  final printed = printedLabels(rows.map((r) => (r.groupKey, r.subLabel)));
  final labels = printed.labels;
  final groupKeys = {for (final g in groups) g.key};
  final subLabels = <String, Set<String>>{};
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    final n = labels[i];
    final p = r.maxPoints;
    if (p == null || !p.isFinite || p <= 0 || p > maxPointsLimit) {
      errs.add("Soru $n: puan 0'dan büyük ve en fazla $maxPointsLimit olmalı.");
    }
    if (r.type == 'CHOICE') {
      if (!labelsOk(r.labels)) {
        errs.add('Soru $n: seçenek etiketleri $minLabels ile $maxLabels arasında, birbirinden farklı harf ya da rakam olmalı.');
      } else if ((r.correctChoice ?? '').isNotEmpty && !lettersOf(r).contains(r.correctChoice)) {
        errs.add('Soru $n: doğru cevap (${r.correctChoice}) seçenekler arasında değil.');
      }
    }
    if (r.text.length > maxText) errs.add('Soru $n: metin en fazla $maxText karakter olabilir.');
    if (r.html.length > maxHtml) errs.add('Soru $n: HTML içerik çok büyük (en fazla $maxHtml karakter).');
    if (r.explanation.length > maxExplanation) errs.add('Soru $n: cevap açıklaması en fazla $maxExplanation karakter olabilir.');
    if (r.type == 'CHOICE') {
      for (final o in optionRows(r)) {
        if (o.text.length > maxOptionText) errs.add('Soru $n: ${o.letter} seçeneği en fazla $maxOptionText karakter olabilir.');
        if (o.rationale.length > maxRationale) errs.add('Soru $n: ${o.letter} açıklaması en fazla $maxRationale karakter olabilir.');
      }
    }
    if (r.topic.trim().length > 120) errs.add('Soru $n: konu en fazla 120 karakter olabilir.');
    final gk = r.groupKey;
    if (gk != null && gk.isNotEmpty) {
      if (!groupKeys.contains(gk)) errs.add('Soru $n: bağlı olduğu grup bulunamadı.');
      final sub = r.subLabel.trim();
      if (sub.length > maxSubLabel) errs.add('Soru $n: alt soru etiketi en fazla $maxSubLabel karakter olabilir.');
      if (sub.isNotEmpty) {
        final set = subLabels.putIfAbsent(gk, () => <String>{});
        if (!set.add(sub)) errs.add('Soru $n: alt soru etiketi ($sub) grupta tekrar ediyor.');
      }
    }
  }
  for (final g in groups) {
    if (g.text.length > maxText) errs.add('Grup metni en fazla $maxText karakter olabilir.');
    if (g.html.length > maxHtml) errs.add('Grup HTML içeriği çok büyük (en fazla $maxHtml karakter).');
  }
  for (final k in splitGroups(rows)) {
    errs.add('Grup ${printed.groupNumbers[k] ?? ''}: bir grubun soruları ardışık olmalı (araya başka soru girmemeli).');
  }
  return errs;
}

/// Points as the request carries them: whole numbers without a fraction.
num _jsonNum(double v) => v == v.truncateToDouble() ? v.toInt() : v;

/// Body of POST /api/courses/{id}/exams and PUT /api/exams/{id}.
Json buildExamRequest(String title, String examDate, List<QuestionDraft> rows, [List<GroupDraft> groups = const []]) {
  final questions = <Json>[
    for (final r in rows)
      () {
        final choice = r.type == 'CHOICE';
        final labels = choice ? validLabels(r.labels) : null;
        return <String, dynamic>{
          if (r.id != null) 'id': r.id,
          'type': r.type,
          'text': r.text.trim().isNotEmpty ? r.text : null,
          'topic': r.topic.trim().isNotEmpty ? r.topic.trim() : null,
          'maxPoints': _jsonNum(r.maxPoints ?? 0),
          'choiceCount': labels?.length,
          'choiceLabels': labels,
          'correctChoice': choice ? r.correctChoice : null,
          'topicIds': r.topicIds,
          if (r.groupKey != null && r.groupKey!.isNotEmpty) ...{'groupRef': r.groupKey, 'subLabel': r.subLabel.trim().isNotEmpty ? r.subLabel.trim() : null},
          if (r.contentEdited) ...{
            'options': requestOptions(r),
            'explanation': r.explanation.trim().isNotEmpty ? r.explanation : null,
            'html': r.html.trim().isNotEmpty ? r.html : '',
          },
        };
      }(),
  ];
  final groupReqs = <Json>[
    for (final g in pruneGroups(rows, groups))
      {if (g.id != null) 'id': g.id, 'ref': g.key, 'text': g.text.trim().isNotEmpty ? g.text : null, 'html': g.html.trim().isNotEmpty ? g.html : null},
  ];
  return {'title': title.trim(), 'examDate': examDate.isNotEmpty ? examDate : null, 'questions': questions, if (groupReqs.isNotEmpty) 'groups': groupReqs};
}

/// Existing questions that were removed or changed type (their answers are deleted on save).
({int removed, int typeChanged}) destructiveChanges(List<ExamQuestion> original, List<QuestionDraft> rows) {
  final byId = {for (final r in rows) if (r.id != null) r.id!: r};
  var removed = 0, typeChanged = 0;
  for (final q in original) {
    final r = byId[q.id];
    if (r == null) {
      removed++;
    } else if (r.type != q.type) {
      typeChanged++;
    }
  }
  return (removed: removed, typeChanged: typeChanged);
}

/// Effective topics of a row that come from its pool question, not from its explicit `topicIds`.
List<Topic> inheritedTopics(QuestionDraft r) => r.effectiveTopics.where((t) => !r.topicIds.contains(t.id)).toList();

/// Distinct non-empty trimmed topics in first-use order.
List<String> topicsOf(List<QuestionDraft> rows) {
  final seen = <String>{};
  for (final r in rows) {
    final t = r.topic.trim();
    if (t.isNotEmpty) seen.add(t);
  }
  return seen.toList();
}

List<T> moveRow<T>(List<T> rows, int index, int delta) {
  final j = index + delta;
  if (index < 0 || index >= rows.length || j < 0 || j >= rows.length) return rows;
  final copy = [...rows];
  final t = copy[index];
  copy[index] = copy[j];
  copy[j] = t;
  return copy;
}

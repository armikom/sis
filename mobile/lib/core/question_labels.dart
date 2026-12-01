/// Numbering and option labels of exam questions, shared by the staff screens and the student review.
/// Mirrors the server (ExamLabels) and the web client (shared/question-labels.ts): questions are stored in entry
/// order; a group of sub-questions takes one printed number, so Q1, Q2, group(Q3, Q4), Q5 print as 1, 2, 3a, 3b, 4.
library;

const defaultLabels = 'ABCDEFGHIJ';
const minLabels = 2;
const maxLabels = 10;

/// Label sets offered in the editor: (labels, display name).
const labelPresets = <(String, String)>[
  ('ABCD', 'A–D'),
  ('ABCDE', 'A–E'),
  ('ABC', 'A–C'),
  ('AB', 'A–B'),
  ('ABCDEF', 'A–F'),
  ('DY', 'D / Y'),
  ('TF', 'T / F'),
  ('10', '1 / 0'),
  ('EH', 'E / H'),
];

/// Option labels of a question as single characters: stored labels, else A.. of choiceCount, else none.
List<String> optionLabels({required String type, String? choiceLabels, int? choiceCount}) {
  if (type != 'CHOICE') return const [];
  final stored = (choiceLabels ?? '').trim();
  if (stored.isNotEmpty) return stored.split('');
  final n = (choiceCount ?? 0).clamp(0, maxLabels);
  return defaultLabels.substring(0, n).split('');
}

/// One upper-case letter or digit.
bool isLabel(String? s) => s != null && RegExp(r'^[A-Z0-9]$').hasMatch(s);

/// Labels of a student-review question: stored labels, else the letters seen in the options / answer counts.
List<String> reviewLabels({required String type, String? choiceLabels, Iterable<String> optionLetters = const [], Iterable<String> countKeys = const []}) {
  if (type != 'CHOICE') return const [];
  final stored = (choiceLabels ?? '').trim();
  if (stored.isNotEmpty) return stored.split('');
  final seen = <String>{};
  for (final l in optionLetters) {
    if (l.isNotEmpty) seen.add(l.toUpperCase());
  }
  for (final k in countKeys) {
    if (isLabel(k)) seen.add(k.toUpperCase());
  }
  return seen.toList()..sort();
}

/// Normalises a label set as typed: separators (whitespace , / |) dropped, letters upper-cased. Null unless
/// [minLabels]..[maxLabels] distinct characters from A-Z / 0-9 remain (same rule as the server).
String? normalizeLabels(String raw) {
  final s = raw.replaceAll(RegExp(r'[\s,/|]+'), '').toUpperCase();
  if (s.length < minLabels || s.length > maxLabels) return null;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (!RegExp(r'[A-Z0-9]').hasMatch(c) || s.indexOf(c) != i) return null;
  }
  return s;
}

/// "A–D" for ABCD, "D/Y" for DY.
String describeLabels(String labels) {
  if (labels.isEmpty) return '';
  if (labels.length >= 3 && defaultLabels.startsWith(labels)) return '${labels[0]}–${labels[labels.length - 1]}';
  return labels.split('').join('/');
}

/// a, b, …, z, aa, ab, …
String autoSubLabel(int index) {
  var s = '';
  var i = index;
  do {
    s = String.fromCharCode(97 + (i % 26)) + s;
    i = (i ~/ 26) - 1;
  } while (i >= 0);
  return s;
}

/// Printed labels of items in entry order ("1", "2", "3a", "3b", "4"). Each item: (groupKey or null, subLabel or null).
/// Returns the labels and the printed number of every group key.
({List<String> labels, Map<Object, int> groupNumbers}) printedLabels(Iterable<(Object? groupKey, String? subLabel)> items) {
  final groupNumbers = <Object, int>{};
  final indexInGroup = <Object, int>{};
  final labels = <String>[];
  var n = 0;
  for (final (key, subLabel) in items) {
    if (key == null) {
      labels.add('${++n}');
      continue;
    }
    groupNumbers.putIfAbsent(key, () => ++n);
    final i = indexInGroup[key] ?? 0;
    indexInGroup[key] = i + 1;
    final sub = (subLabel ?? '').trim().isNotEmpty ? subLabel!.trim() : autoSubLabel(i);
    labels.add('${groupNumbers[key]}$sub');
  }
  return (labels: labels, groupNumbers: groupNumbers);
}

/// The label the server sent, or the position for older servers.
String questionLabel(Map<String, dynamic> q) {
  final l = q['label']?.toString().trim() ?? '';
  return l.isNotEmpty ? l : '${q['position'] ?? ''}';
}

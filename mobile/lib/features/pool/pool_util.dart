import 'dart:convert';

import '../../core/api.dart' show Json;
import '../../core/json.dart';
import '../../ui/html.dart';

/// Pure helpers of the question pool (port of the web client's `pool-util.ts` and of `findSection` in
/// `shared/topics/topic.ts`). No widgets here, so everything is unit-tested in `test/pool/`.

const letters = ['A', 'B', 'C', 'D'];

/// `option_a`…`option_d` of a question by letter.
String optionOf(Json q, String letter) => q.str('option_${letter.toLowerCase()}');

/// `rationale_a`…`rationale_d` of a question by letter ("" while hidden).
String rationaleOf(Json q, String letter) => q.str('rationale_${letter.toLowerCase()}');

/// Two levels on screen: a comment and its replies. A reply to a reply is shown under the same first comment.
List<({Json root, List<Json> replies})> threadTree(List<Json> comments) {
  final byId = <int, Json>{for (final c in comments) c.integer('id'): c};
  Json rootOf(Json c) {
    final seen = <int>{};
    while (true) {
      final parent = c.intOrNull('parent_id');
      final id = c.integer('id');
      if (parent == null || !byId.containsKey(parent) || seen.contains(id)) return c;
      seen.add(id);
      c = byId[parent]!;
    }
  }

  final roots = comments.where((c) {
    final parent = c.intOrNull('parent_id');
    return parent == null || !byId.containsKey(parent);
  });
  return [
    for (final root in roots) (root: root, replies: [for (final c in comments) if (!identical(c, root) && identical(rootOf(c), root)) c]),
  ];
}

/// The next approved question the student has not answered: the first after [currentId], else the first one.
int? nextTodo(List<Json> list, int currentId) {
  final todo = [
    for (final x in list)
      if (x.str('status') == 'APPROVED' && !x.flag('mine') && !x.flag('attempted') && x.integer('id') != currentId) x.integer('id'),
  ];
  for (final id in todo) {
    if (id > currentId) return id;
  }
  return todo.isEmpty ? null : todo.first;
}

/// The stored automatic-check JSON, or null when missing or broken.
Json? parseAiReview(String? review) {
  if (review == null || review.isEmpty) return null;
  try {
    final r = jsonDecode(review);
    return r is Map ? Map<String, dynamic>.from(r) : null;
  } catch (_) {
    return null;
  }
}

/// Sum of the per-chapter draw counts of the exam builder (numbers, numeric strings; anything else counts 0).
int examTotal(Map<dynamic, dynamic> counts) {
  var sum = 0;
  for (final v in counts.values) {
    if (v is num) {
      sum += v.toInt();
    } else if (v is String) {
      sum += int.tryParse(v.trim()) ?? 0;
    }
  }
  return sum;
}

/// A JSON array of strings, tolerant of anything else (the AI review's `issues`).
List<String> stringList(dynamic v) => v is List ? [for (final e in v) e.toString()] : const [];

/* ---------- chapter text: sections ---------- */

/// One piece of a chapter text: a heading (level 1–4) with the text up to the next heading. The text before the
/// first heading has [level] 0 and an empty [id]. [id] is the heading id of the web client (`slug` of its text).
class DocSection {
  const DocSection({required this.id, required this.level, required this.title, required this.markdown});
  final String id;
  final int level;
  final String title;
  final String markdown;
}

final _atxHeading = RegExp(r'^ {0,3}(#{1,4})[ \t]+(.+?)[ \t]*#*[ \t]*$');
final _fence = RegExp(r'^ {0,3}(```|~~~)');

/// The visible text of a Markdown heading line ("## 2. **Static** testing" → "2. Static testing").
String headingText(String headingLine) => htmlToText(markdownToHtml(headingLine));

/// Splits a chapter text at its h1–h4 headings (headings inside fenced code blocks are text). Each section is
/// rendered as its own widget so the screen can scroll to it.
List<DocSection> splitDocSections(String? markdown) {
  final text = (markdown ?? '').replaceAll('\r\n', '\n');
  if (text.trim().isEmpty) return const [];
  final out = <DocSection>[];
  var id = '', title = '', level = 0;
  final buf = <String>[];
  String? fence;

  void flush() {
    final body = buf.join('\n');
    if (level > 0 || body.trim().isNotEmpty) out.add(DocSection(id: id, level: level, title: title, markdown: body));
    buf.clear();
  }

  for (final line in text.split('\n')) {
    final f = _fence.firstMatch(line);
    if (f != null) {
      if (fence == null) {
        fence = f.group(1);
      } else if (fence == f.group(1)) {
        fence = null;
      }
    }
    final h = fence == null && f == null ? _atxHeading.firstMatch(line) : null;
    if (h != null) {
      flush();
      level = h.group(1)!.length;
      title = headingText(line);
      id = slug(title);
    }
    buf.add(line);
  }
  flush();
  return out;
}

/// Index of the section with heading id [fragment], or -1. When the exact id is missing (the title changed
/// slightly, or the other language is shown), the first section whose id starts with the same section number
/// ("4-…") is used — unless [exactOnly].
int findSection(List<DocSection> sections, String fragment, {bool exactOnly = false}) {
  if (fragment.isEmpty) return -1;
  final exact = sections.indexWhere((s) => s.level > 0 && s.id == fragment);
  if (exact >= 0 || exactOnly) return exact;
  final num = RegExp(r'^(\d+)-').firstMatch(fragment)?.group(1);
  return num == null ? -1 : sections.indexWhere((s) => s.level > 0 && s.id.startsWith('$num-'));
}

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/json.dart';
import '../core/store.dart';
import 'html.dart';
import 'widgets.dart';

/// A chapter topic (a numbered "## N. Title" section of a chapter text) in one shape for every screen.
/// The pool endpoints send it snake_case, the exam/result endpoints camelCase: [Topic.fromPool] / [Topic.fromApi]
/// are the only mapping points.
class Topic {
  const Topic({required this.id, this.chapterId, this.chapterNumber, this.chapterTitle = '', required this.number, this.titleEn = '', this.titleTr = ''});

  /// Pool shape (`title_en`, `chapter_id`…). [chapter] fills the chapter fields for topics listed inside a chapter.
  factory Topic.fromPool(Json t, {int? chapterId, int? chapterNumber, String? chapterTitle}) => Topic(
        id: t.integer('id'),
        chapterId: t.intOrNull('chapter_id') ?? chapterId,
        chapterNumber: t.intOrNull('chapter_number') ?? chapterNumber,
        chapterTitle: t.strOrNull('chapter_title') ?? chapterTitle ?? '',
        number: t.integer('number'),
        titleEn: t.str('title_en'),
        titleTr: t.str('title_tr'),
      );

  /// Exam/result shape (`titleEn`, `chapterId`…).
  factory Topic.fromApi(Json t) => Topic(
        id: t.integer('id'),
        chapterId: t.intOrNull('chapterId'),
        chapterNumber: t.intOrNull('chapterNumber'),
        chapterTitle: t.str('chapterTitle'),
        number: t.integer('number'),
        titleEn: t.str('titleEn'),
        titleTr: t.str('titleTr'),
      );

  static List<Topic> listFromPool(dynamic list, {int? chapterId, int? chapterNumber, String? chapterTitle}) =>
      [for (final t in asJsonList(list)) Topic.fromPool(t, chapterId: chapterId, chapterNumber: chapterNumber, chapterTitle: chapterTitle)];
  static List<Topic> listFromApi(dynamic list) => [for (final t in asJsonList(list)) Topic.fromApi(t)];

  final int id;
  final int? chapterId, chapterNumber;
  final String chapterTitle;
  final int number;
  final String titleEn, titleTr;

  /// The title in a language ('en' | 'tr'), falling back to the other one.
  String title(String lang) => lang == 'tr' ? (titleTr.isNotEmpty ? titleTr : titleEn) : (titleEn.isNotEmpty ? titleEn : titleTr);

  /// The section heading as it appears in the chapter text: "4. Infeasible test requirements".
  String heading(String lang) => '$number. ${title(lang)}';

  /// Chip text: "W5 · 4. Infeasible test requirements" (W = week / chapter number).
  String label(String lang) => chapterNumber != null ? 'W$chapterNumber · ${heading(lang)}' : heading(lang);

  /// Heading id of the section in the rendered chapter text.
  String fragment(String lang) => slug(heading(lang));
}

/// The remembered reading language of chapter texts ('en' by default), shared with the chapter screen.
String preferredLang() => Store.get('docLang') == 'tr' ? 'tr' : 'en';
Future<void> setPreferredLang(String lang) => Store.set('docLang', lang);

/// [want] when that text has content, else the other language when it has, else [want].
String pickLang(String want, String? en, String? tr) {
  bool has(String l) => ((l == 'en' ? en : tr) ?? '').trim().isNotEmpty;
  if (has(want)) return want;
  final other = want == 'en' ? 'tr' : 'en';
  return has(other) ? other : want;
}

/// Topics grouped by chapter for pickers: the chapter [firstChapterId] first, then by chapter number.
List<({int? chapterId, String label, List<Topic> topics})> groupTopicsByChapter(List<Topic> topics, {int? firstChapterId}) {
  final groups = <int?, ({int? chapterId, int number, String label, List<Topic> topics})>{};
  for (final t in topics) {
    final g = groups.putIfAbsent(
        t.chapterId,
        () => (
              chapterId: t.chapterId,
              number: t.chapterNumber ?? 1 << 30,
              label: t.chapterTitle.isNotEmpty ? t.chapterTitle : (t.chapterNumber != null ? 'W${t.chapterNumber}' : ''),
              topics: <Topic>[],
            ));
    g.topics.add(t);
  }
  final list = groups.values.toList();
  for (final g in list) {
    g.topics.sort((a, b) => a.number.compareTo(b.number));
  }
  list.sort((a, b) {
    if (firstChapterId != null && (a.chapterId == firstChapterId) != (b.chapterId == firstChapterId)) return a.chapterId == firstChapterId ? -1 : 1;
    return a.number.compareTo(b.number);
  });
  return [for (final g in list) (chapterId: g.chapterId, label: g.label, topics: g.topics)];
}

/// Section Markdown for the preview: a first heading line with the section's own number is dropped
/// (the dialog shows it as its title).
String stripLeadingHeading(String? markdown, int number) {
  final text = markdown ?? '';
  final m = RegExp(r'^\s*#{1,6}\s+(\d+)[.)]?\s[^\n]*\n?').firstMatch(text);
  return m != null && int.tryParse(m.group(1)!) == number ? text.substring(m.end) : text;
}

/// Topics as small chips ("W5 · 4. Infeasible test requirements"); a tap opens the preview.
class TopicChips extends StatelessWidget {
  const TopicChips(this.topics, {super.key, this.lang});
  final List<Topic> topics;

  /// Title language; default: the remembered reading language.
  final String? lang;

  @override
  Widget build(BuildContext context) {
    if (topics.isEmpty) return const SizedBox.shrink();
    final l = lang ?? preferredLang();
    final c = context.sis;
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final t in topics)
        Tooltip(
          message: 'Konuyu önizle / Preview the topic',
          child: Material(
            color: c.primarySoft,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => showTopicPreview(context, t.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.bookmark_outline, size: 13, color: c.primary),
                  const SizedBox(width: 5),
                  Flexible(child: Text(t.label(l), style: context.text.labelMedium!.copyWith(color: c.primary, fontWeight: FontWeight.w500))),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Multi-select of topics, grouped by chapter ([firstChapterId] first and open).
class TopicPicker extends StatelessWidget {
  const TopicPicker({super.key, required this.topics, required this.selected, required this.onChanged, this.firstChapterId, this.lang});
  final List<Topic> topics;
  final List<int> selected;
  final ValueChanged<List<int>> onChanged;
  final int? firstChapterId;
  final String? lang;

  @override
  Widget build(BuildContext context) {
    if (topics.isEmpty) {
      return Text('Bu ders için konu yok. Konular bölüm metinlerindeki numaralı "## N. Başlık" başlıklarından gelir.', style: context.text.bodySmall);
    }
    final l = lang ?? preferredLang();
    final groups = groupTopicsByChapter(topics, firstChapterId: firstChapterId);
    final on = selected.toSet();
    return DecoratedBox(
      decoration: BoxDecoration(border: Border.all(color: context.sis.line), borderRadius: BorderRadius.circular(10), color: context.sis.surface),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text('${selected.length} konu seçili / ${selected.length} topics selected', style: context.text.bodySmall),
        ),
        for (var i = 0; i < groups.length; i++)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: PageStorageKey('tpk-${groups[i].chapterId}'),
              initiallyExpanded: (i == 0 && firstChapterId != null) || groups.length == 1 || groups[i].topics.any((t) => on.contains(t.id)),
              tilePadding: const EdgeInsets.symmetric(horizontal: 12),
              dense: true,
              title: Text('${groups[i].label}  (${groups[i].topics.where((t) => on.contains(t.id)).length}/${groups[i].topics.length})', style: context.text.titleSmall),
              children: [
                for (final t in groups[i].topics)
                  CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: on.contains(t.id),
                    title: Text(t.heading(l), style: context.text.bodyMedium),
                    onChanged: (v) => onChanged(v == true ? [...selected.where((x) => x != t.id), t.id] : selected.where((x) => x != t.id).toList()),
                  ),
              ],
            ),
          ),
      ]),
    );
  }
}

/// Quick preview of one topic (GET /api/pool/topics/{id}): the section text in English / Turkish, with links to
/// the chapter and to practising the topic when the course pool is open to the person.
Future<void> showTopicPreview(BuildContext context, int topicId) {
  final router = GoRouter.of(context);
  return showAdaptiveSheet<void>(
    context,
    title: 'Konu / Topic',
    maxWidth: 720,
    builder: (sheetContext) => _TopicPreview(topicId: topicId, router: router),
  );
}

class _TopicPreview extends StatefulWidget {
  const _TopicPreview({required this.topicId, required this.router});
  final int topicId;
  final GoRouter router;
  @override
  State<_TopicPreview> createState() => _TopicPreviewState();
}

class _TopicPreviewState extends State<_TopicPreview> {
  Json? _topic;
  String? _error;
  String _lang = preferredLang();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final t = await api.getMap('/api/pool/topics/${widget.topicId}');
      if (!mounted) return;
      setState(() {
        _lang = pickLang(preferredLang(), t.strOrNull('content_en'), t.strOrNull('content_tr'));
        _topic = t;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Notice(_error!, tone: Tone.danger);
    final t = _topic;
    if (t == null) return const LoadingView();
    final topic = Topic.fromPool(t);
    final markdown = stripLeadingHeading(_lang == 'tr' ? t.strOrNull('content_tr') : t.strOrNull('content_en'), topic.number);
    final courseId = t.integer('course_id');
    final canNavigate = auth.isAdmin || (auth.course(courseId)?.poolEnabled ?? false);
    final chapterPath = '/courses/$courseId/pool/chapters/${t.integer('chapter_id')}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('W${t.integer('chapter_number')} · ${t.str('chapter_title')}', style: context.text.bodySmall),
      const SizedBox(height: 2),
      Text(topic.heading(_lang), style: context.text.titleLarge),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'tr', label: Text('Türkçe'))],
          selected: {_lang},
          onSelectionChanged: (s) {
            setState(() => _lang = s.first);
            setPreferredLang(s.first);
          },
        ),
      ),
      const SizedBox(height: 12),
      if (markdown.trim().isEmpty)
        Text('Bu konunun metni henüz yok. / The text of this topic is not available yet.', style: context.text.bodyMedium!.copyWith(color: context.sis.muted))
      else
        MarkdownView(markdown),
      const SizedBox(height: 16),
      if (canNavigate)
        Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
          OutlinedButton(
            onPressed: () {
              Navigator.pop(context);
              widget.router.go(Uri(path: chapterPath, queryParameters: {'lang': _lang}, fragment: topic.fragment(_lang)).toString());
            },
            child: const Text('Bölümde aç / Open in chapter'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              widget.router.go(Uri(path: chapterPath, queryParameters: {'tab': 'questions', 'topic': '${topic.id}'}).toString());
            },
            child: const Text('Bu konudan soru çöz / Practise this topic'),
          ),
        ])
      else
        Text('Bu dersin soru havuzu kapalı; yalnızca önizleme. / The question pool of this course is closed; preview only.', style: context.text.bodySmall),
    ]);
  }
}

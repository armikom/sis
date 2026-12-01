import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api.dart';
import '../../../core/json.dart';
import '../../../ui/html.dart';
import '../../../ui/topics.dart';
import '../../../ui/widgets.dart';
import '../pool_api.dart';
import '../pool_frame.dart';
import '../pool_messages.dart';
import '../pool_util.dart';
import '../pool_widgets.dart';

/// Staff: approve / send back / reject the questions of the course.
class ReviewPage extends StatelessWidget {
  const ReviewPage({super.key, required this.courseId});
  final int courseId;
  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: courseId,
        title: PmReview.title,
        section: PoolSection.review,
        staffOnly: true,
        builder: (context, me) => _Review(me: me),
      );
}

class _Review extends StatefulWidget {
  const _Review({required this.me});
  final PoolMe me;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  String _status = 'PENDING';
  int? _chapterId;
  List<Json> _chapters = const [];
  Map<String, int> _counts = const {};
  List<Json>? _questions;
  String _error = '';
  final _notes = <int, TextEditingController>{};
  List<Topic> _courseTopics = const [];
  int? _editing;
  List<int> _draftTopics = const [];
  bool _savingTopics = false;

  /// Question whose decision is being sent.
  int? _deciding;
  Timer? _timer;
  int _request = 0;

  int get _courseId => widget.me.courseId;

  @override
  void initState() {
    super.initState();
    poolApi.courseTopics(_courseId).then((list) {
      if (mounted) setState(() => _courseTopics = Topic.listFromPool(list));
    }, onError: (Object _) {});
    poolApi.chapters(_courseId).then((list) {
      if (mounted) setState(() => _chapters = list);
    }, onError: (Object _) {});
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _notes.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _note(int id) => _notes.putIfAbsent(id, TextEditingController.new);

  void _setCounts(List<Json> counts) {
    _counts = {for (final c in counts) c.str('status'): c.integer('count')};
    setPoolPending(_courseId, _counts['PENDING'] ?? 0);
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() => _error = '');
    try {
      final r = await Future.wait<List<Json>>([
        poolApi.staffQuestions(_courseId, _status, chapterId: _chapterId),
        poolApi.questionCounts(_courseId),
      ]);
      if (!mounted || request != _request) return;
      setState(() {
        _questions = r[0];
        _setCounts(r[1]);
      });
    } catch (e) {
      if (mounted && request == _request) {
        setState(() {
          _error = errorText(e);
          _questions ??= const [];
        });
      }
    }
  }

  void _pick(String status) {
    setState(() {
      _status = status;
      _questions = null;
      _editing = null;
    });
    _load();
  }

  void _startEdit(Json q) => setState(() {
        _draftTopics = [for (final t in asJsonList(q['topics'])) t.integer('id')];
        _editing = q.integer('id');
      });

  /// PUT …/questions/{id}/topics; the reply may be the topics, `{topics}`, or nothing (then built from the course list).
  Future<void> _saveTopics(Json q) async {
    final id = q.integer('id');
    final ids = _draftTopics;
    setState(() {
      _savingTopics = true;
      _error = '';
    });
    try {
      final res = await poolApi.setQuestionTopics(_courseId, id, ids);
      final List<Json> topics;
      if (res is List) {
        topics = asJsonList(res);
      } else if (res is Map && res['topics'] is List) {
        topics = asJsonList(res['topics']);
      } else {
        topics = [
          for (final t in _courseTopics)
            if (ids.contains(t.id))
              {'id': t.id, 'chapter_id': t.chapterId ?? 0, 'chapter_number': t.chapterNumber ?? 0, 'chapter_title': t.chapterTitle, 'number': t.number, 'title_en': t.titleEn, 'title_tr': t.titleTr},
        ];
      }
      if (!mounted) return;
      setState(() {
        q['topics'] = topics;
        _editing = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = PmReview.questionError(id, errorText(e)));
    }
    if (mounted) setState(() => _savingTopics = false);
  }

  /// [action]: APPROVE | REVISE | REJECT. The note is needed for the last two (the server says so).
  Future<void> _decide(Json q, String action) async {
    final id = q.integer('id');
    setState(() {
      _error = '';
      _deciding = id;
    });
    try {
      await poolApi.decide(_courseId, id, action, _notes[id]?.text ?? '');
      if (!mounted) return;
      setState(() => _questions = [...?_questions?.where((x) => x.integer('id') != id)]);
      final counts = await poolApi.questionCounts(_courseId);
      if (mounted) setState(() => _setCounts(counts));
    } catch (e) {
      if (mounted) setState(() => _error = PmReview.questionError(id, errorText(e)));
    }
    if (mounted) setState(() => _deciding = null);
  }

  /// [what]: ai-check | explain. The AI works in the background: look again a little later.
  Future<void> _rerun(Json q, String what) async {
    try {
      await poolApi.rerun(_courseId, q.integer('id'), what);
      if (!mounted) return;
      setState(() => q['ai_status'] = what == 'ai-check' && widget.me.aiEnabled ? 'RUNNING' : q['ai_status']);
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 6), () {
        if (mounted) _load();
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _push(String path) async {
    await context.push(path);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final questions = _questions;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
        ChoiceTabs<String>(
          items: [for (final (s, label) in PmReview.statuses) (s, '$label (${_counts[s] ?? 0})')],
          selected: _status,
          onSelected: _pick,
        ),
        _ChapterSelect(
          chapters: _chapters,
          value: _chapterId,
          onChanged: (id) {
            setState(() {
              _chapterId = id;
              _questions = null;
            });
            _load();
          },
        ),
      ]),
      const SizedBox(height: 12),
      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice(_error, tone: Tone.danger)),
      if (questions == null)
        const LoadingView()
      else if (questions.isEmpty)
        const EmptyView(message: PmReview.nothing, icon: Icons.fact_check_outlined),
      for (final q in questions ?? const <Json>[]) _card(q),
    ]);
  }

  Widget _card(Json q) {
    final s = context.sis;
    final id = q.integer('id');
    final status = q.str('status');
    final topics = Topic.listFromPool(q['topics']);
    final correct = q.str('correct').trim();
    final explanation = q.str('explanation');
    final busy = _deciding == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SectionCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MetaRow(children: [
            Text('#$id · ${PmReview.week} ${q.integer('chapter_number')}', style: mono(context, size: 12, color: s.muted)),
            TextLink(q.str('author_name'), onTap: () => _push('${widget.me.base}/staff/students/${q.integer('author_id')}')),
            Text('(${q.str('author')})'),
            Text(fmtDateTime(q.date('created_at'))),
            if (q.integer('attempts') > 0) Text(PmReview.answeredCorrectly(q.integer('correct_attempts'), q.integer('attempts'))),
            if (q.integer('open_flags') > 0) Pill(PmReview.openFlags(q.integer('open_flags')), tone: Tone.danger, icon: Icons.flag_outlined),
          ]),
          const SizedBox(height: 8),
          PlainQuestionText(q.str('stem'), style: context.text.titleMedium),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(PmReview.topics, style: context.text.bodySmall),
            if (topics.isNotEmpty) TopicChips(topics) else Text(PmReview.noTopics, style: context.text.bodySmall),
            if (_courseTopics.isNotEmpty && _editing != id) TextLink(PmReview.editTopics, onTap: () => _startEdit(q)),
          ]),
          if (_editing == id) ...[
            const SizedBox(height: 8),
            TopicPicker(topics: _courseTopics, selected: _draftTopics, firstChapterId: q.intOrNull('chapter_id'), onChanged: (ids) => setState(() => _draftTopics = ids)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              FilledButton(onPressed: _savingTopics ? null : () => _saveTopics(q), child: const Text(PmReview.saveTopics)),
              TextButton(onPressed: () => setState(() => _editing = null), child: const Text(PmReview.cancel)),
            ]),
          ],
          const SizedBox(height: 10),
          for (final l in letters)
            OptionCard(
              dense: true,
              letter: l,
              text: optionOf(q, l),
              rationale: rationaleOf(q, l),
              state: correct == l ? OptionState.correct : OptionState.idle,
            ),
          Text('${PmReview.reference} ${q.str('reference')}', style: context.text.bodySmall),
          const SizedBox(height: 8),
          AiReviewBox(status: q.strOrNull('ai_status'), review: q.strOrNull('ai_review')),
          if (q.str('ai_status') == 'SKIPPED') Text(PmReview.noCheck, style: context.text.bodySmall),
          if (explanation.isNotEmpty) ...[
            const SizedBox(height: 8),
            PoolNote(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(PmReview.explanation, style: context.text.labelMedium),
                const SizedBox(height: 4),
                MarkdownView(explanation, style: context.text.bodySmall!.copyWith(color: s.ink, fontSize: 13.5)),
              ]),
            ),
          ],
          if (q.str('instructor_note').isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text('${PmReview.lastNote} ${q.str('instructor_note')}', style: context.text.bodySmall)),
          const SizedBox(height: 10),
          TextField(controller: _note(id), minLines: 2, maxLines: 5, decoration: const InputDecoration(hintText: PmReview.notePlaceholder)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (status != 'APPROVED')
              FilledButton.icon(onPressed: busy ? null : () => _decide(q, 'APPROVE'), icon: const Icon(Icons.check, size: 18), label: const Text(PmReview.approve)),
            if (status != 'NEEDS_REVISION')
              OutlinedButton.icon(onPressed: busy ? null : () => _decide(q, 'REVISE'), icon: const Icon(Icons.undo, size: 18), label: const Text(PmReview.sendBack)),
            if (status != 'REJECTED')
              OutlinedButton.icon(
                onPressed: busy ? null : () => _decide(q, 'REJECT'),
                style: OutlinedButton.styleFrom(foregroundColor: s.danger),
                icon: const Icon(Icons.block, size: 18),
                label: const Text(PmReview.reject),
              ),
            OutlinedButton(onPressed: () => _push('${widget.me.base}/questions/$id/edit'), child: const Text(PmReview.editText)),
            OutlinedButton(onPressed: () => _push('${widget.me.base}/questions/$id'), child: const Text(PmReview.open)),
            TextButton(onPressed: () => _rerun(q, 'ai-check'), child: const Text(PmReview.rerunCheck)),
            if (status == 'APPROVED') TextButton(onPressed: () => _rerun(q, 'explain'), child: const Text(PmReview.rerunExplain)),
          ]),
        ]),
      ),
    );
  }
}

/// "All chapters" or one chapter.
class _ChapterSelect extends StatelessWidget {
  const _ChapterSelect({required this.chapters, required this.value, required this.onChanged});
  final List<Json> chapters;
  final int? value;
  final ValueChanged<int?> onChanged;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 320),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: context.sis.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: context.sis.line)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            // 0 stands for "all chapters" (ids start at 1).
            value: value ?? 0,
            isExpanded: true,
            style: context.text.bodyMedium,
            items: [
              const DropdownMenuItem(value: 0, child: Text(PmReview.allChapters)),
              for (final c in chapters) DropdownMenuItem(value: c.integer('id'), child: Text(c.str('title'), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => onChanged(v == null || v == 0 ? null : v),
          ),
        ),
      );
}

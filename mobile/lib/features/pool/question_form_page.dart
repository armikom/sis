import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/json.dart';
import '../../ui/topics.dart';
import '../../ui/widgets.dart';
import 'pool_api.dart';
import 'pool_frame.dart';
import 'pool_messages.dart';
import 'pool_util.dart';

/// Write a question (…/chapters/:chapterId/new) or change one (…/questions/:id/edit).
class QuestionFormPage extends StatelessWidget {
  const QuestionFormPage({super.key, required this.courseId, this.questionId, this.chapterId});
  final int courseId;

  /// Set on …/questions/:id/edit
  final int? questionId;

  /// Set on …/chapters/:chapterId/new
  final int? chapterId;

  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: courseId,
        title: questionId != null ? PmForm.titleEdit : PmForm.titleNew,
        backTo: questionId != null
            ? '/courses/$courseId/pool/questions/$questionId'
            : '/courses/$courseId/pool/chapters/$chapterId?tab=questions',
        maxWidth: 760,
        builder: (context, me) => _Form(me: me, questionId: questionId, chapterId: chapterId),
      );
}

class _Form extends StatefulWidget {
  const _Form({required this.me, this.questionId, this.chapterId});
  final PoolMe me;
  final int? questionId;
  final int? chapterId;
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  final _stem = TextEditingController();
  final _reference = TextEditingController();
  final _options = {for (final l in letters) l: TextEditingController()};
  final _rationales = {for (final l in letters) l: TextEditingController()};
  String _correct = '';
  int? _chapterId;
  String _chapterTitle = '';
  String _error = '';
  bool _busy = false;
  bool _ready = false;
  bool _checked = false;

  /// All topics of the course (GET …/topics); empty when the course has none or the request fails.
  List<Topic> _courseTopics = const [];
  List<int> _topicIds = const [];

  PoolMe get me => widget.me;

  @override
  void initState() {
    super.initState();
    _chapterId = widget.chapterId;
    _ready = widget.questionId == null;
    _load();
  }

  @override
  void dispose() {
    _stem.dispose();
    _reference.dispose();
    for (final c in [..._options.values, ..._rationales.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    poolApi.courseTopics(me.courseId).then((list) {
      if (mounted) setState(() => _courseTopics = Topic.listFromPool(list));
    }, onError: (Object _) {});
    try {
      final id = widget.questionId;
      if (id != null) {
        final q = await poolApi.question(id);
        if (!mounted) return;
        _stem.text = q.str('stem');
        _reference.text = q.str('reference');
        for (final l in letters) {
          _options[l]!.text = optionOf(q, l);
          _rationales[l]!.text = rationaleOf(q, l);
        }
        setState(() {
          _correct = q.str('correct').trim();
          _chapterId = q.intOrNull('chapter_id');
          _topicIds = [for (final t in asJsonList(q['topics'])) t.integer('id')];
          _ready = true;
        });
      }
      final chapterId = _chapterId;
      if (chapterId != null) {
        final ch = await poolApi.chapter(chapterId);
        if (mounted) setState(() => _chapterTitle = ch.str('title'));
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  bool get _complete =>
      _correct.isNotEmpty &&
      [_stem, _reference, ..._options.values, ..._rationales.values].every((c) => c.text.trim().isNotEmpty);

  Future<void> _save() async {
    setState(() => _checked = true);
    if (!_complete) {
      setState(() => _error = PmForm.incomplete);
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    final body = <String, dynamic>{
      'chapter_id': _chapterId,
      'stem': _stem.text,
      for (final l in letters) 'option_${l.toLowerCase()}': _options[l]!.text,
      'correct': _correct,
      for (final l in letters) 'rationale_${l.toLowerCase()}': _rationales[l]!.text,
      'reference': _reference.text,
      // Only when the picker was shown: otherwise the current links stay as they are.
      if (_courseTopics.isNotEmpty) 'topic_ids': _topicIds,
    };
    try {
      final id = widget.questionId;
      if (id == null) {
        final created = await poolApi.createQuestion(body);
        // The new question's page shows the automatic check; "back" then leads to the chapter list.
        if (mounted) context.pushReplacement('${me.base}/questions/$created');
        return;
      }
      if (me.staff) {
        await poolApi.staffUpdateQuestion(me.courseId, id, body);
      } else {
        await poolApi.updateQuestion(id, body);
      }
      if (!mounted) return;
      // Opened from the question (or an instructor list): go back there, it reloads.
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go('${me.base}/questions/$id');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _busy = false;
        });
      }
    }
  }

  String? _required(TextEditingController c) => _checked && c.text.trim().isEmpty ? '' : null;

  @override
  Widget build(BuildContext context) {
    final s = context.sis;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_chapterTitle.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_chapterTitle, style: context.text.bodyMedium!.copyWith(color: s.muted))),
      Card(
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: widget.questionId == null,
            leading: Icon(Icons.lightbulb_outline, color: s.warning),
            title: Text(PmForm.goodTitle, style: context.text.titleSmall),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (a, b, c) in PmForm.tips)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8, right: 9),
                      child: Container(width: 5, height: 5, decoration: BoxDecoration(color: s.muted, shape: BoxShape.circle)),
                    ),
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [TextSpan(text: a), TextSpan(text: b, style: const TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: c)]),
                        style: context.text.bodyMedium,
                      ),
                    ),
                  ]),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      if (!_ready)
        _error.isEmpty ? const LoadingView() : ErrorView(message: _error)
      else ...[
        TextField(
          controller: _stem,
          minLines: 4,
          maxLines: 10,
          maxLength: 800,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: PmForm.stem, alignLabelWithHint: true, errorText: _required(_stem)),
        ),
        const SizedBox(height: 14),
        Text(PmForm.options, style: context.text.titleMedium),
        const SizedBox(height: 2),
        Text(PmForm.optionsHint, style: context.text.bodySmall),
        const SizedBox(height: 10),
        for (final l in letters) _option(l),
        if (_checked && _correct.isEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(PmForm.isCorrect, style: context.text.bodySmall!.copyWith(color: s.danger))),
        const SizedBox(height: 6),
        TextField(
          controller: _reference,
          maxLength: 200,
          decoration: InputDecoration(labelText: PmForm.reference, helperText: PmForm.referenceHint, helperMaxLines: 3, errorText: _required(_reference)),
        ),
        if (_courseTopics.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(PmForm.topics, style: context.text.titleSmall),
          Text(PmForm.topicsHint, style: context.text.bodySmall),
          const SizedBox(height: 8),
          TopicPicker(topics: _courseTopics, selected: _topicIds, firstChapterId: _chapterId, onChanged: (ids) => setState(() => _topicIds = ids)),
        ],
        if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Notice(_error, tone: Tone.danger)),
        const SizedBox(height: 16),
        SizedBox(
          height: 50,
          child: FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(widget.questionId != null ? PmForm.save : PmForm.send),
          ),
        ),
        if (!me.staff) Padding(padding: const EdgeInsets.only(top: 8), child: Text(PmForm.after, style: context.text.bodySmall, textAlign: TextAlign.center)),
      ],
    ]);
  }

  Widget _option(String l) {
    final s = context.sis;
    final isCorrect = _correct == l;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
          color: s.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isCorrect ? s.success : s.line, width: isCorrect ? 1.8 : 1),
        ),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _correct = l),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: isCorrect ? s.success : s.paper, shape: BoxShape.circle, border: isCorrect ? null : Border.all(color: s.line)),
                  child: Text(l, style: mono(context, size: 14, weight: FontWeight.w600, color: isCorrect ? s.surface : s.ink)),
                ),
                const SizedBox(width: 10),
                Icon(isCorrect ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 20, color: isCorrect ? s.success : s.muted),
                const SizedBox(width: 6),
                Expanded(child: Text(PmForm.isCorrect, style: context.text.bodyMedium!.copyWith(color: isCorrect ? s.success : s.muted, fontWeight: isCorrect ? FontWeight.w600 : FontWeight.w400))),
              ]),
            ),
          ),
          const SizedBox(height: 4),
          TextField(
            controller: _options[l],
            maxLength: 300,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(labelText: '${PmForm.option} $l', counterText: '', errorText: _required(_options[l]!)),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _rationales[l],
            maxLength: 600,
            minLines: 2,
            maxLines: 6,
            decoration: InputDecoration(
              labelText: _correct.isEmpty ? PmForm.whyAny : (isCorrect ? PmForm.whyCorrect : PmForm.whyWrong),
              alignLabelWithHint: true,
              counterText: '',
              errorText: _required(_rationales[l]!),
            ),
          ),
        ]),
      ),
    );
  }
}

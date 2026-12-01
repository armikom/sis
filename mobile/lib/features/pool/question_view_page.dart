import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../ui/html.dart';
import '../../ui/topics.dart';
import '../../ui/widgets.dart';
import 'pool_api.dart';
import 'pool_frame.dart';
import 'pool_messages.dart';
import 'pool_util.dart';
import 'pool_widgets.dart';

/// One question. Attempt first: the key, the reasons and the discussion appear only after the first answer, and
/// only the first answer counts (the server enforces both; `revealed` tells the state).
class QuestionViewPage extends StatefulWidget {
  const QuestionViewPage({super.key, required this.courseId, required this.questionId});
  final int courseId;
  final int questionId;
  @override
  State<QuestionViewPage> createState() => _QuestionViewPageState();
}

class _QuestionViewPageState extends State<QuestionViewPage> {
  /// Known after the question is loaded: the back arrow then leads to the chapter's question list.
  int? _chapterId;

  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: widget.courseId,
        title: PmQuestion.title(widget.questionId),
        backTo: _chapterId == null ? null : '/courses/${widget.courseId}/pool/chapters/$_chapterId?tab=questions',
        builder: (context, me) => QuestionView(
          me: me,
          questionId: widget.questionId,
          onChapter: (id) {
            if (id != _chapterId) setState(() => _chapterId = id);
          },
        ),
      );
}

class QuestionView extends StatefulWidget {
  const QuestionView({super.key, required this.me, required this.questionId, this.onChapter});
  final PoolMe me;
  final int questionId;
  final ValueChanged<int>? onChapter;
  @override
  State<QuestionView> createState() => QuestionViewState();
}

class QuestionViewState extends State<QuestionView> {
  Json? _q;
  String _selected = '';
  String _error = '';
  bool _busy = false;
  int? _nextId;
  bool _flagged = false;
  Timer? _timer;

  PoolMe get me => widget.me;
  int get _id => widget.questionId;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      await _load();
      if (!me.staff) await _findNext();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _load() async {
    final q = await poolApi.question(_id);
    if (!mounted) return;
    setState(() {
      _q = q;
      _error = '';
    });
    widget.onChapter?.call(q.integer('chapter_id'));
    // While the automatic check runs, look again every few seconds.
    _timer?.cancel();
    if (q.str('ai_status') == 'RUNNING') {
      _timer = Timer(const Duration(seconds: 4), () => _load().catchError((Object _) {}));
    }
  }

  Future<void> _findNext() async {
    final q = _q;
    if (q == null) return;
    final next = nextTodo(await poolApi.chapterQuestions(q.integer('chapter_id')), q.integer('id'));
    if (mounted) setState(() => _nextId = next);
  }

  /// Sends the first (and only) answer; the response carries the key, the reasons and the explanation.
  Future<void> answer() async {
    if (_selected.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final q = await poolApi.attempt(_id, _selected);
      if (mounted) setState(() => _q = q);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  void select(String letter) => setState(() => _selected = letter);

  String get _chapterPath => '${me.base}/chapters/${_q!.integer('chapter_id')}?tab=questions';

  Future<void> _remove() async {
    if (!await confirmDialog(context, title: PmQuestion.deleteConfirm, confirmLabel: PmQuestion.delete, cancelLabel: PmReview.cancel, danger: true)) return;
    try {
      await poolApi.deleteQuestion(_id);
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(_chapterPath);
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _flag() async {
    final reason = await promptDialog(context, title: PmQuestion.report, hint: PmQuestion.flagPrompt, confirmLabel: PmThread.send, maxLines: 4);
    if (reason == null || reason.isEmpty) return;
    try {
      await poolApi.flag(_id, reason);
      if (mounted) setState(() => _flagged = true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _edit() async {
    await context.push('${me.base}/questions/$_id/edit');
    if (!mounted) return;
    try {
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q;
    if (q == null) {
      return _error.isEmpty
          ? const LoadingView()
          : ErrorView(
              message: _error,
              onRetry: () {
                setState(() => _error = '');
                _start();
              });
    }
    final status = q.str('status');
    final mine = q.flag('mine');
    final revealed = q.flag('revealed');
    final editable = me.staff || (mine && (status == 'PENDING' || status == 'NEEDS_REVISION'));
    final discussable = revealed && (status == 'APPROVED' || me.staff);
    final topics = Topic.listFromPool(q['topics']);
    final note = q.str('instructor_note');

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MetaRow(children: [
        Text('#${q.integer('id')}', style: mono(context, size: 12, color: context.sis.muted)),
        if (mine) const Pill(PmQuestion.mine, tone: Tone.info) else Text('${PmQuestion.by} ${q.str('author')}'),
        if (mine || me.staff) StatusBadge(status),
      ]),
      const SizedBox(height: 10),
      PlainQuestionText(q.str('stem'), style: context.text.titleLarge!.copyWith(height: 1.35)),
      if (topics.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: TopicChips(topics)),
      const SizedBox(height: 14),

      // Author: feedback and next steps.
      if (mine) ...[
        switch (status) {
          'PENDING' => const PoolNote(child: Text(PmQuestion.pending)),
          'NEEDS_REVISION' => PoolNote(tone: Tone.warning, child: LeadText(PmQuestion.revise, note)),
          'REJECTED' => PoolNote(tone: Tone.danger, child: LeadText(PmQuestion.rejected, '$note${PmQuestion.rejectedEnd}')),
          'APPROVED' => const PoolNote(tone: Tone.success, child: Text(PmQuestion.approved)),
          _ => const SizedBox.shrink(),
        },
        const SizedBox(height: 10),
        if (status != 'APPROVED') ...[AiReviewBox(status: q.strOrNull('ai_status'), review: q.strOrNull('ai_review')), const SizedBox(height: 10)],
      ] else if (me.staff) ...[
        AiReviewBox(status: q.strOrNull('ai_status'), review: q.strOrNull('ai_review')),
        const SizedBox(height: 10),
      ],

      if (!revealed) ...[
        // Before the answer: choose one option.
        for (final l in letters)
          OptionCard(
            letter: l,
            text: optionOf(q, l),
            state: _selected == l ? OptionState.picked : OptionState.idle,
            onTap: _busy ? null : () => select(l),
          ),
        const SizedBox(height: 4),
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: _selected.isEmpty || _busy ? null : answer,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_selected.isEmpty ? PmQuestion.answer : '${PmQuestion.answer}: $_selected'),
          ),
        ),
        const SizedBox(height: 8),
        Text(PmQuestion.onlyOnce, style: context.text.bodySmall, textAlign: TextAlign.center),
      ] else ...[
        // After the answer: key, reasons, explanation.
        ..._revealed(q),
      ],

      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(_error, tone: Tone.danger)),
      const SizedBox(height: 16),
      if (revealed && _nextId != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: () => context.pushReplacement('${me.base}/questions/$_nextId'),
              icon: const Icon(Icons.arrow_forward, size: 19),
              iconAlignment: IconAlignment.end,
              label: const Text(PmQuestion.next),
            ),
          ),
        ),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (editable) OutlinedButton.icon(onPressed: _edit, icon: const Icon(Icons.edit_outlined, size: 18), label: const Text(PmQuestion.change)),
        if (mine && status != 'APPROVED')
          OutlinedButton.icon(
            onPressed: _remove,
            style: OutlinedButton.styleFrom(foregroundColor: context.sis.danger),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text(PmQuestion.delete),
          ),
        if (revealed && !mine && !me.staff && !_flagged)
          TextButton.icon(onPressed: _flag, icon: const Icon(Icons.flag_outlined, size: 18), label: const Text(PmQuestion.report)),
        if (_flagged) Text(PmQuestion.thanks, style: context.text.bodySmall),
      ]),
      if (discussable) PoolThread(key: ValueKey('thread-$_id'), questionId: _id, me: me),
    ]);
  }

  List<Widget> _revealed(Json q) {
    final correct = q.str('correct').trim();
    final my = q.str('my_selected').trim();
    final explanation = q.str('explanation');
    return [
      if (my.isNotEmpty) ...[
        PoolNote(
          tone: my == correct ? Tone.success : Tone.danger,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(my == correct ? Icons.check_circle : Icons.cancel, size: 22, color: my == correct ? context.sis.success : context.sis.danger),
            const SizedBox(width: 10),
            Expanded(
              child: LeadText(my == correct ? PmQuestion.correctBang : PmQuestion.notCorrect, PmQuestion.youChose(my, correct), style: context.text.bodyLarge),
            ),
          ]),
        ),
        const SizedBox(height: 12),
      ],
      for (final l in letters)
        OptionCard(
          letter: l,
          text: optionOf(q, l),
          state: correct == l ? OptionState.correct : (my == l ? OptionState.wrong : OptionState.idle),
          rationale: rationaleOf(q, l),
          badges: [
            if (correct == l) const Pill(PmQuestion.correct, tone: Tone.success),
            if (my == l) const Pill(PmQuestion.yourAnswer),
          ],
        ),
      Text('${PmQuestion.reasonsBy} ${q.str('reference')}', style: context.text.bodySmall),
      if (explanation.isNotEmpty) ...[
        const SizedBox(height: 12),
        PoolNote(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [
              const TextSpan(text: '${PmQuestion.explanation} ', style: TextStyle(fontWeight: FontWeight.w600)),
              TextSpan(text: PmQuestion.explanationBy, style: context.text.bodySmall),
            ])),
            const SizedBox(height: 6),
            MarkdownView(explanation, style: context.text.bodyMedium),
          ]),
        ),
      ],
    ];
  }
}

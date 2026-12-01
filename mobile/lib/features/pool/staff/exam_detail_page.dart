import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api.dart';
import '../../../core/json.dart';
import '../../../ui/html.dart';
import '../../../ui/widgets.dart';
import '../pool_api.dart';
import '../pool_frame.dart';
import '../pool_messages.dart';
import '../pool_util.dart';
import '../pool_widgets.dart';

/// Staff: one drawn exam — print forms/keys, swap or remove questions.
class ExamDetailPage extends StatelessWidget {
  const ExamDetailPage({super.key, required this.courseId, required this.examId});
  final int courseId;
  final int examId;
  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: courseId,
        title: PmExam.title,
        staffOnly: true,
        backTo: '/courses/$courseId/pool/staff/exams',
        builder: (context, me) => _ExamDetail(me: me, examId: examId),
      );
}

class _ExamDetail extends StatefulWidget {
  const _ExamDetail({required this.me, required this.examId});
  final PoolMe me;
  final int examId;
  @override
  State<_ExamDetail> createState() => _ExamDetailState();
}

class _ExamDetailState extends State<_ExamDetail> {
  Json? _exam;
  String _error = '';

  /// Item being swapped or removed.
  int? _acting;

  int get _courseId => widget.me.courseId;
  String get _base => widget.me.base;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final exam = await poolApi.exam(_courseId, widget.examId);
      if (mounted) setState(() => _exam = exam);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  /// [what]: swap | remove.
  Future<void> _act(Json item, String what) async {
    setState(() => _error = '');
    if (what == 'remove' && !await confirmDialog(context, title: PmExam.removeConfirm, confirmLabel: PmExam.remove, cancelLabel: PmReview.cancel, danger: true)) return;
    if (!mounted) return;
    setState(() => _acting = item.integer('item_id'));
    try {
      await poolApi.examItem(_courseId, widget.examId, item.integer('item_id'), what);
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    if (mounted) setState(() => _acting = null);
  }

  Future<void> _removeExam() async {
    if (!await confirmDialog(context, title: PmExam.deleteConfirm, confirmLabel: PmQuestion.delete, cancelLabel: PmReview.cancel, danger: true)) return;
    try {
      await poolApi.deleteExam(_courseId, widget.examId);
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('$_base/staff/exams');
      }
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
    final exam = _exam;
    if (exam == null) {
      return _error.isEmpty
          ? const LoadingView()
          : ErrorView(
              message: _error,
              onRetry: () {
                setState(() => _error = '');
                _load();
              });
    }
    final items = exam.list('items');
    final forms = exam.integer('forms');
    final s = context.sis;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(exam.str('title'), style: context.text.headlineSmall),
      const SizedBox(height: 2),
      Text(PmExam.meta(items.length, forms), style: context.text.bodyMedium!.copyWith(color: s.muted)),
      const SizedBox(height: 12),
      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice(_error, tone: Tone.danger)),
      SectionCard(
        title: PmExam.print,
        subtitle: PmExam.printHint,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var n = 1; n <= forms && n <= letters.length; n++) ...[
              OutlinedButton.icon(
                onPressed: () => context.push('$_base/staff/exams/${widget.examId}/print/$n'),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: Text('${PmExam.form} ${letters[n - 1]}'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push('$_base/staff/exams/${widget.examId}/print/$n?key=1'),
                icon: const Icon(Icons.key_outlined, size: 18),
                label: Text('${PmExam.key} ${letters[n - 1]}'),
              ),
            ],
          ]),
          const SizedBox(height: 12),
          const PoolNote(tone: Tone.warning, child: Text(PmExam.reprint)),
        ]),
      ),
      const Eyebrow(PmExam.questions),
      Text(PmExam.orderHint, style: context.text.bodySmall),
      const SizedBox(height: 10),
      for (var i = 0; i < items.length; i++) _item(i, items[i]),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _removeExam,
          style: OutlinedButton.styleFrom(foregroundColor: s.danger),
          icon: const Icon(Icons.delete_outline, size: 18),
          label: const Text(PmExam.deleteExam),
        ),
      ),
    ]);
  }

  Widget _item(int i, Json q) {
    final s = context.sis;
    final correct = q.str('correct').trim();
    final busy = _acting == q.integer('item_id');
    final questionId = q.integer('question_id');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SectionCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MetaRow(children: [
            Text('${i + 1} · ${PmExam.week} ${q.integer('chapter_number')} · #$questionId', style: mono(context, size: 12, color: s.muted)),
            Text(q.str('author_name')),
            if (q.integer('attempts') > 0) Text(PmReview.answeredCorrectly(q.integer('correct_attempts'), q.integer('attempts'))),
            if (q.integer('open_flags') > 0) Pill(PmExam.openReports(q.integer('open_flags')), tone: Tone.danger, icon: Icons.flag_outlined),
            if (q.str('status') != 'APPROVED') const Pill(PmExam.notApproved, tone: Tone.danger),
          ]),
          const SizedBox(height: 8),
          PlainQuestionText(q.str('stem'), style: context.text.titleSmall!.copyWith(fontSize: 15)),
          const SizedBox(height: 6),
          for (final l in letters)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '$l) ${optionOf(q, l)}',
                style: context.text.bodyMedium!.copyWith(color: correct == l ? s.success : s.ink, fontWeight: correct == l ? FontWeight.w700 : FontWeight.w400),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: busy ? null : () => _act(q, 'swap'), icon: const Icon(Icons.swap_horiz, size: 18), label: const Text(PmExam.swap)),
            OutlinedButton(
              onPressed: busy ? null : () => _act(q, 'remove'),
              style: OutlinedButton.styleFrom(foregroundColor: s.danger),
              child: const Text(PmExam.remove),
            ),
            TextButton(onPressed: () => _push('$_base/questions/$questionId/edit'), child: const Text(PmExam.editText)),
            TextButton(onPressed: () => _push('$_base/questions/$questionId'), child: const Text(PmExam.open)),
          ]),
        ]),
      ),
    );
  }
}

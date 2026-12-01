import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api.dart';
import '../../../core/json.dart';
import '../../../ui/widgets.dart';
import '../pool_api.dart';
import '../pool_frame.dart';
import '../pool_messages.dart';
import '../pool_widgets.dart';

/// Staff: one student's questions, answers, comments and reports in this course (id = person id).
class StudentDetailPage extends StatelessWidget {
  const StudentDetailPage({super.key, required this.courseId, required this.personId});
  final int courseId;
  final int personId;

  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: courseId,
        title: PmStudent.title,
        staffOnly: true,
        backTo: '/courses/$courseId/pool/staff/students',
        builder: (context, me) => AsyncView<Json>(
          load: () => poolApi.student(me.courseId, personId),
          builder: (context, s, _) => _body(context, me, s),
        ),
      );

  Widget _body(BuildContext context, PoolMe me, Json s) {
    final questions = s.list('questions'), attempts = s.list('attempts_by_chapter'), comments = s.list('comments'), flags = s.list('flags');
    final muted = context.sis.muted;
    void openQuestion(int id) => context.push('${me.base}/questions/$id');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.str('full_name'), style: context.text.headlineSmall),
      const SizedBox(height: 4),
      MetaRow(children: [
        if (s.str('student_no').isNotEmpty) Text(s.str('student_no'), style: mono(context, size: 12.5, color: muted)),
        if (s.str('email').isNotEmpty) Text(s.str('email')),
        Text('${PmStudent.nickname} ${s.str('nickname')}'),
        Text('${PmStudent.lastLogin} ${s.date('last_login_at') == null ? PmStudents.never : fmtDateTime(s.date('last_login_at'))}'),
      ]),
      Eyebrow(PmStudent.written(questions.length)),
      for (final q in questions)
        TapCard(
          onTap: () => openQuestion(q.integer('id')),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MetaRow(children: [
              Text('#${q.integer('id')} · ${PmStudent.week} ${q.integer('chapter_number')}', style: mono(context, size: 12, color: muted)),
              StatusBadge(q.str('status')),
              Text(fmtDateTime(q.date('created_at'))),
            ]),
            const SizedBox(height: 6),
            Text(q.str('stem'), style: context.text.bodyLarge),
          ]),
        ),
      const Eyebrow(PmStudent.byChapter),
      if (attempts.isEmpty)
        Text(PmStudent.noAnswers, style: context.text.bodyMedium!.copyWith(color: muted))
      else
        Align(
          alignment: Alignment.centerLeft,
          child: Card(
            child: DataTable(
              headingRowHeight: 40,
              dataRowMinHeight: 36,
              dataRowMaxHeight: 40,
              columns: [
                for (final h in const [PmStudent.week, PmStudent.answered, PmStudent.correct]) DataColumn(label: Text(h, style: context.text.labelMedium), numeric: true),
              ],
              rows: [
                for (final a in attempts)
                  DataRow(cells: [
                    for (final k in const ['chapter_number', 'attempts', 'correct']) DataCell(Text('${a.integer(k)}', style: mono(context, size: 13))),
                  ]),
              ],
            ),
          ),
        ),
      Eyebrow(PmStudent.comments(comments.length)),
      for (final c in comments)
        TapCard(
          onTap: () => openQuestion(c.integer('question_id')),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MetaRow(children: [
              Text('${fmtDateTime(c.date('created_at'))} ${PmStudent.on} #${c.integer('question_id')}: ${c.str('stem')}'),
              if (c.flag('deleted')) const Pill(PmStudent.hidden, tone: Tone.danger),
            ]),
            const SizedBox(height: 6),
            Text(c.str('body'), style: context.text.bodyMedium),
          ]),
        ),
      Eyebrow(PmStudent.flags(flags.length)),
      for (final f in flags)
        TapCard(
          onTap: () => openQuestion(f.integer('question_id')),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${fmtDateTime(f.date('created_at'))} ${PmStudent.on} #${f.integer('question_id')}', style: context.text.bodySmall),
            const SizedBox(height: 6),
            Text(f.str('reason'), style: context.text.bodyMedium),
          ]),
        ),
    ]);
  }
}

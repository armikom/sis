import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api.dart';
import '../../../core/json.dart';
import '../../../ui/widgets.dart';
import '../pool_api.dart';
import '../pool_frame.dart';
import '../pool_messages.dart';
import '../pool_widgets.dart';

/// Staff: participation table. The class list itself is managed on the SIS course page.
class StudentsPage extends StatefulWidget {
  const StudentsPage({super.key, required this.courseId});
  final int courseId;
  @override
  State<StudentsPage> createState() => _StudentsPageState();
}

class _StudentsPageState extends State<StudentsPage> {
  final _view = GlobalKey<AsyncViewState<List<Json>>>();

  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: widget.courseId,
        title: PmStudents.title,
        section: PoolSection.students,
        staffOnly: true,
        maxWidth: 1180,
        onRefresh: () async => _view.currentState?.reload(),
        builder: (context, me) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(alignment: Alignment.centerLeft, child: TextLink(PmStudents.rosterLink, onTap: () => context.go('/t/courses/${me.courseId}'))),
          const SizedBox(height: 10),
          AsyncView<List<Json>>(
            key: _view,
            load: () => poolApi.students(me.courseId),
            builder: (context, students, _) {
              if (students.isEmpty) return const EmptyView(message: PmStudents.empty, icon: Icons.groups_outlined);
              void open(Json s) => context.push('${me.base}/staff/students/${s.integer('id')}');
              return context.isCompact ? _rows(context, students, open) : _table(context, students, open);
            },
          ),
        ]),
      );

  static String _lastLogin(Json s) => s.date('last_login_at') == null ? PmStudents.never : fmtDateTime(s.date('last_login_at'));

  Widget _rows(BuildContext context, List<Json> students, void Function(Json) open) => ListCard(children: [
        for (final s in students)
          RowTile(
            onTap: () => open(s),
            title: Text(s.str('full_name')),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${s.str('student_no', '—')} · ${s.str('nickname')}', style: mono(context, size: 12, color: context.sis.muted)),
              const SizedBox(height: 4),
              Wrap(spacing: 10, runSpacing: 2, children: [
                Text('${PmStudents.questions} ${s.integer('questions')}/${s.integer('approved')}'),
                Text('${PmStudents.chapters} ${s.integer('chapters')}'),
                Text('${PmStudents.answers} ${s.integer('attempts')}/${s.integer('correct')}'),
                Text('${PmStudents.comments} ${s.integer('comments')}'),
                if (s.integer('flags') > 0) Text('${PmStudents.flags} ${s.integer('flags')}'),
              ]),
              Text('${PmStudents.lastLogin}: ${_lastLogin(s)}'),
            ]),
          ),
      ]);

  Widget _table(BuildContext context, List<Json> students, void Function(Json) open) {
    final num = mono(context, size: 13);
    DataColumn col(String label, {String? tip, bool numeric = false}) =>
        DataColumn(label: Text(label, style: context.text.labelMedium), tooltip: tip, numeric: numeric);
    return Card(
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: DataTable(
              showCheckboxColumn: false,
              columnSpacing: 22,
              headingRowHeight: 44,
              columns: [
                col(PmStudents.student),
                col(PmStudents.no),
                col(PmStudents.nickname),
                col(PmStudents.questions, tip: PmStudents.questionsTitle, numeric: true),
                col(PmStudents.chapters, tip: PmStudents.chaptersTitle, numeric: true),
                col(PmStudents.answers, tip: PmStudents.answersTitle, numeric: true),
                col(PmStudents.comments, numeric: true),
                col(PmStudents.flags, numeric: true),
                col(PmStudents.lastLogin),
              ],
              rows: [
                for (final s in students)
                  DataRow(
                    onSelectChanged: (_) => open(s),
                    cells: [
                      DataCell(Text(s.str('full_name'), style: context.text.titleSmall!.copyWith(color: context.sis.primary))),
                      DataCell(Text(s.str('student_no'), style: num)),
                      DataCell(Text(s.str('nickname'), style: num)),
                      DataCell(Text('${s.integer('questions')} / ${s.integer('approved')}', style: num)),
                      DataCell(Text('${s.integer('chapters')}', style: num)),
                      DataCell(Text('${s.integer('attempts')} / ${s.integer('correct')}', style: num)),
                      DataCell(Text('${s.integer('comments')}', style: num)),
                      DataCell(Text('${s.integer('flags')}', style: num)),
                      DataCell(Text(_lastLogin(s), style: context.text.bodySmall)),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

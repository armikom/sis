import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'pool_api.dart';
import 'pool_frame.dart';
import 'pool_messages.dart';
import 'pool_widgets.dart';

/// My questions in this course, with status and instructor notes.
class MinePage extends StatefulWidget {
  const MinePage({super.key, required this.courseId});
  final int courseId;
  @override
  State<MinePage> createState() => _MinePageState();
}

class _MinePageState extends State<MinePage> {
  final _view = GlobalKey<AsyncViewState<List<Json>>>();

  Future<void> _reload() async => _view.currentState?.reload();

  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: widget.courseId,
        title: PmMine.title,
        section: PoolSection.mine,
        onRefresh: _reload,
        builder: (context, me) => AsyncView<List<Json>>(
          key: _view,
          load: () => poolApi.myQuestions(me.courseId),
          builder: (context, questions, _) {
            if (questions.isEmpty) {
              return EmptyView(
                message: PmMine.empty,
                icon: Icons.edit_note,
                action: OutlinedButton(onPressed: () => context.go(me.base), child: const Text(PmMine.emptyLink)),
              );
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final q in questions)
                TapCard(
                  onTap: () async {
                    await context.push('${me.base}/questions/${q.integer('id')}');
                    if (mounted) await _reload();
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(q.str('chapter_title'), style: context.text.bodySmall),
                    const SizedBox(height: 2),
                    Text(q.str('stem'), style: context.text.bodyLarge),
                    const SizedBox(height: 8),
                    MetaRow(children: [
                      StatusBadge(q.str('status')),
                      if (q.str('ai_status') == 'RUNNING') const Text(PmMine.running),
                      if (q.str('status') == 'APPROVED') Text(PmMine.answers(q.integer('attempts'))),
                      if (q.integer('comments') > 0) CommentCount(q.integer('comments')),
                    ]),
                    if (q.str('instructor_note').isNotEmpty && q.str('status') != 'APPROVED') ...[
                      const SizedBox(height: 8),
                      PoolNote(tone: Tone.warning, child: LeadText(PmMine.instructor, q.str('instructor_note'))),
                    ],
                  ]),
                ),
            ]);
          },
        ),
      );
}

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'pool_api.dart';
import 'pool_frame.dart';
import 'pool_messages.dart';
import 'pool_widgets.dart';

/// Pool home: the chapters with my progress.
class ChaptersHomePage extends StatefulWidget {
  const ChaptersHomePage({super.key, required this.courseId});
  final int courseId;
  @override
  State<ChaptersHomePage> createState() => _ChaptersHomePageState();
}

class _ChaptersHomePageState extends State<ChaptersHomePage> {
  final _view = GlobalKey<AsyncViewState<List<Json>>>();

  Future<void> _reload() async => _view.currentState?.reload();

  Future<void> _open(PoolMe me, Json c) async {
    await context.push('${me.base}/chapters/${c.integer('id')}');
    if (mounted) await _reload();
  }

  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: widget.courseId,
        title: PmHome.title,
        section: PoolSection.chapters,
        fresh: true,
        onRefresh: _reload,
        builder: (context, me) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!me.staff) ...[
            PoolNote(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                LeadText(PmHome.howTitle, PmHome.how(me.target)),
                const SizedBox(height: 6),
                Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: '${PmHome.nickname} '),
                    TextSpan(text: me.nickname, style: mono(context, size: 12.5, weight: FontWeight.w600)),
                    const TextSpan(text: PmHome.nicknameEnd),
                  ]),
                  style: context.text.bodySmall,
                ),
              ]),
            ),
            const SizedBox(height: 14),
          ],
          AsyncView<List<Json>>(
            key: _view,
            load: () => poolApi.chapters(me.courseId),
            builder: (context, chapters, _) {
              if (chapters.isEmpty) return const EmptyView(message: PmHome.empty, icon: Icons.menu_book_outlined);
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final c in chapters) _ChapterCard(chapter: c, me: me, onTap: () => _open(me, c)),
              ]);
            },
          ),
        ]),
      );
}

class _ChapterCard extends StatelessWidget {
  const _ChapterCard({required this.chapter, required this.me, required this.onTap});
  final Json chapter;
  final PoolMe me;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = chapter;
    final approved = c.integer('approved');
    final attempts = c.integer('my_attempts');
    final mine = c.integer('my_questions');
    return TapCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(c.str('title'), style: context.text.titleMedium)),
          if (!c.flag('open')) const Padding(padding: EdgeInsets.only(left: 8), child: Pill(PmHome.closed, icon: Icons.lock_outline)),
        ]),
        const SizedBox(height: 8),
        MetaRow(children: [
          if (!me.staff) ...[
            Pill('${PmHome.myQuestions} $mine/${me.target}', tone: mine >= me.target ? Tone.success : Tone.warning),
            Text(PmHome.answered(attempts, approved)),
            if (attempts > 0) Text('${PmHome.correct} ${c.integer('my_correct')}'),
          ] else
            Text(PmHome.approved(approved)),
          if (!c.flag('has_doc_en') && !c.flag('has_doc_tr')) const Text(PmHome.noText),
        ]),
        if (!me.staff && approved > 0) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: (attempts / approved).clamp(0, 1).toDouble(), minHeight: 6),
          ),
        ],
      ]),
    );
  }
}

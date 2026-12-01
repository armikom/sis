import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api.dart';
import '../../../core/json.dart';
import '../../../ui/widgets.dart';
import '../pool_api.dart';
import '../pool_frame.dart';
import '../pool_messages.dart';
import '../pool_widgets.dart';

/// Staff: problems reported by students.
class FlagsPage extends StatefulWidget {
  const FlagsPage({super.key, required this.courseId});
  final int courseId;
  @override
  State<FlagsPage> createState() => _FlagsPageState();
}

class _FlagsPageState extends State<FlagsPage> {
  final _view = GlobalKey<AsyncViewState<List<Json>>>();

  Future<void> _reload() async => _view.currentState?.reload();

  Future<void> _push(String path) async {
    await context.push(path);
    if (mounted) await _reload();
  }

  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: widget.courseId,
        title: PmFlags.title,
        section: PoolSection.flags,
        staffOnly: true,
        onRefresh: _reload,
        builder: (context, me) => AsyncView<List<Json>>(
          key: _view,
          load: () => poolApi.flags(me.courseId),
          builder: (context, flags, reload) {
            if (flags.isEmpty) return const EmptyView(message: PmFlags.empty, icon: Icons.flag_outlined);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final f in flags)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SectionCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      MetaRow(children: [
                        Pill(f.flag('resolved') ? PmFlags.done : PmFlags.open, tone: f.flag('resolved') ? Tone.success : Tone.danger),
                        Text('${f.str('student_name')} (${f.str('nickname')})'),
                        Text(fmtDateTime(f.date('created_at'))),
                      ]),
                      const SizedBox(height: 8),
                      Text(f.str('reason'), style: context.text.titleSmall),
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: () => _push('${me.base}/questions/${f.integer('question_id')}'),
                        child: Text.rich(
                          TextSpan(children: [
                            const TextSpan(text: '${PmFlags.on} '),
                            TextSpan(text: '#${f.integer('question_id')}', style: TextStyle(color: context.sis.primary, fontWeight: FontWeight.w600)),
                            TextSpan(text: ': ${f.str('stem')}'),
                          ]),
                          style: context.text.bodySmall,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        OutlinedButton(onPressed: () => _push('${me.base}/questions/${f.integer('question_id')}/edit'), child: const Text(PmFlags.edit)),
                        if (!f.flag('resolved'))
                          BusyButton(
                            label: PmFlags.markDone,
                            icon: Icons.check,
                            onPressed: () async {
                              final ok = await guard(context, () async {
                                await poolApi.resolveFlag(me.courseId, f.integer('id'));
                                return true;
                              });
                              if (ok == true) await reload();
                            },
                          ),
                      ]),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}

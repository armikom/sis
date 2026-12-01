import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'common.dart';

/// `/t` — the courses I can see, the attendance sessions open right now, and "new course".
class CoursesPage extends StatefulWidget {
  const CoursesPage({super.key});
  @override
  State<CoursesPage> createState() => _CoursesPageState();
}

class _CoursesPageState extends State<CoursesPage> {
  final _view = GlobalKey<AsyncViewState<(List<Json>, List<Json>)>>();

  Future<(List<Json>, List<Json>)> _load() async {
    final [courses, open] = await Future.wait([
      api.getList('/api/courses'),
      api.getList('/api/sessions', query: {'status': 'OPEN'}).catchError((Object _) => const <dynamic>[]),
    ]);
    return (asJsonList(courses), asJsonList(open));
  }

  Future<void> _create() async {
    final created = await showAdaptiveSheet<bool>(context, title: 'Yeni ders', builder: (_) => const _CourseForm());
    if (created != true || !mounted) return;
    await _view.currentState?.reload();
    // My roles changed: the creator becomes OWNER.
    await auth.refresh();
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
        title: 'Dersler',
        onRefresh: () async => _view.currentState?.reload(),
        actions: [
          if (context.isCompact)
            IconButton(tooltip: 'Yeni ders', icon: const Icon(Icons.add), onPressed: _create)
          else
            FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add, size: 18), label: const Text('Yeni ders')),
        ],
        child: AsyncView<(List<Json>, List<Json>)>(
          key: _view,
          load: _load,
          builder: (context, data, reload) {
            final (courses, open) = data;
            final active = courses.where((c) => !c.flag('archived')).toList();
            final archived = courses.where((c) => c.flag('archived')).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (open.isNotEmpty) ...[
                const Eyebrow('Açık yoklamalar'),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: context.sis.success)),
                  child: Column(children: [
                    for (var i = 0; i < open.length; i++) ...[
                      if (i > 0) const Divider(),
                      RowTile(
                        leading: const Pill('Açık', tone: Tone.success, icon: Icons.sensors),
                        title: Text('${open[i].str('courseCode')} · ${open[i].str('title')}'),
                        subtitle: Text('${open[i].integer('attendanceCount')} katılım'),
                        trailing: Text(open[i].str('code'), style: mono(context, size: 16, weight: FontWeight.w600)),
                        onTap: () => context.push('/t/sessions/${open[i].integer('id')}'),
                      ),
                    ],
                  ]),
                ),
              ],
              if (courses.isEmpty)
                EmptyView(
                  message: 'Henüz ders eklenmedi.',
                  icon: Icons.class_outlined,
                  action: FilledButton(onPressed: _create, child: const Text('Yeni ders')),
                )
              else ...[
                if (active.isNotEmpty) ...[const Eyebrow('Dersler'), ListCard(children: [for (final c in active) _CourseRow(c)])],
                if (archived.isNotEmpty) ...[const Eyebrow('Arşivde'), ListCard(children: [for (final c in archived) _CourseRow(c)])],
              ],
            ]);
          },
        ),
      );
}

class _CourseRow extends StatelessWidget {
  const _CourseRow(this.c);
  final Json c;
  @override
  Widget build(BuildContext context) {
    final staff = c.flag('staff');
    final role = c.strOrNull('myRole');
    return RowTile(
      leading: Container(
        constraints: const BoxConstraints(minWidth: 76),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: context.sis.primarySoft, borderRadius: BorderRadius.circular(8)),
        child: Text(c.str('code'), style: mono(context, size: 13, weight: FontWeight.w600, color: context.sis.primary)),
      ),
      title: Text(c.str('name')),
      subtitle: Text([c.str('term'), if (role != null) roleLabel(role), if (c.flag('archived')) 'Arşivde'].join(' · ')),
      trailing: staff ? Pill('${c.integer('rosterCount')} öğrenci', tone: Tone.info) : null,
      // Courses I only attend as a student open in the student area, as in the web client.
      onTap: () => context.push('${staff ? '/t/courses' : '/courses'}/${c.integer('id')}'),
    );
  }
}

class _CourseForm extends StatefulWidget {
  const _CourseForm();
  @override
  State<_CourseForm> createState() => _CourseFormState();
}

class _CourseFormState extends State<_CourseForm> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _term = TextEditingController();
  String _error = '';

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _term.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final code = _code.text.trim(), name = _name.text.trim(), term = _term.text.trim();
    if (code.isEmpty || name.isEmpty) {
      setState(() => _error = 'Ders kodu ve ders adı gerekli.');
      return;
    }
    setState(() => _error = '');
    try {
      await api.post('/api/courses', {'code': code, 'name': name, if (term.isNotEmpty) 'term': term});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _code, autofocus: true, maxLength: 32, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Ders kodu', counterText: '')),
        const SizedBox(height: 12),
        TextField(controller: _name, maxLength: 200, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Ders adı', counterText: '')),
        const SizedBox(height: 12),
        TextField(
          controller: _term,
          maxLength: 16,
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(labelText: 'Dönem', counterText: '', helperText: 'Boş bırakılırsa bu dönem (ör. 2026-FALL)'),
        ),
        const SizedBox(height: 16),
        FormError(_error),
        BusyButton(onPressed: _save, label: 'Kaydet', expand: true),
      ]);
}

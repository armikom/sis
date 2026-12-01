import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';

/// "2026-03-14" (a LocalDate of the server) → "14 Mar 2026"; anything else as it is.
String formatDay(String? day) {
  if (day == null || day.isEmpty) return '';
  final d = DateTime.tryParse(day);
  return d == null ? day : fmtDate(d);
}

/// A course page for a student: my published exam results and the entry to the question pool when the course has
/// one. Attendance is staff only and does not appear here.
class MyCoursePage extends StatefulWidget {
  const MyCoursePage({super.key, required this.courseId});
  final int courseId;
  @override
  State<MyCoursePage> createState() => _MyCoursePageState();
}

class _MyCoursePageState extends State<MyCoursePage> {
  Json? _course;
  List<Json> _results = const [];
  Object? _error;

  int get courseId => widget.courseId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([
        api.getMap('/api/courses/$courseId'),
        api.getList('/api/courses/$courseId/my-results'),
      ]);
      final course = r[0] as Json;
      final results = r[1];
      if (!mounted) return;
      setState(() {
        _course = course;
        _results = asJsonList(results);
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final known = auth.course(courseId);
    final course = _course;
    final results = _results;
    return PageScaffold(
      title: course?.str('code') ?? known?.code ?? 'Ders',
      subtitle: course?.str('name') ?? known?.name,
      backTo: '/courses',
      onRefresh: _load,
      child: course == null
          ? (_error != null
              ? ErrorView(
                  message: errorText(_error!),
                  onRetry: () {
                    setState(() => _error = null);
                    _load();
                  })
              : const LoadingView())
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Notice(errorText(_error!), tone: Tone.danger)),
              _Header(course: course, courseId: courseId),
              const Eyebrow('Sınav sonuçlarım'),
              if (results.isEmpty)
                const Card(child: EmptyView(message: 'Henüz sınav sonucu yok.', icon: Icons.assignment_outlined))
              else
                ListCard(children: [for (final r in results) _ResultRow(courseId: courseId, result: r)]),
              if (results.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: Text('Bir sınava dokunarak sorularınızı, doğru cevapları ve tekrar edilecek konuları görün.', style: context.text.bodySmall),
                ),
            ]),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.course, required this.courseId});
  final Json course;
  final int courseId;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final pool = course.flag('poolEnabled');
    final staff = course.flag('staff');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(course.str('code'), style: mono(context, size: 13, weight: FontWeight.w600, color: c.primary)),
          const SizedBox(height: 2),
          Text(course.str('name'), style: context.text.headlineSmall),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (course.str('term').isNotEmpty) Pill(course.str('term'), icon: Icons.calendar_today_outlined),
            if (course.flag('archived')) const Pill('Arşivde', icon: Icons.inventory_2_outlined),
          ]),
          if (pool || staff) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (pool)
                FilledButton.icon(
                  onPressed: () => context.push('/courses/$courseId/pool'),
                  icon: const Icon(Icons.quiz_outlined, size: 18),
                  label: const Text('Soru havuzu / Question pool'),
                ),
              if (staff)
                OutlinedButton.icon(
                  onPressed: () => context.go('/t/courses/$courseId'),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('Ders yönetimi'),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.courseId, required this.result});
  final int courseId;
  final Json result;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final points = result.numOrNull('points');
    final max = result.numOrNull('maxPoints');
    final share = points != null && max != null && max > 0 ? (points / max).clamp(0.0, 1.0) : null;
    final day = formatDay(result.strOrNull('examDate'));
    return RowTile(
      onTap: () => context.push('/courses/$courseId/results/${result.integer('examId')}'),
      leading: Icon(Icons.assignment_turned_in_outlined, color: c.primary, size: 22),
      title: Text(result.str('title')),
      subtitle: Text(day.isEmpty ? 'Ayrıntılar' : '$day · Ayrıntılar'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: fmtNum(points), style: mono(context, size: 16, weight: FontWeight.w600)),
            TextSpan(text: ' / ${fmtNum(max)}', style: mono(context, size: 13, color: c.muted)),
          ])),
          if (share != null) ...[
            const SizedBox(height: 4),
            SizedBox(
              width: 72,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(value: share, minHeight: 4, backgroundColor: c.line, color: c.primary),
              ),
            ),
          ],
        ]),
        const SizedBox(width: 6),
        Icon(Icons.chevron_right, color: c.muted, size: 20),
      ]),
    );
  }
}

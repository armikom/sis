import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';

const _roleNames = {'OWNER': 'Sahip', 'INSTRUCTOR': 'Öğretim elemanı', 'ASSISTANT': 'Asistan', 'STUDENT': 'Öğrenci'};

/// "Derslerim": the courses of the signed-in person (GET /api/auth/me) — the student's home. Each card says what the
/// course offers: published exam results and the question pool. Courses where the person is staff open the staff
/// screens. Attendance is never shown here (staff only).
class MyCoursesPage extends StatefulWidget {
  const MyCoursesPage({super.key});
  @override
  State<MyCoursesPage> createState() => _MyCoursesPageState();
}

class _MyCoursesPageState extends State<MyCoursesPage> {
  /// Course id → my published results (student courses only); absent while loading or when the request failed.
  final Map<int, List<Json>> _results = {};
  bool _refreshing = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    await auth.refresh();
    if (!mounted) return;
    setState(() => _refreshing = false);
    final courses = (auth.me?.courses ?? const <MyCourse>[]).where((c) => c.isStudent).toList();
    await Future.wait([for (final c in courses) _loadResults(c.id)]);
  }

  Future<void> _loadResults(int courseId) async {
    try {
      final list = asJsonList(await api.getList('/api/courses/$courseId/my-results'));
      if (mounted) setState(() => _results[courseId] = list);
    } catch (_) {
      // The card simply shows no result line; the course page reports the error.
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: auth,
        builder: (context, _) {
          final all = auth.me?.courses ?? const <MyCourse>[];
          final active = all.where((c) => !c.archived).toList();
          final archived = all.where((c) => c.archived).toList();
          final me = auth.me;
          return PageScaffold(
            title: 'Derslerim',
            subtitle: me == null ? null : (me.studentNo != null && me.studentNo!.isNotEmpty ? '${me.studentNo} · ${me.fullName}' : me.fullName),
            onRefresh: _refresh,
            child: all.isEmpty
                ? (_refreshing && !auth.loaded
                    ? const LoadingView()
                    : EmptyView(
                        message: 'Kayıtlı olduğunuz ders yok.',
                        icon: Icons.school_outlined,
                        action: auth.isStaff ? OutlinedButton(onPressed: () => context.go('/t'), child: const Text('Ders yönetimi')) : null,
                      ))
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (active.isNotEmpty) _grid(active),
                    if (archived.isNotEmpty) ...[
                      const Eyebrow('Arşivde'),
                      _grid(archived),
                    ],
                  ]),
          );
        },
      );

  Widget _grid(List<MyCourse> courses) => AutoGrid(
        minItemWidth: 320,
        gap: 12,
        children: [for (final c in courses) _CourseCard(course: c, results: _results[c.id])],
      );
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({required this.course, required this.results});
  final MyCourse course;
  final List<Json>? results;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final course = this.course;
    final home = course.isStaff ? '/t/courses/${course.id}' : '/courses/${course.id}';
    void open() => course.isStaff ? context.go(home) : context.push(home);
    final latest = _latest(results);
    return Opacity(
      opacity: course.archived ? 0.75 : 1,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(course.code, style: mono(context, size: 13, weight: FontWeight.w600, color: c.primary)),
                    const SizedBox(height: 2),
                    Text(course.name, style: context.text.titleMedium),
                  ]),
                ),
                Icon(Icons.chevron_right, color: c.muted, size: 20),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (course.term.isNotEmpty) Pill(course.term, icon: Icons.calendar_today_outlined),
                if (course.isStaff) Pill(_roleNames[course.role] ?? course.role, tone: Tone.info, icon: Icons.badge_outlined),
                if (course.archived) const Pill('Arşivde', icon: Icons.inventory_2_outlined),
              ]),
              const SizedBox(height: 10),
              const Divider(),
              const SizedBox(height: 6),
              if (course.isStaff)
                _Line(icon: Icons.settings_outlined, text: 'Ders yönetimi', hint: 'Yoklama, sınavlar, öğrenci listesi', onTap: open)
              else ...[
                _Line(
                  icon: Icons.assignment_turned_in_outlined,
                  text: results == null
                      ? 'Sınav sonuçlarım'
                      : results!.isEmpty
                          ? 'Henüz sınav sonucu yok.'
                          : '${results!.length} sınav sonucu',
                  hint: latest == null ? null : 'Son: ${latest.str('title')}',
                  trailing: latest == null
                      ? null
                      : Text('${fmtNum(latest.numOrNull('points'))} / ${fmtNum(latest.numOrNull('maxPoints'))}', style: mono(context, size: 13, weight: FontWeight.w600)),
                  muted: results != null && results!.isEmpty,
                  onTap: results != null && results!.isEmpty ? null : open,
                ),
              ],
              if (course.poolEnabled)
                _Line(
                  icon: Icons.quiz_outlined,
                  text: 'Soru havuzu / Question pool',
                  hint: course.isStaff ? null : 'Bölümleri okuyun, soru çözün ve yazın',
                  onTap: () => context.push('/courses/${course.id}/pool'),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The result with the latest exam date (the server's first one when no dates are set).
Json? _latest(List<Json>? results) {
  if (results == null || results.isEmpty) return null;
  var best = results.first;
  for (final r in results) {
    final d = r.str('examDate'), b = best.str('examDate');
    if (d.isNotEmpty && (b.isEmpty || d.compareTo(b) > 0)) best = r;
  }
  return best;
}

/// One "what is available" line of a course card.
class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text, this.hint, this.trailing, this.onTap, this.muted = false});
  final IconData icon;
  final String text;
  final String? hint;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        child: Row(children: [
          Icon(icon, size: 18, color: muted ? c.muted : c.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(text, style: context.text.bodyMedium!.copyWith(color: muted ? c.muted : c.ink, fontWeight: muted ? FontWeight.w400 : FontWeight.w500)),
              if (hint != null) Text(hint!, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (onTap != null) ...[const SizedBox(width: 4), Icon(Icons.arrow_forward, size: 15, color: c.muted)],
        ]),
      ),
    );
  }
}

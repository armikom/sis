import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth.dart';
import '../core/config.dart';
import 'theme.dart';

class _Dest {
  const _Dest(this.label, this.icon, this.selectedIcon, this.location, this.matches);
  final String label;
  final IconData icon, selectedIcon;
  final String location;
  final bool Function(String path) matches;
}

/// Navigation frame of the signed-in area: a rail on wide screens, a bottom bar on phones.
/// Staff see the course management destinations, students their courses and the check-in.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  List<_Dest> _destinations() {
    final me = auth.me;
    final staff = auth.isStaff;
    bool isStudentArea(String p) => p == '/courses' || p.startsWith('/courses/');
    return [
      if (staff)
        _Dest('Dersler', Icons.class_outlined, Icons.class_, '/t',
            (p) => p == '/t' || p.startsWith('/t/courses') || p.startsWith('/t/exams') || p.startsWith('/t/sessions')),
      if (!staff || (me?.hasStudentCourses ?? false)) _Dest('Derslerim', Icons.school_outlined, Icons.school, '/courses', isStudentArea),
      if (staff) _Dest('Derslikler', Icons.meeting_room_outlined, Icons.meeting_room, '/t/classrooms', (p) => p.startsWith('/t/classrooms')),
      if (!staff) _Dest('Yoklama', Icons.qr_code_scanner, Icons.qr_code_scanner, '/', (p) => false),
      if (auth.isAdmin) _Dest('Kişiler', Icons.groups_outlined, Icons.groups, '/t/admin/people', (p) => p.startsWith('/t/admin')),
      _Dest('AI agent', Icons.smart_toy_outlined, Icons.smart_toy, '/agent', (p) => p.startsWith('/agent')),
      _Dest('Hesap', Icons.account_circle_outlined, Icons.account_circle, '/account', (p) => p == '/account'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final dests = _destinations();
    var index = dests.indexWhere((d) => d.matches(location));
    // Staff looking at a course pool (/courses/:id/pool) came from "Dersler".
    if (auth.isStaff && location.contains('/pool')) {
      final m = RegExp(r'^/courses/(\d+)/pool').firstMatch(location);
      if (m != null && auth.isStaffOf(int.parse(m.group(1)!))) index = 0;
    }
    void go(int i) => context.go(dests[i].location);

    if (context.isCompact) {
      return Scaffold(
        body: child,
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: context.sis.line))),
          child: NavigationBar(
            selectedIndex: index < 0 ? 0 : index,
            indicatorColor: index < 0 ? Colors.transparent : null,
            onDestinationSelected: go,
            destinations: [
              for (final d in dests) NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
            ],
          ),
        ),
      );
    }

    final extended = MediaQuery.sizeOf(context).width >= 1180;
    return Scaffold(
      body: Row(children: [
        DecoratedBox(
          decoration: BoxDecoration(color: context.sis.surface, border: Border(right: BorderSide(color: context.sis.line))),
          child: SafeArea(
            child: NavigationRail(
              extended: extended,
              minExtendedWidth: 208,
              backgroundColor: Colors.transparent,
              selectedIndex: index < 0 ? null : index,
              onDestinationSelected: go,
              labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 16),
                child: _Brand(extended: extended),
              ),
              destinations: [
                for (final d in dests) NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: Text(d.label)),
              ],
            ),
          ),
        ),
        Expanded(child: child),
      ]),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.extended});
  final bool extended;
  @override
  Widget build(BuildContext context) {
    final mark = const BrandMark(size: 36);
    if (!extended) return mark;
    return SizedBox(
      width: 176,
      child: Row(children: [
        mark,
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(appTitle, style: context.text.titleMedium),
          Text(appSubtitle, style: context.text.bodySmall),
        ]),
      ]),
    );
  }
}

/// The app's mark: a QR finder pattern, the thing every attendance starts with.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 56});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _MarkPainter(context.sis.primary, context.sis.surface)),
      );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color, this.hole);
  final Color color, hole;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final p = Paint()..color = color;
    RRect r(double inset, double radius) => RRect.fromRectAndRadius(Rect.fromLTWH(inset, inset, s - 2 * inset, s - 2 * inset), Radius.circular(radius));
    canvas.drawRRect(r(0, s * 0.26), p);
    canvas.drawRRect(r(s * 0.16, s * 0.14), Paint()..color = hole);
    canvas.drawRRect(r(s * 0.31, s * 0.08), p);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color || old.hole != hole;
}

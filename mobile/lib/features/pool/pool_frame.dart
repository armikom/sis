import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart' show Json;
import '../../core/auth.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'pool_api.dart';
import 'pool_messages.dart';

/// The sections of the pool menu.
enum PoolSection { chapters, mine, review, students, flags, exams, chapterTexts }

class _Entry {
  const _Entry(this.section, this.label, this.icon, this.path);
  final PoolSection section;
  final String label;
  final IconData icon;
  final String path;
}

/// The menu of a person: students get "My questions", staff of the course the instructor screens.
List<_Entry> _entries(PoolMe me) => [
      _Entry(PoolSection.chapters, PmNav.chapters, Icons.menu_book_outlined, me.base),
      if (!me.staff)
        _Entry(PoolSection.mine, PmNav.mine, Icons.edit_note, '${me.base}/mine')
      else ...[
        _Entry(PoolSection.review, PmNav.review, Icons.fact_check_outlined, '${me.base}/staff/review'),
        _Entry(PoolSection.students, PmNav.students, Icons.groups_outlined, '${me.base}/staff/students'),
        _Entry(PoolSection.flags, PmNav.flags, Icons.flag_outlined, '${me.base}/staff/flags'),
        _Entry(PoolSection.exams, PmNav.exams, Icons.assignment_outlined, '${me.base}/staff/exams'),
        _Entry(PoolSection.chapterTexts, PmNav.chapterTexts, Icons.article_outlined, '${me.base}/staff/chapters'),
      ],
    ];

/// Questions waiting for a decision, per course: the badge on "Review". Refreshed by the menu row and by the
/// review screen.
final ValueNotifier<Map<int, int>> poolPendingCounts = ValueNotifier(const {});

void setPoolPending(int courseId, int count) {
  if (poolPendingCounts.value[courseId] == count) return;
  poolPendingCounts.value = {...poolPendingCounts.value, courseId: count};
}

/// PENDING out of the `[{status, count}]` answer of …/staff/questions/counts.
int pendingOf(List<Json> counts) {
  for (final c in counts) {
    if (c.str('status') == 'PENDING') return c.integer('count');
  }
  return 0;
}

/// Where the back arrow of the pool home leads: the course page (staff: the course management page).
String poolCourseUrl(int courseId, {required bool staff}) => staff ? '/t/courses/$courseId' : '/courses/$courseId';

/// Frame of every pool screen (the web client's pool shell): loads my place in the course pool
/// (GET …/me, kept for the session), shows the server's error when the pool is closed to me, sends non-staff away
/// from the instructor screens, and puts the pool menu on the page — as a row of sections on the main screens
/// ([section]) and as a menu button in the title bar everywhere.
class PoolPage extends StatefulWidget {
  const PoolPage({
    super.key,
    required this.courseId,
    required this.title,
    required this.builder,
    this.section,
    this.staffOnly = false,
    this.backTo,
    this.fresh = false,
    this.maxWidth = 960,
    this.onRefresh,
  });

  final int courseId;
  final String title;
  final Widget Function(BuildContext context, PoolMe me) builder;

  /// A main screen of the menu: the section row is shown with this entry selected.
  final PoolSection? section;

  /// Instructor screen: other people go to the pool home.
  final bool staffOnly;

  /// Back target without history; default: the pool home (the pool home itself: the course page).
  final String? backTo;

  /// Ask the server for `me` again even when it is known (the pool home does).
  final bool fresh;
  final double maxWidth;
  final Future<void> Function()? onRefresh;

  @override
  State<PoolPage> createState() => _PoolPageState();
}

class _PoolPageState extends State<PoolPage> {
  PoolMe? _me;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _me = PoolSession.peek(widget.courseId);
    _load(fresh: widget.fresh);
  }

  @override
  void didUpdateWidget(PoolPage old) {
    super.didUpdateWidget(old);
    if (old.courseId != widget.courseId) {
      _me = PoolSession.peek(widget.courseId);
      _error = null;
      _load();
    }
  }

  Future<void> _load({bool fresh = false}) async {
    final courseId = widget.courseId;
    if (_me != null && !fresh) return;
    try {
      final me = await PoolSession.load(courseId, fresh: fresh);
      if (!mounted || courseId != widget.courseId) return;
      setState(() {
        _me = me;
        _error = null;
      });
    } catch (e) {
      if (!mounted || courseId != widget.courseId) return;
      // A refresh that fails keeps what is on screen.
      if (_me == null) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    final home = '/courses/${widget.courseId}/pool';
    if (me == null) {
      final failed = _error;
      return PageScaffold(
        title: widget.title,
        subtitle: Pm.appName,
        backTo: failed != null ? auth.homeLocation : (widget.section == PoolSection.chapters ? poolCourseUrl(widget.courseId, staff: auth.isStaffOf(widget.courseId)) : home),
        child: failed == null
            ? const LoadingView()
            : Column(mainAxisSize: MainAxisSize.min, children: [
                ErrorView(
                  message: errorText(failed),
                  // The pool is closed or the course is not mine: trying again helps only when the network failed.
                  onRetry: failed is ApiException && !failed.isOffline
                      ? null
                      : () {
                          setState(() => _error = null);
                          _load();
                        },
                ),
                OutlinedButton(onPressed: () => context.go(auth.homeLocation), child: const Text(PmNav.home)),
              ]),
      );
    }
    if (widget.staffOnly && !me.staff) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(me.base);
      });
      return PageScaffold(title: widget.title, backTo: me.base, child: const LoadingView());
    }
    final isHome = widget.section == PoolSection.chapters;
    return PageScaffold(
      title: widget.title,
      subtitle: '${me.code} ${Pm.appName}',
      backTo: widget.backTo ?? (isHome ? poolCourseUrl(me.courseId, staff: me.staff) : me.base),
      maxWidth: widget.maxWidth,
      onRefresh: widget.onRefresh,
      actions: [PoolMenuButton(me: me, current: widget.section)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.section != null) ...[PoolSectionRow(me: me, current: widget.section!), const SizedBox(height: 14)],
        widget.builder(context, me),
      ]),
    );
  }
}

/// The pool menu as a row of sections (scrolls sideways on a phone).
class PoolSectionRow extends StatefulWidget {
  const PoolSectionRow({super.key, required this.me, required this.current});
  final PoolMe me;
  final PoolSection current;
  @override
  State<PoolSectionRow> createState() => _PoolSectionRowState();
}

class _PoolSectionRowState extends State<PoolSectionRow> {
  @override
  void initState() {
    super.initState();
    // The review screen loads the counts itself.
    if (widget.me.staff && widget.current != PoolSection.review) _loadPending();
  }

  Future<void> _loadPending() async {
    try {
      setPoolPending(widget.me.courseId, pendingOf(await poolApi.questionCounts(widget.me.courseId)));
    } catch (_) {
      // Only a badge: the review screen reports real failures.
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final me = widget.me;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final e in _entries(me))
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Material(
              color: e.section == widget.current ? c.primarySoft : c.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide(color: e.section == widget.current ? c.primary : c.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: e.section == widget.current ? null : () => context.go(e.path),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(e.icon, size: 17, color: e.section == widget.current ? c.primary : c.muted),
                    const SizedBox(width: 7),
                    Text(e.label, style: context.text.labelLarge!.copyWith(color: e.section == widget.current ? c.primary : c.ink)),
                    if (e.section == PoolSection.review) _PendingBadge(courseId: me.courseId),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class _PendingBadge extends StatelessWidget {
  const _PendingBadge({required this.courseId});
  final int courseId;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Map<int, int>>(
        valueListenable: poolPendingCounts,
        builder: (context, counts, _) {
          final n = counts[courseId] ?? 0;
          if (n == 0) return const SizedBox.shrink();
          return Container(
            margin: const EdgeInsets.only(left: 7),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: context.sis.warning, borderRadius: BorderRadius.circular(999)),
            child: Text('$n', style: mono(context, size: 11.5, weight: FontWeight.w600, color: context.sis.surface)),
          );
        },
      );
}

/// The pool menu behind a button in the title bar: every pool screen can reach every section, the AI agent page
/// and the course page.
class PoolMenuButton extends StatelessWidget {
  const PoolMenuButton({super.key, required this.me, this.current});
  final PoolMe me;
  final PoolSection? current;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final entries = _entries(me);
    return PopupMenuButton<String>(
      tooltip: PmNav.menu,
      icon: const Icon(Icons.menu),
      onSelected: (path) => context.go(path),
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          enabled: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('${me.code} ${Pm.appName}', style: context.text.titleSmall),
            if (!me.staff)
              Tooltip(
                message: PmNav.nicknameTitle,
                child: Text(me.nickname, style: mono(context, size: 12.5, color: c.muted)),
              ),
          ]),
        ),
        const PopupMenuDivider(),
        for (final e in entries)
          PopupMenuItem<String>(
            value: e.path,
            child: Row(children: [
              Icon(e.icon, size: 19, color: e.section == current ? c.primary : c.muted),
              const SizedBox(width: 12),
              Expanded(child: Text(e.label, style: context.text.bodyMedium!.copyWith(fontWeight: e.section == current ? FontWeight.w600 : FontWeight.w400))),
              if (e.section == PoolSection.review) _PendingBadge(courseId: me.courseId),
            ]),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: '/agent',
          child: Tooltip(
            message: PmNav.agentTitle,
            child: Row(children: [Icon(Icons.smart_toy_outlined, size: 19, color: c.muted), const SizedBox(width: 12), const Text(PmNav.agent)]),
          ),
        ),
        PopupMenuItem<String>(
          value: poolCourseUrl(me.courseId, staff: me.staff),
          child: Row(children: [Icon(Icons.school_outlined, size: 19, color: c.muted), const SizedBox(width: 12), const Text(PmNav.backToCourse)]),
        ),
      ],
    );
  }
}

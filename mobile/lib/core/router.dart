import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/agent/routes.dart';
import '../features/auth/account_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/verify_page.dart';
import '../features/checkin/routes.dart';
import '../features/exam/routes.dart';
import '../features/pool/routes.dart';
import '../features/student/routes.dart';
import '../features/teacher/routes.dart';
import '../ui/shell.dart';
import '../ui/widgets.dart';
import 'auth.dart';

/// Route parameters as numbers: `state.id('courseId')`.
extension RouteParams on GoRouterState {
  int id(String name) => int.tryParse(pathParameters[name] ?? '') ?? 0;
}

/// Paths open to everybody: check-in by code or QR and the sign-in screens.
bool _isPublic(String path) =>
    path == '/' || path.startsWith('/c/') || path.startsWith('/q/') || path == '/login' || path == '/login/verify';

/*
 * The paths are the same as the web client's (frontend/src/app/app.routes.ts), so links and docs carry over:
 * staff screens under /t, signed-in student screens under /courses, the question pool under /courses/:courseId/pool,
 * check-in ('/', '/c/:code', '/q/:token') public. Each feature folder exports its routes:
 *   shell routes  → shown inside the navigation frame (AppShell)
 *   root routes   → full screen (camera, projector, print)
 */
GoRouter buildRouter() => GoRouter(
      initialLocation: auth.signedIn ? auth.homeLocation : '/',
      refreshListenable: auth,
      redirect: (context, state) {
        final path = state.uri.path;
        if (!auth.signedIn) {
          if (_isPublic(path)) return null;
          return Uri(path: '/login', queryParameters: {'next': state.uri.toString()}).toString();
        }
        if (path == '/login') return auth.homeLocation;
        // Staff area: students are sent to their own courses.
        if ((path == '/t' || path.startsWith('/t/')) && !auth.isStaff) return '/courses';
        if (path.startsWith('/t/admin') && !auth.isAdmin) return '/t';
        return null;
      },
      errorBuilder: (context, state) => PageScaffold(
        title: 'Sayfa bulunamadı',
        backTo: auth.signedIn ? auth.homeLocation : '/',
        child: const EmptyView(message: 'Aradığınız sayfa bulunamadı.', icon: Icons.travel_explore),
      ),
      routes: [
        ...checkinRootRoutes,
        GoRoute(path: '/login', builder: (context, state) => LoginPage(next: state.uri.queryParameters['next'])),
        GoRoute(path: '/login/verify', builder: (context, state) => VerifyPage(token: state.uri.queryParameters['token'] ?? '')),
        GoRoute(path: '/t/login', redirect: (_, _) => '/login'),
        ...teacherRootRoutes,
        ...examRootRoutes,
        ...poolRootRoutes,
        ShellRoute(
          builder: (context, state, child) => AppShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/account', builder: (context, state) => const AccountPage()),
            ...agentShellRoutes,
            // Pool routes (/courses/:courseId/pool…) sit before the student routes (/courses/:id).
            ...poolShellRoutes,
            ...studentShellRoutes,
            ...examShellRoutes,
            ...checkinShellRoutes,
            ...teacherShellRoutes,
          ],
        ),
      ],
    );

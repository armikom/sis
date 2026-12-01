import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../../core/router.dart';
import 'admin_people_page.dart';
import 'classrooms_page.dart';
import 'course_detail_page.dart';
import 'course_student_page.dart';
import 'courses_page.dart';
import 'display_page.dart';
import 'session_create_page.dart';
import 'session_dashboard_page.dart';

/// Staff screens inside the navigation frame (frontend/src/app/app.routes.ts, the 't' children except exams).
final List<RouteBase> teacherShellRoutes = [
  GoRoute(path: '/t', builder: (context, state) => const CoursesPage()),
  GoRoute(
    path: '/t/courses/:id/students/:personId',
    builder: (context, state) => CourseStudentPage(key: ValueKey('student-${state.id('id')}-${state.id('personId')}'), courseId: state.id('id'), personId: state.id('personId')),
  ),
  GoRoute(path: '/t/courses/:id', builder: (context, state) => CourseDetailPage(key: ValueKey('course-${state.id('id')}'), id: state.id('id'))),
  GoRoute(path: '/t/classrooms', builder: (context, state) => const ClassroomsPage()),
  GoRoute(path: '/t/sessions/new', builder: (context, state) => SessionCreatePage(courseId: int.tryParse(state.uri.queryParameters['courseId'] ?? ''))),
  GoRoute(path: '/t/sessions/:id', builder: (context, state) => SessionDashboardPage(key: ValueKey('session-${state.id('id')}'), id: state.id('id'))),
  GoRoute(path: '/t/admin/people', builder: (context, state) => const AdminPeoplePage()),
  GoRoute(path: '/t/admin/teachers', redirect: (_, _) => '/t/admin/people'),
];

/// Full screen, no navigation frame: the projector view.
final List<RouteBase> teacherRootRoutes = [
  GoRoute(path: '/t/sessions/:id/display', builder: (context, state) => DisplayPage(key: ValueKey('display-${state.id('id')}'), id: state.id('id'))),
];

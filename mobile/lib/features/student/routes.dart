import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router.dart';
import 'my_course_page.dart';
import 'my_courses_page.dart';
import 'my_result_page.dart';

/// Signed-in student area (the web client's `courses` routes). The pool routes (/courses/:courseId/pool…) are listed
/// before these in the router, so `/courses/:id` never takes them.
final List<RouteBase> studentShellRoutes = [
  GoRoute(path: '/courses', builder: (context, state) => const MyCoursesPage()),
  GoRoute(
    path: '/courses/:id/results/:examId',
    builder: (context, state) => MyResultPage(
      key: ValueKey('my-result-${state.id('id')}-${state.id('examId')}'),
      courseId: state.id('id'),
      examId: state.id('examId'),
    ),
  ),
  GoRoute(
    path: '/courses/:id',
    builder: (context, state) => MyCoursePage(key: ValueKey('my-course-${state.id('id')}'), courseId: state.id('id')),
  ),
];

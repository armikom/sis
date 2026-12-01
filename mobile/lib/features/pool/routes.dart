import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'chapter_page.dart';
import 'chapters_home_page.dart';
import 'mine_page.dart';
import 'question_form_page.dart';
import 'question_view_page.dart';
import 'staff/chapters_admin_page.dart';
import 'staff/exam_detail_page.dart';
import 'staff/exam_print_page.dart';
import 'staff/exams_page.dart';
import 'staff/flags_page.dart';
import 'staff/review_page.dart';
import 'staff/student_detail_page.dart';
import 'staff/students_page.dart';

/*
 * Question pool of one course: /courses/:courseId/pool… — the same paths and query parameters as the web client
 * (frontend/src/app/pool/pool.routes.ts). One set of screens for students and staff; the instructor screens check
 * `me.staff` (PoolPage.staffOnly) and the server enforces it on every /staff/ endpoint.
 */

const _pool = '/courses/:courseId/pool';

int _id(GoRouterState s, String name) => int.tryParse(s.pathParameters[name] ?? '') ?? 0;

GoRoute _route(String path, Widget Function(GoRouterState s, int courseId) page) =>
    GoRoute(path: path, builder: (context, state) => page(state, _id(state, 'courseId')));

final List<RouteBase> poolShellRoutes = [
  _route(_pool, (s, c) => ChaptersHomePage(key: ValueKey('pool-$c'), courseId: c)),
  _route('$_pool/mine', (s, c) => MinePage(key: ValueKey('pool-mine-$c'), courseId: c)),
  _route('$_pool/chapters/:chapterId/new', (s, c) => QuestionFormPage(key: ValueKey('pool-new-${_id(s, 'chapterId')}'), courseId: c, chapterId: _id(s, 'chapterId'))),
  _route(
    '$_pool/chapters/:id',
    (s, c) => ChapterPage(
      key: ValueKey('pool-chapter-${_id(s, 'id')}'),
      courseId: c,
      chapterId: _id(s, 'id'),
      tab: s.uri.queryParameters['tab'],
      topic: s.uri.queryParameters['topic'],
      lang: s.uri.queryParameters['lang'],
      fragment: s.uri.fragment,
    ),
  ),
  _route('$_pool/questions/:id/edit', (s, c) => QuestionFormPage(key: ValueKey('pool-edit-${_id(s, 'id')}'), courseId: c, questionId: _id(s, 'id'))),
  _route('$_pool/questions/:id', (s, c) => QuestionViewPage(key: ValueKey('pool-question-${_id(s, 'id')}'), courseId: c, questionId: _id(s, 'id'))),
  GoRoute(path: '$_pool/staff', redirect: (context, state) => '/courses/${state.pathParameters['courseId']}/pool/staff/review'),
  _route('$_pool/staff/review', (s, c) => ReviewPage(key: ValueKey('pool-review-$c'), courseId: c)),
  _route('$_pool/staff/students/:id', (s, c) => StudentDetailPage(key: ValueKey('pool-student-${_id(s, 'id')}'), courseId: c, personId: _id(s, 'id'))),
  _route('$_pool/staff/students', (s, c) => StudentsPage(key: ValueKey('pool-students-$c'), courseId: c)),
  _route('$_pool/staff/chapters', (s, c) => ChaptersAdminPage(key: ValueKey('pool-chapters-$c'), courseId: c)),
  _route('$_pool/staff/flags', (s, c) => FlagsPage(key: ValueKey('pool-flags-$c'), courseId: c)),
  _route('$_pool/staff/exams/:id', (s, c) => ExamDetailPage(key: ValueKey('pool-exam-${_id(s, 'id')}'), courseId: c, examId: _id(s, 'id'))),
  _route('$_pool/staff/exams', (s, c) => ExamsPage(key: ValueKey('pool-exams-$c'), courseId: c)),
  // Anything else under the pool: its home (as the web client does).
  GoRoute(path: '$_pool/:rest(.*)', redirect: (context, state) => '/courses/${state.pathParameters['courseId']}/pool'),
];

/// Print view: full screen, no navigation frame.
final List<RouteBase> poolRootRoutes = [
  _route(
    '$_pool/staff/exams/:id/print/:form',
    (s, c) => ExamPrintPage(
      key: ValueKey('pool-print-${_id(s, 'id')}-${_id(s, 'form')}-${s.uri.queryParameters['key']}'),
      courseId: c,
      examId: _id(s, 'id'),
      form: _id(s, 'form'),
      showKey: s.uri.queryParameters['key'] == '1',
    ),
  ),
];

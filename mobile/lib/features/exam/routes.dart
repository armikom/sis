import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../core/router.dart';
import 'course_learning_page.dart';
import 'exam_detail_page.dart';
import 'exam_edit_page.dart';
import 'exam_entry_page.dart';
import 'exam_sheets_page.dart';

/// Staff screens of the exams (same paths and query parameters as the web client's app.routes.ts).
final List<RouteBase> examShellRoutes = [
  GoRoute(
    path: '/t/courses/:id/learning',
    builder: (context, state) => CourseLearningPage(key: ValueKey('learning-${state.id('id')}'), courseId: state.id('id'), student: state.uri.queryParameters['student']),
  ),
  // The course comes as ?courseId=, as in the web client.
  GoRoute(
    path: '/t/exams/new',
    builder: (context, state) => ExamEditPage(key: const ValueKey('exam-new'), courseId: int.tryParse(state.uri.queryParameters['courseId'] ?? '')),
  ),
  GoRoute(path: '/t/exams/:id/edit', builder: (context, state) => ExamEditPage(key: ValueKey('exam-edit-${state.id('id')}'), examId: state.id('id'))),
  GoRoute(
    path: '/t/exams/:id/entry',
    // Unsaved entries: ask before the screen is left.
    onExit: (context, state) => ExamEntryGuard.canLeave(state.id('id')),
    builder: (context, state) => ExamEntryPage(key: ValueKey('exam-entry-${state.id('id')}'), examId: state.id('id'), student: state.uri.queryParameters['student']),
  ),
  GoRoute(
    path: '/t/exams/:id/sheets',
    builder: (context, state) => ExamSheetsPage(key: ValueKey('exam-sheets-${state.id('id')}'), examId: state.id('id'), student: state.uri.queryParameters['student']),
  ),
  GoRoute(path: '/t/exams/:id', builder: (context, state) => ExamDetailPage(key: ValueKey('exam-${state.id('id')}'), examId: state.id('id'))),
];

/// Nothing is full screen: the printout is a PDF handed to the system print dialog.
final List<RouteBase> examRootRoutes = [];

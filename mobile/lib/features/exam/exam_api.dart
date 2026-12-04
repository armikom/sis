/// The exam endpoints (ExamController on the server) as typed calls.
library;

import '../../core/api.dart';
import '../../core/json.dart';
import 'memory_models.dart';
import 'models.dart';

/// How the exam screens reach the server: the app's JSON client. Widget tests put a fake in [examHttp].
class ExamHttp {
  const ExamHttp();
  Future<dynamic> get(String path) => api.get(path);
  Future<dynamic> post(String path, [Object? body]) => api.post(path, body);
  Future<dynamic> put(String path, [Object? body]) => api.put(path, body);
  Future<dynamic> delete(String path) => api.delete(path);
}

ExamHttp examHttp = const ExamHttp();

Future<Json> _map(String path) async => Map<String, dynamic>.from(await examHttp.get(path) as Map);
Future<List<dynamic>> _list(String path) async => (await examHttp.get(path) as List?) ?? const [];

String _no(String studentNo) => Uri.encodeComponent(studentNo);

Future<Exam> fetchExam(int id) async => Exam.fromJson(await _map('/api/exams/$id'));

Future<List<ExamResult>> fetchResults(int examId) async => [for (final r in asJsonList(await _list('/api/exams/$examId/results'))) ExamResult.fromJson(r)];

Future<List<RosterEntry>> fetchRoster(int courseId) async => [for (final r in asJsonList(await _list('/api/courses/$courseId/roster'))) RosterEntry.fromJson(r)];

Future<Json> fetchAnalysis(int examId) => _map('/api/exams/$examId/analysis');

Future<void> publishExam(int id, bool published) => examHttp.post('/api/exams/$id/${published ? 'publish' : 'unpublish'}');

Future<void> deleteExam(int id) => examHttp.delete('/api/exams/$id');

Future<Exam> saveExam({int? examId, int? courseId, required Json request}) async {
  final r = examId != null ? await examHttp.put('/api/exams/$examId', request) : await examHttp.post('/api/courses/$courseId/exams', request);
  return Exam.fromJson(Map<String, dynamic>.from(r as Map));
}

Future<ExamResult> saveResult(int examId, String studentNo, Json request) async =>
    ExamResult.fromJson(Map<String, dynamic>.from(await examHttp.put('/api/exams/$examId/results/${_no(studentNo)}', request) as Map));

Future<void> deleteResult(int examId, String studentNo) => examHttp.delete('/api/exams/$examId/results/${_no(studentNo)}');

Future<List<ExamDraftDto>> fetchDrafts(int examId) async => [for (final d in asJsonList(await _list('/api/exams/$examId/drafts'))) ExamDraftDto.fromJson(d)];

/// Returns the server's `updatedAt` of the stored draft.
Future<String> saveDraft(int examId, String studentNo, Json sheet) async {
  final r = await examHttp.put('/api/exams/$examId/drafts/${_no(studentNo)}', sheet);
  return r is Map ? '${r['updatedAt'] ?? ''}' : '';
}

Future<void> deleteDraft(int examId, String studentNo) => examHttp.delete('/api/exams/$examId/drafts/${_no(studentNo)}');

/// `{sent, withoutEmail, results, notifiedAt}`.
Future<Json> notifyExam(int examId, {String? message, required bool includeReport}) async =>
    Map<String, dynamic>.from(await examHttp.post('/api/exams/$examId/notify', {'message': message, 'includeReport': includeReport}) as Map);

String examCsvUrl(int examId) => '/api/exams/$examId/results.csv';

Future<Json> fetchCourse(int courseId) => _map('/api/courses/$courseId');

Future<Json> fetchCourseLearning(int courseId) => _map('/api/courses/$courseId/learning');

Future<Json> fetchStudentLearning(int courseId, String studentNo) => _map('/api/courses/$courseId/learning/students/${_no(studentNo)}');

/// Chapter topics of the course (pool endpoint, snake_case); callers treat a failure as "no topics".
Future<List<dynamic>> fetchCourseTopics(int courseId) => _list('/api/pool/courses/$courseId/topics');

/* ---------- course memory: staff notes and the transfer analysis ---------- */

/// Notes of a course, newest first; the filters are optional (topic matches exactly).
Future<List<CourseNote>> fetchCourseNotes(int courseId, {String? studentNo, String? topic, int? examId}) async {
  final q = <String, String>{'studentNo': ?studentNo, 'topic': ?topic, if (examId != null) 'examId': '$examId'};
  final path = Uri(path: '/api/courses/$courseId/notes', queryParameters: q.isEmpty ? null : q).toString();
  return [for (final n in asJsonList(await _list(path))) CourseNote.fromJson(n)];
}

Future<CourseNote> createCourseNote(int courseId, NoteRequest request) async =>
    CourseNote.fromJson(Map<String, dynamic>.from(await examHttp.post('/api/courses/$courseId/notes', request.toJson()) as Map));

/// Replaces every field of the note (an omitted topic/student/exam unties it).
Future<CourseNote> updateCourseNote(int noteId, NoteRequest request) async =>
    CourseNote.fromJson(Map<String, dynamic>.from(await examHttp.put('/api/notes/$noteId', request.toJson()) as Map));

Future<void> deleteCourseNote(int noteId) => examHttp.delete('/api/notes/$noteId');

Future<TransferData> fetchTransfer(int examId) async => TransferData.fromJson(await _map('/api/exams/$examId/transfer'));

/// Only the listed questions change; a null pair clears the pair and its recognition option.
Future<TransferData> saveExamPairs(int examId, List<PairEdit> pairs) async =>
    TransferData.fromJson(Map<String, dynamic>.from(await examHttp.put('/api/exams/$examId/pairs', {'pairs': [for (final p in pairs) p.toJson()]}) as Map));

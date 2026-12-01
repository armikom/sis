import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/json.dart';

/// My place in the pool of one course (GET /api/pool/courses/{id}/me).
class PoolMe {
  PoolMe(Json j) : this._(j, j['course'] is Map ? Map<String, dynamic>.from(j['course'] as Map) : const {});
  PoolMe._(Json j, Json course)
      : courseId = course.integer('id'),
        code = course.str('code'),
        name = course.str('name'),
        term = course.str('term'),
        staff = j.flag('staff'),
        nickname = j.str('nickname'),
        target = j.integer('questions_per_chapter'),
        askAiPerDay = j.integer('ask_ai_per_day'),
        aiEnabled = j.flag('ai_enabled');
  final int courseId;
  final String code, name, term;

  /// Staff of this course: the instructor screens are theirs (the server enforces it on every /staff/ endpoint).
  final bool staff;

  /// What other students see instead of my name.
  final String nickname;

  /// Questions a student writes per chapter.
  final int target;
  final int askAiPerDay;

  /// False when the server has no AI key: no ask-AI, no automatic check.
  final bool aiEnabled;

  /// Router prefix of every pool screen of this course.
  String get base => '/courses/$courseId/pool';
}

/// Question-pool endpoints (/api/pool/**, snake_case fields — docs/API-POOL.md). Replaceable in tests ([poolApi]).
class PoolApi {
  String _staff(int courseId, String rest) => '/api/pool/courses/$courseId/staff/$rest';
  Future<List<Json>> _list(String path, {Map<String, dynamic>? query}) async => asJsonList(await api.get(path, query: query));

  /* course context */
  Future<Json> me(int courseId) => api.getMap('/api/pool/courses/$courseId/me');

  /* chapters */
  Future<List<Json>> chapters(int courseId) => _list('/api/pool/courses/$courseId/chapters');
  Future<Json> chapter(int id) => api.getMap('/api/pool/chapters/$id');
  Future<List<Json>> chapterQuestions(int chapterId, {int? topicId}) =>
      _list('/api/pool/chapters/$chapterId/questions', query: {'topic_id': topicId});

  /* topics */
  Future<List<Json>> courseTopics(int courseId) => _list('/api/pool/courses/$courseId/topics');
  Future<List<Json>> syncTopics(int courseId, int chapterId) async => asJsonList(await api.post(_staff(courseId, 'chapters/$chapterId/topics/sync')));

  /// The answer is `{ok, topics}`; older servers may send the list or nothing.
  Future<dynamic> setQuestionTopics(int courseId, int questionId, List<int> topicIds) =>
      api.put(_staff(courseId, 'questions/$questionId/topics'), {'topic_ids': topicIds});

  /* questions */
  Future<List<Json>> myQuestions(int courseId) => _list('/api/pool/courses/$courseId/questions/mine');
  Future<Json> question(int id) => api.getMap('/api/pool/questions/$id');
  Future<int> createQuestion(Json q) async => Map<String, dynamic>.from(await api.post('/api/pool/questions', q) as Map).integer('id');
  Future<void> updateQuestion(int id, Json q) => api.put('/api/pool/questions/$id', q);
  Future<void> deleteQuestion(int id) => api.delete('/api/pool/questions/$id');
  Future<Json> attempt(int id, String selected) async =>
      Map<String, dynamic>.from(await api.post('/api/pool/questions/$id/attempt', {'selected': selected}) as Map);
  Future<void> flag(int id, String reason) => api.post('/api/pool/questions/$id/flag', {'reason': reason});
  Future<List<Json>> comments(int id) => _list('/api/pool/questions/$id/comments');
  Future<void> comment(int id, String body, int? parentId, {required bool askAi}) =>
      api.post('/api/pool/questions/$id/${askAi ? 'ask-ai' : 'comments'}', {'body': body, 'parent_id': parentId});

  /* staff */
  Future<List<Json>> staffQuestions(int courseId, String status, {int? chapterId, int? topicId}) =>
      _list(_staff(courseId, 'questions'), query: {'status': status, 'chapter_id': chapterId, 'topic_id': topicId});
  Future<List<Json>> questionCounts(int courseId) => _list(_staff(courseId, 'questions/counts'));

  /// [action]: APPROVE | REVISE | REJECT.
  Future<void> decide(int courseId, int questionId, String action, String note) =>
      api.post(_staff(courseId, 'questions/$questionId/decision'), {'action': action, 'note': note});
  Future<void> staffUpdateQuestion(int courseId, int questionId, Json q) => api.put(_staff(courseId, 'questions/$questionId'), q);

  /// [what]: ai-check | explain.
  Future<void> rerun(int courseId, int questionId, String what) => api.post(_staff(courseId, 'questions/$questionId/$what'));
  Future<List<Json>> students(int courseId) => _list(_staff(courseId, 'students'));
  Future<Json> student(int courseId, int personId) => api.getMap(_staff(courseId, 'students/$personId'));
  Future<List<Json>> flags(int courseId) => _list(_staff(courseId, 'flags'));
  Future<void> resolveFlag(int courseId, int flagId) => api.post(_staff(courseId, 'flags/$flagId/resolve'));
  Future<void> hideComment(int courseId, int commentId) => api.post(_staff(courseId, 'comments/$commentId/hide'));
  Future<void> createChapter(int courseId, Json c) => api.post(_staff(courseId, 'chapters'), c);
  Future<void> updateChapter(int courseId, int chapterId, Json c) => api.put(_staff(courseId, 'chapters/$chapterId'), c);
  Future<void> deleteChapter(int courseId, int chapterId) => api.delete(_staff(courseId, 'chapters/$chapterId'));

  /* exams */
  Future<List<Json>> exams(int courseId) => _list(_staff(courseId, 'exams'));
  Future<int> createExam(int courseId, Json e) async => Map<String, dynamic>.from(await api.post(_staff(courseId, 'exams'), e) as Map).integer('id');
  Future<Json> exam(int courseId, int examId) => api.getMap(_staff(courseId, 'exams/$examId'));
  Future<void> deleteExam(int courseId, int examId) => api.delete(_staff(courseId, 'exams/$examId'));

  /// [what]: swap | remove.
  Future<void> examItem(int courseId, int examId, int itemId, String what) => api.post(_staff(courseId, 'exams/$examId/items/$itemId/$what'));
  Future<Json> examForm(int courseId, int examId, int form) => api.getMap(_staff(courseId, 'exams/$examId/forms/$form'));
}

PoolApi poolApi = PoolApi();

/// `me` of the pools opened in this session, per course: pool screens show at once when moving between them.
/// Forgotten when another person signs in.
class PoolSession {
  PoolSession._();
  static final _loaded = <int, PoolMe>{};
  static final _pending = <int, Future<PoolMe>>{};
  static int? _personId;

  static void _checkPerson() {
    final id = auth.me?.id;
    if (id != _personId) {
      _personId = id;
      clear();
    }
  }

  static void clear() {
    _loaded.clear();
    _pending.clear();
  }

  /// What is already known (null: call [load]).
  static PoolMe? peek(int courseId) {
    _checkPerson();
    return _loaded[courseId];
  }

  /// Loads `me` of a course; concurrent callers share the request. [fresh] asks the server again.
  static Future<PoolMe> load(int courseId, {bool fresh = false}) {
    _checkPerson();
    final known = _loaded[courseId];
    if (known != null && !fresh) return Future.value(known);
    return _pending[courseId] ??= () async {
      try {
        final me = PoolMe(await poolApi.me(courseId));
        _loaded[courseId] = me;
        return me;
      } finally {
        _pending.remove(courseId);
      }
    }();
  }
}

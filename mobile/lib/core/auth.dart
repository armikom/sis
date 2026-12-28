import 'package:flutter/foundation.dart';

import 'api.dart';
import 'json.dart';
import 'platform.dart' as platform;
import 'store.dart';

/// One course of the signed-in person with their role in it (GET /api/auth/me).
class MyCourse {
  MyCourse(Json j)
      : id = j.integer('id'),
        code = j.str('code'),
        name = j.str('name'),
        term = j.str('term'),
        language = j.str('language', 'tr'),
        role = j.str('role', 'STUDENT'),
        attendanceEnabled = j.flag('attendanceEnabled'),
        poolEnabled = j.flag('poolEnabled'),
        archived = j.flag('archived');
  final int id;
  final String code, name, term, language;

  /// OWNER | INSTRUCTOR | ASSISTANT | STUDENT
  final String role;
  final bool attendanceEnabled, poolEnabled, archived;
  bool get isStudent => role == 'STUDENT';
  bool get isStaff => !isStudent;
}

/// The signed-in person. [staff]: staff of at least one course, or a system admin.
class Me {
  Me(Json j)
      : id = j.integer('id'),
        fullName = j.str('fullName'),
        email = j.strOrNull('email'),
        studentNo = j.strOrNull('studentNo'),
        nickname = j.str('nickname'),
        username = j.strOrNull('username'),
        systemAdmin = j.flag('systemAdmin'),
        staff = j.flag('staff'),
        viewAsCourseId = (j['viewAs'] as Map?)?['courseId'] as int?,
        courses = j.list('courses').map(MyCourse.new).toList();
  final int id;
  final String fullName, nickname;
  final String? email, studentNo, username;
  final bool systemAdmin, staff;
  final List<MyCourse> courses;

  /// Set while a staff member looks at this course as the student (read-only).
  final int? viewAsCourseId;

  bool get hasStudentCourses => courses.any((c) => c.isStudent);
}

/// Sign-in state of the app; listen to it to rebuild on sign-in/out. Use the global [auth].
class Auth extends ChangeNotifier {
  Auth._();
  static final Auth instance = Auth._();

  Me? _me;
  bool _loaded = false;

  Me? get me => _me;
  bool get loaded => _loaded;
  bool get signedIn => _me != null;
  bool get isAdmin => _me?.systemAdmin ?? false;
  bool get isStaff => _me?.staff ?? false;

  /// Where a person lands after signing in: staff → /t, students → /courses.
  String get homeLocation => isStaff ? '/t' : '/courses';

  /// My role in a course, or null (system admins are not necessarily enrolled).
  String? roleIn(int courseId) {
    for (final c in _me?.courses ?? const <MyCourse>[]) {
      if (c.id == courseId) return c.role;
    }
    return null;
  }

  MyCourse? course(int courseId) {
    for (final c in _me?.courses ?? const <MyCourse>[]) {
      if (c.id == courseId) return c;
    }
    return null;
  }

  /// Staff of this course (system admins count).
  bool isStaffOf(int courseId) => isAdmin || (course(courseId)?.isStaff ?? false);

  Future<void> init() async {
    await api.init();
    api.onUnauthorized = () {
      if (_me != null) {
        _me = null;
        notifyListeners();
      }
    };
    await refresh();
  }

  /// Reloads /api/auth/me (e.g. after creating a course or being added as staff).
  Future<void> refresh() async {
    try {
      _me = Me(await api.getMap('/api/auth/me'));
    } catch (_) {
      _me = null;
    }
    _loaded = true;
    notifyListeners();
  }

  Future<Me> login(String username, String password) async =>
      _signedIn(await api.post('/api/auth/login', {'username': username, 'password': password}));

  /// Asks for a sign-in link by e-mail; true when the address may sign in (is on a roster / staff list).
  Future<bool> requestLink(String email) async {
    final r = await api.post('/api/auth/request', {'email': email});
    return r is Map && r['onRoster'] == true;
  }

  /// Completes a mailed link. Accepts the bare token or the whole link pasted from the e-mail.
  Future<Me> verify(String tokenOrLink) async {
    var token = tokenOrLink.trim();
    final m = RegExp(r'[?&#]token=([^&#\s]+)').firstMatch(token);
    if (m != null) token = Uri.decodeComponent(m.group(1)!);
    return _signedIn(await api.post('/api/auth/verify', {'token': token}));
  }

  /// Look at the course as one of its students (staff); read-only until [endViewAs].
  Future<Me> viewAs(int courseId, int personId) async =>
      _signedIn(await api.post('/api/auth/view-as', {'courseId': courseId, 'personId': personId}));

  Future<Me> endViewAs() async => _signedIn(await api.delete('/api/auth/view-as'));

  Future<void> logout() async {
    try {
      await api.post('/api/auth/logout');
    } catch (_) {}
    await platform.clearSessionCookies();
    await Store.removeByPrefix(examDraftPrefix);
    _me = null;
    notifyListeners();
  }

  Me _signedIn(dynamic json) {
    final me = Me(Map<String, dynamic>.from(json as Map));
    _me = me;
    _loaded = true;
    notifyListeners();
    return me;
  }
}

Auth get auth => Auth.instance;

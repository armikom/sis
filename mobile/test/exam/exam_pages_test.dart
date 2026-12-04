import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sis_mobile/core/api.dart';
import 'package:sis_mobile/core/store.dart';
import 'package:sis_mobile/features/exam/entry_draft.dart';
import 'package:sis_mobile/features/exam/exam_api.dart';
import 'package:sis_mobile/features/exam/routes.dart';
import 'package:sis_mobile/ui/theme.dart';
import 'package:sis_mobile/ui/widgets.dart' show SectionCard;

/// In-memory server for the exam endpoints.
class FakeHttp extends ExamHttp {
  final calls = <(String, String, Object?)>[];
  List<Map<String, dynamic>> results = [
    {
      'id': 1, 'studentNo': '1001', 'fullName': 'Ada Example', 'note': null, 'totalPoints': 8, 'gradedCount': 6, 'complete': true, 'updatedAt': 't0',
      'answers': [
        {'questionId': 11, 'answer': 'B', 'points': 4},
        {'questionId': 12, 'answer': 'A', 'points': 0},
        {'questionId': 13, 'answer': 'D', 'points': 2},
        {'questionId': 14, 'answer': null, 'points': 0},
        {'questionId': 15, 'answer': 'an answer', 'points': 2},
        {'questionId': 16, 'answer': null, 'points': 0},
      ],
    },
  ];
  List<Map<String, dynamic>> drafts = [];
  bool failDrafts = false;
  int _nextNote = 100;
  List<Map<String, dynamic>> notes = [
    {'id': 2, 'courseId': 3, 'topic': 'Konu B', 'studentNo': null, 'fullName': null, 'examId': 7, 'examTitle': 'Örnek Vize', 'body': 'Konu B tekrar edilecek',
      'authorName': 'Hoca Example', 'createdAt': '2026-03-16T09:00:00Z', 'updatedAt': '2026-03-16T09:00:00Z'},
    {'id': 1, 'courseId': 3, 'topic': null, 'studentNo': '1001', 'fullName': 'Ada Example', 'examId': null, 'examTitle': null, 'body': 'Ada ofis saatine geldi',
      'authorName': 'Hoca Example', 'createdAt': '2026-03-15T09:00:00Z', 'updatedAt': '2026-03-15T09:00:00Z'},
  ];

  /// Question 11 of exam 7 is paired with question 61 of an earlier quiz; 'A' repeats the earlier answer.
  static final transfer = <String, dynamic>{
    'examId': 7, 'title': 'Örnek Vize', 'participants': 2, 'pairedQuestions': 1, 'average': 0.58, 'earlierAverage': 0.91, 'band': 'RECOGNITION',
    'recognitionPicks': 1, 'recognitionOpportunities': 2, 'recognitionShare': 0.5, 'studentsWithRecognition': 1,
    'questions': [
      {'questionId': 11, 'position': 1, 'label': '1', 'topic': 'Konu A', 'correctChoice': 'B', 'pairedQuestionId': 61, 'pairedExamId': 6, 'pairedExamTitle': 'Quiz Example',
        'pairedLabel': '2', 'pairedCorrectChoice': 'A', 'recognitionChoice': 'A', 'answered': 2, 'rate': 0.5, 'sameStudents': 2, 'rateSameStudents': 0.5,
        'pairedRate': 1.0, 'pairedRateAll': 1.0, 'drop': 0.5, 'dropFlag': true, 'recognitionCount': 1, 'recognitionShare': 0.5, 'recognitionFlag': true,
        'choiceCounts': {'A': 1, 'B': 1, '': 0}},
      for (final (id, pos, label) in const [(12, 2, '2'), (13, 3, '3a'), (14, 4, '3b'), (15, 5, '4'), (16, 6, '5')])
        {'questionId': id, 'position': pos, 'label': label, 'pairedQuestionId': null, 'recognitionChoice': null, 'answered': 2, 'sameStudents': 0, 'dropFlag': false, 'recognitionFlag': false},
    ],
    'students': [
      {'studentNo': '1002', 'fullName': 'Işık Sample', 'percent': 0.4, 'earlierPercent': 0.95, 'thisRate': 0.0, 'pairedRate': 1.0, 'drop': 1.0, 'recognitionChoices': ['1-A'], 'flagged': true},
      {'studentNo': '1001', 'fullName': 'Ada Example', 'percent': 0.8, 'earlierPercent': 0.99, 'thisRate': 1.0, 'pairedRate': 1.0, 'drop': 0.0, 'recognitionChoices': [], 'flagged': false},
    ],
    'candidates': [
      {'examId': 6, 'title': 'Quiz Example', 'examDate': '2026-02-20', 'questions': [
        {'id': 60, 'label': '1', 'topic': 'Konu B', 'correctChoice': 'C', 'text': 'Önceki birinci soru'},
        {'id': 61, 'label': '2', 'topic': 'Konu A', 'correctChoice': 'A', 'text': 'Önceki ikinci soru'},
      ]},
    ],
    'thresholds': {'drop': 0.15, 'recognition': 0.10, 'studentHigh': 0.90, 'studentLow': 0.55, 'studentRecognition': 2},
  };

  Map<String, dynamic> _note(int id, Map sent, [String createdAt = '2026-03-17T09:00:00Z']) {
    final no = sent['studentNo'] as String?;
    final examId = sent['examId'] as int?;
    return {
      'id': id, 'courseId': 3, 'topic': sent['topic'], 'studentNo': no, 'fullName': no == null ? null : (roster.firstWhere((r) => r['studentNo'] == no)['fullName']),
      'examId': examId, 'examTitle': examId == null ? null : (examId == 7 ? 'Örnek Vize' : 'Quiz Example'), 'body': sent['body'], 'authorName': 'Hoca Example',
      'createdAt': createdAt, 'updatedAt': '2026-03-17T09:00:00Z',
    };
  }

  static final exam = <String, dynamic>{
    'id': 7, 'courseId': 3, 'courseCode': 'TST101', 'courseName': 'Sample Course', 'title': 'Örnek Vize', 'examDate': '2026-03-14',
    'totalPoints': 26, 'resultCount': 1, 'createdAt': '', 'published': true, 'notifiedAt': null, 'notifiedCount': null,
    'groups': [
      {'id': 5, 'position': 3, 'label': '3', 'text': 'Ortak kök metni', 'html': null, 'questionIds': [13, 14]},
    ],
    'questions': [
      {'id': 11, 'position': 1, 'label': '1', 'type': 'CHOICE', 'text': 'İlk soru\n```\nint x = 1;\n```', 'topic': 'Konu A', 'maxPoints': 4, 'choiceCount': 4, 'choiceLabels': 'ABCD', 'correctChoice': 'B',
        'options': [{'letter': 'A', 'text': 'bir', 'rationale': null}, {'letter': 'B', 'text': 'iki', 'rationale': 'çünkü'}], 'explanation': 'Açıklama', 'topicIds': [], 'topics': []},
      {'id': 12, 'position': 2, 'label': '2', 'type': 'CHOICE', 'text': null, 'html': '<p>Zengin <b>içerik</b></p>', 'topic': 'Konu B', 'maxPoints': 4, 'choiceCount': 4, 'choiceLabels': 'ABCD', 'correctChoice': 'C'},
      {'id': 13, 'position': 3, 'label': '3a', 'groupId': 5, 'type': 'CHOICE', 'text': 'Doğru mu?', 'topic': null, 'maxPoints': 2, 'choiceCount': 2, 'choiceLabels': 'DY', 'correctChoice': 'D'},
      {'id': 14, 'position': 4, 'label': '3b', 'groupId': 5, 'type': 'CHOICE', 'text': null, 'topic': null, 'maxPoints': 2, 'choiceCount': 2, 'choiceLabels': 'DY', 'correctChoice': null},
      {'id': 15, 'position': 5, 'label': '4', 'type': 'OPEN', 'text': 'Açık uçlu', 'topic': 'Konu A', 'maxPoints': 10, 'choiceCount': null, 'correctChoice': null},
      {'id': 16, 'position': 6, 'label': '5', 'type': 'FREE', 'text': null, 'topic': null, 'maxPoints': 4, 'choiceCount': null, 'correctChoice': null},
    ],
  };

  static const roster = [
    {'personId': 1, 'studentNo': '1001', 'fullName': 'Ada Example', 'email': 'ada@example.org'},
    {'personId': 2, 'studentNo': '1002', 'fullName': 'Işık Sample', 'email': null},
    {'personId': 3, 'studentNo': '1003', 'fullName': 'Can Tester', 'email': null},
  ];

  static final analysis = <String, dynamic>{
    'examId': 7, 'totalPoints': 26, 'resultCount': 1, 'average': 8, 'median': 8, 'min': 8, 'max': 8,
    'questions': [
      {'questionId': 11, 'position': 1, 'label': '1', 'type': 'CHOICE', 'topic': 'Konu A', 'maxPoints': 4, 'gradedCount': 1, 'averagePoints': 4, 'successRate': 1.0, 'choiceCounts': {'A': 0, 'B': 1, 'C': 0, 'D': 0, '': 0}},
      {'questionId': 12, 'position': 2, 'label': '2', 'type': 'CHOICE', 'topic': 'Konu B', 'maxPoints': 4, 'gradedCount': 1, 'averagePoints': 0, 'successRate': 0.0, 'choiceCounts': {'A': 1, '': 0}},
      {'questionId': 15, 'position': 5, 'label': '4', 'type': 'OPEN', 'topic': 'Konu A', 'maxPoints': 10, 'gradedCount': 1, 'averagePoints': 2, 'successRate': 0.2, 'choiceCounts': null},
    ],
    'topics': [
      {'topic': 'Konu A', 'questionCount': 2, 'maxPoints': 14, 'successRate': 0.43, 'weakStudentCount': 1},
      {'topic': 'Konu B', 'questionCount': 1, 'maxPoints': 4, 'successRate': 0.0, 'weakStudentCount': 1},
    ],
    'students': [
      {'studentNo': '1001', 'fullName': 'Ada Example', 'totalPoints': 8, 'percent': 0.31, 'complete': true, 'weakTopics': ['Konu A', 'Konu B']},
    ],
  };

  static final learning = <String, dynamic>{
    'courseId': 3,
    'exams': [
      {'id': 7, 'courseId': 3, 'title': 'Örnek Vize', 'examDate': '2026-03-14', 'questionCount': 6, 'totalPoints': 26, 'resultCount': 1, 'averagePoints': 8, 'createdAt': '', 'published': true},
    ],
    'topics': [
      {'topic': 'Konu A', 'questionCount': 2, 'successRate': 0.43, 'weakStudents': [{'studentNo': '1001', 'fullName': 'Ada Example', 'successRate': 0.43}]},
    ],
    'students': [
      {'studentNo': '1001', 'fullName': 'Ada Example', 'examCount': 1, 'percent': 0.31, 'weakTopics': ['Konu A']},
    ],
  };

  static final studentLearning = <String, dynamic>{
    'courseId': 3, 'studentNo': '1001', 'fullName': 'Ada Example',
    'exams': [{'examId': 7, 'title': 'Örnek Vize', 'examDate': '2026-03-14', 'totalPoints': 8, 'maxPoints': 26, 'percent': 0.31, 'complete': true}],
    'topics': [{'topic': 'Konu A', 'questionCount': 2, 'earnedPoints': 6, 'maxPoints': 14, 'successRate': 0.43}],
    'missedQuestions': [{'examId': 7, 'examTitle': 'Örnek Vize', 'position': 2, 'label': '2', 'topic': 'Konu B', 'text': 'Soru metni', 'answer': 'A', 'correctChoice': 'C', 'points': 0, 'maxPoints': 4}],
  };

  dynamic _copy(Object? v) => jsonDecode(jsonEncode(v));

  @override
  Future<dynamic> get(String path) async {
    calls.add(('GET', path, null));
    if (path == '/api/exams/7') return _copy(exam);
    if (path == '/api/exams/7/results') return _copy(results);
    if (path == '/api/exams/7/analysis') return _copy(analysis);
    if (path == '/api/exams/7/drafts') {
      if (failDrafts) throw ApiException(0, 'NETWORK', 'offline');
      return _copy(drafts);
    }
    if (path == '/api/courses/3/roster') return _copy(roster);
    if (path == '/api/courses/3') return {'id': 3, 'code': 'TST101', 'name': 'Sample Course'};
    if (path == '/api/courses/3/learning') return _copy(learning);
    if (path == '/api/courses/3/notes') return _copy(notes);
    if (path == '/api/exams/7/transfer') return _copy(transfer);
    if (path.startsWith('/api/courses/3/learning/students/')) return _copy(studentLearning);
    if (path == '/api/pool/courses/3/topics') {
      return [
        {'id': 1, 'chapter_id': 2, 'chapter_number': 5, 'chapter_title': 'W5 Graphs', 'number': 4, 'title_en': 'Coverage', 'title_tr': 'Kapsama', 'question_count': 3},
      ];
    }
    throw ApiException(404, 'NOT_FOUND', 'Bulunamadı.');
  }

  @override
  Future<dynamic> put(String path, [Object? body]) async {
    final sent = _copy(body);
    calls.add(('PUT', path, sent));
    if (path.startsWith('/api/exams/7/results/')) {
      final no = Uri.decodeComponent(path.split('/').last);
      final r = <String, dynamic>{'id': 9, 'studentNo': no, 'fullName': sent['fullName'] ?? '', 'note': null, 'totalPoints': 6, 'gradedCount': 6, 'complete': true, 'updatedAt': 't1', 'answers': sent['answers']};
      results = [...results.where((x) => x['studentNo'] != no), r];
      return _copy(r);
    }
    if (path.startsWith('/api/exams/7/drafts/')) {
      if (failDrafts) throw ApiException(0, 'NETWORK', 'offline');
      return {'studentNo': path.split('/').last, 'updatedAt': 'd${calls.length}'};
    }
    if (path == '/api/exams/7') return _copy(exam);
    if (path.startsWith('/api/notes/')) {
      final id = int.parse(path.split('/').last);
      final old = notes.firstWhere((n) => n['id'] == id);
      final n = _note(id, sent as Map, old['createdAt'] as String);
      notes = [for (final x in notes) x['id'] == id ? n : x];
      return _copy(n);
    }
    if (path == '/api/exams/7/pairs') {
      final t = _copy(transfer) as Map<String, dynamic>;
      for (final p in (sent as Map)['pairs'] as List) {
        final q = (t['questions'] as List).firstWhere((q) => q['questionId'] == p['questionId']) as Map;
        q['pairedQuestionId'] = p['pairedQuestionId'];
        q['recognitionChoice'] = p['recognitionChoice'];
      }
      return t;
    }
    throw ApiException(404, 'NOT_FOUND', 'Bulunamadı.');
  }

  @override
  Future<dynamic> post(String path, [Object? body]) async {
    calls.add(('POST', path, _copy(body)));
    if (path == '/api/courses/3/exams') return _copy({...exam, 'id': 8});
    if (path == '/api/courses/3/notes') {
      final n = _note(_nextNote++, _copy(body) as Map);
      notes = [n, ...notes];
      return _copy(n);
    }
    return null;
  }

  @override
  Future<dynamic> delete(String path) async {
    calls.add(('DELETE', path, null));
    return null;
  }

  Iterable<(String, String, Object?)> of(String method, String prefix) => calls.where((c) => c.$1 == method && c.$2.startsWith(prefix));
}

late FakeHttp http;

Future<GoRouter> _pump(WidgetTester tester, String location, Size size, {Map<String, Object> stored = const {}}) async {
  SharedPreferences.setMockInitialValues(stored);
  await Store.init();
  await initializeDateFormatting('tr_TR');
  http = FakeHttp();
  examHttp = http;
  addTearDown(() => examHttp = const ExamHttp());
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: location, routes: [
    GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('home'))),
    GoRoute(path: '/t/courses/:id', builder: (context, state) => const Scaffold(body: Text('course page'))),
    ...examShellRoutes,
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router, theme: buildTheme(Brightness.light)));
  await tester.pumpAndSettle();
  return router;
}

/// No layout or build error so far; a failure names the widget.
void _ok(WidgetTester tester) {
  final e = tester.takeException();
  if (e is FlutterError) fail(e.toStringDeep().split('\n').take(14).join('\n'));
  expect(e, isNull);
}

const phone = Size(390, 844);
const laptop = Size(1366, 800);

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key, {String? character}) async {
  await tester.sendKeyEvent(key, character: character);
  await tester.pump();
}

void main() {
  for (final (name, size) in const [('phone', phone), ('laptop', laptop)]) {
    testWidgets('exam detail: results, analysis and questions ($name)', (tester) async {
      await _pump(tester, '/t/exams/7', size);
      expect(find.text('Örnek Vize'), findsWidgets);
      expect(find.text('Öğrencilere açık'), findsOneWidget);
      expect(find.textContaining('öğrenci için sonuç girildi'), findsOneWidget);
      expect(find.text('Işık Sample'), findsOneWidget);
      expect(find.text('Tümü (3)'), findsOneWidget);

      await tester.tap(find.text('Girilmedi (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Ada Example'), findsNothing);

      await tester.tap(find.text('Analiz'));
      await tester.pumpAndSettle();
      expect(find.text('Puan dağılımı'), findsOneWidget);
      expect(find.text('Soru başarıları'), findsOneWidget);
      expect(find.text('Zayıf'), findsWidgets);

      await tester.tap(find.text('Sorular'));
      await tester.pumpAndSettle();
      expect(find.text('Anahtar: B'), findsOneWidget);
      expect(find.textContaining('Soru grubu · 2 alt soru'), findsOneWidget);
      _ok(tester);
    });

    testWidgets('exam detail: export sheet builds the CSV preview ($name)', (tester) async {
      await _pump(tester, '/t/exams/7', size);
      await tester.ensureVisible(find.text('Not dışa aktar'));
      await tester.tap(find.text('Not dışa aktar'));
      await tester.pumpAndSettle();
      expect(find.text('Dışa aktarılacak (3)'), findsOneWidget);
      expect(find.textContaining('OgrenciNo;AdSoyad;Not'), findsOneWidget);
      await tester.tap(find.text('Tüm cevaplar'));
      await tester.pumpAndSettle();
      expect(find.text('Dışa aktarılacak (8)'), findsOneWidget);
      _ok(tester);
    });

    testWidgets('exam sheets and course learning render ($name)', (tester) async {
      final router = await _pump(tester, '/t/exams/7/sheets?student=1001', size);
      expect(find.text('Öğrenci dökümleri'), findsOneWidget);
      expect(find.textContaining('Verilen cevap'), findsWidgets);
      expect(find.text('Ortak kök metni'), findsOneWidget);
      _ok(tester);

      router.go('/t/courses/3/learning?student=1001');
      await tester.pumpAndSettle();
      expect(find.text('Öğrenme durumu'), findsOneWidget);
      expect(find.text('Sınav geçmişi'), findsOneWidget);
      expect(find.text('Kaçırılan sorular'), findsOneWidget);
      await tester.tap(find.text('Konu A').first);
      await tester.pumpAndSettle();
      expect(find.text('Numaraları kopyala'), findsOneWidget);
      _ok(tester);
    });

    testWidgets('exam editor: loads, edits content and saves ($name)', (tester) async {
      await _pump(tester, '/t/exams/7/edit', Size(size.width, 4000)); // tall: the question list is built lazily
      expect(find.text('Sınavı düzenle'), findsOneWidget);
      expect(find.textContaining('Mevcut anahtar (3/4)'), findsOneWidget);
      expect(find.text('Soru grubu 3'), findsOneWidget);

      await tester.ensureVisible(find.text('İçerik (kayıtlı)').first);
      await tester.tap(find.text('İçerik (kayıtlı)').first);
      await tester.pumpAndSettle();
      expect(find.text('Soru 1 içeriği'), findsOneWidget);
      _ok(tester);

      await tester.tap(find.text('Kaydet').first);
      await tester.pumpAndSettle();
      final put = http.of('PUT', '/api/exams/7').single.$3 as Map;
      expect(put['title'], 'Örnek Vize');
      expect(put['examDate'], '2026-03-14');
      final qs = put['questions'] as List;
      expect(qs, hasLength(6));
      expect(qs[0]['options'], [
        {'letter': 'A', 'text': 'bir', 'rationale': null},
        {'letter': 'B', 'text': 'iki', 'rationale': 'çünkü'},
      ]);
      expect(qs[2]['groupRef'], 'g5');
      expect(qs[2]['choiceLabels'], 'DY');
      expect((put['groups'] as List).single, {'id': 5, 'ref': 'g5', 'text': 'Ortak kök metni', 'html': null});
      _ok(tester);
    });
  }

  testWidgets('new exam: bulk rows, answer key, create', (tester) async {
    await _pump(tester, '/t/exams/new?courseId=3', laptop);
    expect(find.text('Yeni sınav'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Başlık'), 'Deneme');
    await tester.enterText(find.widgetWithText(TextField, 'Adet'), '3');
    await tester.tap(find.widgetWithText(OutlinedButton, 'Ekle'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'ABCDABCD…'), 'a c');
    await tester.pumpAndSettle();
    expect(find.textContaining('2 harf girildi, 3 seçenekli soru var.'), findsOneWidget);
    await tester.tap(find.text('Uygula'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 / 3 seçenekli soruya'), findsOneWidget);
    await tester.tap(find.text('Kaydet').first);
    await tester.pumpAndSettle();
    final post = http.of('POST', '/api/courses/3/exams').single.$3 as Map;
    expect(post['title'], 'Deneme');
    expect([for (final q in post['questions'] as List) q['correctChoice']], ['A', 'C', null]);
    _ok(tester);
  });

  testWidgets('answer entry on a laptop: keyboard flow, draft, save, next student', (tester) async {
    await _pump(tester, '/t/exams/7/entry?student=1002', laptop);
    expect(find.text('Cevap girişi'), findsOneWidget);
    expect(find.text('0/6 girildi'), findsOneWidget);

    // b (correct), ı (not a label: refused), a, y, space (blank) → the OPEN question is next
    await _key(tester, LogicalKeyboardKey.keyB, character: 'b');
    await _key(tester, LogicalKeyboardKey.keyI, character: 'ı');
    await _key(tester, LogicalKeyboardKey.keyA, character: 'a');
    await _key(tester, LogicalKeyboardKey.keyY, character: 'y');
    await _key(tester, LogicalKeyboardKey.space, character: ' ');
    await tester.pumpAndSettle();
    expect(find.text('4/6 girildi'), findsOneWidget);
    expect(find.text('Kaydedilmedi'), findsOneWidget);

    // the draft is on the device at once and on the server after the pause
    final local = parseDraftsForTest(Store.get(draftKey(7)));
    expect(local.keys, ['1002']);
    expect(local['1002']!['cells'][0], {'entered': true, 'answer': 'B', 'points': '', 'text': ''});
    expect(local['1002']!['cells'][3], {'entered': true, 'answer': null, 'points': '', 'text': ''});
    await tester.pump(const Duration(seconds: 2));
    expect(http.of('PUT', '/api/exams/7/drafts/1002'), isNotEmpty);

    // points of the OPEN question (focused by the flow), Enter → FREE question, points, Enter on the last → save
    await tester.enterText(find.widgetWithText(TextField, 'Puan').first, '7,5');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Puan').last, '4');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();

    final saved = http.of('PUT', '/api/exams/7/results/1002').single.$3 as Map;
    expect(saved['fullName'], 'Işık Sample');
    expect(saved['answers'], [
      {'questionId': 11, 'answer': 'B', 'points': null},
      {'questionId': 12, 'answer': 'A', 'points': null},
      {'questionId': 13, 'answer': 'Y', 'points': null},
      {'questionId': 14, 'answer': null, 'points': null},
      {'questionId': 15, 'answer': null, 'points': 7.5},
      {'questionId': 16, 'answer': null, 'points': 4},
    ]);
    expect(find.text('Kaydedilmedi'), findsNothing);
    expect(find.textContaining('Sonraki öğrenci: 1003'), findsOneWidget);
    expect(Store.get(draftKey(7)), isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(http.of('DELETE', '/api/exams/7/drafts/1002'), isNotEmpty);

    await tester.tap(find.textContaining('Sonraki öğrenci: 1003'));
    await tester.pumpAndSettle();
    expect(find.text('Can Tester'), findsWidgets);
    expect(find.text('0/6 girildi'), findsOneWidget);

    // Backspace clears the previous question, arrows move, Ctrl+Enter saves from anywhere (after confirming blanks)
    await _key(tester, LogicalKeyboardKey.keyC, character: 'c');
    await _key(tester, LogicalKeyboardKey.keyD, character: 'd');
    await _key(tester, LogicalKeyboardKey.backspace);
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('1/6 girildi'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.textContaining('3 seçenekli soru girilmedi (2, 3a, 3b)'), findsOneWidget);
    await tester.tap(find.text('Boş kaydet'));
    await tester.pumpAndSettle();
    expect(http.of('GET', '/api/exams/7/results'), hasLength(1)); // changing the student keeps the screen (no reload)
    final second = http.of('PUT', '/api/exams/7/results/1003').single.$3 as Map;
    expect((second['answers'] as List).first, {'questionId': 11, 'answer': 'C', 'points': null});
    await tester.pump(const Duration(seconds: 2));
    _ok(tester);
  });

  testWidgets('answer entry on a phone: tap targets, restored draft, discard', (tester) async {
    final qs = '[[11,"CHOICE","ABCD"],[12,"CHOICE","ABCD"],[13,"CHOICE","DY"],[14,"CHOICE","DY"],[15,"OPEN",""],[16,"FREE",""]]';
    final draft = jsonEncode({
      'v': 1,
      'questions': qs,
      'students': {
        '1003': {
          'base': '["","","","",[null,""],[null,""]]',
          'name': 'Can Tester',
          'active': 1,
          'cells': [
            {'entered': true, 'answer': 'A', 'points': '', 'text': ''},
            for (var i = 0; i < 5; i++) {'entered': false, 'answer': null, 'points': '', 'text': ''},
          ],
        },
      },
    });
    await _pump(tester, '/t/exams/7/entry', phone, stored: {'flutter.${draftKey(7)}': draft});
    expect(find.textContaining('Kaydedilmemiş taslağı olan öğrenciler'), findsOneWidget);
    expect(find.text('Taslak'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(http.of('PUT', '/api/exams/7/drafts/1003'), isNotEmpty); // the local draft reaches the server

    await tester.tap(find.widgetWithText(OutlinedButton, '1003 Can Tester'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kaydedilmemiş taslak geri yüklendi'), findsOneWidget);
    expect(find.text('1/6 girildi'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Soru 2 C'));
    await tester.pumpAndSettle();
    expect(find.text('2/6 girildi'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Soru 2 C')); // the same option again clears it
    await tester.pumpAndSettle();
    expect(find.text('1/6 girildi'), findsOneWidget);

    await tester.tap(find.text('Taslağı at'));
    await tester.pumpAndSettle();
    expect(find.text('0/6 girildi'), findsOneWidget);
    expect(Store.get(draftKey(7)), isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(http.of('DELETE', '/api/exams/7/drafts/1003'), isNotEmpty);
    _ok(tester);
  });

  testWidgets('answer entry asks before unsaved entries are left behind', (tester) async {
    final router = await _pump(tester, '/t/exams/7/entry?student=1002', laptop);
    await _key(tester, LogicalKeyboardKey.keyA, character: 'a');
    expect(Store.get(draftKey(7)), isNotNull);
    router.go('/');
    await tester.pumpAndSettle();
    expect(find.textContaining('Kaydetmeden devam edilsin mi?'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(find.text('Cevap girişi'), findsOneWidget);
    expect(find.text('1/6 girildi'), findsOneWidget);

    router.go('/');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Devam et'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(Store.get(draftKey(7)), isNull); // a confirmed leave discards the draft
    expect(http.of('DELETE', '/api/exams/7/drafts/1002'), isNotEmpty);
    _ok(tester);
  });

  testWidgets('course learning: choosing a student opens the detail and keeps the screen', (tester) async {
    await _pump(tester, '/t/courses/3/learning', laptop);
    expect(find.text('Sınav geçmişi'), findsNothing);
    await tester.tap(find.text('1 sınav'));
    await tester.pumpAndSettle();
    expect(find.text('Sınav geçmişi'), findsOneWidget);
    expect(http.of('GET', '/api/courses/3/learning/students/1001'), hasLength(1));
    expect(http.calls.where((c) => c.$2 == '/api/courses/3/learning'), hasLength(1));
    await tester.tap(find.text('Kapat'));
    await tester.pumpAndSettle();
    expect(find.text('Sınav geçmişi'), findsNothing);
    _ok(tester);
  });

  testWidgets('course learning: staff notes are listed, added, edited and deleted', (tester) async {
    await _pump(tester, '/t/courses/3/learning', laptop);
    expect(find.text('HOCA NOTLARI'), findsOneWidget);
    expect(find.text('Konu B tekrar edilecek'), findsOneWidget);
    expect(find.text('Ada ofis saatine geldi'), findsOneWidget);
    expect(find.text('1001 · Ada Example'), findsOneWidget);
    expect(find.textContaining('Hoca Example'), findsNWidgets(2));

    await tester.tap(find.text('Not ekle'));
    await tester.pumpAndSettle();
    expect(find.text('Yeni not'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('note-body')), 'Yeni gözlem');
    await tester.tap(find.byKey(const ValueKey('note-topic-')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Konu A').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(http.of('POST', '/api/courses/3/notes').single.$3, {'body': 'Yeni gözlem', 'topic': 'Konu A', 'studentNo': null, 'examId': null});
    expect(find.text('Yeni gözlem'), findsOneWidget);
    _ok(tester);

    await tester.tap(find.byTooltip('Notu düzenle').first);
    await tester.pumpAndSettle();
    expect(find.text('Notu düzenle'), findsWidgets);
    await tester.enterText(find.byKey(const ValueKey('note-body')), 'Düzeltilmiş gözlem');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(http.of('PUT', '/api/notes/100').single.$3, {'body': 'Düzeltilmiş gözlem', 'topic': 'Konu A', 'studentNo': null, 'examId': null});
    expect(find.text('Düzeltilmiş gözlem'), findsOneWidget);

    await tester.tap(find.byTooltip('Notu sil').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sil'));
    await tester.pumpAndSettle();
    expect(http.of('DELETE', '/api/notes/100'), hasLength(1));
    expect(find.text('Düzeltilmiş gözlem'), findsNothing);
    _ok(tester);
  });

  testWidgets('course learning: a student shows their notes and a new note is tied to them', (tester) async {
    await _pump(tester, '/t/courses/3/learning?student=1001', phone);
    final detail = find.ancestor(of: find.text('Sınav geçmişi'), matching: find.byType(SectionCard));
    expect(find.descendant(of: detail, matching: find.text('Ada ofis saatine geldi')), findsOneWidget);
    expect(find.descendant(of: detail, matching: find.text('Konu B tekrar edilecek')), findsNothing);
    final add = find.descendant(of: detail, matching: find.text('Not ekle'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('note-body')), 'Takviye önerildi');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect((http.of('POST', '/api/courses/3/notes').single.$3 as Map)['studentNo'], '1001');
    expect(find.descendant(of: detail, matching: find.text('Takviye önerildi')), findsOneWidget);
    _ok(tester);
  });

  for (final (name, size) in const [('phone', phone), ('laptop', laptop)]) {
    testWidgets('exam detail: transfer analysis, pair editor and note ($name)', (tester) async {
      await _pump(tester, '/t/exams/7', size);
      await tester.tap(find.text('Transfer'));
      await tester.pumpAndSettle();
      expect(find.text('Transfer analizi'), findsOneWidget);
      expect(find.textContaining('Önceki sınav çoğunlukla soruları tanımayı ölçmüş'), findsOneWidget);
      expect(find.text('%58'), findsOneWidget);
      expect(find.text('%91'), findsOneWidget);
      expect(find.text('Işık Sample'), findsOneWidget);
      expect(find.text('1-A'), findsOneWidget);
      expect(find.text('A · %50 (1)'), findsOneWidget);
      _ok(tester);

      // Pair question 2 with the quiz's question 1 and mark D as the recognition option.
      final pair = find.byKey(const ValueKey('pair-12-null'));
      await tester.ensureVisible(pair);
      await tester.tap(pair);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Soru 1 (C)').last);
      await tester.pumpAndSettle();
      final rec = find.byKey(const ValueKey('rec-12-60-'));
      await tester.ensureVisible(rec);
      await tester.tap(rec);
      await tester.pumpAndSettle();
      await tester.tap(find.text('D').last);
      await tester.pumpAndSettle();
      expect(find.text('1 soruda kaydedilmemiş değişiklik'), findsOneWidget);
      await tester.ensureVisible(find.text('Eşleri kaydet'));
      await tester.tap(find.text('Eşleri kaydet'));
      await tester.pumpAndSettle();
      expect(http.of('PUT', '/api/exams/7/pairs').single.$3, {
        'pairs': [{'questionId': 12, 'pairedQuestionId': 60, 'recognitionChoice': 'D'}],
      });
      expect(find.text('1 soruda kaydedilmemiş değişiklik'), findsNothing);
      _ok(tester);

      final note = find.text('Ders hafızasına not ekle');
      await tester.ensureVisible(note);
      await tester.tap(note);
      await tester.pumpAndSettle();
      expect(find.text('Transfer: Örnek Vize ort. %58 (önceki %91), bant RECOGNITION; düşüş > 15: 1; tanıma çeldiricisi oranı %50'), findsOneWidget);
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      final sent = http.of('POST', '/api/courses/3/notes').single.$3 as Map;
      expect(sent['examId'], 7);
      expect(sent['body'], startsWith('Transfer: Örnek Vize'));
      _ok(tester);
    });
  }

  testWidgets('answer entry keeps drafts on the device when the server copy fails', (tester) async {
    await _pump(tester, '/t/exams/7/entry?student=1002', laptop);
    http.failDrafts = true;
    await _key(tester, LogicalKeyboardKey.keyA, character: 'a');
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('Taslaklar yalnızca bu cihazda'), findsOneWidget);
    expect(Store.get(draftKey(7)), isNotNull);
    http.failDrafts = false;
    await tester.pump(const Duration(seconds: 16)); // the retry
    await tester.pump();
    expect(find.text('Taslaklar yalnızca bu cihazda'), findsNothing);
    _ok(tester);
  });
}

/// The stored draft entry as plain JSON (`students` part).
Map<String, dynamic> parseDraftsForTest(String? raw) => raw == null ? {} : Map<String, dynamic>.from((jsonDecode(raw) as Map)['students'] as Map);

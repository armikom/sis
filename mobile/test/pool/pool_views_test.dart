import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sis_mobile/core/api.dart' show Json;
import 'package:sis_mobile/core/store.dart';
import 'package:sis_mobile/features/pool/pool_api.dart';
import 'package:sis_mobile/features/pool/pool_widgets.dart';
import 'package:sis_mobile/features/pool/routes.dart';
import 'package:sis_mobile/ui/theme.dart';

// Port of frontend/src/app/pool/pool-views.spec.ts (render smoke tests with a fake API).

const Json me = {
  'course': {'id': 7, 'code': 'TEST 101', 'name': 'QA', 'term': '2026-FALL', 'language': 'en'},
  'staff': false, 'nickname': 'blue-fox', 'questions_per_chapter': 2, 'ask_ai_per_day': 5, 'ai_enabled': true,
};
const Json question = {
  'id': 5, 'chapter_id': 1, 'stem': 'Which one?', 'option_a': 'a1', 'option_b': 'b1', 'option_c': 'c1', 'option_d': 'd1',
  'status': 'APPROVED', 'author': 'red-cat', 'mine': false, 'revealed': false,
};

class FakeApi extends PoolApi {
  final attempts = <String>[];
  final topicFilters = <int?>[];
  bool staff = false;

  @override
  Future<Json> me(int courseId) async => {...me_, 'staff': staff};
  @override
  Future<Json> chapter(int id) async => {
        'id': 1, 'number': 1, 'title': 'Week 1', 'open': true, 'course_id': 7,
        'doc_en': '# Week 1\n\nintro\n\n## 1. First topic\n\nalpha text\n\n## 2. Second topic\n\nbeta text\n',
        'doc_tr': '# Hafta 1\n\n## 1. İlk konu\n\nalfa metni\n\n## 2. İkinci konu\n\nbeta metni\n',
        'topics': [
          {'id': 11, 'number': 1, 'title_en': 'First topic', 'title_tr': 'İlk konu'},
          {'id': 12, 'number': 2, 'title_en': 'Second topic', 'title_tr': 'İkinci konu'},
        ],
      };
  @override
  Future<List<Json>> questionCounts(int courseId) async => [
        {'status': 'PENDING', 'count': 3},
      ];
  @override
  Future<List<Json>> staffQuestions(int courseId, String status, {int? chapterId, int? topicId}) async => [
        {
          'id': 9, 'chapter_id': 1, 'chapter_number': 1, 'stem': 'Pending stem?', 'option_a': 'a1', 'option_b': 'b1', 'option_c': 'c1', 'option_d': 'd1',
          'correct': 'C', 'rationale_a': 'ra', 'rationale_b': 'rb', 'rationale_c': 'rc', 'rationale_d': 'rd', 'reference': 'W1', 'status': status,
          'ai_status': 'DONE', 'ai_review': '{"verdict":"IMPROVE","key_correct":"no","issues":["Too long"]}',
          'author': 'red-cat', 'author_name': 'Test Student', 'author_id': 4, 'attempts': 0, 'correct_attempts': 0, 'open_flags': 0,
        },
      ];
  @override
  Future<List<Json>> courseTopics(int courseId) async => [];
  @override
  Future<List<Json>> chapters(int courseId) async => [
        {'id': 1, 'number': 1, 'title': 'Week 1', 'open': true, 'has_doc_en': true, 'has_doc_tr': false, 'approved': 4, 'my_questions': 1, 'my_attempts': 2, 'my_correct': 1},
      ];
  @override
  Future<Json> question(int id) async => {...question_};
  @override
  Future<List<Json>> chapterQuestions(int chapterId, {int? topicId}) async {
    topicFilters.add(topicId);
    return [
      {'id': 5, 'stem': 'Which one?', 'author': 'red-cat', 'status': 'APPROVED', 'mine': false, 'attempted': false},
      if (topicId == null) {'id': 6, 'stem': 'And this one?', 'author': 'red-cat', 'status': 'APPROVED', 'mine': false, 'attempted': false},
    ];
  }
  @override
  Future<Json> attempt(int id, String selected) async {
    attempts.add(selected);
    return {...question_, 'revealed': true, 'my_selected': selected, 'correct': 'B', 'rationale_a': 'ra', 'rationale_b': 'rb', 'rationale_c': 'rc', 'rationale_d': 'rd', 'reference': 'W1'};
  }

  @override
  Future<List<Json>> comments(int id) async => [];
}

const me_ = me;
const question_ = question;

Future<void> pumpPool(WidgetTester tester, String location) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp.router(
    theme: buildTheme(Brightness.light),
    routerConfig: GoRouter(initialLocation: location, routes: poolShellRoutes),
  ));
  await tester.pumpAndSettle();
}

void main() {
  late FakeApi fake;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    PoolSession.clear();
    poolApi = fake = FakeApi();
  });

  testWidgets('shows chapters with my progress', (tester) async {
    await pumpPool(tester, '/courses/7/pool');
    expect(find.text('Week 1'), findsOneWidget);
    expect(find.text('My questions 1/2'), findsOneWidget);
    expect(find.text('Answered 2 of 4'), findsOneWidget);
    expect(find.textContaining('blue-fox', findRichText: true), findsWidgets);
    // A student's menu: chapters and my questions, no instructor screens.
    expect(find.text('My questions'), findsOneWidget);
    expect(find.text('Review'), findsNothing);
  });

  testWidgets('hides the key until the first answer, then reveals it', (tester) async {
    await pumpPool(tester, '/courses/7/pool/questions/5');
    expect(find.text('Which one?'), findsOneWidget);
    expect(find.byType(OptionCard), findsNWidgets(4));
    expect(find.text('rb'), findsNothing);
    expect(find.text('Discussion'), findsNothing);
    // Nothing is sent before an option is chosen.
    await tester.tap(find.widgetWithText(FilledButton, 'Answer'));
    await tester.pumpAndSettle();
    expect(fake.attempts, isEmpty);

    await tester.tap(find.text('a1'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Answer: A'));
    await tester.pumpAndSettle();
    expect(fake.attempts, ['A']);
    expect(find.textContaining('Not correct.', findRichText: true), findsOneWidget);
    expect(find.textContaining('You chose A. The correct answer is B.', findRichText: true), findsOneWidget);
    expect(find.text('rb'), findsOneWidget);
    expect(find.text('Discussion'), findsOneWidget);
    expect(find.text('Next question'), findsOneWidget);
    // Other students appear by nickname only.
    expect(find.textContaining('red-cat'), findsOneWidget);
  });

  testWidgets('opens a chapter text at the section of a #fragment, in the language that has it', (tester) async {
    // The Turkish fragment while English is the reading language: the text switches to Turkish.
    await pumpPool(tester, '/courses/7/pool/chapters/1#2-ikinci-konu');
    expect(find.text('Topics in this chapter / Bu bölümün konuları'), findsOneWidget);
    expect(find.textContaining('beta metni', findRichText: true), findsOneWidget);
    expect(find.textContaining('beta text', findRichText: true), findsNothing);
    expect(find.text('2. Questions (2)'), findsOneWidget);
  });

  testWidgets('filters the question list of a chapter by a topic from the link', (tester) async {
    await pumpPool(tester, '/courses/7/pool/chapters/1?tab=questions&topic=12');
    expect(fake.topicFilters, contains(12));
    expect(find.text('2. Second topic'), findsOneWidget);
    expect(find.text('Which one?'), findsOneWidget);
    expect(find.text('And this one?'), findsNothing);
    expect(find.text('Write a question'), findsOneWidget);
  });

  testWidgets('sends a student away from the instructor screens', (tester) async {
    await pumpPool(tester, '/courses/7/pool/staff/review');
    expect(find.text('Review questions'), findsNothing);
    expect(find.text('Week 1'), findsOneWidget);
  });

  testWidgets('shows staff the review list with the automatic check and the pending count', (tester) async {
    fake.staff = true;
    await pumpPool(tester, '/courses/7/pool/staff/review');
    expect(find.text('Waiting (3)'), findsOneWidget);
    expect(find.text('Pending stem?'), findsOneWidget);
    expect(find.text('Too long'), findsOneWidget);
    expect(find.text('The marked answer may be wrong. Check your key.'), findsOneWidget);
    expect(find.text('Approve'), findsOneWidget);
    expect(find.text('Chapter texts'), findsOneWidget);
  });
}

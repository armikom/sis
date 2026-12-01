import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sis_mobile/core/store.dart';
import 'package:sis_mobile/features/student/my_result_page.dart';
import 'package:sis_mobile/ui/theme.dart';

const _topic = {'id': 1, 'chapterId': 2, 'chapterNumber': 5, 'chapterTitle': 'W5', 'number': 4, 'titleEn': 'Graph coverage', 'titleTr': 'Çizge kapsama'};

final _result = <String, dynamic>{
  'examId': 7, 'title': 'Örnek sınav', 'examDate': '2026-03-14', 'points': 6.5, 'maxPoints': 14,
  'stats': {'participants': 30, 'average': 8.25, 'median': 8, 'maxPoints': 14},
  'reviewTopics': [
    {'topic': _topic, 'missed': 1, 'total': 2},
  ],
  'groups': [
    {'id': 5, 'position': 3, 'label': '3', 'text': 'Ortak metin\n```\nint x = 1;\n```', 'html': null},
  ],
  'questions': [
    {
      'position': 1, 'label': '1', 'type': 'CHOICE', 'text': 'İlk soru', 'myAnswer': 'B', 'correctChoice': 'C', 'correct': false,
      'points': 0, 'maxPoints': 4, 'explanation': 'Açıklama metni', 'topics': [_topic],
      'options': [
        {'letter': 'A', 'text': 'bir', 'rationale': 'A gerekçesi'},
        {'letter': 'B', 'text': 'iki', 'rationale': 'B gerekçesi'},
        {'letter': 'C', 'text': 'üç', 'rationale': 'C gerekçesi'},
      ],
      'stats': {'answered': 30, 'correctShare': 0.6, 'averagePoints': 2.4, 'choiceCounts': {'A': 3, 'B': 6, 'C': 18, 'blank': 3}},
    },
    {'position': 2, 'label': '2', 'type': 'CHOICE', 'text': 'İkinci soru', 'myAnswer': 'A', 'correctChoice': 'A', 'correct': true, 'points': 5, 'maxPoints': 5},
    {'position': 3, 'label': '3a', 'type': 'OPEN', 'html': '<p>Zengin <b>içerik</b></p>', 'myAnswer': 'uzun cevap', 'points': 1.5, 'maxPoints': 5, 'groupId': 5},
  ],
};

Future<void> _pump(WidgetTester tester, Size size) async {
  SharedPreferences.setMockInitialValues({});
  await Store.init();
  await initializeDateFormatting('tr_TR');
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (context, state) => MyResultPage(courseId: 1, examId: 7, initial: _result)),
  ]);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router, theme: buildTheme(Brightness.light)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the score, what to review and the questions on a phone', (tester) async {
    await _pump(tester, const Size(360, 5000));
    expect(find.text('Sınav değerlendirmesi'), findsOneWidget);
    expect(find.text('%46'), findsOneWidget);
    expect(find.text('2 sorudan 1 tanesi yanlış'), findsOneWidget);
    expect(find.text("Sınıfın %60'ı doğru yanıtladı"), findsOneWidget);
    expect(find.text('Soru 1'), findsOneWidget);
    expect(find.text('Soru 3 · Soru grubu'), findsNothing);
    expect(find.text('Soru 3'), findsOneWidget);
    expect(find.text('Soru 3a'), findsOneWidget);
    expect(find.text('Açıklama metni'), findsOneWidget);
    expect(find.text('Boş bırakan: %10 · 3'), findsOneWidget);

    // Rationales: the key's and my choice's first, the rest on demand.
    expect(find.text('B gerekçesi'), findsOneWidget);
    expect(find.text('C gerekçesi'), findsOneWidget);
    expect(find.text('A gerekçesi'), findsNothing);
    await tester.tap(find.text('Tüm açıklamaları göster'));
    await tester.pumpAndSettle();
    expect(find.text('A gerekçesi'), findsOneWidget);

    // "Only missed" hides the question answered right.
    await tester.tap(find.text('Yalnızca yanlışlar (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Soru 2'), findsNothing);
    expect(find.text('Soru 1'), findsOneWidget);

    // "Most missed" re-sorts and drops the group stems.
    await tester.tap(find.text('En çok yanlış yapılanlar'));
    await tester.pumpAndSettle();
    expect(find.text('Soru 3'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lays out on a wide window', (tester) async {
    await _pump(tester, const Size(1400, 3000));
    expect(find.text('Soru 3a'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

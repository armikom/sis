import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sis_mobile/features/teacher/common.dart';
import 'package:sis_mobile/features/teacher/session_dashboard_page.dart';
import 'package:sis_mobile/ui/widgets.dart';

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  Widget host(Widget child, {Brightness brightness = Brightness.light}) =>
      MaterialApp(theme: buildTheme(brightness), home: Scaffold(body: SingleChildScrollView(child: child)));

  testWidgets('table card lays out on a phone and on a wide window', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in const [Size(360, 640), Size(1280, 800)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(host(
        TableCard(columns: const ['Öğrenci No', 'Ad Soyad', 'Başarı', ''], rows: [
          for (var i = 0; i < 3; i++)
            [
              Text('10$i'),
              const Text('Deneme Öğrenci'),
              RateBar(i == 0 ? null : i / 2),
              const Wrap(spacing: 4, children: [FlagPill('LATENCY_HIGH'), FlagPill('UNKNOWN_FLAG')]),
            ],
        ]),
        brightness: size.width < 720 ? Brightness.dark : Brightness.light,
      ));
      expect(tester.takeException(), isNull);
      expect(find.text('Yüksek gecikme'), findsNWidgets(3));
      expect(find.text('UNKNOWN_FLAG'), findsNWidgets(3));
      expect(find.text('%50'), findsOneWidget);
    }
  });

  test('flag labels and explanations', () {
    expect(flagLabel('DEVICE_SHARED'), 'Cihaz paylaşımı');
    expect(flagDescription('SCREEN_SUSPECT'), 'QR karede çok büyük (olası ekrandan okuma)');
    expect(flagDescription('NEW_FLAG'), '');
    expect(flagLabels.keys.toSet(), flagDescriptions.keys.toSet());
  });

  test('decision label of a record', () {
    Map<String, dynamic> a(String decision, String status, [String source = 'CHECKIN']) => {'teacherDecision': decision, 'status': status, 'source': source};
    expect(decisionLabel(a('APPROVED', 'FLAGGED')), 'Onaylandı');
    expect(decisionLabel(a('APPROVED', 'ACCEPTED', 'MANUAL')), 'Manuel');
    expect(decisionLabel(a('REJECTED', 'FLAGGED')), 'Reddedildi');
    expect(decisionLabel(a('EXCUSED', 'ACCEPTED')), 'İzinli');
    expect(decisionLabel(a('NONE', 'ACCEPTED')), 'Kabul');
    expect(decisionLabel(a('NONE', 'FLAGGED')), 'Şüpheli');
  });

  test('Turkish lower-casing for search', () => expect(trLower('IŞIK İNCİ'), 'ışık inci'));
}

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sis_mobile/core/store.dart';
import 'package:sis_mobile/features/agent/agent_help_content.dart';
import 'package:sis_mobile/features/agent/agent_help_page.dart';
import 'package:sis_mobile/ui/theme.dart';

void main() {
  test('both languages have the same sections; staff have no progress section', () {
    for (final teacher in [false, true]) {
      final en = helpSections(lang: 'en', teacher: teacher);
      final tr = helpSections(lang: 'tr', teacher: teacher);
      expect(en.map((s) => s.id), tr.map((s) => s.id));
      expect(en.map((s) => s.id).toSet().length, en.length);
      expect(en.any((s) => s.id == 'progress'), !teacher);
      expect(en.length, teacher ? 9 : 10);
      for (var i = 0; i < en.length; i++) {
        expect(en[i].blocks.map((b) => b.runtimeType), tr[i].blocks.map((b) => b.runtimeType), reason: en[i].id);
      }
    }
  });

  test('links inside the text lead to an existing section or to the token page', () {
    final link = RegExp(r'href="([^"]+)"');
    for (final lang in ['en', 'tr']) {
      for (final teacher in [false, true]) {
        final sections = helpSections(lang: lang, teacher: teacher);
        final ids = sections.map((s) => s.id).toSet();
        Iterable<String> texts(HelpBlock b) => switch (b) {
              Para(:final html) => [html],
              Note(:final html) => [html],
              Steps(:final steps) => steps,
              Chat(:final lines) => lines.map((l) => l.$2),
              Pairs(:final rows) => rows.map((r) => r.$2),
              Code() || Prompts() || Tools() => const [],
            };
        for (final s in sections) {
          for (final html in s.blocks.expand(texts)) {
            for (final m in link.allMatches(html)) {
              final href = m.group(1)!;
              expect(href == '/agent' || href.startsWith('https://') || (href.startsWith('#') && ids.contains(href.substring(1))), isTrue, reason: href);
            }
          }
        }
      }
    }
  });

  testWidgets('the guide opens a section from the list and switches language', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [GoRoute(path: '/', builder: (context, state) => const AgentHelpPage())]);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router, theme: buildTheme(Brightness.light)));
    await tester.pumpAndSettle();
    expect(find.text('How to use the AI agent (MCP)'), findsOneWidget);
    expect(find.text('Call whoami from sis.'), findsOneWidget);
    expect(find.text('Claude Desktop'), findsNothing);

    await tester.tap(find.widgetWithText(ActionChip, 'Steps for each app'));
    await tester.pumpAndSettle();
    expect(find.text('Claude Desktop'), findsOneWidget);

    // The page scrolled to the opened section: bring the language switch back.
    await tester.ensureVisible(find.text('Türkçe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Türkçe'));
    await tester.pumpAndSettle();
    expect(find.text('Yapay zekâ ajanı (MCP) nasıl kullanılır?'), findsOneWidget);
    expect(Store.get('agentHelpLang'), 'tr');

    await tester.ensureVisible(find.text('Tümünü aç'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tümünü aç'));
    await tester.pumpAndSettle();
    expect(find.text('Sorunlar ve çözümler'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

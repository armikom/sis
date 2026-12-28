import 'package:material_ui/material_ui.dart';

import 'core/config.dart';
import 'core/router.dart';
import 'ui/theme.dart';
import 'ui/view_as_bar.dart';

class SisApp extends StatefulWidget {
  const SisApp({super.key});
  @override
  State<SisApp> createState() => _SisAppState();
}

class _SisAppState extends State<SisApp> {
  late final _router = buildRouter();

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: appTitle,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        routerConfig: _router,
        builder: (context, child) => ViewAsFrame(router: _router, child: child!),
        locale: const Locale('tr', 'TR'),
        supportedLocales: const [Locale('tr', 'TR'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
      );
}

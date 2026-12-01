import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/auth.dart';
import 'core/store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('tr_TR');
  // The first screen depends on who is signed in, so the session is looked up before the first frame.
  await Store.init();
  await auth.init();
  runApp(const SisApp());
}

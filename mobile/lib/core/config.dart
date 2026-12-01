import 'package:flutter/foundation.dart';

/// Where the SIS server lives. On the web the app is served by the server itself (same origin, under /app/),
/// so the origin of the page is used; native builds talk to production unless API_BASE is given at build time:
/// `flutter build apk --dart-define=API_BASE=https://example.org`.
const String _apiBaseEnv = String.fromEnvironment('API_BASE');

String get apiBase {
  if (_apiBaseEnv.isNotEmpty) return _apiBaseEnv.replaceFirst(RegExp(r'/+$'), '');
  if (kIsWeb) return Uri.base.origin;
  return 'https://sis.armikom.com';
}

/// Absolute URL of a server path ("/api/…", "/mcp").
String serverUrl(String path) => '$apiBase$path';

const String appTitle = 'SIS';
const String appSubtitle = 'Öğrenci Bilgi Sistemi';

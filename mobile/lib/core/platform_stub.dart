import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'platform_types.dart';

Future<void> configureDio(Dio dio) => throw UnsupportedError('platform');
Future<String?> readXsrfToken(Uri base) => throw UnsupportedError('platform');
Future<void> clearSessionCookies() => throw UnsupportedError('platform');
SseConnection openSse(Uri url, {required SseEventHandler onEvent, required void Function() onOpen, required void Function() onError, required List<String> events}) =>
    throw UnsupportedError('platform');
Future<void> saveFile(String fileName, Uint8List bytes, String mimeType) => throw UnsupportedError('platform');
/// Opens a server URL that needs the session cookie in a new tab (web only); returns false elsewhere.
bool openInBrowserTab(String url) => false;

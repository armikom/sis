import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'platform_types.dart';

CookieJar? _jar;

/// Session, device and XSRF cookies live in the app's private storage (the browser keeps them on the web).
Future<void> configureDio(Dio dio) async {
  final dir = await getApplicationSupportDirectory();
  _jar = PersistCookieJar(storage: FileStorage('${dir.path}/cookies'));
  dio.interceptors.add(CookieManager(_jar!));
}

Future<String?> readXsrfToken(Uri base) async {
  final cookies = await _jar?.loadForRequest(base.resolve('/api/')) ?? const <Cookie>[];
  for (final c in cookies) {
    if (c.name == 'XSRF-TOKEN' && c.value.isNotEmpty) return c.value;
  }
  return null;
}

Future<void> clearSessionCookies() async {
  await _jar?.deleteAll();
}

class _IoSse implements SseConnection {
  HttpClient? client;
  StreamSubscription<String>? sub;
  bool closed = false;
  @override
  void close() {
    closed = true;
    sub?.cancel();
    client?.close(force: true);
  }
}

SseConnection openSse(Uri url, {required SseEventHandler onEvent, required void Function() onOpen, required void Function() onError, required List<String> events}) {
  final conn = _IoSse();
  () async {
    try {
      final client = conn.client = HttpClient();
      final req = await client.getUrl(url);
      req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      final cookies = await _jar?.loadForRequest(url) ?? const <Cookie>[];
      if (cookies.isNotEmpty) {
        req.headers.set(HttpHeaders.cookieHeader, cookies.map((c) => '${c.name}=${c.value}').join('; '));
      }
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('SSE ${res.statusCode}');
      if (conn.closed) return;
      onOpen();
      var event = 'message';
      final data = StringBuffer();
      conn.sub = res.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        if (line.isEmpty) {
          if (data.isNotEmpty) onEvent(event, data.toString());
          event = 'message';
          data.clear();
        } else if (line.startsWith('event:')) {
          event = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          if (data.isNotEmpty) data.write('\n');
          data.write(line.substring(5).trimLeft());
        }
      }, onError: (_) {
        if (!conn.closed) onError();
      }, onDone: () {
        if (!conn.closed) onError();
      }, cancelOnError: true);
    } catch (_) {
      if (!conn.closed) onError();
    }
  }();
  return conn;
}

/// Native: writes the file to a temporary folder and opens the share sheet (save to Files, send, print…).
Future<void> saveFile(String fileName, Uint8List bytes, String mimeType) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mimeType, name: fileName)]));
}

bool openInBrowserTab(String url) => false;

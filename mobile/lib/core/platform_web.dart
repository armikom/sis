import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/browser.dart';
import 'package:dio/dio.dart';
import 'package:web/web.dart' as web;

import 'platform_types.dart';

Future<void> configureDio(Dio dio) async {
  dio.httpClientAdapter = BrowserHttpClientAdapter(withCredentials: true);
}

Future<String?> readXsrfToken(Uri base) async {
  for (final part in web.document.cookie.split(';')) {
    final kv = part.trim();
    if (kv.startsWith('XSRF-TOKEN=')) {
      final v = kv.substring('XSRF-TOKEN='.length);
      return v.isEmpty ? null : Uri.decodeComponent(v);
    }
  }
  return null;
}

Future<void> clearSessionCookies() async {}

class _WebSse implements SseConnection {
  _WebSse(this._es);
  final web.EventSource _es;
  @override
  void close() => _es.close();
}

SseConnection openSse(Uri url, {required SseEventHandler onEvent, required void Function() onOpen, required void Function() onError, required List<String> events}) {
  final es = web.EventSource(url.toString(), web.EventSourceInit(withCredentials: true));
  es.onopen = ((web.Event _) => onOpen()).toJS;
  es.onerror = ((web.Event _) {
    es.close();
    onError();
  }).toJS;
  for (final name in events) {
    es.addEventListener(
        name,
        ((web.Event e) {
          final data = (e as web.MessageEvent).data;
          onEvent(name, data.isA<JSString>() ? (data as JSString).toDart : '');
        }).toJS);
  }
  return _WebSse(es);
}

Future<void> saveFile(String fileName, Uint8List bytes, String mimeType) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final a = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body!.appendChild(a);
  a.click();
  a.remove();
  web.URL.revokeObjectURL(url);
}

bool openInBrowserTab(String url) {
  web.window.open(url, '_blank');
  return true;
}

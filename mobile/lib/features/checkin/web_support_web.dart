import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:web/web.dart' as web;

/// The id mobile_scanner gives its zxing-wasm script tag; it loads nothing when a tag with this id exists.
const String _scriptId = 'mobile-scanner-zxing-wasm';

/// Vendored copies (web/zxing/, zxing-wasm 3.1.6 — the version mobile_scanner pins), relative to the base href.
const String _scriptUrl = 'zxing/index.js';
const String _wasmDir = 'zxing/';

Future<void>? _prepared;

/// mobile_scanner falls back to zxing-wasm where the browser has no BarcodeDetector, and would fetch the script and
/// its .wasm from a CDN, which the server's Content-Security-Policy forbids. Load our own copy and point the
/// module at the local .wasm before the plugin starts.
Future<void> prepareWebScanner() => _prepared ??= _prepare().catchError((Object _) {
      _prepared = null; // try again on the next start
    });

Future<void> _prepare() async {
  MobileScannerPlatform.instance.setBarcodeLibraryScriptUrl(_scriptUrl);
  if (web.document.querySelector('script#$_scriptId') == null) {
    final done = Completer<void>();
    final script = web.HTMLScriptElement()
      ..id = _scriptId
      ..async = true
      ..src = _scriptUrl;
    script.onload = ((web.Event _) {
      if (!done.isCompleted) done.complete();
    }).toJS;
    script.onerror = ((web.Event _) {
      script.remove();
      if (!done.isCompleted) done.completeError(StateError('zxing script'));
    }).toJS;
    web.document.head!.appendChild(script);
    await done.future;
  }
  final module = globalContext.getProperty<JSObject?>('ZXingWASM'.toJS);
  if (module == null) throw StateError('zxing module');
  final overrides = JSObject()..setProperty('locateFile'.toJS, ((JSString path, JSString prefix) => '$_wasmDir${path.toDart}'.toJS).toJS);
  module.callMethod<JSAny?>('prepareZXingModule'.toJS, JSObject()..setProperty('overrides'.toJS, overrides));
}

/// The preview element of mobile_scanner: the only playing camera video of the page.
web.HTMLVideoElement? _video() {
  final list = web.document.querySelectorAll('video');
  for (var i = 0; i < list.length; i++) {
    final v = list.item(i) as web.HTMLVideoElement;
    if (v.srcObject != null && v.videoWidth > 0) return v;
  }
  return null;
}

(String deviceId, String label)? webCameraInfo() {
  try {
    final stream = _video()?.srcObject;
    if (stream == null || !stream.isA<web.MediaStream>()) return null;
    final tracks = (stream as web.MediaStream).getVideoTracks().toDart;
    if (tracks.isEmpty) return null;
    final settings = tracks.first.getSettings() as JSObject;
    final id = settings.getProperty<JSAny?>('deviceId'.toJS);
    return (id.isA<JSString>() ? (id as JSString).toDart : '', tracks.first.label);
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> webGrabFrame({int maxWidth = 640, double quality = 0.6}) async {
  try {
    final video = _video();
    if (video == null) return null;
    final w = video.videoWidth < maxWidth ? video.videoWidth : maxWidth;
    final h = (video.videoHeight * (w / video.videoWidth)).round();
    final canvas = web.HTMLCanvasElement()
      ..width = w
      ..height = h;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    if (ctx == null) return null;
    // Synchronous snapshot: the frame on screen at the moment the token was reported.
    ctx.drawImage(video, 0, 0, w, h);
    final done = Completer<web.Blob?>();
    canvas.toBlob(((web.Blob? b) => done.complete(b)).toJS, 'image/jpeg', quality.toJS);
    final blob = await done.future;
    if (blob == null) return null;
    final buffer = await blob.arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  } catch (_) {
    return null;
  }
}

String? webUserAgent() => web.window.navigator.userAgent;
String? webPlatform() => web.window.navigator.platform;

bool webCameraAvailable() => web.window.navigator.has('mediaDevices') && web.window.navigator.getProperty<JSAny?>('mediaDevices'.toJS) != null;

import 'dart:typed_data';

/// Makes the vendored zxing-wasm reader available to mobile_scanner (web only).
Future<void> prepareWebScanner() async {}

/// Identity of the running camera track: (deviceId, label). Null outside the browser.
(String deviceId, String label)? webCameraInfo() => null;

/// Snapshot of the camera preview as a JPEG at most [maxWidth] wide. Null outside the browser.
Future<Uint8List?> webGrabFrame({int maxWidth = 640, double quality = 0.6}) async => null;

String? webUserAgent() => null;
String? webPlatform() => null;

/// False when the page cannot use the camera at all (no mediaDevices: insecure origin or an old browser).
bool webCameraAvailable() => true;

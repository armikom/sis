/// Browser-only helpers of the scanner (vendored zxing-wasm, evidence frame, camera identity); no-ops elsewhere.
library;

export 'web_support_stub.dart' if (dart.library.js_interop) 'web_support_web.dart';

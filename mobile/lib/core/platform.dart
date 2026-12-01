/// Platform seam: cookies, server-sent events and file saving differ between the browser and native builds.
library;

export 'platform_stub.dart'
    if (dart.library.js_interop) 'platform_web.dart'
    if (dart.library.io) 'platform_io.dart';

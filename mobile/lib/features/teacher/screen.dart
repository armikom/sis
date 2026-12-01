/// Screen control of the projector view: keep the screen awake, full screen. Browser and native builds differ.
library;

export 'screen_io.dart' if (dart.library.js_interop) 'screen_web.dart';

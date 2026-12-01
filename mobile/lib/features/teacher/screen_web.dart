import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Browser: Screen Wake Lock API (released by the browser whenever the tab is hidden, so [acquire] is called
/// again when it comes back) and the Fullscreen API.
class ScreenControl {
  ScreenControl({this.onFullscreenChange}) {
    _listener = ((web.Event _) => onFullscreenChange?.call(isFullscreen)).toJS;
    web.document.addEventListener('fullscreenchange', _listener);
  }
  final void Function(bool fullscreen)? onFullscreenChange;
  late final JSFunction _listener;
  web.WakeLockSentinel? _lock;

  bool get canKeepAwake => true;
  bool get isFullscreen => web.document.fullscreenElement != null;

  Future<bool> acquire() async {
    try {
      _lock = await web.window.navigator.wakeLock.request('screen').toDart;
      return true;
    } catch (_) {
      return false; // optional: old browser, or the tab is not visible
    }
  }

  Future<void> setFullscreen(bool on) async {
    try {
      if (on) {
        await web.document.documentElement?.requestFullscreen().toDart;
      } else if (isFullscreen) {
        await web.document.exitFullscreen().toDart;
      }
    } catch (_) {
      // needs a user gesture; the button stays visible
    }
  }

  Future<void> dispose() async {
    web.document.removeEventListener('fullscreenchange', _listener);
    try {
      await _lock?.release().toDart;
    } catch (_) {}
  }
}

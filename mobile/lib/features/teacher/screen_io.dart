import 'package:flutter/services.dart';

/// Native builds: full screen hides the system bars. Keeping the screen awake needs a platform plugin, which the
/// app does not have, so [acquire] reports false and the projector view tells the user.
class ScreenControl {
  ScreenControl({this.onFullscreenChange});
  final void Function(bool fullscreen)? onFullscreenChange;
  bool _fullscreen = false;

  bool get canKeepAwake => false;
  bool get isFullscreen => _fullscreen;

  Future<bool> acquire() async => false;

  Future<void> setFullscreen(bool on) async {
    _fullscreen = on;
    await SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    onFullscreenChange?.call(on);
  }

  Future<void> dispose() async {
    if (_fullscreen) await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
}

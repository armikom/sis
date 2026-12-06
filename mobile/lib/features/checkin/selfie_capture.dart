import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import 'live_scanner.dart' show shrinkFrame;

/// The server refuses larger images (app.frames.max-bytes).
const int _maxBytes = 300000;
const Duration _settle = Duration(milliseconds: 600);

/// Front-camera photo taken right before a check-in completes, so the staff can see who held the phone.
/// Nothing is shown on screen. Best effort: any failure (no front camera, permission, timeout) gives null and
/// the server flags the attendance NO_SELFIE. The QR camera must already be released.
Future<Uint8List?> captureSelfie({Duration timeout = const Duration(seconds: 5)}) async {
  CameraController? controller;
  final shot = () async {
    final cameras = await availableCameras();
    final front = cameras.where((c) => c.lensDirection == CameraLensDirection.front).firstOrNull;
    if (front == null) return null;
    final c = controller = CameraController(front, ResolutionPreset.medium, enableAudio: false);
    await c.initialize();
    await Future<void>.delayed(_settle); // exposure / white balance
    final raw = await (await c.takePicture()).readAsBytes();
    Uint8List? small;
    try {
      small = await shrinkFrame(raw);
    } catch (_) {
      small = null;
    }
    final jpeg = small ?? raw;
    return jpeg.isNotEmpty && jpeg.length <= _maxBytes ? jpeg : null;
  }().catchError((Object _) => null);
  try {
    return await Future.any<Uint8List?>([shot, Future<Uint8List?>.delayed(timeout, () => null)]);
  } finally {
    // The camera may still be opening after a timeout: release it whenever that finishes.
    unawaited(shot.whenComplete(() => controller?.dispose()).catchError((Object _) => null));
  }
}

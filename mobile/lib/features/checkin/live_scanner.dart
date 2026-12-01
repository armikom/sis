import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'clock_sync.dart';
import 'jpeg_encoder.dart';
import 'scanner_engine.dart';
import 'web_support.dart';

const String _generic = 'Bir hata oluştu.';
const String msgCameraDenied = 'Kamera izni reddedildi.';
const String msgCameraNotFound = 'Kullanılabilir bir kamera bulunamadı.';
const String msgCameraBusy = 'Kamera başka bir uygulama tarafından kullanılıyor. Diğer uygulamaları kapatıp tekrar deneyin.';
const String msgCameraInsecure = 'Kamera yalnızca güvenli (HTTPS) bağlantıda kullanılabilir.';

/// Evidence frame: at most this wide, JPEG quality 0.6 — what the web client uploads (06 §5.5).
const int frameMaxWidth = 640;
const int _frameQuality = 60;

/// The server refuses larger frames (app.frames.max-bytes).
const int _frameMaxBytes = 300000;

/// Turkish, user-facing explanation for a camera that did not start.
String cameraErrorMessage(MobileScannerException e) {
  final detail = e.errorDetails?.message ?? '';
  switch (e.errorCode) {
    case MobileScannerErrorCode.permissionDenied:
      return '$msgCameraDenied ${_permissionHint()}';
    case MobileScannerErrorCode.unsupported:
      return detail.contains('NotSupportedError') || !webCameraAvailable() ? msgCameraInsecure : msgCameraNotFound;
    default:
      if (detail.contains('SecurityError')) return '$msgCameraDenied ${_permissionHint()}';
      if (detail.contains('OverconstrainedError')) return msgCameraNotFound;
      if (detail.contains('NotReadableError') || detail.contains('AbortError')) return msgCameraBusy;
      return _generic;
  }
}

String _permissionHint() {
  final ios = defaultTargetPlatform == TargetPlatform.iOS;
  if (kIsWeb) {
    return ios
        ? 'İzin vermek için: Ayarlar › Safari › Kamera › İzin Ver, ardından sayfayı yenileyin.'
        : 'İzin vermek için: adres çubuğundaki simge › Site ayarları › Kamera › İzin ver, ardından sayfayı yenileyin.';
  }
  return ios
      ? 'İzin vermek için: Ayarlar › SIS › Kamera, ardından tekrar deneyin.'
      : 'İzin vermek için: Ayarlar › Uygulamalar › SIS › İzinler › Kamera, ardından tekrar deneyin.';
}

/// What the client can say about the camera in use (02 §9).
class CameraIdentity {
  const CameraIdentity({required this.deviceId, required this.label});

  /// The browser's per-origin camera id; empty where the platform has none (Android/iOS apps).
  final String deviceId;
  final String label;
}

/// Camera + QR decoding (mobile_scanner) wired to the [ScannerEngine], the Flutter counterpart of the web
/// client's camera / frame loop / decoder. Use [openCamera] from the tap, then [startDecoding] once the clock is
/// synced. Show [LiveScannerView] while it runs.
///
/// Frame time: mobile_scanner reports a decoded frame without its capture time, so the frame time is the moment
/// the result reaches Dart, read from the monotonic clock, and reported as source `callback` (02 §6).
class LiveScanner {
  LiveScanner({
    required String sessionCode,
    required int target,
    required this.frameCapture,
    required this.clock,
    required void Function(ScanEvent event) onNewToken,
    this.onFrame,
  }) {
    engine = ScannerEngine(
      sessionCode: sessionCode,
      target: target,
      frameCapture: frameCapture && onFrame != null,
      onNewToken: onNewToken,
      onCaptureFrame: _captureFrame,
      onFeedback: () => unawaited(HapticFeedback.lightImpact()),
      monotonicMs: MonotonicClock.instance.nowMs,
    );
    // Images are only produced by the Android/iOS plugin and cost a JPEG per reported frame, so they are asked
    // for only when a frame must be uploaded, and detection is then paced more slowly. (The plugin's
    // "unrestricted" speed queues every camera frame on iOS; a short pause between frames is safer.)
    final wantImage = engine.frameCapture && !kIsWeb;
    controller = MobileScannerController(
      autoStart: false,
      facing: CameraFacing.back,
      formats: const [BarcodeFormat.qrCode],
      cameraResolution: const Size(1280, 720),
      detectionSpeed: DetectionSpeed.normal,
      detectionTimeoutMs: wantImage ? 100 : 30,
      returnImage: wantImage,
    );
  }

  final bool frameCapture;
  final ClockSync clock;

  /// Receives the evidence frame (JPEG) of the first new token.
  final void Function(Uint8List jpeg, int seq)? onFrame;

  late final ScannerEngine engine;
  late final MobileScannerController controller;
  StreamSubscription<BarcodeCapture>? _sub;
  Timer? _hintTimer;
  BarcodeCapture? _current;
  bool _stopped = false;

  /// Opens the camera and starts the preview. On failure sets the engine's error and returns false.
  Future<bool> openCamera() async {
    engine.state = ScannerState.starting;
    try {
      if (kIsWeb) {
        if (!webCameraAvailable()) throw const MobileScannerException(errorCode: MobileScannerErrorCode.unsupported);
        await prepareWebScanner();
      }
      _sub = controller.barcodes.listen(_onCapture, onError: (Object _) {});
      await controller.start();
      final error = controller.value.error;
      if (error != null) throw error;
      if (_stopped) return false;
      if (!controller.value.isRunning) throw const MobileScannerException(errorCode: MobileScannerErrorCode.genericError);
      return true;
    } catch (e) {
      final message = e is MobileScannerException ? cameraErrorMessage(e) : _generic;
      await stop();
      engine.fail(message);
      return false;
    }
  }

  /// Starts decoding; the clock must already be synced.
  void startDecoding() {
    if (_stopped || engine.state == ScannerState.error) return;
    engine.startDecoding();
    _hintTimer?.cancel();
    _hintTimer = Timer.periodic(const Duration(seconds: 5), (_) => engine.tick());
  }

  void _onCapture(BarcodeCapture capture) {
    // First thing: the time of this result on the monotonic timeline.
    final at = MonotonicClock.instance.nowMs();
    if (engine.state != ScannerState.scanning) return;
    for (final b in capture.barcodes) {
      final text = b.rawValue;
      if (text == null || text.isEmpty) continue;
      final size = capture.size;
      _current = capture;
      try {
        engine.handleResult(DecodeResult(
          text: text,
          corners: b.corners.length == 4 ? [for (final c in b.corners) [c.dx, c.dy]] : null,
          w: size.width.isFinite ? size.width.round() : 0,
          h: size.height.isFinite ? size.height.round() : 0,
          frameServerMs: clock.toServer(at),
          source: 'callback',
        ));
      } finally {
        _current = null;
      }
      return; // one symbol per frame, like the web decoder
    }
  }

  void _captureFrame(int seq, DecodeResult frame) {
    final sink = onFrame;
    if (sink == null) return;
    final image = _current?.image;
    final Future<Uint8List?> jpeg = kIsWeb ? webGrabFrame(maxWidth: frameMaxWidth, quality: _frameQuality / 100) : shrinkFrame(image);
    unawaited(jpeg.then((bytes) {
      if (bytes != null && bytes.isNotEmpty) sink(bytes, seq);
    }, onError: (Object _) {}));
  }

  /// Camera identity for the completion call; null when nothing is known.
  CameraIdentity? cameraInfo() {
    if (kIsWeb) {
      final info = webCameraInfo();
      return info == null ? null : CameraIdentity(deviceId: info.$1, label: info.$2);
    }
    final facing = controller.value.cameraDirection == CameraFacing.front ? 'ön kamera' : 'arka kamera';
    return CameraIdentity(deviceId: '', label: 'SIS uygulaması (${defaultTargetPlatform.name}, $facing)');
  }

  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _hintTimer?.cancel();
    _hintTimer = null;
    await _sub?.cancel();
    _sub = null;
    try {
      await controller.dispose();
    } catch (_) {
      // The camera is released on a best-effort basis; nothing to tell the user.
    }
  }

  void markDone() {
    engine.markDone();
    unawaited(stop());
  }

  void dispose() {
    unawaited(stop());
    engine.dispose();
  }
}

/// Scales the plugin's full-size JPEG down to the upload size. Falls back to the original when it is small enough.
Future<Uint8List?> shrinkFrame(Uint8List? source) async {
  if (source == null || source.isEmpty) return null;
  try {
    final probe = await ui.ImmutableBuffer.fromUint8List(source);
    final descriptor = await ui.ImageDescriptor.encoded(probe);
    final w = descriptor.width < frameMaxWidth ? descriptor.width : frameMaxWidth;
    final h = (descriptor.height * (w / descriptor.width)).round();
    final codec = await descriptor.instantiateCodec(targetWidth: w, targetHeight: h);
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    probe.dispose();
    if (data == null) throw StateError('no pixels');
    return await compute(encodeJpeg, JpegInput(data.buffer.asUint8List(), w, h, _frameQuality));
  } catch (_) {
    return source.length <= _frameMaxBytes ? source : null;
  }
}

/// Camera preview with the framing square; overlays (progress, buttons) go on top via [child].
class LiveScannerView extends StatelessWidget {
  const LiveScannerView({super.key, required this.scanner, this.child});
  final LiveScanner scanner;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Stack(fit: StackFit.expand, children: [
        MobileScanner(
          controller: scanner.controller,
          fit: BoxFit.cover,
          useAppLifecycleState: false,
          placeholderBuilder: (_) => const ColoredBox(color: Colors.black),
          errorBuilder: (_, _) => const ColoredBox(color: Colors.black),
        ),
        const IgnorePointer(child: ScanFrame()),
        ?child,
      ]),
    );
  }
}

/// The framing square over a camera preview.
class ScanFrame extends StatelessWidget {
  const ScanFrame({super.key});
  @override
  Widget build(BuildContext context) => const CustomPaint(painter: _FramePainter(), size: Size.infinite);
}

/// Dims everything outside a centred square and outlines it.
class _FramePainter extends CustomPainter {
  const _FramePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final side = (size.shortestSide * 0.7).clamp(120.0, 260.0);
    final hole = RRect.fromRectAndRadius(Rect.fromCenter(center: size.center(Offset.zero), width: side, height: side), const Radius.circular(12));
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(hole)),
      Paint()..color = const Color(0x66000000),
    );
    canvas.drawRRect(
        hole,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = const Color(0xB3FFFFFF));
  }

  @override
  bool shouldRepaint(_FramePainter oldDelegate) => false;
}

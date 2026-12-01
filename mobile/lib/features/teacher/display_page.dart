import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../core/sse.dart';
import 'clock_sync.dart';
import 'screen.dart';
import 'slot.dart';
import 'token_codec.dart';

const _quietZone = 4;
const _resync = Duration(seconds: 60);

enum _Phase { loading, starting, running, closed }

/// `/t/sessions/:id/display` — the projector view: a QR code that changes every `refreshMs`.
///
/// Implements docs/legacy-yoklama/02-PROTOCOL.md §3–§5: slot `k` starts at `epochStartMs + k * refreshMs` on the
/// server clock (measured offset on a monotonic clock, never the device time); its token is signed and its QR
/// matrix built one slot ahead, and it is shown on the first frame at or after its planned time.
class DisplayPage extends StatefulWidget {
  const DisplayPage({super.key, required this.id});
  final int id;
  @override
  State<DisplayPage> createState() => _DisplayPageState();
}

class _DisplayPageState extends State<DisplayPage> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _clock = serverClock;
  final _focus = FocusNode();
  late final ScreenControl _screen = ScreenControl(onFullscreenChange: (_) {
    if (mounted) setState(() {});
  });
  late final Ticker _ticker = createTicker(_tick);

  Json? _cfg;
  List<int> _key = const [];
  String _code = '', _qrBaseUrl = '';
  int _epochStartMs = 0, _refreshMs = 1000;
  double _closesAtMs = 0;

  _Phase _phase = _Phase.loading;
  String _error = '';
  String _remaining = '';
  int _liveCount = 0;
  int _shownSeq = -1;
  QrImage? _shown;
  final _prepared = <int, QrImage>{};
  final _progress = ValueNotifier<double>(0);

  bool _debug = false;
  int _lateFrames = 0;
  bool _awake = false;

  SseSubscription? _sse;
  Timer? _resyncTimer;
  bool _disposed = false;

  int get id => widget.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _sse?.close();
    _resyncTimer?.cancel();
    _progress.dispose();
    _focus.dispose();
    unawaited(_screen.dispose());
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final cfg = await api.getMap('/api/sessions/$id/display-config');
      _key = decodeSessionKey(cfg.str('sessionKeyB64'));
      _code = cfg.str('code');
      _epochStartMs = cfg.integer('epochStartMs');
      _refreshMs = cfg.integer('refreshMs', 1000);
      _qrBaseUrl = cfg.str('qrBaseUrl');
      final closesAt = DateTime.tryParse(cfg.str('closesAt'));
      if (_key.isEmpty || _code.isEmpty || _refreshMs <= 0 || closesAt == null) throw ApiException(0, 'DISPLAY_CONFIG', 'Projeksiyon bilgileri eksik geldi.');
      _closesAtMs = closesAt.millisecondsSinceEpoch.toDouble();
      await _clock.measure(8);
      if (_disposed) return;
      setState(() => _cfg = cfg);
    } catch (e) {
      if (_disposed) return;
      setState(() {
        _error = errorText(e);
        _phase = _Phase.closed;
      });
      return;
    }

    unawaited(_refreshCount());
    _sse = SseSubscription.session(
      id,
      {
        'session': (data) {
          if (_disposed || data is! Map) return;
          final count = data['attendanceCount'];
          if (count is num && count.toInt() != _liveCount) setState(() => _liveCount = count.toInt());
          final closesAt = data['closesAt'] is String ? DateTime.tryParse(data['closesAt'] as String) : null;
          if (closesAt != null) _closesAtMs = closesAt.millisecondsSinceEpoch.toDouble();
          if (data['status'] == 'CLOSED') _closesAtMs = math.min(_closesAtMs, _clock.now());
        },
      },
      onReconnect: () => unawaited(_refreshCount()),
    );
    _resyncTimer = Timer.periodic(_resync, (_) => unawaited(_resyncClock()));
    unawaited(_keepAwake());

    final first = math.max(0, slotAt(_clock.now(), _epochStartMs, _refreshMs).seq);
    _prepare(first);
    _prepare(first + 1);
    if (!_disposed) unawaited(_ticker.start());
  }

  Future<void> _resyncClock() async {
    try {
      await _clock.measure(8);
      if (!_disposed && _debug) setState(() {});
    } catch (_) {
      // keep the last offset
    }
  }

  Future<void> _refreshCount() async {
    try {
      final s = await api.getMap('/api/sessions/$id');
      if (!_disposed) setState(() => _liveCount = s.integer('attendanceCount'));
    } catch (_) {
      // keep the SSE value
    }
  }

  Future<void> _keepAwake() async {
    final ok = await _screen.acquire();
    if (!_disposed && ok != _awake) setState(() => _awake = ok);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _disposed || _cfg == null) return;
    // Back in front: the offset may have drifted and the browser dropped the wake lock.
    unawaited(_resyncClock());
    unawaited(_keepAwake());
    _shownSeq = -1; // force a redraw for the current slot
  }

  /// Signs the token for [seq] and builds its QR matrix ahead of time (02 §4).
  QrImage _prepare(int seq) => _prepared.putIfAbsent(seq, () {
        final token = signToken(_key, _code, seq, _epochStartMs + seq * _refreshMs);
        // The QR carries a URL so that a generic phone camera opens the site too.
        final content = _qrBaseUrl.isEmpty ? token : '$_qrBaseUrl$token';
        return QrImage(QrCode.fromData(data: content, errorCorrectLevel: QrErrorCorrectLevel.M));
      });

  void _tick(Duration _) {
    if (_disposed) return;
    final now = _clock.now();
    final remaining = formatRemaining(now, _closesAtMs);
    var phase = _phase;
    QrImage? shown = _shown;
    var shownSeq = _shownSeq;

    if (now >= _closesAtMs) {
      phase = _Phase.closed;
    } else {
      final slot = slotAt(now, _epochStartMs, _refreshMs);
      if (slot.seq < 0) {
        phase = _Phase.starting;
      } else {
        if (slot.seq != shownSeq) {
          if (!_prepared.containsKey(slot.seq)) _lateFrames++;
          try {
            shown = _prepare(slot.seq);
            shownSeq = slot.seq;
            _prepared.removeWhere((k, _) => k < slot.seq);
            // Next slot's token after this frame is out.
            final next = slot.seq + 1;
            Timer.run(() {
              if (!_disposed) _prepare(next);
            });
          } catch (e) {
            if (_error.isEmpty) setState(() => _error = 'QR kodu üretilemedi.');
          }
        }
        if (shownSeq == slot.seq) phase = _Phase.running;
        _progress.value = slot.progress;
      }
    }
    if (phase != _phase || shownSeq != _shownSeq || remaining != _remaining) {
      setState(() {
        _phase = phase;
        _shown = shown;
        _shownSeq = shownSeq;
        _remaining = remaining;
      });
    }
  }

  void _toggleFullscreen() => unawaited(_screen.setFullscreen(!_screen.isFullscreen));

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/t/sessions/$id');
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.keyD) {
      setState(() => _debug = !_debug);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.keyF) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape && !_screen.isFullscreen) {
      _leave();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /* ---------- build ---------- */

  static const _ink = Color(0xFF000000);
  static const _soft = Color(0xFF444444);
  static const _rule = Color(0xFFE0E0E0);

  @override
  Widget build(BuildContext context) {
    // Always black on white, whatever the app theme: the QR needs the contrast and the room is usually dim.
    return Theme(
      data: ThemeData(brightness: Brightness.light, fontFamily: 'Plex', scaffoldBackgroundColor: Colors.white),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: Scaffold(
            backgroundColor: Colors.white,
            body: SafeArea(
              child: LayoutBuilder(builder: (context, box) {
                final wide = box.maxWidth >= 720 && box.maxWidth > box.maxHeight;
                final side = wide ? math.min(box.maxHeight * 0.88, box.maxWidth * 0.62) : math.min(box.maxWidth - 16, box.maxHeight * 0.58);
                final content = wide
                    ? Row(children: [
                        Expanded(child: Center(child: _qr(side))),
                        Container(width: 1, color: _rule),
                        SizedBox(width: math.min(300, box.maxWidth * 0.3), child: _panel(wide: true)),
                      ])
                    : Column(children: [
                        const SizedBox(height: 8),
                        _qr(side),
                        Expanded(child: _panel(wide: false)),
                      ]);
                return Stack(children: [
                  Positioned.fill(child: content),
                  if (_debug)
                    Positioned(
                      left: 6,
                      bottom: 4,
                      child: Text(
                        'offset=${_clock.sync?.offsetMs.round()} rtt=${_clock.sync?.rttMs.round()} late=$_lateFrames seq=$_shownSeq',
                        style: const TextStyle(fontFamily: 'PlexMono', fontSize: 11, color: Color(0xFF666666)),
                      ),
                    ),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }

  Widget _qr(double side) {
    final running = _phase == _Phase.running && _shown != null;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: side,
        height: side,
        child: running
            ? Semantics(
                label: 'Yoklama QR kodu',
                image: true,
                child: RepaintBoundary(child: CustomPaint(painter: _QrMatrixPainter(_shown!, MediaQuery.devicePixelRatioOf(context)))),
              )
            : Center(
                child: _phase == _Phase.loading
                    ? const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3, color: _ink))
                    : Icon(_phase == _Phase.closed ? Icons.lock_clock : Icons.hourglass_top, size: 56, color: _rule),
              ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: side,
        height: 6,
        child: ValueListenableBuilder<double>(
          valueListenable: _progress,
          builder: (context, p, _) => LinearProgressIndicator(value: running ? p.clamp(0, 1).toDouble() : 0, color: _ink, backgroundColor: const Color(0xFFEEEEEE), minHeight: 6),
        ),
      ),
    ]);
  }

  Widget _panel({required bool wide}) {
    final cfg = _cfg;
    final status = switch (_phase) { _Phase.loading => 'Yükleniyor…', _Phase.starting => 'Başlıyor…', _Phase.closed => 'Yoklama kapandı.', _Phase.running => '' };
    const soft = TextStyle(color: _soft, fontSize: 17);
    final children = <Widget>[
      if (cfg != null) ...[
        Text(cfg.str('courseCode'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: _ink)),
        Text(cfg.str('title'), textAlign: TextAlign.center, style: const TextStyle(color: _soft, fontSize: 15)),
        Semantics(
          label: 'Katılım kodu',
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(cfg.str('code'), style: const TextStyle(fontFamily: 'PlexMono', fontSize: 40, fontWeight: FontWeight.w600, letterSpacing: 4, color: _ink)),
          ),
        ),
        Text(cfg.str('joinUrl'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: _soft)),
        if (wide && cfg.str('joinUrl').isNotEmpty)
          QrImageView(data: cfg.str('joinUrl'), size: 120, padding: const EdgeInsets.all(4), errorCorrectionLevel: QrErrorCorrectLevel.M, backgroundColor: Colors.white),
        Text('$_liveCount katılım', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: _ink)),
        if (_remaining.isNotEmpty) Text('Kalan: $_remaining', style: soft.copyWith(fontFamily: 'PlexMono')),
      ],
      if (status.isNotEmpty) Text(status, style: soft),
      if (_error.isNotEmpty) Text(_error, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFB00020))),
      if (cfg != null && _phase != _Phase.closed && !_awake)
        Text(
          _screen.canKeepAwake ? 'Ekran uyanık tutulamadı; ekran koruyucuyu kapatın.' : 'Cihazın ekran kilidi süresini uzatın: uygulama ekranı uyanık tutamaz.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, color: _soft),
        ),
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
        if (!_screen.isFullscreen)
          OutlinedButton.icon(
            onPressed: _toggleFullscreen,
            style: OutlinedButton.styleFrom(foregroundColor: _ink, side: const BorderSide(color: _rule)),
            icon: const Icon(Icons.fullscreen, size: 18),
            label: const Text('Tam ekran'),
          ),
        if (!_screen.isFullscreen || _phase == _Phase.closed)
          TextButton.icon(onPressed: _leave, style: TextButton.styleFrom(foregroundColor: _soft), icon: const Icon(Icons.arrow_back, size: 18), label: const Text('Yoklamaya dön')),
        if (_screen.isFullscreen && _phase != _Phase.closed)
          IconButton(tooltip: 'Tam ekrandan çık', onPressed: _toggleFullscreen, color: _rule, icon: const Icon(Icons.fullscreen_exit)),
      ]),
    ];
    return GestureDetector(
      // No keyboard on a phone or tablet: a long press shows the timing figures ("d" on a keyboard).
      onLongPress: () => setState(() => _debug = !_debug),
      behavior: HitTestBehavior.opaque,
      child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(wide ? 24 : 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: wide ? 16 : 8), children[i]],
          ]),
        ),
      ),
    );
  }
}

/// Black modules on white with a 4-module quiet zone. Every module covers the same whole number of device
/// pixels and nothing is anti-aliased, so cameras see hard edges.
class _QrMatrixPainter extends CustomPainter {
  _QrMatrixPainter(this.image, this.devicePixelRatio);
  final QrImage image;
  final double devicePixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final n = image.moduleCount;
    final total = n + _quietZone * 2;
    final px = math.max(1, (math.min(size.width, size.height) * devicePixelRatio / total).floor());
    final module = px / devicePixelRatio;
    final extent = total * module;
    final left = ((size.width - extent) / 2 * devicePixelRatio).round() / devicePixelRatio;
    final top = ((size.height - extent) / 2 * devicePixelRatio).round() / devicePixelRatio;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
    final dark = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (var r = 0; r < n; r++) {
      // Runs of dark modules are drawn as one rectangle: fewer draw calls and no hairlines between modules.
      var c = 0;
      while (c < n) {
        if (!image.isDark(r, c)) {
          c++;
          continue;
        }
        final startCol = c;
        while (c < n && image.isDark(r, c)) {
          c++;
        }
        canvas.drawRect(Rect.fromLTWH(left + (startCol + _quietZone) * module, top + (r + _quietZone) * module, (c - startCol) * module, module), dark);
      }
    }
  }

  @override
  bool shouldRepaint(_QrMatrixPainter old) => old.image != image || old.devicePixelRatio != devicePixelRatio;
}

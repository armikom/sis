import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'clock_sync.dart';
import 'live_scanner.dart';
import 'scanner_engine.dart';

/// Distinct tokens of one calibration round.
const int calibrationTokens = 5;

const Map<String, String> _labels = {'FRONT': 'Ön', 'MIDDLE': 'Orta', 'BACK': 'Arka', 'OTHER': 'Diğer'};

enum _Phase { select, scanning, sending, result }

/// `/t/sessions/:id/calibrate` — staff measure the room: with the display running, one round each from the
/// front, the middle and the back of the classroom. The server derives the latency threshold from the rounds.
class CalibratePage extends StatefulWidget {
  const CalibratePage({super.key, required this.sessionId});
  final int sessionId;

  @override
  State<CalibratePage> createState() => _CalibratePageState();
}

class _CalibratePageState extends State<CalibratePage> {
  final ClockSync _clock = ClockSync.shared;
  Json? _session;
  List<Json> _runs = const [];
  bool _loaded = false;
  _Phase _phase = _Phase.select;
  Json? _lastResult;
  String _error = '';
  String _info = '';
  String _label = 'FRONT';
  LiveScanner? _scanner;
  final List<ScanEvent> _scans = [];
  bool _finishing = false;
  bool _preparing = false;

  int get _id => widget.sessionId;

  @override
  void initState() {
    super.initState();
    unawaited(_guarded(_load));
  }

  @override
  void dispose() {
    unawaited(_scanner?.stop());
    super.dispose();
  }

  Future<void> _load() async {
    final (s, r) = await (api.getMap('/api/sessions/$_id'), api.getList('/api/sessions/$_id/calibration-runs')).wait;
    if (!mounted) return;
    setState(() {
      _session = s;
      _runs = asJsonList(r);
      _loaded = true;
    });
  }

  /// Runs [action]; a failure is shown in the error line of the page.
  Future<void> _guarded(Future<void> Function() action) async {
    try {
      await action();
    } on ParallelWaitError<dynamic, dynamic> catch (e) {
      final errors = e.errors as (Object?, Object?);
      if (mounted) setState(() => _error = errorText(errors.$1 ?? errors.$2 ?? e));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _startRun() async {
    setState(() {
      _error = '';
      _info = '';
      _scans.clear();
      _finishing = false;
      _preparing = true;
    });
    final scanner = LiveScanner(
      sessionCode: _session!.str('code'),
      target: calibrationTokens,
      frameCapture: false,
      clock: _clock,
      onNewToken: (event) {
        _scans.add(event);
        if (mounted) setState(() {});
        if (_scans.length >= calibrationTokens) unawaited(_finishRun());
      },
    );
    _scanner = scanner;
    final opening = scanner.openCamera();
    setState(() => _phase = _Phase.scanning);
    if (!await opening) {
      if (!mounted || _scanner != scanner) return;
      setState(() {
        _error = scanner.engine.error;
        _phase = _Phase.select;
        _scanner = null;
      });
      return;
    }
    try {
      await _clock.measure(8);
    } catch (e) {
      await scanner.stop();
      if (!mounted || _scanner != scanner) return;
      setState(() {
        _error = errorText(e);
        _phase = _Phase.select;
        _scanner = null;
      });
      return;
    }
    if (!mounted || _scanner != scanner) return;
    setState(() => _preparing = false);
    scanner.startDecoding();
  }

  void _cancelRun() {
    unawaited(_scanner?.stop());
    setState(() {
      _scanner = null;
      _phase = _Phase.select;
    });
  }

  Future<void> _finishRun() async {
    if (_finishing) return;
    _finishing = true;
    _scanner?.markDone();
    setState(() => _phase = _Phase.sending);
    final sync = _clock.sync!;
    try {
      final result = await api.post('/api/sessions/$_id/calibration-runs', {
        'label': _label,
        'sync': {'offsetMs': wireMs(sync.offsetMs), 'rttMs': wireMs(sync.rttMs)},
        'scans': [for (final s in _scans) s.toJson()],
      });
      if (!mounted) return;
      setState(() {
        _lastResult = Map<String, dynamic>.from(result as Map);
        _phase = _Phase.result;
        _scanner = null;
      });
      await _guarded(_load);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorText(e);
        _phase = _Phase.select;
        _scanner = null;
      });
    }
  }

  Future<void> _deleteRun(Json run) async {
    final ok = await confirmDialog(context, title: 'Tur silinsin mi?', message: '${_labelOf(run.str('label'))} turu kalibrasyondan çıkarılır.', confirmLabel: 'Sil');
    if (!ok) return;
    await _guarded(() async {
      await api.delete('/api/sessions/$_id/calibration-runs/${run.integer('id')}');
      await _load();
    });
  }

  Future<void> _reevaluate() => _guarded(() async {
        final r = await api.post('/api/sessions/$_id/reevaluate');
        final updated = r is Map ? Map<String, dynamic>.from(r).integer('updated') : 0;
        if (mounted) setState(() => _info = '$updated kayıt güncellendi.');
        await _load();
      });

  String _labelOf(String l) => _labels[l] ?? l;
  String _area(Json r) => '${fmtNum((r.numOrNull('maxAreaRatio') ?? 0) * 100, digits: 1)}%';

  @override
  Widget build(BuildContext context) {
    final s = _session;
    final open = s?.str('status') == 'OPEN';
    final scanner = _scanner;
    return PageScaffold(
      title: 'Kalibrasyon',
      subtitle: s?.str('title'),
      backTo: '/t/sessions/$_id',
      maxWidth: 640,
      child: !_loaded && _error.isEmpty
          ? const Padding(padding: EdgeInsets.only(top: 48), child: LoadingView())
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Display açıkken sınıfın önünden, ortasından ve arkasından birer tur okutun.', style: context.text.bodyMedium?.copyWith(color: context.sis.muted)),
              const SizedBox(height: 12),
              if (s != null)
                AutoGrid(minItemWidth: 140, children: [
                  StatTile(label: 'Gecikme eşiği', value: '${s.integer('effectiveLatencyThresholdMs')} ms'),
                  StatTile(label: 'Kaynak', value: s.str('thresholdSource') == 'CALIBRATED' ? 'kalibre' : 'varsayılan', tone: s.str('thresholdSource') == 'CALIBRATED' ? Tone.success : Tone.neutral),
                  if (s.intOrNull('baselineLatencyMs') != null) StatTile(label: 'Baseline', value: '${s.integer('baselineLatencyMs')} ms'),
                ]),
              if (s != null && !open) ...[
                const SizedBox(height: 12),
                const Notice('Kalibrasyon yalnızca açık bir oturumda yapılabilir.', tone: Tone.warning),
              ],
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 12),
                Notice(_error, tone: Tone.danger),
              ],
              if (_runs.isNotEmpty) ...[
                const SizedBox(height: 16),
                ListCard(children: [
                  for (final r in _runs)
                    RowTile(
                      title: Text(_labelOf(r.str('label'))),
                      subtitle: Text('gecikme ${r.integer('minLatencyMs')} ms · alan ${_area(r)} · ${r.integer('validScanCount')} geçerli tarama'),
                      trailing: IconButton(tooltip: 'Turu sil', icon: Icon(Icons.close, color: context.sis.danger), onPressed: () => _deleteRun(r)),
                    ),
                ]),
              ],
              const SizedBox(height: 16),
              if (_phase == _Phase.scanning && scanner != null)
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(
                      aspectRatio: context.isCompact ? 3 / 4 : 4 / 3,
                      child: LiveScannerView(
                        scanner: scanner,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text('${_scans.length} / $calibrationTokens', style: mono(context, size: 22, weight: FontWeight.w600, color: Colors.white).copyWith(shadows: const [Shadow(blurRadius: 4)])),
                              if (_preparing) const Text('Hazırlanıyor…', style: TextStyle(color: Colors.white)),
                              ListenableBuilder(
                                listenable: scanner.engine,
                                builder: (context, _) => scanner.engine.lastHint.isEmpty
                                    ? const SizedBox.shrink()
                                    : Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 16),
                                        child: Text(scanner.engine.lastHint, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                                      ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: _cancelRun, child: const Text('İptal'))),
                ]),
              if (_phase == _Phase.select && open)
                SectionCard(
                  title: 'Yeni tur',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Konum', style: context.text.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final e in _labels.entries)
                        ChoiceChip(label: Text(e.value), selected: _label == e.key, onSelected: (_) => setState(() => _label = e.key)),
                    ]),
                    const SizedBox(height: 16),
                    FilledButton.icon(onPressed: _startRun, icon: const Icon(Icons.photo_camera_outlined), label: const Text('Turu başlat')),
                  ]),
                ),
              if (_phase == _Phase.sending) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Row(children: [SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 12), Text('Gönderiliyor…')])),
              if (_phase == _Phase.result && _lastResult != null) ...[
                SectionCard(
                  title: 'Sonuç',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('gecikme ${_lastResult!.integer('minLatencyMs')} ms, alan ${_area(_lastResult!)}', style: mono(context, size: 15)),
                    const SizedBox(height: 4),
                    Text('${_lastResult!.integer('validScanCount')} geçerli tarama', style: context.text.bodySmall?.copyWith(color: context.sis.muted)),
                  ]),
                ),
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: () => setState(() => _phase = _Phase.select), child: const Text('Yeni tur'))),
              ],
              const SizedBox(height: 20),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (_runs.isNotEmpty) BusyButton(onPressed: _reevaluate, label: 'Kalibrasyona göre yeniden değerlendir', outlined: true),
                OutlinedButton(
                  onPressed: () => context.canPop() ? context.pop() : context.go('/t/sessions/$_id'),
                  child: const Text('Panele dön'),
                ),
              ]),
              if (_info.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_info, style: context.text.bodySmall?.copyWith(color: context.sis.muted)),
              ],
            ]),
    );
  }
}

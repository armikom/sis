import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart' show Json;
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'checkin_flow.dart';
import 'live_scanner.dart';
import 'web_support.dart';

/// `/c/:code` — the student's check-in: number, camera, the rotating QR codes, result. Public, full screen.
/// Students see neither flags nor timing values here: only progress and the outcome.
class CheckinFlowPage extends StatefulWidget {
  const CheckinFlowPage({super.key, required this.code});
  final String code;

  @override
  State<CheckinFlowPage> createState() => _CheckinFlowPageState();
}

class _CheckinFlowPageState extends State<CheckinFlowPage> {
  late final CheckinFlow _flow;
  final _studentNo = TextEditingController();

  @override
  void initState() {
    super.initState();
    _flow = CheckinFlow(code: widget.code, clientInfo: _clientInfo)..addListener(_onFlow);
    unawaited(_flow.load().then((_) {
      if (mounted) _studentNo.text = _flow.studentNo;
    }));
  }

  /// What the web client reports: user agent, platform and the screen size in logical pixels.
  Json _clientInfo() {
    final view = View.of(context);
    final size = view.display.size / view.display.devicePixelRatio;
    return {
      'userAgent': webUserAgent() ?? 'SIS uygulaması (${defaultTargetPlatform.name})',
      'platform': webPlatform() ?? defaultTargetPlatform.name,
      'screenW': size.width.round(),
      'screenH': size.height.round(),
    };
  }

  void _onFlow() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _flow
      ..removeListener(_onFlow)
      ..dispose();
    _studentNo.dispose();
    super.dispose();
  }

  Future<void> _submitNo() async {
    _flow.studentNo = _studentNo.text;
    await _flow.startCheckin();
  }

  @override
  Widget build(BuildContext context) {
    final scanner = _flow.scanner;
    if (_flow.state == FlowState.scanning && scanner != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _flow.cancelScan();
        },
        child: Scaffold(backgroundColor: Colors.black, body: _ScanScreen(flow: _flow, scanner: scanner)),
      );
    }
    return Scaffold(
      backgroundColor: context.sis.paper,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: _body(context)),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final s = _flow.session;
    switch (_flow.state) {
      case FlowState.loading:
        return const _Waiting(label: 'Yükleniyor');
      case FlowState.submitting:
        return const _Waiting(label: 'Kaydediliyor…', showLabel: true);
      case FlowState.scanning:
        return const _Waiting(label: 'Hazırlanıyor…', showLabel: true);

      case FlowState.notFound:
        return _Card(children: [
          _StateIcon(icon: Icons.search_off, color: context.sis.muted, soft: context.sis.line),
          _title(context, 'Yoklama bulunamadı.', center: true),
          Text('Kodu projeksiyondaki ekrandan kontrol edip tekrar girin.', textAlign: TextAlign.center, style: _secondary(context)),
          const SizedBox(height: 16),
          _wide(FilledButton(onPressed: () => context.go('/'), child: const Text('Başka bir kod gir'))),
        ]);

      case FlowState.closed:
        return _Card(children: [
          _StateIcon(icon: Icons.lock_clock, color: context.sis.muted, soft: context.sis.line),
          if (s != null) Text('${s.courseCode} · ${s.title}', textAlign: TextAlign.center, style: _secondary(context)),
          _title(context, 'Bu yoklama kapandı.', center: true),
          _wide(OutlinedButton(onPressed: () => context.go('/'), child: const Text('Başka bir kod gir'))),
        ]);

      case FlowState.enterNo:
        return _Card(children: [
          _SessionHeader(courseCode: s!.courseCode, title: s.title, courseName: s.courseName),
          _title(context, 'Öğrenci numaranız'),
          TextField(
            controller: _studentNo,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.go,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 32,
            style: mono(context, size: 22, weight: FontWeight.w600).copyWith(letterSpacing: 1),
            decoration: InputDecoration(
              hintText: 'Öğrenci No',
              counterText: '',
              errorText: _flow.flowError.isEmpty ? null : _flow.flowError,
              errorMaxLines: 4,
            ),
            onSubmitted: (_) => _flow.submitting ? null : _submitNo(),
          ),
          const SizedBox(height: 16),
          _wide(BusyButton(onPressed: _flow.submitting ? null : _submitNo, label: 'Devam', expand: true)),
          const SizedBox(height: 4),
          Center(child: TextButton(onPressed: () => context.go('/'), child: const Text('Başka bir kod gir'))),
        ]);

      case FlowState.intro:
        return _Card(children: [
          _title(context, 'QR Okutma'),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: _flow.studentNo, style: mono(context, size: 14, color: context.sis.muted)),
              if ((_flow.studentName ?? '').isNotEmpty) TextSpan(text: ' — ${_flow.studentName}'),
            ]),
            style: _secondary(context),
          ),
          const SizedBox(height: 12),
          Text('Projeksiyondaki QR kodu kamerayla okutacaksınız. Ekranı çerçevenin içinde tutun; kod her saniye değişir, '
              '${s!.requiredScans} farklı kod okunduğunda işlem tamamlanır.'),
          if (s.frameCapture && (s.privacyNotice ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Gizlilik notu: ', style: TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(text: s.privacyNotice),
              ]),
              style: _secondary(context),
            ),
          ],
          if (s.geoMode == 'FLAG') ...[
            const SizedBox(height: 12),
            Text('Konum izni de istenecek.', style: _secondary(context)),
          ],
          const SizedBox(height: 20),
          _wide(FilledButton.icon(onPressed: _flow.startScanning, icon: const Icon(Icons.photo_camera_outlined), label: const Text('Kamerayı başlat'))),
          const SizedBox(height: 8),
          _wide(OutlinedButton(onPressed: _flow.changeStudentNo, child: const Text('Numarayı değiştir'))),
        ]);

      case FlowState.ble:
        final name = _flow.bleName;
        return _Card(children: [
          _StateIcon(icon: Icons.bluetooth_searching, color: context.sis.primary, soft: context.sis.primarySoft),
          _title(context, 'Bluetooth Doğrulama', center: true),
          Text(
            name != null
                ? (kIsWeb ? 'Ek doğrulama (önerilir): Sınıftaki $name cihazını listeden seçin.' : 'Ek doğrulama (önerilir): Sınıftaki $name cihazına bağlanılacak.')
                : (kIsWeb ? 'Sınıftaki cihazı listeden seçerek ek doğrulama yapın.' : 'Sınıftaki cihaza bağlanarak ek doğrulama yapın.'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          _wide(FilledButton.icon(
            onPressed: _flow.bleBusy ? null : _flow.doBle,
            icon: _flow.bleBusy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.bluetooth),
            label: const Text('Bluetooth ile doğrula'),
          )),
          const SizedBox(height: 8),
          _wide(OutlinedButton(onPressed: _flow.bleBusy ? null : _flow.skipBle, child: const Text('Atla'))),
        ]);

      case FlowState.done:
        final r = _flow.result;
        final name = r?.strOrNull('studentName') ?? '';
        final at = r?.date('recordedAt');
        return _Card(children: [
          _StateIcon(icon: Icons.check_rounded, color: context.sis.success, soft: context.sis.successSoft, size: 88),
          _title(context, 'Yoklamanız alındı', center: true),
          if (r != null)
            Text.rich(
              TextSpan(children: [
                TextSpan(text: r.str('studentNo'), style: mono(context, size: 16)),
                if (name.isNotEmpty) TextSpan(text: ' — $name'),
              ]),
              textAlign: TextAlign.center,
            ),
          if (at != null) ...[
            const SizedBox(height: 4),
            Text(DateFormat('d MMMM yyyy HH:mm:ss', 'tr_TR').format(at), textAlign: TextAlign.center, style: _secondary(context)),
          ],
          const SizedBox(height: 12),
          if (kIsWeb) Text('Bu sayfayı kapatabilirsiniz.', textAlign: TextAlign.center, style: _secondary(context)),
          const SizedBox(height: 12),
          _wide(OutlinedButton(onPressed: () => context.go('/'), child: const Text('Ana sayfaya dön'))),
        ]);

      case FlowState.error:
        return _Card(children: [
          _StateIcon(icon: Icons.priority_high_rounded, color: context.sis.danger, soft: context.sis.dangerSoft),
          const SizedBox(height: 4),
          Text(_flow.flowError.isEmpty ? msgGeneric : _flow.flowError, textAlign: TextAlign.center, style: TextStyle(color: context.sis.danger, fontWeight: FontWeight.w500)),
          const SizedBox(height: 20),
          if (_flow.canRetry) ...[
            _wide(FilledButton(
              onPressed: () {
                // The session may never have loaded: then "retry" means loading it again.
                if (_flow.session == null) {
                  unawaited(_flow.reload().then((_) {
                    if (mounted) _studentNo.text = _flow.studentNo;
                  }));
                } else {
                  _flow.retry();
                }
              },
              child: const Text('Tekrar dene'),
            )),
            const SizedBox(height: 4),
            Center(child: TextButton(onPressed: () => context.go('/'), child: const Text('Ana sayfaya dön'))),
          ] else
            _wide(OutlinedButton(onPressed: () => context.go('/'), child: const Text('Ana sayfaya dön'))),
        ]);
    }
  }

  TextStyle? _secondary(BuildContext context) => context.text.bodyMedium?.copyWith(color: context.sis.muted);

  Widget _title(BuildContext context, String text, {bool center = false}) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 14),
        child: Text(text, textAlign: center ? TextAlign.center : TextAlign.start, style: context.text.headlineSmall),
      );

  Widget _wide(Widget button) => SizedBox(width: double.infinity, height: 48, child: button);
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SectionCard(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children),
      );
}

class _SessionHeader extends StatelessWidget {
  const _SessionHeader({required this.courseCode, required this.title, required this.courseName});
  final String courseCode, title, courseName;
  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodyMedium?.copyWith(color: context.sis.muted);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text.rich(TextSpan(children: [
        TextSpan(text: courseCode, style: mono(context, size: 14, color: context.sis.muted)),
        TextSpan(text: ' · $title'),
      ]), style: muted),
      if (courseName.isNotEmpty) Text(courseName, style: muted),
    ]);
  }
}

class _StateIcon extends StatelessWidget {
  const _StateIcon({required this.icon, required this.color, required this.soft, this.size = 56});
  final IconData icon;
  final Color color, soft;
  final double size;
  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: size,
          height: size,
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
          child: Icon(icon, color: color, size: size * 0.58),
        ),
      );
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.label, this.showLabel = false});
  final String label;
  final bool showLabel;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(semanticsLabel: label),
        if (showLabel) ...[const SizedBox(height: 16), Text(label)],
      ]);
}

/// Camera with the progress of the scan: how many distinct codes the server has accepted so far.
class _ScanScreen extends StatelessWidget {
  const _ScanScreen({required this.flow, required this.scanner});
  final CheckinFlow flow;
  final LiveScanner scanner;

  @override
  Widget build(BuildContext context) {
    final required = flow.session?.requiredScans ?? 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: LiveScannerView(
        scanner: scanner,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB3000000)]),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 40, 16, 16),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Semantics(
                    liveRegion: true,
                    child: Text('${flow.validCount} / $required', style: mono(context, size: 22, weight: FontWeight.w600, color: Colors.white)),
                  ),
                  const SizedBox(height: 8),
                  ExcludeSemantics(
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (var i = 0; i < required; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 14,
                          height: 14,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < flow.validCount ? Colors.white : Colors.transparent,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  if (flow.preparing) const _Hint('Hazırlanıyor…'),
                  ListenableBuilder(
                    listenable: scanner.engine,
                    builder: (context, _) => scanner.engine.lastHint.isEmpty ? const SizedBox.shrink() : _Hint(scanner.engine.lastHint),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0xB3FFFFFF)), padding: const EdgeInsets.symmetric(horizontal: 28)),
                      onPressed: flow.cancelScan,
                      child: const Text('İptal'),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
      );
}

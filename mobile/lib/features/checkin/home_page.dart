import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/auth.dart';
import '../../core/config.dart';
import '../../ui/shell.dart';
import '../../ui/widgets.dart';
import 'live_scanner.dart';
import 'token_codec.dart';
import 'web_support.dart';

/// Keeps only valid code characters, so a typo like "O" for "0" is caught while typing.
class CodeInputFormatter extends TextInputFormatter {
  const CodeInputFormatter();
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final clean = cleanCode(newValue.text);
    if (clean == newValue.text) return newValue;
    return TextEditingValue(text: clean, selection: TextSelection.collapsed(offset: clean.length));
  }
}

/// The session code inside a scanned QR: a rotating token (bare or as a `/q/<token>` URL) or a join link
/// (`/c/<CODE>`). Null when the QR is something else.
String? codeFromQr(String raw) {
  final token = parseToken(raw.trim());
  if (token != null) return token.code;
  final m = RegExp(r'/c/([A-HJ-NP-Z2-9]{6})(?:[/?#]|$)').firstMatch(raw.trim());
  return m?.group(1);
}

/// `/` — the front door: type the 6-character code shown on the projector, or scan the projected QR.
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  bool get _complete => _code.text.length == codeLength;

  void _go() {
    if (_complete) context.push('/c/${_code.text}');
  }

  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final code = await Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => const QrCodeScanPage()),
    );
    if (code != null && mounted) unawaited(context.push('/c/$code'));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const BrandMark(size: 68),
                const SizedBox(height: 14),
                Text(appTitle, style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(appSubtitle, style: context.text.bodyLarge?.copyWith(color: c.muted)),
                const SizedBox(height: 28),
                SectionCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('Yoklama kodunu girin', style: context.text.titleMedium),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _code,
                      textAlign: TextAlign.center,
                      textCapitalization: TextCapitalization.characters,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.visiblePassword,
                      textInputAction: TextInputAction.go,
                      inputFormatters: const [CodeInputFormatter()],
                      style: mono(context, size: 30, weight: FontWeight.w600).copyWith(letterSpacing: 8),
                      decoration: InputDecoration(
                        hintText: '6 haneli kod',
                        hintStyle: context.text.bodyLarge?.copyWith(color: c.muted, letterSpacing: 0),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                      ),
                      onSubmitted: (_) => _go(),
                    ),
                    const SizedBox(height: 8),
                    Text('Kod, projeksiyondaki ekranda yazılıdır.', style: context.text.bodySmall?.copyWith(color: c.muted)),
                    const SizedBox(height: 16),
                    SizedBox(height: 50, child: FilledButton(onPressed: _complete ? _go : null, child: const Text('Devam'))),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(children: [
                        Expanded(child: Divider(color: c.line)),
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('veya', style: context.text.bodySmall?.copyWith(color: c.muted))),
                        Expanded(child: Divider(color: c.line)),
                      ]),
                    ),
                    SizedBox(
                      height: 50,
                      child: OutlinedButton.icon(onPressed: _scan, icon: const Icon(Icons.qr_code_scanner), label: const Text('QR okut')),
                    ),
                  ]),
                ),
                const SizedBox(height: 20),
                if (auth.signedIn)
                  TextButton.icon(
                    onPressed: () => context.go(auth.homeLocation),
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: Text(auth.isStaff ? 'Derslerime ve panele dön' : 'Derslerime dön'),
                  )
                else
                  TextButton.icon(
                    onPressed: () => context.push('/login'),
                    icon: const Icon(Icons.login, size: 18),
                    label: const Text('Giriş yap (öğrenci ve öğretim elemanı)'),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Camera that reads the projected QR once and returns the session code it belongs to (pops with the code).
/// The check-in itself, with its timed scans, starts afterwards on `/c/<code>`.
class QrCodeScanPage extends StatefulWidget {
  const QrCodeScanPage({super.key});
  @override
  State<QrCodeScanPage> createState() => _QrCodeScanPageState();
}

class _QrCodeScanPageState extends State<QrCodeScanPage> {
  final _controller = MobileScannerController(autoStart: false, formats: const [BarcodeFormat.qrCode], detectionTimeoutMs: 150);
  StreamSubscription<BarcodeCapture>? _sub;
  String? _error;
  String _hint = '';
  bool _found = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      if (!webCameraAvailable()) throw const MobileScannerException(errorCode: MobileScannerErrorCode.unsupported);
      await prepareWebScanner();
      _sub = _controller.barcodes.listen(_onCapture, onError: (Object _) {});
      await _controller.start();
      final error = _controller.value.error;
      if (error != null) throw error;
    } catch (e) {
      if (mounted) setState(() => _error = e is MobileScannerException ? cameraErrorMessage(e) : 'Bir hata oluştu.');
    }
  }

  void _onCapture(BarcodeCapture capture) {
    if (_found || !mounted) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.isEmpty) continue;
      final code = codeFromQr(raw);
      if (code != null) {
        _found = true;
        unawaited(HapticFeedback.lightImpact());
        Navigator.of(context).pop(code);
        return;
      }
      if (_hint.isEmpty) setState(() => _hint = 'Bu bir yoklama QR kodu değil. Projeksiyondaki kodu okutun.');
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      backgroundColor: Colors.black,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Stack(fit: StackFit.expand, children: [
          if (error == null)
            MobileScanner(
              controller: _controller,
              fit: BoxFit.cover,
              useAppLifecycleState: false,
              placeholderBuilder: (_) => const ColoredBox(color: Colors.black),
              errorBuilder: (_, _) => const ColoredBox(color: Colors.black),
            ),
          if (error == null) const IgnorePointer(child: ScanFrame()),
          if (error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.no_photography_outlined, color: Colors.white, size: 44),
                    const SizedBox(height: 12),
                    Text(error, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                    const SizedBox(height: 8),
                    const Text('Kodu elle de girebilirsiniz.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xB3FFFFFF))),
                  ]),
                ),
              ),
            ),
          SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
                child: Row(children: [
                  IconButton(tooltip: 'Kapat', color: Colors.white, icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop()),
                  const SizedBox(width: 4),
                  const Text('QR okut', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
                ]),
              ),
              const Spacer(),
              if (error == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                  child: Text(
                    _hint.isEmpty ? 'Projeksiyondaki QR kodu çerçevenin içine alın.' : _hint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 15, shadows: [Shadow(blurRadius: 6)]),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

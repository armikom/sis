import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth.dart';
import '../../core/config.dart';
import '../../ui/shell.dart';
import '../../ui/widgets.dart';

/// Sign-in: everybody with an e-mail on a roster gets a single-use link (15 minutes); staff may also use
/// username + password. In the native app the mailed link opens the web site, so the link can be pasted here.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.next});

  /// Where to go after signing in (the page that asked for the sign-in).
  final String? next;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _link = TextEditingController();
  bool _staffOpen = false;
  bool _linkSent = false;
  String? _emailError;
  String? _staffError;
  String? _linkError;

  @override
  void dispose() {
    _email.dispose();
    _username.dispose();
    _password.dispose();
    _link.dispose();
    super.dispose();
  }

  void _done() {
    final next = widget.next;
    context.go(next != null && next.startsWith('/') && !next.startsWith('/login') ? next : auth.homeLocation);
  }

  Future<void> _requestLink() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _emailError = 'Geçerli bir e-posta adresi yazın.');
      return;
    }
    setState(() => _emailError = null);
    try {
      final onRoster = await auth.requestLink(email);
      if (!mounted) return;
      setState(() {
        _linkSent = onRoster;
        _emailError = onRoster ? null : 'Bu e-posta adresi hiçbir derste kayıtlı değil. Adresi kontrol edin veya dersin öğretim elemanına başvurun.';
      });
    } catch (e) {
      if (mounted) setState(() => _emailError = errorText(e));
    }
  }

  Future<void> _verifyPasted() async {
    if (_link.text.trim().isEmpty) return;
    setState(() => _linkError = null);
    try {
      await auth.verify(_link.text);
      if (mounted) _done();
    } catch (e) {
      if (mounted) setState(() => _linkError = errorText(e));
    }
  }

  Future<void> _login() async {
    if (_username.text.trim().isEmpty || _password.text.isEmpty) return;
    setState(() => _staffError = null);
    try {
      await auth.login(_username.text.trim(), _password.text);
      if (mounted) _done();
    } on ApiException catch (e) {
      if (mounted) setState(() => _staffError = e.isUnauthorized ? 'Kullanıcı adı veya şifre hatalı.' : e.message);
    } catch (e) {
      if (mounted) setState(() => _staffError = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const BrandMark(size: 44),
                  const SizedBox(width: 12),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(appTitle, style: context.text.headlineSmall),
                    Text(appSubtitle, style: context.text.bodySmall),
                  ]),
                ]),
                const SizedBox(height: 28),
                Text('Giriş', style: context.text.headlineMedium),
                const SizedBox(height: 6),
                Text('Okul e-posta adresinize tek kullanımlık bir giriş bağlantısı gönderilir.', style: context.text.bodyMedium!.copyWith(color: c.muted)),
                const SizedBox(height: 20),
                AutofillGroup(
                  child: TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _requestLink(),
                    decoration: InputDecoration(labelText: 'Okul e-posta adresiniz', errorText: _emailError, errorMaxLines: 4),
                  ),
                ),
                const SizedBox(height: 12),
                BusyButton(onPressed: _requestLink, label: _linkSent ? 'Yeni bağlantı iste' : 'Giriş bağlantısı gönder', icon: Icons.mail_outline, expand: true),
                if (_linkSent) ...[
                  const SizedBox(height: 14),
                  const Notice('Giriş bağlantısı gönderildi. E-postanızı kontrol edin; bağlantı 15 dakika geçerlidir.', tone: Tone.success),
                  if (!kIsWeb) ...[
                    const SizedBox(height: 14),
                    Text('Bağlantı tarayıcıda açılır. Uygulamada giriş yapmak için e-postadaki bağlantıyı kopyalayıp buraya yapıştırın.',
                        style: context.text.bodySmall),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _link,
                      autocorrect: false,
                      decoration: InputDecoration(labelText: 'E-postadaki bağlantı', errorText: _linkError, errorMaxLines: 3),
                      onSubmitted: (_) => _verifyPasted(),
                    ),
                    const SizedBox(height: 10),
                    BusyButton(onPressed: _verifyPasted, label: 'Bağlantıyla giriş yap', outlined: true, expand: true),
                  ],
                ],
                const SizedBox(height: 22),
                const Divider(),
                InkWell(
                  onTap: () => setState(() => _staffOpen = !_staffOpen),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(children: [
                      Expanded(child: Text('Personel girişi (kullanıcı adı ve şifre)', style: context.text.titleSmall)),
                      Icon(_staffOpen ? Icons.expand_less : Icons.expand_more, color: c.muted),
                    ]),
                  ),
                ),
                if (_staffOpen)
                  AutofillGroup(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      TextField(
                        controller: _username,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: 'Kullanıcı adı'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _password,
                        obscureText: true,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _login(),
                        decoration: InputDecoration(labelText: 'Şifre', errorText: _staffError, errorMaxLines: 3),
                      ),
                      const SizedBox(height: 12),
                      BusyButton(onPressed: _login, label: 'Giriş yap', outlined: true, expand: true),
                      const SizedBox(height: 12),
                    ]),
                  ),
                const Divider(),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => context.go('/'),
                  icon: const Icon(Icons.qr_code_scanner, size: 18),
                  label: const Text('Yoklamaya katıl (kod ile)'),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

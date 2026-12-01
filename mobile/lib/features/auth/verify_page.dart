import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth.dart';
import '../../ui/widgets.dart';

/// Completes a mailed sign-in link (/login/verify?token=…).
class VerifyPage extends StatefulWidget {
  const VerifyPage({super.key, required this.token});
  final String token;
  @override
  State<VerifyPage> createState() => _VerifyPageState();
}

class _VerifyPageState extends State<VerifyPage> {
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    if (widget.token.isEmpty) {
      setState(() => _error = 'Bu bağlantı artık geçerli değil. Yeni bir bağlantı isteyin.');
      return;
    }
    try {
      await auth.verify(widget.token);
      if (mounted) context.go(auth.homeLocation);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: _error == null
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  const LoadingView(),
                  Text('Giriş yapılıyor…', style: context.text.bodyLarge),
                ])
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Notice(_error!, tone: Tone.danger),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: () => context.go('/login'), child: const Text('Yeni bağlantı iste')),
                    ]),
                  ),
                ),
        ),
      );
}

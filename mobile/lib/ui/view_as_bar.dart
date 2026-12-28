import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth.dart';

/// Puts a bar under every page while a staff member looks at SIS as a student, with the way back.
class ViewAsFrame extends StatefulWidget {
  const ViewAsFrame({super.key, required this.router, required this.child});
  final GoRouter router;
  final Widget child;
  @override
  State<ViewAsFrame> createState() => _ViewAsFrameState();
}

class _ViewAsFrameState extends State<ViewAsFrame> {
  static const _background = Color(0xFF7C2D12);
  bool _busy = false, _failed = false;

  Future<void> _back(Me student) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await auth.endViewAs();
      widget.router.go('/t/courses/${student.viewAsCourseId}/students/${student.id}');
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: auth,
        builder: (context, _) {
          final me = auth.me;
          final on = me?.viewAsCourseId != null;
          return Column(children: [
            // The bar covers the bottom inset, so the page above must not leave room for it again.
            Expanded(child: MediaQuery.removePadding(context: context, removeBottom: on, child: widget.child)),
            if (on)
              Material(
                color: _background,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(children: [
                      Expanded(
                        child: Text(
                          _failed ? 'Geri dönülemedi, tekrar deneyin.' : 'Öğrenci görünümü: ${me!.fullName} · yalnızca bakabilirsiniz',
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 12),
                      TextButton(
                        style: TextButton.styleFrom(backgroundColor: Colors.white, foregroundColor: _background),
                        onPressed: _busy ? null : () => _back(me!),
                        child: const Text('Hesabıma dön'),
                      ),
                    ]),
                  ),
                ),
              ),
          ]);
        },
      );
}

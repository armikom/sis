import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth.dart';
import '../../core/config.dart';
import '../../ui/widgets.dart';

/// Who is signed in, shortcuts between the staff and the student area, sign out.
class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) {
    final me = auth.me;
    if (me == null) return const SizedBox.shrink();
    final c = context.sis;
    final initials = me.fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).take(2).map((p) => p.substring(0, 1).toUpperCase()).join();
    return PageScaffold(
      title: 'Hesap',
      maxWidth: 640,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(16)),
                child: Text(initials, style: context.text.titleLarge!.copyWith(color: c.primary)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(me.fullName, style: context.text.titleLarge),
                  if ((me.email ?? me.username) != null) Text(me.email ?? me.username!, style: context.text.bodySmall),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    if (me.studentNo != null) Pill('No ${me.studentNo}'),
                    if (me.nickname.isNotEmpty) Pill('Takma ad: ${me.nickname}', tone: Tone.purple),
                    if (me.systemAdmin) const Pill('Sistem yöneticisi', tone: Tone.info),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
        const Eyebrow('Kısayollar'),
        ListCard(children: [
          if (me.staff) RowTile(leading: const Icon(Icons.class_outlined), title: const Text('Ders yönetimi'), subtitle: const Text('Yoklama, sınavlar, soru havuzu'), onTap: () => context.go('/t')),
          if (!me.staff || me.hasStudentCourses) RowTile(leading: const Icon(Icons.school_outlined), title: const Text('Derslerim'), subtitle: const Text('Sınav sonuçları ve soru havuzu'), onTap: () => context.go('/courses')),
          RowTile(leading: const Icon(Icons.qr_code_scanner), title: const Text('Yoklamaya katıl'), subtitle: const Text('Kod girerek veya QR okutarak'), onTap: () => context.go('/')),
          RowTile(leading: const Icon(Icons.smart_toy_outlined), title: const Text('AI agent'), subtitle: const Text('Kişisel MCP anahtarı ve kurulum'), onTap: () => context.go('/agent')),
        ]),
        const SizedBox(height: 20),
        BusyButton(
          outlined: true,
          danger: true,
          icon: Icons.logout,
          label: 'Çıkış',
          onPressed: () async {
            await auth.logout();
            if (context.mounted) context.go('/login');
          },
        ),
        const SizedBox(height: 16),
        Center(child: Text('$appTitle · ${Uri.parse(apiBase).host}', style: context.text.bodySmall)),
      ]),
    );
  }
}

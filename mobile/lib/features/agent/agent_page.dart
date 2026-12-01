import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/config.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'agent_snippets.dart';
import 'code_block.dart';

/// Personal MCP token and ready-made client configuration. One token for all my courses.
///
/// The token is a secret the server sends once (POST /api/mcp-token): it lives only in this screen's state, is never
/// logged or stored, and leaves the screen only through the clipboard when the person copies it.
class AgentPage extends StatefulWidget {
  const AgentPage({super.key});
  @override
  State<AgentPage> createState() => _AgentPageState();
}

class _AgentPageState extends State<AgentPage> {
  Json? _info;
  String _token = '';
  String _client = mcpClients.first.$1;
  String? _error;
  bool _loading = true;

  /// Staff of any course see the instructor wording (the same token serves all courses).
  bool get _teacher => auth.isStaff;

  String get _endpoint {
    final e = _info?.str('endpoint') ?? '';
    return e.isNotEmpty ? e : serverUrl('/mcp');
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _token = '';
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final info = await api.getMap('/api/mcp-token');
      if (!mounted) return;
      setState(() {
        _info = info;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorText(e);
        _loading = false;
      });
    }
  }

  Future<void> _create() async {
    if (_info?.flag('has_token') ?? false) {
      final ok = await confirmDialog(
        context,
        title: 'Create a new token? / Yeni token oluşturulsun mu?',
        message: 'A new token replaces the old one. Agents that use the old token stop working.\n\n'
            'Yeni token eskisinin yerine geçer; eski token ile çalışan ajanlar durur.',
        confirmLabel: 'Oluştur / Create',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _error = null);
    try {
      final d = Map<String, dynamic>.from(await api.post('/api/mcp-token') as Map);
      if (!mounted) return;
      // The token is kept apart from the info map so that nothing else on the screen can show it by accident.
      final token = d.remove('token')?.toString() ?? '';
      setState(() {
        _token = token;
        _info = {...d, 'has_token': true, 'endpoint': d.strOrNull('endpoint') ?? _info?.strOrNull('endpoint')};
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _remove() async {
    final ok = await confirmDialog(
      context,
      title: 'Delete the token? / Token silinsin mi?',
      message: 'Your agent can no longer connect.\n\nAjanınız artık bağlanamaz.',
      confirmLabel: 'Sil / Delete',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _error = null);
    try {
      await api.delete('/api/mcp-token');
      if (!mounted) return;
      setState(() => _token = '');
      final info = await api.getMap('/api/mcp-token');
      if (mounted) setState(() => _info = info);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  void _openHelp() => context.push('/agent/help');

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final info = _info;
    final snippet = agentSnippet(_client, _endpoint, _token.isNotEmpty ? _token : tokenPlaceholder);
    final small = context.text.bodySmall!;

    return PageScaffold(
      title: 'AI agent (MCP)',
      subtitle: 'Yapay zekâ ajanı',
      backTo: auth.homeLocation,
      actions: [TextButton.icon(onPressed: _openHelp, icon: const Icon(Icons.menu_book_outlined, size: 18), label: const Text('Guide / Rehber'))],
      onRefresh: _token.isEmpty ? _load : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          'Connect your own AI agent (Claude, ChatGPT-style tools, Copilot …) to the question pool of your SIS courses with MCP. '
          '${_teacher ? 'Your agent can review questions, read participation and study reports, handle problem reports and build exams.' : 'Your agent can teach the chapters, quiz you with pool questions, keep your progress and notes, and help you review your mistakes.'}',
          style: context.text.bodyLarge,
        ),
        const SizedBox(height: 6),
        Text(
          'Kendi yapay zekâ ajanınızı MCP ile SIS derslerinizin soru havuzuna bağlayın. '
          '${_teacher ? 'Ajan soruları incelemenize, katılım ve çalışma raporlarını okumanıza, bildirimleri ele almanıza ve sınav hazırlamanıza yardım eder.' : 'Ajan bölümleri anlatır, havuzdaki sorularla sizi sınar, ilerlemenizi ve notlarınızı saklar, yanlışlarınızı tekrar ettirir.'}',
          style: context.text.bodyMedium!.copyWith(color: c.muted),
        ),
        const SizedBox(height: 12),
        Notice(
          'New to MCP? Read "How to use the AI agent" first: step by step for each app, a first session, rules and problems.\n'
          'MCP\'de yeni misiniz? Önce kullanım rehberini okuyun.',
          icon: Icons.menu_book_outlined,
          action: TextButton(onPressed: _openHelp, child: const Text('Aç / Open')),
        ),
        const SizedBox(height: 8),
        const Notice(
          'One token works for all your courses: the tools take a course argument (the course code), and list_courses shows your courses.\n'
          'Tek token tüm dersleriniz için geçerlidir: araçlar course (ders kodu) parametresi alır, list_courses derslerinizi listeler.',
          tone: Tone.neutral,
        ),
        if (!_teacher) ...[
          const SizedBox(height: 8),
          const Notice(
            'The same rules apply: you see the answer only after you choose, and only your first answer counts. Choose yourself; '
            'do not let the agent answer for you. The instructor can see your study notes and diary.\n'
            'Kurallar aynı: cevabı seçtikten sonra görürsünüz, yalnız ilk cevap sayılır. Seçimi siz yapın. Eğitmen çalışma '
            'notlarınızı ve günlüğünüzü görebilir.',
            tone: Tone.warning,
            icon: Icons.gavel_outlined,
          ),
        ],
        if (_error != null) ...[const SizedBox(height: 10), Notice(_error!, tone: Tone.danger)],
        const SizedBox(height: 14),

        // Endpoint and token
        if (_loading)
          const Card(child: LoadingView())
        else if (info == null)
          Card(
            child: ErrorView(
                message: _error ?? 'Beklenmeyen bir hata oluştu.',
                onRetry: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  _load();
                }),
          )
        else
          SectionCard(
            title: 'Your token',
            subtitle: 'Token\'ınız',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Endpoint / Adres', style: small),
              const SizedBox(height: 4),
              CodeBlock(_endpoint),
              const SizedBox(height: 14),
              Text('Token', style: small),
              const SizedBox(height: 4),
              if (_token.isNotEmpty) ...[
                const Notice(
                  'Copy it now: it is shown only once. Keep it secret, like a password.\n'
                  'Şimdi kopyalayın: yalnızca bir kez gösterilir. Parola gibi gizli tutun.',
                  tone: Tone.success,
                  icon: Icons.key_outlined,
                ),
                const SizedBox(height: 6),
                CodeBlock(_token, wrap: true, tone: Tone.success, copyMessage: 'Token kopyalandı. / Token copied.'),
              ] else if (info.flag('has_token'))
                _TokenFacts(info: info)
              else
                Text('You have no token yet. / Henüz token\'ınız yok.', style: context.text.bodyMedium!.copyWith(color: c.muted)),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                BusyButton(onPressed: _create, icon: Icons.vpn_key_outlined, label: info.flag('has_token') ? 'Create a new token' : 'Create my token'),
                if (info.flag('has_token')) BusyButton(onPressed: _remove, icon: Icons.delete_outline, label: 'Delete token', outlined: true, danger: true),
              ]),
            ]),
          ),

        // Client configuration
        const Eyebrow('Connect / Bağlan'),
        SectionCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (id, label) in mcpClients)
                ChoiceChip(label: Text(label), selected: _client == id, showCheckmark: false, onSelected: (_) => setState(() => _client = id)),
            ]),
            const SizedBox(height: 12),
            Text(snippet.where, style: small),
            const SizedBox(height: 6),
            CodeBlock(snippet.text, copyMessage: 'Ayar metni kopyalandı. / Configuration copied.'),
            if (_token.isEmpty) ...[
              const SizedBox(height: 8),
              Text('Create a token above and it appears here instead of $tokenPlaceholder. / Yukarıda token oluşturunca $tokenPlaceholder yerine görünür.', style: small),
            ],
            if (context.isCompact) ...[
              const SizedBox(height: 8),
              Text('MCP apps run on a computer, not on a phone: create the token there, or send this text to your computer in a safe way. / '
                  'MCP uygulamaları bilgisayarda çalışır: token\'ı bilgisayarda oluşturun ya da bu metni bilgisayarınıza güvenli bir yolla aktarın.', style: small),
            ],
          ]),
        ),

        // Example requests
        const Eyebrow('Try it / Deneyin'),
        ListCard(children: [
          for (final (en, tr) in _teacher ? _teacherExamples : _studentExamples) _Example(en: en, tr: tr),
        ]),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Clients that show MCP prompts list ready commands too (for example '),
            TextSpan(text: '/study_chapter', style: mono(context, size: 12)),
            const TextSpan(text: ', '),
            TextSpan(text: '/quiz_me', style: mono(context, size: 12)),
            const TextSpan(text: ', '),
            TextSpan(text: '/weekly_report', style: mono(context, size: 12)),
            const TextSpan(text: '). / Prompt destekleyen istemcilerde hazır komutlar da görünür.'),
          ]),
          style: small,
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _openHelp,
            icon: const Icon(Icons.menu_book_outlined, size: 18),
            label: const Text('How to use the AI agent / Kullanım rehberi'),
          ),
        ),
        const SizedBox(height: 4),
        Text('More examples, steps for each app and solutions to common problems. / Daha fazla örnek, uygulamaya göre adımlar ve sık görülen sorunlar.', style: small),
      ]),
    );
  }
}

const _studentExamples = <(String, String)>[
  ('Show my courses, then my progress in the first one.', 'Derslerimi, sonra ilkindeki ilerlememi göster.'),
  ('Show my progress and tell me what to study next.', 'İlerlememi göster, sırada ne var?'),
  ('Teach me week 6 and then quiz me with 5 pool questions.', '6. haftayı anlat, sonra 5 soru sor.'),
  ("Let's review the questions I got wrong.", 'Yanlış yaptığım soruları tekrar edelim.'),
  ('I wrote a question for week 7; give me feedback.', '7. hafta için soru yazdım, geri bildirim ver.'),
];

const _teacherExamples = <(String, String)>[
  ('Go through the waiting questions of week 7 with me.', '7. haftanın bekleyen sorularını birlikte inceleyelim.'),
  ('Write a weekly report: who is behind, which chapters need questions?', 'Haftalık rapor yaz.'),
  ('Which approved questions may have a wrong key?', 'Hangi onaylı soruların anahtarı yanlış olabilir?'),
  ("What are the most common weak points in the students' study notes?", 'Öğrenci notlarında en sık zayıf konular?'),
];

/// Hint, creation time and last use of the existing token (the token itself cannot be shown again).
class _TokenFacts extends StatelessWidget {
  const _TokenFacts({required this.info});
  final Json info;
  @override
  Widget build(BuildContext context) {
    final lastUsed = info.date('last_used_at');
    return Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(info.str('hint'), style: mono(context, size: 14, weight: FontWeight.w600)),
      Text('created / oluşturuldu: ${fmtDateTime(info.date('created_at'))}', style: context.text.bodySmall),
      Text('last used / son kullanım: ${lastUsed == null ? 'never / hiç' : fmtDateTime(lastUsed)}', style: context.text.bodySmall),
    ]);
  }
}

/// An example request; a tap copies the sentence in the tapped language.
class _Example extends StatelessWidget {
  const _Example({required this.en, required this.tr});
  final String en, tr;
  @override
  Widget build(BuildContext context) => RowTile(
        dense: true,
        leading: Icon(Icons.chat_bubble_outline, size: 18, color: context.sis.primary),
        title: Text('"$en"'),
        subtitle: Text('"$tr"'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: 'Copy (English)',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.copy, size: 17),
            onPressed: () => copyToClipboard(context, en, message: 'Copied.'),
          ),
          IconButton(
            tooltip: 'Kopyala (Türkçe)',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.translate, size: 17),
            onPressed: () => copyToClipboard(context, tr),
          ),
        ]),
      );
}

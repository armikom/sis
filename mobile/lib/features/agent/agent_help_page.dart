import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth.dart';
import '../../core/store.dart';
import '../../ui/widgets.dart';
import 'agent_help_content.dart';
import 'code_block.dart';

const _langKey = 'agentHelpLang';

/// User guide for the AI agent (MCP), English and Turkish; staff of any course read the instructor version.
/// Numbered sections that fold, an "on this page" list that jumps to a section, copyable commands and sentences.
class AgentHelpPage extends StatefulWidget {
  const AgentHelpPage({super.key});
  @override
  State<AgentHelpPage> createState() => _AgentHelpPageState();
}

class _AgentHelpPageState extends State<AgentHelpPage> {
  String _lang = Store.get(_langKey) == 'tr' ? 'tr' : 'en';
  final bool _teacher = auth.isStaff;
  final Set<String> _open = {'what', 'need', 'setup'};
  final Map<String, GlobalKey> _keys = {};

  GlobalKey _keyOf(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  void _setLang(String lang) {
    setState(() => _lang = lang);
    Store.set(_langKey, lang);
  }

  /// Opens a section and scrolls it to the top of the page.
  void _goTo(String id) {
    setState(() => _open.add(id));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _keys[id]?.currentContext;
      if (target != null && mounted) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    });
  }

  /// Links of the text: "#section" jumps inside the page, "/agent" opens the token page, the rest leaves the app.
  Future<bool> _onLink(String url) async {
    if (url.startsWith('#')) {
      _goTo(url.substring(1));
    } else if (url.startsWith('/')) {
      context.go(url);
    } else {
      final uri = Uri.tryParse(url);
      if (uri != null && (uri.isScheme('http') || uri.isScheme('https'))) await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final en = _lang == 'en';
    final sections = helpSections(lang: _lang, teacher: _teacher);
    final allOpen = sections.every((s) => _open.contains(s.id));
    return PageScaffold(
      title: en ? 'Guide' : 'Rehber',
      subtitle: 'AI agent (MCP)',
      backTo: '/agent',
      maxWidth: 820,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(helpTitle(_lang), style: context.text.headlineSmall),
        const SizedBox(height: 4),
        Text(
          _teacher
              ? (en ? 'Version for course staff.' : 'Ders personeli için sürüm.')
              : (en ? 'Version for students.' : 'Öğrenciler için sürüm.'),
          style: context.text.bodySmall,
        ),
        const SizedBox(height: 12),
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'tr', label: Text('Türkçe'))],
            selected: {_lang},
            onSelectionChanged: (s) => _setLang(s.first),
          ),
          TextButton.icon(
            onPressed: () => setState(() => allOpen ? _open.clear() : _open.addAll(sections.map((s) => s.id))),
            icon: Icon(allOpen ? Icons.unfold_less : Icons.unfold_more, size: 18),
            label: Text(allOpen ? (en ? 'Collapse all' : 'Tümünü kapat') : (en ? 'Expand all' : 'Tümünü aç')),
          ),
        ]),
        const SizedBox(height: 10),
        SectionCard(
          title: en ? 'On this page' : 'Bu sayfada',
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < sections.length; i++)
              ActionChip(
                avatar: Text('${i + 1}', style: mono(context, size: 12, weight: FontWeight.w600, color: context.sis.primary)),
                label: Text(sections[i].short ?? sections[i].title),
                onPressed: () => _goTo(sections[i].id),
              ),
          ]),
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < sections.length; i++)
          _SectionView(
            key: _keyOf(sections[i].id),
            number: i + 1,
            section: sections[i],
            open: _open.contains(sections[i].id),
            lang: _lang,
            onToggle: () => setState(() {
              if (!_open.remove(sections[i].id)) _open.add(sections[i].id);
            }),
            onLink: _onLink,
          ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => context.go('/agent'),
            icon: const Icon(Icons.vpn_key_outlined, size: 18),
            label: Text(en ? 'Go to my token' : 'Token sayfasına git'),
          ),
        ),
      ]),
    );
  }
}

typedef _LinkHandler = Future<bool> Function(String url);

String _css(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// An HTML fragment of the guide: inline code in the monospace face, links handled by the page.
class _Rich extends StatelessWidget {
  const _Rich(this.html, {required this.onLink, this.small = false});
  final String html;
  final _LinkHandler onLink;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return HtmlWidget(
      html,
      textStyle: small ? context.text.bodySmall : context.text.bodyLarge!.copyWith(height: 1.5),
      onTapUrl: onLink,
      customStylesBuilder: (el) => switch (el.localName) {
        'code' => {'font-family': 'PlexMono', 'font-size': '0.9em', 'background-color': _css(c.paper), 'color': _css(c.ink)},
        'a' => {'color': _css(c.primary)},
        'li' => {'margin-bottom': '6px'},
        _ => null,
      },
    );
  }
}

class _SectionView extends StatelessWidget {
  const _SectionView({super.key, required this.number, required this.section, required this.open, required this.lang, required this.onToggle, required this.onLink});
  final int number;
  final HelpSection section;
  final bool open;
  final String lang;
  final VoidCallback onToggle;
  final _LinkHandler onLink;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Row(children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(8)),
                    child: Text('$number', style: mono(context, size: 13, weight: FontWeight.w600, color: c.primary)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(section.title, style: context.text.titleMedium)),
                  Icon(open ? Icons.expand_less : Icons.expand_more, color: c.muted),
                ]),
              ),
            ),
          ),
          if (open) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < section.blocks.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _block(context, section.blocks[i]),
                ],
              ]),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _block(BuildContext context, HelpBlock block) => switch (block) {
        Para(:final html, :final small) => _Rich(html, onLink: onLink, small: small),
        Note(:final html, :final warning) => _NoteBox(html: html, warning: warning, onLink: onLink),
        Code(:final code) => CodeBlock(code, wrap: true),
        Steps() => _StepsTile(steps: block, onLink: onLink),
        Prompts(:final items) => _PromptList(items: items),
        Chat(:final lines) => _ChatBox(lines: lines, onLink: onLink),
        Tools(:final rows) => _ToolTable(rows: rows, lang: lang),
        Pairs() => _PairTable(pairs: block, onLink: onLink),
      };
}

class _NoteBox extends StatelessWidget {
  const _NoteBox({required this.html, required this.warning, required this.onLink});
  final String html;
  final bool warning;
  final _LinkHandler onLink;
  @override
  Widget build(BuildContext context) {
    final (fg, bg) = toneColors(context, warning ? Tone.warning : Tone.info);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(warning ? Icons.warning_amber_outlined : Icons.info_outline, size: 18, color: fg),
        const SizedBox(width: 10),
        Expanded(
          child: HtmlWidget(
            html,
            textStyle: context.text.bodyMedium!.copyWith(color: context.sis.ink, height: 1.45),
            onTapUrl: onLink,
            customStylesBuilder: (el) => el.localName == 'code' ? {'font-family': 'PlexMono', 'font-size': '0.9em'} : null,
          ),
        ),
      ]),
    );
  }
}

/// The steps for one app, folded until opened.
class _StepsTile extends StatelessWidget {
  const _StepsTile({required this.steps, required this.onLink});
  final Steps steps;
  final _LinkHandler onLink;
  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return DecoratedBox(
      decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(10)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: PageStorageKey('steps-${steps.title}'),
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            leading: Icon(Icons.terminal, size: 20, color: c.primary),
            title: Text(steps.title, style: context.text.titleSmall),
            subtitle: steps.subtitle == null ? null : Text(steps.subtitle!, style: context.text.bodySmall),
            children: [
              for (var i = 0; i < steps.steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 26, child: Text('${i + 1}.', style: mono(context, size: 14, weight: FontWeight.w600, color: c.primary))),
                    Expanded(child: _Rich(steps.steps[i], onLink: onLink)),
                  ]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sentences for the agent; a tap copies one.
class _PromptList extends StatelessWidget {
  const _PromptList({required this.items});
  final List<String> items;
  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final text in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: c.paper,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: c.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => copyToClipboard(context, text, message: 'Kopyalandı. / Copied.'),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                child: Row(children: [
                  Icon(Icons.chat_bubble_outline, size: 16, color: c.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text, style: context.text.bodyMedium)),
                  const SizedBox(width: 8),
                  Tooltip(message: 'Kopyala / Copy', child: Icon(Icons.copy, size: 16, color: c.muted)),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// A short example conversation; the first speaker of the list is the person.
class _ChatBox extends StatelessWidget {
  const _ChatBox({required this.lines, required this.onLink});
  final List<(String, String)> lines;
  final _LinkHandler onLink;
  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final person = lines.isEmpty ? '' : lines.first.$1;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.paper, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (who, html) in lines)
          Align(
            alignment: who == person ? Alignment.centerRight : Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.88,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
                decoration: BoxDecoration(
                  color: who == person ? c.primarySoft : c.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: who == person ? null : Border.all(color: c.line),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(who, style: context.text.labelMedium!.copyWith(color: who == person ? c.primary : c.muted, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  HtmlWidget(html, textStyle: context.text.bodyMedium!.copyWith(height: 1.4), onTapUrl: onLink),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Area → tools; a tap on a tool name copies it.
class _ToolTable extends StatelessWidget {
  const _ToolTable({required this.rows, required this.lang});
  final List<ToolRow> rows;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    Widget chip(String tool) => Material(
          color: c.paper,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: BorderSide(color: c.line)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => copyToClipboard(context, tool, message: '$tool: ${lang == 'en' ? 'copied.' : 'kopyalandı.'}'),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4), child: Text(tool, style: mono(context, size: 12))),
          ),
        );
    Widget tools(ToolRow r) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 5, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (var i = 0; i < r.tools.length; i++) ...[
              if (r.flow && i > 0) Icon(Icons.arrow_forward, size: 14, color: c.muted),
              chip(r.tools[i]),
            ],
          ]),
          if (r.note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(r.note!, style: context.text.bodySmall)),
        ]);
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 560;
      return DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: wide
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 170, child: Text(rows[i].area, style: context.text.titleSmall)),
                      Expanded(child: tools(rows[i])),
                    ])
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(rows[i].area, style: context.text.titleSmall),
                      const SizedBox(height: 6),
                      tools(rows[i]),
                    ]),
            ),
          ],
        ]),
      );
    });
  }
}

/// "You see → what to do": two columns on wide screens, stacked on phones.
class _PairTable extends StatelessWidget {
  const _PairTable({required this.pairs, required this.onLink});
  final Pairs pairs;
  final _LinkHandler onLink;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 560;
      Widget seen(String text) => Text(text, style: mono(context, size: 13, weight: FontWeight.w600));
      return DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (wide)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
              child: Row(children: [
                Expanded(flex: 4, child: Text(pairs.headA.toUpperCase(), style: context.text.labelSmall)),
                const SizedBox(width: 14),
                Expanded(flex: 6, child: Text(pairs.headB.toUpperCase(), style: context.text.labelSmall)),
              ]),
            ),
          for (var i = 0; i < pairs.rows.length; i++) ...[
            if (i > 0 || wide) const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: wide
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(flex: 4, child: seen(pairs.rows[i].$1)),
                      const SizedBox(width: 14),
                      Expanded(flex: 6, child: _Rich(pairs.rows[i].$2, onLink: onLink)),
                    ])
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(pairs.headA.toUpperCase(), style: context.text.labelSmall),
                      const SizedBox(height: 2),
                      seen(pairs.rows[i].$1),
                      const SizedBox(height: 8),
                      Text(pairs.headB.toUpperCase(), style: context.text.labelSmall),
                      const SizedBox(height: 2),
                      _Rich(pairs.rows[i].$2, onLink: onLink),
                    ]),
            ),
          ],
        ]),
      );
    });
  }
}

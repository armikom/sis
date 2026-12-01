import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/json.dart';
import '../../ui/html.dart';
import '../../ui/widgets.dart';
import 'pool_api.dart';
import 'pool_messages.dart';
import 'pool_util.dart';

/// "Waiting for approval", "Approved"…
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) {
    final (label, tone) = Pm.status(status);
    return Pill(label, tone: tone);
  }
}

/// A tinted box with free content (the web client's `.note`).
class PoolNote extends StatelessWidget {
  const PoolNote({super.key, this.tone = Tone.info, required this.child});
  final Tone tone;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final (fg, bg) = toneColors(context, tone);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: fg, width: 3)),
      ),
      child: DefaultTextStyle.merge(style: context.text.bodyMedium!.copyWith(color: context.sis.ink), child: child),
    );
  }
}

/// "**Bold start** rest" in one paragraph.
class LeadText extends StatelessWidget {
  const LeadText(this.lead, this.rest, {super.key, this.style});
  final String lead;
  final String rest;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(text: lead, style: const TextStyle(fontWeight: FontWeight.w600)),
          TextSpan(text: ' $rest'),
        ]),
        style: style,
      );
}

/// Small grey facts in a row that wraps: "#12 · by blue-fox · 3 comments".
class MetaRow extends StatelessWidget {
  const MetaRow({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
        style: context.text.bodySmall,
        child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: children),
      );
}

/// Number of comments with a speech-bubble icon.
class CommentCount extends StatelessWidget {
  const CommentCount(this.count, {super.key});
  final int count;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.chat_bubble_outline, size: 13, color: context.sis.muted),
        const SizedBox(width: 4),
        Text('$count', style: mono(context, size: 12, color: context.sis.muted)),
      ]);
}

/// A row of choices of which one is on (tabs and filters); scrolls sideways when it does not fit.
class ChoiceTabs<T> extends StatelessWidget {
  const ChoiceTabs({super.key, required this.items, required this.selected, required this.onSelected});
  final List<(T, String)> items;
  final T selected;
  final ValueChanged<T> onSelected;
  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(11), border: Border.all(color: c.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (value, label) in items)
            Semantics(
              selected: value == selected,
              button: true,
              child: Material(
                color: value == selected ? c.primarySoft : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: value == selected ? null : () => onSelected(value),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                    child: Text(label, style: context.text.labelLarge!.copyWith(color: value == selected ? c.primary : c.muted)),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// A card that opens something when [onTap] is given.
class TapCard extends StatelessWidget {
  const TapCard({super.key, this.onTap, required this.child, this.padding = const EdgeInsets.all(14)});
  final VoidCallback? onTap;
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Card(child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child))),
      );
}

/// Result of the automatic (AI) check of a question. Nothing is shown when the check was skipped (no AI key on
/// the server) or has no result.
class AiReviewBox extends StatelessWidget {
  const AiReviewBox({super.key, required this.status, required this.review});
  final String? status;
  final String? review;

  @override
  Widget build(BuildContext context) {
    if (status == 'RUNNING') {
      return PoolNote(
        child: Row(children: [
          const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          const Expanded(child: Text(PmAi.running)),
        ]),
      );
    }
    if (status == 'FAILED') return const PoolNote(tone: Tone.warning, child: Text(PmAi.failed));
    final r = status == 'DONE' ? parseAiReview(review) : null;
    if (r == null) return const SizedBox.shrink();
    final ok = r['verdict'] == 'OK';
    final issues = stringList(r['issues']);
    final duplicates = stringList(r['duplicate_of']).map((d) => '#$d').join(', ');
    final suggestion = r.str('english_suggestion');
    final small = context.text.bodySmall!.copyWith(color: context.sis.ink);
    return PoolNote(
      tone: ok ? Tone.success : Tone.warning,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: '${PmAi.title} ${ok ? PmAi.ok : PmAi.improve} ', style: const TextStyle(fontWeight: FontWeight.w600)),
          TextSpan(text: PmAi.disclaimer, style: context.text.bodySmall),
        ])),
        if (r['key_correct'] == 'no')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(PmAi.keyWrong, style: TextStyle(color: context.sis.danger, fontWeight: FontWeight.w600)),
          )
        else if (r['key_correct'] == 'unsure')
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(PmAi.keyUnsure, style: small)),
        for (final issue in issues)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.only(top: 7, right: 8, left: 2), child: _Dot()),
              Expanded(child: Text(issue)),
            ]),
          ),
        if (duplicates.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(PmAi.duplicate(duplicates), style: small)),
        if (suggestion.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: LeadText(PmAi.simpler, suggestion, style: small)),
      ]),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();
  @override
  Widget build(BuildContext context) =>
      Container(width: 5, height: 5, decoration: BoxDecoration(color: context.sis.muted, shape: BoxShape.circle));
}

enum OptionState { idle, picked, correct, wrong }

/// One answer option as a large card: the letter, the text, after the answer the reason. Tappable while choosing.
class OptionCard extends StatelessWidget {
  const OptionCard({super.key, required this.letter, required this.text, this.state = OptionState.idle, this.rationale, this.badges = const [], this.onTap, this.dense = false});
  final String letter;
  final String text;
  final OptionState state;
  final String? rationale;
  final List<Widget> badges;
  final VoidCallback? onTap;

  /// Smaller paddings for the instructor lists.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final (border, bg, letterBg, letterFg) = switch (state) {
      OptionState.idle => (c.line, c.surface, c.paper, c.ink),
      OptionState.picked => (c.primary, c.primarySoft, c.primary, c.surface),
      OptionState.correct => (c.success, c.successSoft, c.success, c.surface),
      OptionState.wrong => (c.danger, c.dangerSoft, c.danger, c.surface),
    };
    final size = dense ? 26.0 : 34.0;
    return Padding(
      padding: EdgeInsets.only(bottom: dense ? 6 : 10),
      child: Semantics(
        button: onTap != null,
        selected: state == OptionState.picked,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: border, width: state == OptionState.idle ? 1 : 1.8)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: dense ? 10 : 14, vertical: dense ? 8 : 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: letterBg, shape: BoxShape.circle, border: state == OptionState.idle ? Border.all(color: c.line) : null),
                  child: Text(letter, style: mono(context, size: dense ? 13 : 15, weight: FontWeight.w600, color: letterFg)),
                ),
                SizedBox(width: dense ? 10 : 14),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: dense ? 3 : 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(text, style: dense ? context.text.bodyMedium : context.text.bodyLarge),
                      if (badges.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 6, runSpacing: 4, children: badges)),
                      if (rationale != null && rationale!.isNotEmpty)
                        Padding(padding: const EdgeInsets.only(top: 6), child: Text(rationale!, style: context.text.bodySmall!.copyWith(fontSize: 13.5))),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A piece of a chapter text. Like the shared HtmlView, but built at once (so the screen can scroll to a section
/// right after it appears) and with in-page links ("#section") reported through [onAnchor].
class DocHtml extends StatelessWidget {
  const DocHtml(this.markdown, {super.key, this.onAnchor});
  final String markdown;
  final ValueChanged<String>? onAnchor;

  @override
  Widget build(BuildContext context) => HtmlWidget(
        markdownToHtml(markdown),
        baseUrl: Uri.parse('$apiBase/'),
        buildAsync: false,
        textStyle: context.text.bodyLarge,
        onTapUrl: (url) async {
          if (url.startsWith('#')) {
            var fragment = url.substring(1);
            try {
              fragment = Uri.decodeComponent(fragment);
            } catch (_) {
              // Not percent-encoded: use it as written.
            }
            onAnchor?.call(fragment);
            return true;
          }
          final uri = Uri.tryParse(url);
          if (uri == null || !(uri.isScheme('http') || uri.isScheme('https') || uri.isScheme('mailto'))) return true;
          await launchUrl(uri, mode: LaunchMode.externalApplication);
          return true;
        },
        customStylesBuilder: (el) => switch (el.localName) {
          'table' => {'border-collapse': 'collapse'},
          'td' || 'th' => {'border': '1px solid #c8ccc4', 'padding': '4px 8px'},
          'pre' || 'code' => {'font-family': 'PlexMono'},
          _ => null,
        },
      );
}

/// Discussion under a question, with "ask the AI helper" (only when the server has AI switched on). Other
/// students appear by nickname; the server sends real names to staff only.
class PoolThread extends StatefulWidget {
  const PoolThread({super.key, required this.questionId, required this.me});
  final int questionId;
  final PoolMe me;
  @override
  State<PoolThread> createState() => _PoolThreadState();
}

class _PoolThreadState extends State<PoolThread> {
  final _body = TextEditingController();
  List<Json> _comments = const [];
  bool _loaded = false;
  Json? _replyTo;

  /// '' | 'send' | 'ai'
  String _busy = '';
  String _error = '';

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
    _load().catchError((Object e) {
      if (mounted) setState(() => _error = errorText(e));
    });
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await poolApi.comments(widget.questionId);
    if (!mounted) return;
    setState(() {
      _comments = list;
      _loaded = true;
    });
  }

  Future<void> _send(bool askAi) async {
    if (_body.text.trim().isEmpty || _busy.isNotEmpty) return;
    setState(() {
      _busy = askAi ? 'ai' : 'send';
      _error = '';
    });
    try {
      await poolApi.comment(widget.questionId, _body.text, _replyTo?.intOrNull('id'), askAi: askAi);
      if (!mounted) return;
      _body.clear();
      _replyTo = null;
      await _load();
    } catch (e) {
      // "The AI helper is switched off", the daily limit and an AI that did not answer come as plain messages.
      // The comment itself may have been stored before the AI failed: show the thread as it is now.
      if (mounted) setState(() => _error = errorText(e));
      if (askAi) {
        try {
          await _load();
        } catch (_) {}
      }
    }
    if (mounted) setState(() => _busy = '');
  }

  Future<void> _hide(Json c) async {
    if (!await confirmDialog(context, title: PmThread.hideConfirm, confirmLabel: PmThread.hide, cancelLabel: PmReview.cancel, danger: true)) return;
    try {
      await poolApi.hideComment(widget.me.courseId, c.integer('id'));
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Widget _comment(Json c, {required bool reply}) {
    final s = context.sis;
    final ai = c.flag('is_ai');
    final realName = c.strOrNull('real_name');
    return Container(
      margin: EdgeInsets.only(left: reply ? 22 : 0, bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
      decoration: BoxDecoration(
        color: ai ? s.purpleSoft : s.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ai ? s.purple.withValues(alpha: 0.35) : s.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        MetaRow(children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (ai) Padding(padding: const EdgeInsets.only(right: 5), child: Icon(Icons.smart_toy_outlined, size: 15, color: s.purple)),
            Text(c.str('author'), style: context.text.labelMedium!.copyWith(color: ai ? s.purple : s.ink)),
          ]),
          if (realName != null && realName.isNotEmpty && !ai) Text('($realName)'),
          if (c.flag('wrote_question')) const Pill(PmThread.wrote, tone: Tone.info),
          if (c.flag('mine')) const Pill(PmThread.you),
          Text(fmtDateTime(c.date('created_at'))),
          _LinkButton(PmThread.reply, onTap: () => setState(() => _replyTo = c)),
          if (widget.me.staff) _LinkButton(PmThread.hide, onTap: () => _hide(c)),
        ]),
        const SizedBox(height: 4),
        if (ai) MarkdownView(c.str('body'), style: context.text.bodyMedium) else SelectableText(c.str('body'), style: context.text.bodyMedium),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final aiOn = widget.me.aiEnabled;
    final canSend = _busy.isEmpty && _body.text.trim().isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 24),
      Text(PmThread.title, style: context.text.titleLarge),
      const SizedBox(height: 4),
      Text(PmThread.intro, style: context.text.bodySmall),
      const SizedBox(height: 12),
      if (!_loaded && _error.isEmpty)
        const Padding(padding: EdgeInsets.all(12), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))))
      else if (_comments.isEmpty)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(PmThread.empty, style: context.text.bodyMedium!.copyWith(color: context.sis.muted))),
      for (final t in threadTree(_comments)) ...[
        _comment(t.root, reply: false),
        for (final r in t.replies) _comment(r, reply: true),
      ],
      const SizedBox(height: 4),
      SectionCard(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_replyTo != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: MetaRow(children: [
                Text('${PmThread.replyTo} ${_replyTo!.str('author')}'),
                _LinkButton(PmThread.cancel, onTap: () => setState(() => _replyTo = null)),
              ]),
            ),
          TextField(
            controller: _body,
            minLines: 3,
            maxLines: 8,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: PmThread.placeholder, counterText: ''),
          ),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Notice(_error, tone: Tone.danger)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton(
              onPressed: canSend ? () => _send(false) : null,
              child: _busy == 'send' ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text(PmThread.send),
            ),
            if (aiOn)
              OutlinedButton.icon(
                onPressed: canSend ? () => _send(true) : null,
                icon: _busy == 'ai'
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.smart_toy_outlined, size: 18),
                label: Text(_busy == 'ai' ? PmThread.thinking : PmThread.askAi),
              ),
          ]),
          if (aiOn) Padding(padding: const EdgeInsets.only(top: 8), child: Text(PmThread.aiNote, style: context.text.bodySmall)),
        ]),
      ),
    ]);
  }
}

class _LinkButton extends StatelessWidget {
  const _LinkButton(this.label, {required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Text(label, style: context.text.labelMedium!.copyWith(color: context.sis.primary)),
        ),
      );
}

/// A text link inside running text or a meta row.
class TextLink extends StatelessWidget {
  const TextLink(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => _LinkButton(label, onTap: onTap);
}

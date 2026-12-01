import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/html.dart';
import '../../ui/widgets.dart';
import 'detail_logic.dart';

Color levelColor(BuildContext context, RateLevel level) => switch (level) {
      RateLevel.danger => context.sis.danger,
      RateLevel.warning => context.sis.warning,
      RateLevel.success => context.sis.success,
      RateLevel.none => context.sis.muted,
    };

Tone levelTone(RateLevel level) => switch (level) {
      RateLevel.danger => Tone.danger,
      RateLevel.warning => Tone.warning,
      RateLevel.success => Tone.success,
      RateLevel.none => Tone.neutral,
    };

/// Thin horizontal bar filled to [percent] (0..100).
class MiniBar extends StatelessWidget {
  const MiniBar({super.key, required this.percent, required this.color, this.height = 10});
  final int percent;
  final Color color;
  final double height;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(
          height: height,
          child: Stack(children: [
            Positioned.fill(child: ColoredBox(color: context.sis.line)),
            FractionallySizedBox(widthFactor: percent.clamp(0, 100) / 100, child: ColoredBox(color: color, child: const SizedBox.expand())),
          ]),
        ),
      );
}

/// Success rate as a coloured bar with the percent next to it (<50% red, <75% amber, else green).
class RateBar extends StatelessWidget {
  const RateBar(this.rate, {super.key, this.width});
  final num? rate;
  final double? width;
  @override
  Widget build(BuildContext context) {
    final level = rateLevel(rate);
    final color = levelColor(context, level);
    final row = Row(mainAxisSize: width == null ? MainAxisSize.max : MainAxisSize.min, children: [
      Expanded(child: MiniBar(percent: barWidth(rate), color: color)),
      const SizedBox(width: 8),
      SizedBox(
        width: 44,
        child: Text(formatPercent(rate), textAlign: TextAlign.right, style: mono(context, size: 13, weight: FontWeight.w600, color: level == RateLevel.none ? context.sis.muted : color)),
      ),
    ]);
    return width == null ? row : SizedBox(width: width, child: row);
  }
}

/// Question / group text: the rich HTML when there is some, else the plain text with code blocks.
class QuestionContent extends StatelessWidget {
  const QuestionContent({super.key, this.html, this.text, this.style});
  final String? html;
  final String? text;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) =>
      hasRichContent(html) ? HtmlView(sanitizeHtml(html), style: style ?? context.text.bodyMedium) : PlainQuestionText(text, style: style ?? context.text.bodyMedium);
}

/// Inline images above this size are refused: they live inside the question row.
const maxImageBytes = 400000;

/// Rich-content field for questions and groups: the HTML source with a small formatting toolbar (wraps the selection
/// in tags, inserts lists, line breaks and images as data: URIs) and a live preview. What it reports is sanitized.
class HtmlEditorField extends StatefulWidget {
  const HtmlEditorField({super.key, required this.value, required this.onChanged, this.label = 'Zengin içerik'});
  final String value;
  final ValueChanged<String> onChanged;
  final String label;
  @override
  State<HtmlEditorField> createState() => _HtmlEditorFieldState();
}

class _HtmlEditorFieldState extends State<HtmlEditorField> {
  late final TextEditingController _c = TextEditingController(text: widget.value);
  final _focus = FocusNode();
  bool _preview = true;
  String? _notice;

  @override
  void didUpdateWidget(HtmlEditorField old) {
    super.didUpdateWidget(old);
    // A value set from outside (not an echo of our own change) replaces the text.
    if (widget.value != old.value && widget.value != sanitizeHtml(_c.text)) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _emit() {
    widget.onChanged(sanitizeHtml(_c.text));
    setState(() {});
  }

  TextSelection get _sel {
    final s = _c.selection;
    return s.isValid ? s : TextSelection.collapsed(offset: _c.text.length);
  }

  void _wrap(String open, String close) {
    final s = _sel;
    final t = _c.text;
    final inner = t.substring(s.start, s.end);
    _c.value = TextEditingValue(
      text: t.replaceRange(s.start, s.end, '$open$inner$close'),
      selection: inner.isEmpty ? TextSelection.collapsed(offset: s.start + open.length) : TextSelection(baseOffset: s.start + open.length, extentOffset: s.start + open.length + inner.length),
    );
    _focus.requestFocus();
    _emit();
  }

  void _insert(String html) {
    final s = _sel;
    _c.value = TextEditingValue(text: _c.text.replaceRange(s.start, s.end, html), selection: TextSelection.collapsed(offset: s.start + html.length));
    _focus.requestFocus();
    _emit();
  }

  void _list(String tag) {
    final s = _sel;
    final lines = _c.text.substring(s.start, s.end).split('\n').where((l) => l.trim().isNotEmpty).toList();
    final items = lines.isEmpty ? '  <li></li>\n' : lines.map((l) => '  <li>${l.trim()}</li>\n').join();
    _insert('<$tag>\n$items</$tag>\n');
  }

  void _code() {
    final s = _sel;
    final multi = _c.text.substring(s.start, s.end).contains('\n');
    multi ? _wrap('<pre><code>', '</code></pre>') : _wrap('<code>', '</code>');
  }

  void _clearFormat() {
    final s = _sel;
    if (s.isCollapsed) return;
    final plain = _c.text.substring(s.start, s.end).replaceAll(RegExp(r'</?(b|strong|i|em|u|code|pre|span|font|mark|s|sub|sup)\b[^>]*>', caseSensitive: false), '');
    _c.value = TextEditingValue(text: _c.text.replaceRange(s.start, s.end, plain), selection: TextSelection(baseOffset: s.start, extentOffset: s.start + plain.length));
    _emit();
  }

  Future<void> _image() async {
    setState(() => _notice = null);
    try {
      final picked = await FilePicker.pickFiles(type: FileType.image);
      if (picked.isEmpty || !mounted) return;
      final f = picked.first;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      if (bytes.length > maxImageBytes) {
        setState(() => _notice = 'Resim çok büyük (en fazla ${maxImageBytes ~/ 1000} KB). Küçültüp tekrar deneyin.');
        return;
      }
      final ext = f.name.contains('.') ? f.name.split('.').last.toLowerCase() : '';
      final mime = switch (ext) { 'jpg' || 'jpeg' => 'image/jpeg', 'gif' => 'image/gif', 'webp' => 'image/webp', 'svg' => 'image/svg+xml', _ => 'image/png' };
      _insert('<img src="data:$mime;base64,${base64Encode(bytes)}" alt="">');
    } catch (_) {
      if (mounted) setState(() => _notice = 'Resim okunamadı.');
    }
  }

  Widget _tool(IconData icon, String tip, VoidCallback onTap) => IconButton(
        tooltip: tip,
        icon: Icon(icon, size: 18),
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        onPressed: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final html = sanitizeHtml(_c.text);
    return DecoratedBox(
      decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(10), color: c.surface),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            _tool(Icons.format_bold, 'Kalın', () => _wrap('<b>', '</b>')),
            _tool(Icons.format_italic, 'İtalik', () => _wrap('<i>', '</i>')),
            _tool(Icons.format_underlined, 'Altı çizili', () => _wrap('<u>', '</u>')),
            _tool(Icons.code, 'Kod', _code),
            _tool(Icons.format_list_bulleted, 'Liste', () => _list('ul')),
            _tool(Icons.format_list_numbered, 'Numaralı liste', () => _list('ol')),
            _tool(Icons.keyboard_return, 'Satır sonu', () => _insert('<br>\n')),
            _tool(Icons.format_clear, 'Biçimi temizle', _clearFormat),
            _tool(Icons.image_outlined, 'Resim ekle (en fazla ${maxImageBytes ~/ 1000} KB)', _image),
            TextButton.icon(
              onPressed: () => setState(() => _preview = !_preview),
              icon: Icon(_preview ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 16),
              label: Text(_preview ? 'Önizlemeyi gizle' : 'Önizleme'),
            ),
          ]),
        ),
        Divider(height: 1, color: c.line),
        TextField(
          controller: _c,
          focusNode: _focus,
          minLines: 3,
          maxLines: 12,
          autocorrect: false,
          enableSuggestions: false,
          style: TextStyle(fontFamily: 'PlexMono', fontSize: 13, height: 1.4, color: c.ink),
          decoration: InputDecoration(
            hintText: 'HTML: <p>…</p>, <b>, <i>, <code>, <ul><li>, <table>, <img>',
            semanticCounterText: widget.label,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            contentPadding: const EdgeInsets.all(12),
          ),
          onChanged: (_) => _emit(),
        ),
        if (_notice != null) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: Text(_notice!, style: context.text.bodySmall!.copyWith(color: c.danger))),
        if (_preview && hasRichContent(html)) ...[
          Divider(height: 1, color: c.line),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('ÖNİZLEME', style: context.text.labelSmall),
              const SizedBox(height: 6),
              HtmlView(html, style: context.text.bodyMedium),
            ]),
          ),
        ],
      ]),
    );
  }
}

/// Tinted box with a coloured bar on its left edge: group stems, answer explanations.
class AccentBox extends StatelessWidget {
  const AccentBox({super.key, required this.child, this.margin = EdgeInsets.zero, this.padding = const EdgeInsets.all(10), this.barWidth = 4});
  final Widget child;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;
  final double barWidth;
  @override
  Widget build(BuildContext context) => Padding(
        padding: margin,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: DecoratedBox(
            decoration: BoxDecoration(color: context.sis.primarySoft, border: Border(left: BorderSide(color: context.sis.primary, width: barWidth))),
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

/// Small tinted label whose text wraps (topic names can be long), unlike the one-line status badge.
class TextPill extends StatelessWidget {
  const TextPill(this.label, {super.key, this.tone = Tone.danger});
  final String label;
  final Tone tone;
  @override
  Widget build(BuildContext context) {
    final (fg, bg) = toneColors(context, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: context.text.labelMedium!.copyWith(color: fg)),
    );
  }
}

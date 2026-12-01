import 'package:material_ui/material_ui.dart';

import '../../ui/widgets.dart';

/// Monospace text in a bordered box with a copy button. Long lines scroll sideways ([wrap] false) or wrap.
/// [copyText]: what is copied when it differs from what is shown.
class CodeBlock extends StatelessWidget {
  const CodeBlock(this.text, {super.key, this.wrap = false, this.copyText, this.copyMessage = 'Kopyalandı. / Copied.', this.tone = Tone.neutral});
  final String text;
  final bool wrap;
  final String? copyText;
  final String copyMessage;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final style = TextStyle(fontFamily: 'PlexMono', fontSize: 13, height: 1.45, color: c.ink);
    final content = SelectableText(text, style: style);
    final (fg, bg) = toneColors(context, tone);
    return Container(
      decoration: BoxDecoration(
        color: tone == Tone.neutral ? c.paper : bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: tone == Tone.neutral ? c.line : fg),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: wrap ? content : SingleChildScrollView(scrollDirection: Axis.horizontal, child: content),
          ),
        ),
        IconButton(
          tooltip: 'Kopyala / Copy',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.copy, size: 18),
          onPressed: () => copyToClipboard(context, copyText ?? text, message: copyMessage),
        ),
      ]),
    );
  }
}

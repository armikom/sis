import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import 'theme.dart';

/// Renders server-provided rich text (chapter texts, exam questions with figures, explanations).
/// Scripts never run (the HTML is turned into widgets); relative image URLs resolve against the server.
class HtmlView extends StatelessWidget {
  const HtmlView(this.html, {super.key, this.style});
  final String html;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => HtmlWidget(
        html,
        baseUrl: Uri.parse('$apiBase/'),
        textStyle: style ?? context.text.bodyLarge,
        onTapUrl: (url) async {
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

/// Plain text of an HTML fragment (list previews, search).
String htmlToText(String? html) {
  if (html == null || html.isEmpty) return '';
  return html
      .replaceAll(RegExp(r'<(br|/p|/div|/li|/h\d)\s*/?>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Heading ids as on GitHub, so "Contents" links inside a chapter text work (same as the web client's `slug`).
String slug(String text) => text.trim().toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}\s_-]', unicode: true), '').replaceAll(RegExp(r'\s'), '-');

/// Markdown (chapter texts, topic sections, AI explanations) → HTML for [HtmlView].
String markdownToHtml(String? text) {
  if (text == null || text.isEmpty) return '';
  return md.markdownToHtml(text, extensionSet: md.ExtensionSet.gitHubWeb);
}

/// Renders Markdown. Links to "#section" are reported through [onAnchor] (scroll there yourself).
class MarkdownView extends StatelessWidget {
  const MarkdownView(this.markdown, {super.key, this.style});
  final String markdown;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => HtmlView(markdownToHtml(markdown), style: style);
}

/// Removes what must never be stored from staff-written HTML: scripts, styles, forms, frames, event handlers and
/// javascript: URLs. Rendering never executes anything, this keeps the web client safe too (it sanitizes again).
String sanitizeHtml(String? html) {
  if (html == null || html.isEmpty) return '';
  return html
      .replaceAll(RegExp(r'<(script|style|iframe|object|embed|form|textarea|select|button)\b[\s\S]*?</\1\s*>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<(script|style|iframe|object|embed|form|input|button|textarea|select|link|meta)\b[^>]*>', caseSensitive: false), '')
      .replaceAll(RegExp(r'''\s+on[a-z]+\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)''', caseSensitive: false), '')
      .replaceAll(RegExp(r'''(href|src)\s*=\s*(["']?)\s*javascript:[^"'>\s]*\2''', caseSensitive: false), '');
}

/// True when the HTML has visible text, an image or a table (an editor left with only `<p><br></p>` is empty).
bool hasRichContent(String? html) {
  if (html == null || html.isEmpty) return false;
  return htmlToText(html).isNotEmpty || RegExp(r'<(img|table)\b', caseSensitive: false).hasMatch(html);
}

/// First [max] characters of the content as plain text, for compact summaries.
String richSummary(String? html, [int max = 160]) {
  final t = htmlToText(html);
  return t.length > max ? t.substring(0, max) : t;
}

/// Question text written as plain text: fenced code blocks (```) are shown in a monospace box, the rest as
/// written (line breaks kept, never interpreted as HTML).
class PlainQuestionText extends StatelessWidget {
  const PlainQuestionText(this.text, {super.key, this.style});
  final String? text;
  final TextStyle? style;

  /// (isCode, text) segments.
  static List<(bool, String)> segments(String? text) {
    if (text == null || text.isEmpty) return const [];
    final out = <(bool, String)>[];
    final re = RegExp(r'^```[^\n]*\n([\s\S]*?)^```[ \t]*$', multiLine: true);
    var last = 0;
    for (final m in re.allMatches(text)) {
      final before = text.substring(last, m.start).replaceFirst(RegExp(r'\n$'), '');
      if (before.trim().isNotEmpty) out.add((false, before));
      out.add((true, m.group(1)!.replaceFirst(RegExp(r'\n$'), '')));
      last = m.end;
    }
    final rest = text.substring(last).replaceFirst(RegExp(r'^\n'), '');
    if (rest.trim().isNotEmpty) out.add((false, rest));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final segs = segments(text);
    if (segs.isEmpty) return const SizedBox.shrink();
    final base = style ?? context.text.bodyLarge!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (code, t) in segs)
        if (code)
          Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: context.sis.paper, borderRadius: BorderRadius.circular(8), border: Border.all(color: context.sis.line)),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(t, style: TextStyle(fontFamily: 'PlexMono', fontSize: 13, height: 1.45, color: context.sis.ink)),
            ),
          )
        else
          Text(t, style: base),
    ]);
  }
}

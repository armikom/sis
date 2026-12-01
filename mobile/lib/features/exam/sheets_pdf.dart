/// The per-student exam printout as a PDF (one student per page run), with the bundled Plex fonts embedded so
/// Turkish characters print correctly.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'models.dart';
import 'sheets_logic.dart';

/// A piece of question content for the PDF: a run of text, a code block or an inline image.
class PdfBlock {
  const PdfBlock.text(String this.text)
      : code = false,
        image = null;
  const PdfBlock.code(String this.text)
      : code = true,
        image = null;
  const PdfBlock.image(Uint8List this.image)
      : code = false,
        text = null;
  final String? text;
  final bool code;
  final Uint8List? image;
}

String _entities(String s) => s
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// Readable text of an HTML fragment: block ends become line breaks, list items get a bullet, table cells a gap.
String htmlToPlain(String html) {
  final s = html
      .replaceAll(RegExp(r'<(script|style)\b[\s\S]*?</\1\s*>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'</(td|th)\s*>', caseSensitive: false), '   ')
      .replaceAll(RegExp(r'</(p|div|li|tr|h\d|pre|ul|ol|table|blockquote)\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '');
  return _entities(s).replaceAll(RegExp(r'[ \t]+\n'), '\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

final _imgRe = RegExp(r'''<img\b[^>]*?\bsrc\s*=\s*["']data:image/(png|jpe?g|gif|webp);base64,([^"']+)["'][^>]*>''', caseSensitive: false);
final _fenceRe = RegExp(r'^```[^\n]*\n([\s\S]*?)^```[ \t]*$', multiLine: true);

/// Content blocks of a question or group: rich HTML (text and its data: images) when present, else the plain text
/// with fenced code blocks. The PDF shows rich content as text; tables and inline formatting are flattened.
List<PdfBlock> contentBlocks(String? html, String? text) {
  final out = <PdfBlock>[];
  final rich = (html ?? '').trim();
  if (rich.isNotEmpty && (htmlToPlain(rich).isNotEmpty || _imgRe.hasMatch(rich))) {
    var last = 0;
    void addText(String part) {
      final t = htmlToPlain(part);
      if (t.isNotEmpty) out.add(PdfBlock.text(t));
    }

    for (final m in _imgRe.allMatches(rich)) {
      addText(rich.substring(last, m.start));
      try {
        out.add(PdfBlock.image(base64Decode(m[2]!.replaceAll(RegExp(r'\s'), ''))));
      } catch (_) {
        // an unreadable image is left out
      }
      last = m.end;
    }
    addText(rich.substring(last));
    return out;
  }
  final plain = text ?? '';
  if (plain.trim().isEmpty) return out;
  var last = 0;
  for (final m in _fenceRe.allMatches(plain)) {
    final before = plain.substring(last, m.start).replaceFirst(RegExp(r'\n$'), '');
    if (before.trim().isNotEmpty) out.add(PdfBlock.text(before));
    out.add(PdfBlock.code(m[1]!.replaceFirst(RegExp(r'\n$'), '')));
    last = m.end;
  }
  final rest = plain.substring(last).replaceFirst(RegExp(r'^\n'), '');
  if (rest.trim().isNotEmpty) out.add(PdfBlock.text(rest));
  return out;
}

const _ink = PdfColor.fromInt(0xFF101A2B);
const _muted = PdfColor.fromInt(0xFF5B6472);
const _line = PdfColor.fromInt(0xFFC8CCC4);
const _green = PdfColor.fromInt(0xFF1B7A43);
const _red = PdfColor.fromInt(0xFFB3261E);
const _amber = PdfColor.fromInt(0xFF8A5A00);
const _blue = PdfColor.fromInt(0xFF1F4FA3);
const _soft = PdfColor.fromInt(0xFFF1F3EE);

PdfColor _statusColor(ItemStatus s) => switch (s) {
      ItemStatus.right => _green,
      ItemStatus.wrong => _red,
      ItemStatus.partial => _amber,
      ItemStatus.blank || ItemStatus.ungraded => _blue,
    };

/// Builds the printout. Every widget handed to the page is small or splittable, so long questions flow over pages.
Future<Uint8List> buildSheetsPdf(
  Exam exam,
  List<StudentSheet> sheets, {
  bool showOptions = true,
  bool showExplanation = false,
  bool onlyWrong = false,
  PdfPageFormat format = PdfPageFormat.a4,
}) async {
  // One after the other: Future.wait mishandles the synchronous futures an asset bundle may return.
  Future<pw.Font> font(String name) async => pw.Font.ttf(await rootBundle.load('assets/fonts/$name.ttf'));
  final regular = await font('PlexSans-Regular');
  final bold = await font('PlexSans-SemiBold');
  final monoFont = await font('PlexMono-Regular');
  final doc = pw.Document(
    title: '${exam.courseCode} ${exam.title} — öğrenci dökümleri',
    theme: pw.ThemeData.withFont(base: regular, bold: bold, italic: regular, boldItalic: bold),
  );

  final body = pw.TextStyle(fontSize: 10, color: _ink, lineSpacing: 1.5);
  final small = pw.TextStyle(fontSize: 8.5, color: _muted);
  final strong = pw.TextStyle(fontSize: 10, color: _ink, fontWeight: pw.FontWeight.bold);

  List<pw.Widget> blocks(List<PdfBlock> list, {double indent = 0}) => <pw.Widget>[
        for (final b in list)
          if (b.image != null)
            pw.Padding(
              padding: pw.EdgeInsets.only(left: indent, top: 3, bottom: 3),
              child: pw.Row(children: [pw.ConstrainedBox(constraints: const pw.BoxConstraints(maxHeight: 220, maxWidth: 380), child: pw.Image(pw.MemoryImage(b.image!)))]),
            )
          else ...[
            // Text goes to the page directly (not wrapped), so a long passage can continue on the next page.
            pw.SizedBox(height: b.code ? 3 : 1.5),
            pw.Text(b.text!, overflow: pw.TextOverflow.span, style: b.code ? pw.TextStyle(font: monoFont, fontSize: 8.5, color: _ink, lineSpacing: 1.2) : body),
            pw.SizedBox(height: b.code ? 3 : 1.5),
          ],
      ];

  pw.Widget chip(String text, PdfColor color) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: color, width: 0.7), borderRadius: pw.BorderRadius.circular(3)),
        child: pw.Text(text, style: pw.TextStyle(fontSize: 8.5, color: color, fontWeight: pw.FontWeight.bold)),
      );

  for (final s in sheets) {
    final items = visibleItems(s, onlyWrong: onlyWrong);
    final content = <pw.Widget>[
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('${exam.courseCode} — ${exam.courseName}', style: small),
            pw.Text('${exam.title}${exam.examDate != null ? ' · ${formatExamDate(exam.examDate)}' : ''}', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: _ink)),
          ]),
        ),
        pw.SizedBox(width: 12),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.RichText(
            text: pw.TextSpan(children: [
              pw.TextSpan(text: s.studentNo, style: pw.TextStyle(font: monoFont, fontSize: 10, color: _ink, fontWeight: pw.FontWeight.bold)),
              pw.TextSpan(text: '  ${s.fullName}', style: body),
              if ((s.form ?? '').isNotEmpty) pw.TextSpan(text: ' · Form ${s.form}', style: small),
            ]),
          ),
          pw.RichText(
            text: pw.TextSpan(children: [
              pw.TextSpan(text: formatNumber(s.total), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: _ink)),
              pw.TextSpan(text: ' / ${formatNumber(s.max)}', style: body),
              if (s.percent != null) pw.TextSpan(text: '  (${formatPercent(s.percent)})', style: small),
            ]),
          ),
          if (s.correct + s.wrong + s.blank > 0) pw.Text('Doğru ${s.correct} · Yanlış ${s.wrong} · Boş ${s.blank}', style: small),
        ]),
      ]),
      pw.Padding(padding: const pw.EdgeInsets.only(top: 6, bottom: 4), child: pw.Divider(color: _ink, thickness: 1, height: 1)),
      if (items.isEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 8), child: pw.Text(onlyWrong ? 'Yanlış ya da boş soru yok.' : 'Bu sınavda soru yok.', style: small)),
    ];

    for (final it in items) {
      final q = it.question;
      final g = it.groupHead;
      final indent = q.groupId != null ? 12.0 : 0.0;
      if (g != null) {
        content.add(pw.Container(
          margin: const pw.EdgeInsets.only(top: 8),
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          color: _soft,
          child: pw.Row(children: [pw.Text('${g.label}. ', style: strong), pw.Text('Soru grubu', style: small)]),
        ));
        content.addAll(blocks(contentBlocks(g.html, g.text), indent: 6));
      }
      content.add(pw.Padding(
        padding: pw.EdgeInsets.only(left: indent, top: 8, bottom: 2),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
          pw.Text('${it.label}.', style: strong),
          pw.SizedBox(width: 6),
          chip(itemStatusText[it.status]!, _statusColor(it.status)),
          pw.Spacer(),
          pw.Text('Puan: ${it.points == null ? '—' : formatNumber(it.points)} / ${formatNumber(q.maxPoints)}', style: pw.TextStyle(fontSize: 9, color: _ink)),
        ]),
      ));
      content.addAll(blocks(contentBlocks(q.html, q.text), indent: indent));
      if (q.isChoice) {
        if (showOptions && it.options.any((o) => o.text != null)) {
          for (final o in it.options) {
            content.add(pw.Padding(
              padding: pw.EdgeInsets.only(left: indent + 8, top: 1.5),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.SizedBox(width: 16, child: pw.Text(o.letter, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: o.correct ? _green : (o.mine ? _red : _ink)))),
                pw.Expanded(child: pw.Text(o.text ?? '', style: body)),
                if (o.correct) pw.Padding(padding: const pw.EdgeInsets.only(left: 6), child: pw.Text('doğru', style: pw.TextStyle(fontSize: 8.5, color: _green, fontWeight: pw.FontWeight.bold))),
                if (o.mine) pw.Padding(padding: const pw.EdgeInsets.only(left: 6), child: pw.Text('verilen', style: pw.TextStyle(fontSize: 8.5, color: _blue, fontWeight: pw.FontWeight.bold))),
              ]),
            ));
          }
        }
        final bad = it.status == ItemStatus.wrong || it.status == ItemStatus.blank;
        content.add(pw.Padding(
          padding: pw.EdgeInsets.only(left: indent, top: 4),
          child: pw.Row(children: [
            chip('Verilen cevap: ${it.answer ?? 'Boş'}', it.status == ItemStatus.right ? _green : (bad ? _red : _muted)),
            if ((q.correctChoice ?? '').isNotEmpty) ...[pw.SizedBox(width: 6), chip('Doğru cevap: ${q.correctChoice}', _green)],
          ]),
        ));
      } else if (q.type == 'OPEN') {
        content.add(pw.Padding(padding: pw.EdgeInsets.only(left: indent, top: 4), child: pw.Text('Cevap:', style: small)));
        content.add(pw.Text(it.answer ?? '—', overflow: pw.TextOverflow.span, style: body));
      }
      final expl = (q.explanation ?? '').trim();
      if (showExplanation && expl.isNotEmpty) {
        content.add(pw.Padding(padding: pw.EdgeInsets.only(left: indent, top: 4), child: pw.Text('Açıklama:', style: pw.TextStyle(fontSize: 8.5, color: _blue, fontWeight: pw.FontWeight.bold))));
        content.add(pw.Text(expl, overflow: pw.TextOverflow.span, style: pw.TextStyle(fontSize: 9.5, color: _ink, lineSpacing: 1.5)));
      }
      content.add(pw.Padding(padding: const pw.EdgeInsets.only(top: 6), child: pw.Divider(color: _line, thickness: 0.5, height: 0.5)));
    }

    doc.addPage(pw.MultiPage(
      pageFormat: format,
      margin: const pw.EdgeInsets.symmetric(horizontal: 34, vertical: 40),
      maxPages: 200,
      footer: (context) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('${s.studentNo} · ${exam.courseCode} · ${exam.title}', style: small),
        pw.Text('${context.pageNumber} / ${context.pagesCount}', style: small),
      ]),
      build: (_) => content,
    ));
  }
  return doc.save();
}

import '../../core/pdf_out.dart';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/api.dart' show Json;
import '../../core/json.dart';
import '../../ui/html.dart';
import '../../ui/widgets.dart' show fmtNum;
import 'my_course_page.dart' show formatDay;
import 'my_result_logic.dart';

/// "Yazdır / PDF" of the exam review: the score with the class figures, then the questions as listed on screen (the
/// "only missed" filter and the order apply) with my answer, the key, option texts, the rationales of the key and of
/// my choice, and the explanation. Class bars and the topic list stay on screen, as on the web client's print-out.
/// Rich (HTML) question content is printed as its plain text.
Future<void> printResult({
  required Json result,
  required List<ResultQuestion> questions,
  required bool showGroupHeads,
  required String courseCode,
  required String student,
}) async {
  final bytes = await buildResultPdf(result: result, questions: questions, showGroupHeads: showGroupHeads, courseCode: courseCode, student: student);
  await printPdf(bytes, 'sinav-degerlendirmesi');
}

Future<Uint8List> buildResultPdf({
  required Json result,
  required List<ResultQuestion> questions,
  required bool showGroupHeads,
  required String courseCode,
  required String student,
}) async {
  Future<pw.Font> font(String name) async => pw.Font.ttf(await rootBundle.load('assets/fonts/$name.ttf'));
  final regular = await font('PlexSans-Regular');
  final bold = await font('PlexSans-SemiBold');
  final monoFont = await font('PlexMono-Regular');

  const ink = PdfColor.fromInt(0xFF1B1F2A);
  const muted = PdfColor.fromInt(0xFF5E6675);
  const line = PdfColor.fromInt(0xFFBBBBBB);
  const green = PdfColor.fromInt(0xFF1E7A46);
  const red = PdfColor.fromInt(0xFFB3261E);
  const amber = PdfColor.fromInt(0xFF8A5A00);

  final base = pw.TextStyle(font: regular, fontBold: bold, fontSize: 10, color: ink, lineSpacing: 1.5);
  final small = base.copyWith(fontSize: 8.5, color: muted);
  final strong = base.copyWith(fontWeight: pw.FontWeight.bold);
  final code = pw.TextStyle(font: monoFont, fontSize: 9, color: ink);

  final day = formatDay(result.strOrNull('examDate'));
  final stats = jsonObject(result, 'stats');
  final max = result.numOrNull('maxPoints');

  pw.Widget indent(pw.Widget child, double left) => left == 0 ? child : pw.Padding(padding: pw.EdgeInsets.only(left: left), child: child);

  /// Plain text with fenced code blocks, or the text of the rich content.
  List<pw.Widget> content(String? html, String? text, double left) {
    if (hasRichContent(html)) {
      final figure = RegExp(r'<(img|table)\b', caseSensitive: false).hasMatch(html!);
      final plain = htmlToText(html);
      return [
        if (plain.isNotEmpty) indent(pw.Text(plain, style: base), left),
        if (figure) indent(pw.Text('[Şekil / tablo içerir: uygulamada görüntüleyin.]', style: small), left),
      ];
    }
    return [
      for (final (isCode, t) in PlainQuestionText.segments(text))
        indent(
          isCode
              ? pw.Container(
                  width: double.infinity,
                  margin: const pw.EdgeInsets.symmetric(vertical: 3),
                  padding: const pw.EdgeInsets.all(6),
                  decoration: pw.BoxDecoration(border: pw.Border.all(color: line, width: 0.5)),
                  child: pw.Text(t, style: code),
                )
              : pw.Text(t, style: base),
          left,
        ),
    ];
  }

  final body = <pw.Widget>[
    pw.Text('Sınav değerlendirmesi', style: strong.copyWith(fontSize: 16)),
    pw.Text(['$courseCode ${result.str('title')}'.trim(), if (day.isNotEmpty) day].join(' · '), style: strong),
    if (student.isNotEmpty) pw.Text(student, style: small),
    pw.SizedBox(height: 8),
    pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(border: pw.Border.all(color: line, width: 0.6)),
      child: pw.Row(children: [
        pw.Expanded(child: pw.Text('Puanınız: ${fmtNum(result.numOrNull('points'))} / ${fmtNum(max)}', style: strong.copyWith(fontSize: 12))),
        if (stats != null) ...[
          pw.Text('Sınıf ortalaması: ${fmtNum(stats.numOrNull('average'))} (${stats.integer('participants')} öğrenci)', style: base),
          pw.SizedBox(width: 14),
          pw.Text('Ortanca: ${fmtNum(stats.numOrNull('median'))}', style: base),
        ],
      ]),
    ),
    pw.SizedBox(height: 10),
    pw.Text('Sorular', style: strong.copyWith(fontSize: 12)),
    if (questions.isEmpty) pw.Text('Gösterilecek soru yok.', style: small),
  ];

  for (final q in questions) {
    final g = showGroupHeads ? q.groupHead : null;
    if (g != null) {
      body
        ..add(pw.SizedBox(height: 8))
        ..add(pw.Text('Soru ${g.str('label')} · Soru grubu', style: strong))
        ..addAll(content(g.strOrNull('html'), g.strOrNull('text'), 0));
    }
    final left = q.groupId != null ? 14.0 : 0.0;
    final (statusText, statusColor) = switch (q.status) {
      QuestionStatus.right => ('Doğru', green),
      QuestionStatus.wrong => ('Yanlış', red),
      QuestionStatus.partial => ('Kısmi', amber),
      QuestionStatus.none => ('', muted),
    };
    final mine = (q.myAnswer ?? '').trim();
    final key = q.correctChoice ?? '';
    final isChoice = q.type == 'CHOICE';
    body
      ..add(pw.SizedBox(height: 8))
      ..add(indent(pw.Divider(color: line, thickness: 0.5, height: 6), left))
      ..add(indent(
        pw.Row(children: [
          pw.Text('Soru ${q.printed}', style: strong),
          if (statusText.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(left: 8), child: pw.Text(statusText, style: strong.copyWith(color: statusColor))),
          pw.Spacer(),
          pw.Text('Puan: ${q.points == null ? '—' : fmtNum(q.points)} / ${fmtNum(q.maxPoints)}', style: base),
        ]),
        left,
      ))
      ..addAll(content(q.html, q.text, left));

    if (q.optionRows.isNotEmpty) {
      for (final o in q.optionRows) {
        final marks = [if (o.correct) 'Doğru cevap', if (o.mine) 'Sizin cevabınız'];
        final color = o.correct ? green : (o.mine ? red : ink);
        body.add(indent(
          pw.RichText(
            text: pw.TextSpan(children: [
              pw.TextSpan(text: '${o.letter})  ', style: strong.copyWith(color: color)),
              if (o.text != null) pw.TextSpan(text: o.text, style: base),
              if (marks.isNotEmpty) pw.TextSpan(text: '${o.text != null ? '   ' : ''}[${marks.join(', ')}]', style: strong.copyWith(fontSize: 8.5, color: color)),
            ]),
          ),
          left + 8,
        ));
        if (o.rationale != null && (o.correct || o.mine)) body.add(indent(pw.Text(o.rationale!, style: small), left + 24));
      }
      if (mine.isEmpty && isChoice) body.add(indent(pw.Text('Cevabınız: Boş', style: small), left + 8));
    } else if (isChoice || key.isNotEmpty) {
      body.add(indent(
        pw.RichText(
          text: pw.TextSpan(children: [
            pw.TextSpan(text: 'Cevabınız: ', style: base),
            pw.TextSpan(text: mine.isEmpty ? 'Boş' : mine, style: strong.copyWith(color: q.correct == true ? green : (q.correct == false ? red : ink))),
            if (key.isNotEmpty) ...[
              pw.TextSpan(text: '     Doğru cevap: ', style: base),
              pw.TextSpan(text: key, style: strong.copyWith(color: green)),
            ],
          ]),
        ),
        left + 8,
      ));
    } else if (mine.isNotEmpty) {
      body
        ..add(indent(pw.Text('Cevabınız:', style: small), left + 8))
        ..add(indent(pw.Text(q.myAnswer!, style: base), left + 8));
    }

    final explanation = (q.explanation ?? '').trim();
    if (explanation.isNotEmpty) {
      body
        ..add(pw.SizedBox(height: 3))
        ..add(indent(pw.Text('Cevap açıklaması', style: strong.copyWith(fontSize: 9)), left + 8))
        ..add(indent(pw.Text(q.explanation!, style: base.copyWith(fontSize: 9.5)), left + 8));
    }
  }

  final doc = pw.Document(theme: pw.ThemeData.withFont(base: regular, bold: bold), title: 'Sınav değerlendirmesi');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.symmetric(horizontal: 12 * PdfPageFormat.mm, vertical: 14 * PdfPageFormat.mm),
    footer: (context) => pw.Align(alignment: pw.Alignment.centerRight, child: pw.Text('${context.pageNumber} / ${context.pagesCount}', style: small)),
    build: (context) => body,
  ));
  return doc.save();
}

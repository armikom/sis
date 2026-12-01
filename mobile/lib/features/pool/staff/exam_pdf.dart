import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/api.dart' show Json;
import '../../../core/json.dart';
import '../pool_messages.dart';
import '../pool_util.dart';

/// What the print view shows: one exam form or its answer key (GET …/exams/{id}/forms/{form}).
class ExamSheet {
  ExamSheet({required Json form, required this.showKey, this.courseLine = ''})
      : title = form.str('title'),
        form = form.str('form'),
        questions = form.list('questions');
  final String title;

  /// "A", "B"…
  final String form;
  final List<Json> questions;
  final bool showKey;

  /// "CODE Name · term" under the title ("" when unknown).
  final String courseLine;

  String get heading => showKey ? '$title — ${PmPrint.keyTitle} $form' : title;
  String get documentTitle => '$title - ${showKey ? 'Key' : 'Form'} $form';
  String get fileName => '${documentTitle.replaceAll(RegExp(r'[^\p{L}\p{N} ._-]', unicode: true), '').trim().replaceAll(RegExp(r'[\s-]+'), '-')}.pdf';
}

/// Columns of the answer-key grid.
const keyColumns = 5;

/// The exam form (or key) as an A4 PDF, same content and order as the web client's print view. The bundled Plex
/// fonts are embedded so Turkish characters print.
Future<Uint8List> buildExamPdf(ExamSheet sheet) async {
  Future<pw.Font> font(String name) async => pw.Font.ttf(await rootBundle.load('assets/fonts/$name.ttf'));
  final regular = await font('PlexSans-Regular');
  final bold = await font('PlexSans-Bold');
  final mono = await font('PlexMono-Regular');

  final doc = pw.Document(
    title: sheet.documentTitle,
    theme: pw.ThemeData.withFont(base: regular, bold: bold, italic: regular, boldItalic: bold, fontFallback: [mono]),
  );
  const ink = PdfColors.black;
  final h1 = pw.TextStyle(font: bold, fontSize: 16);
  const body = pw.TextStyle(fontSize: 10.5, lineSpacing: 2);

  pw.Widget line(double width) =>
      pw.Container(width: width, height: 12, margin: const pw.EdgeInsets.only(left: 4, right: 12), decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.7))));

  pw.Widget head(List<pw.Widget> children) => pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 8),
        margin: const pw.EdgeInsets.only(bottom: 14),
        decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 1.6, color: ink))),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: children),
      );

  final content = <pw.Widget>[];
  if (sheet.showKey) {
    content.add(head([
      pw.Text(sheet.heading, style: h1),
      pw.SizedBox(height: 4),
      pw.Text(PmPrint.keyNote, style: body),
    ]));
    final rows = <pw.TableRow>[];
    for (var i = 0; i < sheet.questions.length; i += keyColumns) {
      rows.add(pw.TableRow(children: [
        for (var j = i; j < i + keyColumns; j++)
          j >= sheet.questions.length
              ? pw.SizedBox()
              : pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 3),
                  child: pw.RichText(
                    text: pw.TextSpan(style: const pw.TextStyle(fontSize: 12), children: [
                      pw.TextSpan(text: '${sheet.questions[j].integer('number')}. ', style: pw.TextStyle(font: bold)),
                      pw.TextSpan(text: '${sheet.questions[j].str('correct')} '),
                      pw.TextSpan(text: '(#${sheet.questions[j].integer('question_id')})', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                    ]),
                  ),
                ),
      ]));
    }
    content.add(pw.Table(columnWidths: {for (var i = 0; i < keyColumns; i++) i: const pw.FlexColumnWidth()}, children: rows));
  } else {
    content.add(head([
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: pw.Text(sheet.title, style: h1)),
        pw.SizedBox(width: 12),
        pw.Text('Form ${sheet.form}', style: h1),
      ]),
      if (sheet.courseLine.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 3), child: pw.Text(sheet.courseLine, style: body)),
      pw.SizedBox(height: 12),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Text(PmPrint.name, style: body),
        line(170),
        pw.Text(PmPrint.studentNo, style: body),
        line(90),
        pw.Text(PmPrint.signature, style: body),
        line(80),
      ]),
      pw.SizedBox(height: 8),
      pw.Text(PmPrint.intro(sheet.questions.length), style: body),
    ]));
    for (final q in sheet.questions) {
      final options = q.strings('options');
      // One block per question: a question never breaks over two pages.
      content.add(pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 13),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.RichText(
            text: pw.TextSpan(style: body, children: [
              pw.TextSpan(text: '${q.integer('number')}. ', style: pw.TextStyle(font: bold)),
              pw.TextSpan(text: q.str('stem')),
            ]),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.only(left: 18, top: 4),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              for (var i = 0; i < options.length; i++)
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 1.5), child: pw.Text('${i < letters.length ? letters[i] : '${i + 1}'}) ${options[i]}', style: body)),
            ]),
          ),
        ]),
      ));
    }
  }

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(46, 42, 46, 46),
    footer: (context) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('${sheet.showKey ? 'Key' : 'Form'} ${sheet.form} · ${context.pageNumber}/${context.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
    ),
    build: (context) => content,
  ));
  return doc.save();
}

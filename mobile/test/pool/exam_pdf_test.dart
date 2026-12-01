import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/pool/staff/exam_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final form = {
    'title': 'TEST 101 Ara sınav — çalışma',
    'form': 'B',
    'questions': [
      for (var i = 1; i <= 23; i++)
        {
          'number': i, 'question_id': 100 + i, 'chapter_number': 1,
          'stem': 'Soru $i: aşağıdakilerden hangisi doğrudur? (ğüşiöçı İĞÜŞÖÇ)\nsecond line',
          'options': ['birinci seçenek', 'ikinci seçenek', 'üçüncü seçenek', 'dördüncü seçenek'],
          'correct': 'C',
        },
    ],
  };

  test('names the sheet and its file', () {
    final sheet = ExamSheet(form: form, showKey: false, courseLine: 'TEST 101 QA · 2026-FALL');
    expect(sheet.documentTitle, 'TEST 101 Ara sınav — çalışma - Form B');
    expect(sheet.fileName, 'TEST-101-Ara-sınav-çalışma-Form-B.pdf');
    final key = ExamSheet(form: form, showKey: true);
    expect(key.heading, 'TEST 101 Ara sınav — çalışma — Answer key, Form B');
    expect(key.documentTitle, endsWith('Key B'));
  });

  test('builds the form and the key as PDF with the bundled fonts', () async {
    for (final showKey in [false, true]) {
      final bytes = await buildExamPdf(ExamSheet(form: form, showKey: showKey, courseLine: 'TEST 101 QA · 2026-FALL'));
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
      expect(bytes.length, greaterThan(10000));
    }
  });
}

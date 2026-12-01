import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/exam/models.dart';
import 'package:sis_mobile/features/exam/sheets_logic.dart';
import 'package:sis_mobile/features/exam/sheets_pdf.dart';

// 1x1 transparent PNG
const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rich content becomes text and images', () {
    final blocks = contentBlocks('<p>Önce <b>metin</b></p><ul><li>bir</li><li>iki &amp; üç</li></ul><img alt="" src="data:image/png;base64,$_png"><p>sonra</p>', 'ignored');
    expect(blocks.map((b) => b.image != null ? 'img' : b.text), ['Önce metin\n• bir\n• iki & üç', 'img', 'sonra']);
    expect(blocks[1].image, base64Decode(_png));
  });

  test('plain text keeps fenced code as its own block', () {
    final blocks = contentBlocks(null, 'Soru\n```\nint x = 1;\n```\nNe yazar?');
    expect(blocks.map((b) => (b.code, b.text)), [(false, 'Soru'), (true, 'int x = 1;'), (false, 'Ne yazar?')]);
    expect(contentBlocks('<p><br></p>', '  '), isEmpty);
  });

  test('builds a PDF with Turkish text, groups, options and a long question', () async {
    final exam = Exam(
      id: 1, courseCode: 'TST101', courseName: 'Örnek Ders', title: 'Vize — çğıöşü ÇĞİÖŞÜ', examDate: '2026-03-14', totalPoints: 20,
      groups: const [ExamGroup(id: 9, label: '2', text: 'Ortak kök', questionIds: [2, 3])],
      questions: [
        const ExamQuestion(id: 1, position: 1, label: '1', type: 'CHOICE', maxPoints: 4, choiceLabels: 'ABCD', correctChoice: 'B', html: '<p>Şekle göre</p><img src="data:image/png;base64,$_png">',
            options: [ExamOption(letter: 'A', text: 'bir'), ExamOption(letter: 'B', text: 'iki')], explanation: 'Çünkü öyle.'),
        const ExamQuestion(id: 2, position: 2, label: '2a', groupId: 9, type: 'CHOICE', maxPoints: 2, choiceLabels: 'DY', correctChoice: 'D', text: 'Doğru mu?'),
        const ExamQuestion(id: 3, position: 3, label: '2b', groupId: 9, type: 'CHOICE', maxPoints: 2, choiceLabels: 'DY'),
        ExamQuestion(id: 4, position: 4, label: '3', type: 'OPEN', maxPoints: 12, text: List.filled(400, 'Uzun bir soru metni satırı, sayfaya sığmayacak kadar.').join('\n')),
      ],
    );
    ExamResult r(String no, List<ExamAnswer> a, double total) => ExamResult(studentNo: no, fullName: 'Öğrenci $no', totalPoints: total, answers: a);
    final sheets = buildSheets(exam, [
      r('1002', const [ExamAnswer(questionId: 1, answer: 'A', points: 0), ExamAnswer(questionId: 4, answer: 'serbest cevap', points: 6)], 6),
      r('1001', const [ExamAnswer(questionId: 1, answer: 'B', points: 4), ExamAnswer(questionId: 2, answer: 'D', points: 2)], 6),
    ], const []);
    final all = await buildSheetsPdf(exam, sheets, showExplanation: true);
    expect(utf8.decode(all.sublist(0, 5)), '%PDF-');
    final wrongOnly = await buildSheetsPdf(exam, sheets, onlyWrong: true, showOptions: false);
    expect(wrongOnly.length, lessThan(all.length));
    expect(await buildSheetsPdf(exam, const []), isNotEmpty);
  });
}

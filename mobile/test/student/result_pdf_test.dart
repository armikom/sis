import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sis_mobile/features/student/my_result_logic.dart';
import 'package:sis_mobile/features/student/result_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => initializeDateFormatting('tr_TR'));

  test('builds the printable review with groups, options, code blocks and rich content', () async {
    final result = <String, dynamic>{
      'examId': 1, 'title': 'Örnek sınav', 'examDate': '2026-03-14', 'points': 6.5, 'maxPoints': 14,
      'stats': {'participants': 30, 'average': 8.25, 'median': 8, 'maxPoints': 14},
      'groups': [
        {'id': 5, 'position': 2, 'label': '2', 'text': 'Ortak metin\n```\nint x = 1;\n```', 'html': null},
      ],
      'questions': [
        {
          'position': 1, 'label': '1', 'type': 'CHOICE', 'text': 'İlk soru', 'myAnswer': 'B', 'correctChoice': 'C', 'correct': false,
          'points': 0, 'maxPoints': 4, 'explanation': 'Çünkü öyle.',
          'options': [
            {'letter': 'A', 'text': 'bir', 'rationale': null},
            {'letter': 'B', 'text': 'iki', 'rationale': 'değil'},
            {'letter': 'C', 'text': 'üç', 'rationale': 'evet'},
          ],
        },
        {'position': 2, 'label': '2a', 'type': 'OPEN', 'html': '<p>Şekle bakın <img src="x.png"></p>', 'myAnswer': 'uzun cevap', 'points': 2.5, 'maxPoints': 5, 'groupId': 5},
        {'position': 3, 'label': '2b', 'type': 'CHOICE', 'text': 'Son', 'myAnswer': null, 'correctChoice': 'D', 'points': 4, 'maxPoints': 5, 'groupId': 5},
      ],
    };
    final view = resultView(result);
    final bytes = await buildResultPdf(result: result, questions: view.questions, showGroupHeads: true, courseCode: 'TEST 101', student: '0000 · Örnek Öğrenci');
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(2000));
    final empty = await buildResultPdf(result: result, questions: const [], showGroupHeads: false, courseCode: '', student: '');
    expect(String.fromCharCodes(empty.take(5)), '%PDF-');
  });
}

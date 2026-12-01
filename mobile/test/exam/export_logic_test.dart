import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/exam/export_logic.dart';
import 'package:sis_mobile/features/exam/models.dart';

const questions = [
  ExamQuestion(id: 11, position: 1, type: 'CHOICE', maxPoints: 20, choiceCount: 4, correctChoice: 'B'),
  ExamQuestion(id: 12, position: 2, type: 'CHOICE', maxPoints: 20, choiceCount: 4, correctChoice: 'C'),
  ExamQuestion(id: 13, position: 3, type: 'FREE', maxPoints: 10),
];
const exam = Exam(id: 3, courseId: 1, courseCode: 'MAT101', courseName: 'Matematik', title: 'Vize Sınavı', totalPoints: 50, resultCount: 2, questions: questions);

ExamResult res(String no, String name, List<(int, String?, double?)> answers, double total, [String? note]) => ExamResult(
    id: 1, studentNo: no, fullName: name, note: note, totalPoints: total, gradedCount: answers.length, complete: answers.length == 3,
    answers: [for (final (q, a, p) in answers) ExamAnswer(questionId: q, answer: a, points: p)]);

final results = [
  res('20', 'Bora', [(11, 'B', 20), (12, 'A', 0), (13, null, 7.5)], 27.5),
  res('3', 'yanlış ad', [(11, null, 0)], 0, '=cmd'),
];
const roster = [RosterEntry(studentNo: '3', fullName: 'Ada; Yılmaz'), RosterEntry(studentNo: '9', fullName: 'Cem')];
List<String> lines(String csv) {
  final l = csv.replaceFirst('﻿', '').split('\r\n');
  return l.sublist(0, l.length - 1);
}

void main() {
  group('availableColumns', () {
    test('skips answer column for FREE questions', () {
      final keys = availableColumns(exam).map((c) => c.key);
      expect(keys, contains('q1a'));
      expect(keys, contains('q3p'));
      expect(keys, isNot(contains('q3a')));
    });
    test('hides choice counters without choice questions', () {
      final keys = availableColumns(Exam(id: 3, title: 'x', questions: [questions[2]])).map((c) => c.key);
      expect(keys, isNot(contains('correct')));
    });
  });

  group('buildCsv', () {
    test('writes only the selected columns in order (no, grade)', () {
      final csv = buildCsv(exam, roster, results, ['studentNo', 'points'], defaultExportOptions);
      expect(csv.startsWith('﻿'), true);
      expect(lines(csv), ['OgrenciNo;Not', '3;0', '20;27,5']);
    });
    test('respects reordering, header off, comma separator', () {
      final csv = buildCsv(exam, roster, results, ['points', 'studentNo', 'grade100'], const ExportOptions(separator: ',', includeHeader: false));
      expect(lines(csv), ['0,3,0', '27.5,20,55']);
    });
    test('adds roster students without a result when asked, preferring roster names and quoting', () {
      final csv = buildCsv(exam, roster, results, ['studentNo', 'fullName', 'status', 'points'], const ExportOptions(includeMissing: true));
      expect(lines(csv), ['OgrenciNo;AdSoyad;Durum;Not', '3;"Ada; Yılmaz";Eksik;0', '9;Cem;Girilmedi;', '20;Bora;Tamam;27,5']);
    });
    test('per-question answers/points, counters and formula-guarded notes', () {
      final csv = buildCsv(exam, roster, results, ['studentNo', 'q1a', 'q2a', 'q3p', 'correct', 'wrong', 'blank', 'note'], defaultExportOptions);
      expect(lines(csv), ['OgrenciNo;S1;S2;S3 Puan;Dogru;Yanlis;Bos;Aciklama', '3;;;;0;0;2;"\'=cmd"', '20;B;A;7,5;1;1;0;']);
    });
    test('ignores unknown keys', () {
      expect(lines(buildCsv(exam, const [], results, ['nope', 'studentNo'], defaultExportOptions))[0], 'OgrenciNo');
    });
  });

  group('placeColumn', () {
    test('inserts new keys at index', () => expect(placeColumn(['a', 'b'], 'x', 1), ['a', 'x', 'b']));
    test('moves down accounting for removal', () => expect(placeColumn(['a', 'b', 'c'], 'a', 2), ['b', 'a', 'c']));
    test('moves up', () => expect(placeColumn(['a', 'b', 'c'], 'c', 0), ['c', 'a', 'b']));
    test('clamps', () => expect(placeColumn(['a', 'b'], 'a', 99), ['b', 'a']));
  });

  group('restoreSelection', () {
    final cols = availableColumns(exam);
    test('keeps known saved keys in order', () => expect(restoreSelection(['points', 'q9a', 'studentNo'], cols), ['points', 'studentNo']));
    test('falls back to defaults', () => expect(restoreSelection(null, cols), ['studentNo', 'fullName', 'points']));
  });

  group('escapeCell / exportFilename', () {
    test('does not guard numbers', () => expect(escapeCell('-1', ';', false), '-1'));
    test('quotes embedded quotes', () => expect(escapeCell('a"b', ';', true), '"a""b"'));
    test('builds an ascii file name', () => expect(exportFilename(exam), 'notlar_MAT101_Vize-Sinavi.csv'));
  });
}

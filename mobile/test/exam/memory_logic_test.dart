import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/exam/memory_logic.dart';

Map<String, dynamic> transferJson() => {
      'examId': 8, 'title': 'Vize 2', 'participants': 3, 'pairedQuestions': 3, 'average': 0.58, 'earlierAverage': 0.91, 'band': 'RECOGNITION',
      'recognitionPicks': 4, 'recognitionOpportunities': 17, 'recognitionShare': 0.215, 'studentsWithRecognition': 2,
      'questions': [
        {'questionId': 23, 'position': 3, 'label': '3', 'topic': 'Döngüler', 'correctChoice': 'A', 'pairedQuestionId': 13, 'pairedExamId': 7, 'pairedExamTitle': 'Vize 1', 'pairedLabel': '3',
          'recognitionChoice': 'C', 'answered': 3, 'rate': 0.33, 'sameStudents': 3, 'rateSameStudents': 0.33, 'pairedRate': 1.0, 'drop': 0.67, 'dropFlag': true,
          'recognitionCount': 2, 'recognitionShare': 0.67, 'recognitionFlag': true},
        {'questionId': 21, 'position': 1, 'label': '1', 'topic': null, 'correctChoice': 'B', 'pairedQuestionId': 11, 'pairedExamTitle': 'Vize 1', 'pairedLabel': '1',
          'recognitionChoice': null, 'dropFlag': true, 'drop': 0.2},
        {'questionId': 22, 'position': 2, 'label': '2', 'pairedQuestionId': null, 'recognitionChoice': 'D', 'dropFlag': false},
        {'questionId': 24, 'position': 4, 'label': '4', 'pairedQuestionId': 14, 'pairedExamTitle': 'Vize 1', 'pairedLabel': '4', 'dropFlag': true, 'drop': 0.3},
      ],
      'students': [
        {'studentNo': '2', 'fullName': 'B', 'drop': 0.1, 'flagged': false, 'recognitionChoices': []},
        {'studentNo': '3', 'fullName': 'C', 'drop': null, 'flagged': false},
        {'studentNo': '1', 'fullName': 'A', 'percent': 0.4, 'earlierPercent': 0.95, 'drop': 0.5, 'flagged': true, 'recognitionChoices': ['3-C', '4-B']},
        {'studentNo': '4', 'fullName': 'D', 'drop': 0.3, 'flagged': false},
      ],
      'candidates': [
        {'examId': 7, 'title': 'Vize 1', 'examDate': '2026-03-14', 'questions': [
          {'id': 11, 'label': '1', 'topic': 'Diziler', 'correctChoice': 'B', 'text': 'Soru bir'},
          {'id': 13, 'label': '3', 'topic': null, 'correctChoice': 'C', 'text': 'Soru üç'},
        ]},
      ],
      'thresholds': {'drop': 0.15, 'recognition': 0.10, 'studentHigh': 0.90, 'studentLow': 0.55, 'studentRecognition': 2},
    };

void main() {
  group('models', () {
    test('course note reads the DTO and blanks become null', () {
      final n = CourseNote.fromJson({
        'id': 5, 'courseId': 3, 'topic': '', 'studentNo': '1001', 'fullName': 'Ada', 'examId': 7, 'examTitle': 'Vize', 'body': 'Metin',
        'authorName': 'Hoca', 'createdAt': '2026-03-14T10:00:00Z', 'updatedAt': '2026-03-14T10:00:00Z',
      });
      expect(n.topic, isNull);
      expect(n.studentNo, '1001');
      expect(n.examId, 7);
      expect(n.edited, isFalse);
      expect(CourseNote.fromJson({'id': 1, 'body': 'x', 'createdAt': '2026-03-14T10:00:00Z', 'updatedAt': '2026-03-14T11:00:00Z'}).edited, isTrue);
    });

    test('note request trims and sends nulls for blank ties', () {
      expect(const NoteRequest(body: '  Not  ', topic: ' ', studentNo: '', examId: null).toJson(), {'body': 'Not', 'topic': null, 'studentNo': null, 'examId': null});
      expect(const NoteRequest(body: 'a', topic: 'Konu A', studentNo: '1001', examId: 7).toJson(), {'body': 'a', 'topic': 'Konu A', 'studentNo': '1001', 'examId': 7});
    });

    test('transfer DTO', () {
      final t = TransferData.fromJson(transferJson());
      expect(t.band, 'RECOGNITION');
      expect(t.questions, hasLength(4));
      expect(t.questions.first.paired, isTrue);
      expect(t.questions.first.printed, '3');
      expect(t.candidates.single.questions[1].topic, isNull);
      expect(t.thresholds.studentRecognition, 2);
      expect(TransferData.fromJson({'examId': 1}).thresholds.drop, 0.15);
    });

    test('pair edit clears the recognition option without a pair', () {
      expect(const PairEdit(questionId: 1, pairedQuestionId: null, recognitionChoice: 'C').toJson(), {'questionId': 1, 'pairedQuestionId': null, 'recognitionChoice': null});
      expect(const PairEdit(questionId: 1, pairedQuestionId: 9, recognitionChoice: 'C').toJson(), {'questionId': 1, 'pairedQuestionId': 9, 'recognitionChoice': 'C'});
    });
  });

  group('notes', () {
    final a = CourseNote(id: 1, body: 'a', studentNo: '1', createdAt: DateTime.utc(2026, 3, 1));
    final b = CourseNote(id: 2, body: 'b', createdAt: DateTime.utc(2026, 3, 5));
    final c = CourseNote(id: 3, body: 'c', studentNo: '1', fullName: 'Ada', createdAt: DateTime.utc(2026, 3, 3));

    test('distinct labels in folded Turkish order', () => expect(distinctLabels(['Şema', 'ağaç', null, ' ', 'Çizge', 'ağaç', 'Bellek', 'Döngü']), ['ağaç', 'Bellek', 'Çizge', 'Döngü', 'Şema']));
    test('learning topic labels', () {
      expect(learningTopicLabels({'topics': [{'topic': 'B'}, {'topic': 'A'}, {'topic': null}]}), ['A', 'B']);
      expect(learningTopicLabels(null), isEmpty);
    });
    test('withCurrent adds a missing current value first', () {
      expect(withCurrent(['a', 'b'], 'c'), ['c', 'a', 'b']);
      expect(withCurrent(['a', 'b'], 'a'), ['a', 'b']);
      expect(withCurrent(['a'], null), ['a']);
      expect(withCurrent<(String, String)>([('1', 'Ada')], ('1', ''), (x, y) => x.$1 == y.$1), [('1', 'Ada')]);
    });
    test('newest first and per student', () {
      expect(sortNotes([a, b, c]).map((n) => n.id), [2, 3, 1]);
      expect(notesOf([b, c, a], '1').map((n) => n.id), [3, 1]);
      expect(notesOf([b, c, a], null), hasLength(3));
    });
    test('student label', () {
      expect(noteStudentLabel(c), '1 · Ada');
      expect(noteStudentLabel(a), '1');
    });
  });

  group('transfer', () {
    final t = TransferData.fromJson(transferJson());

    test('band texts', () {
      expect(bandLabel('PARTIAL'), 'Kısmi transfer');
      expect(bandText('TRANSFER'), 'Kavramlar transfer oluyor; çalışma sistemi etkili.');
      expect(bandText('RECOGNITION'), startsWith('Önceki sınav çoğunlukla'));
      expect(bandLabel(null), '—');
      expect(bandText(null), '');
    });

    test('number formats', () {
      expect(formatPercent1(0.215), '%21.5');
      expect(formatPercent1(0.2), '%20');
      expect(formatPercent1(null), '—');
      expect(formatDropPoints(0.37), '37');
      expect(formatDropPoints(-0.05), '-5');
      expect(formatDropPoints(null), '—');
    });

    test('paired questions in position order', () => expect(pairedQuestions(t).map((q) => q.questionId), [21, 23, 24]));

    test('students: flagged first, then by drop, missing drops last', () => expect(sortTransferStudents(t.students).map((s) => s.studentNo), ['1', '4', '2', '3']));

    test('note summary', () {
      expect(transferNoteText(t), 'Transfer: Vize 2 ort. %58 (önceki %91), bant RECOGNITION; düşüş > 15: 1, 3, 4; tanıma çeldiricisi oranı %21.5');
      expect(transferNoteText(TransferData.fromJson({'examId': 1, 'title': 'Final'})), 'Transfer: Final ort. — (önceki —)');
    });

    test('pairs and changes', () {
      final saved = pairsOf(t);
      expect(saved[23], (paired: 13, recognition: 'C'));
      expect(saved[22], (paired: null, recognition: null), reason: 'a recognition option without a pair is ignored');
      final order = [21, 22, 23, 24];
      expect(changedPairs(saved, Map.of(saved), order), isEmpty);
      final draft = {...saved, 22: (paired: 11, recognition: 'A'), 23: (paired: null, recognition: 'C'), 21: (paired: 11, recognition: '')};
      expect(changedPairs(saved, draft, order), [
        const PairEdit(questionId: 22, pairedQuestionId: 11, recognitionChoice: 'A'),
        const PairEdit(questionId: 23, pairedQuestionId: null, recognitionChoice: null),
      ]);
    });

    test('wrong letters and candidates', () {
      expect(wrongLetters(['A', 'B', 'C', 'D'], 'B'), ['A', 'C', 'D']);
      expect(wrongLetters(['A', 'B'], null), ['A', 'B']);
      final found = findCandidate(t.candidates, 13)!;
      expect(candidateLabel(found.$1, found.$2), 'Vize 1 · Soru 3');
      expect(findCandidate(t.candidates, 99), isNull);
      expect(findCandidate(t.candidates, null), isNull);
    });
  });
}

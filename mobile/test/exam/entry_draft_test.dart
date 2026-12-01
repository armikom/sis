import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/exam/entry_draft.dart';
import 'package:sis_mobile/features/exam/entry_logic.dart';
import 'package:sis_mobile/features/exam/models.dart';

ExamQuestion choice(int id, int position, [int choiceCount = 4]) => ExamQuestion(id: id, position: position, type: 'CHOICE', maxPoints: 4, choiceCount: choiceCount);
ExamQuestion open(int id, int position) => ExamQuestion(id: id, position: position, type: 'OPEN', maxPoints: 10);

final qs = [choice(1, 1), choice(2, 2), open(3, 3)];

Drafts sample() {
  var s = emptySheet(3);
  s = updateCell(s, 0, (c) => c.copyWith(entered: true, answer: 'B'));
  s = updateCell(s, 2, (c) => c.copyWith(points: '7,5', text: 'answer'));
  return {'1001': makeDraft(s.withActive(1), '["","",[null,""]]', 'Ada Example')};
}

StudentDraft copy(StudentDraft d, {List<Cell>? cells, int? active, String? synced, String? by}) =>
    StudentDraft(base: d.base, name: d.name, cells: cells ?? d.cells, active: active ?? d.active, synced: synced ?? d.synced, by: by ?? d.by);

void main() {
  group('exam entry drafts', () {
    test('uses one storage key per exam', () => expect(draftKey(42), 'sis.examEntryDraft.42'));

    test('the layout fingerprint is the web client\'s JSON', () {
      expect(questionsKey(qs), '[[1,"CHOICE","ABCD"],[2,"CHOICE","ABCD"],[3,"OPEN",""]]');
    });

    test('round-trips through storage text', () {
      final d = sample();
      final back = parseDrafts(serializeDrafts(qs, d), qs);
      expect(back, d);
      expect(draftSheet(back['1001']!).cells[0], const Cell(entered: true, answer: 'B'));
      expect(draftSheet(back['1001']!).active, 1);
    });

    test('serializes an empty map as null (remove the entry)', () => expect(serializeDrafts(qs, {}), isNull));

    test('drops every draft when the questions changed', () {
      final raw = serializeDrafts(qs, sample());
      expect(parseDrafts(raw, [choice(1, 1), choice(2, 2, 5), open(3, 3)]), isEmpty);
      expect(parseDrafts(raw, [choice(1, 1), choice(2, 2)]), isEmpty);
      expect(questionsKey(qs), isNot(questionsKey([choice(1, 1), choice(2, 2), choice(3, 3)])));
    });

    test('ignores malformed storage content', () {
      expect(parseDrafts(null, qs), isEmpty);
      expect(parseDrafts('not json', qs), isEmpty);
      expect(parseDrafts('[]', qs), isEmpty);
      expect(parseDrafts(jsonEncode({'v': 2, 'questions': questionsKey(qs), 'students': {}}), qs), isEmpty);
      final bad = {
        'v': 1,
        'questions': questionsKey(qs),
        'students': {
          'a': {'base': 1, 'cells': []},
          'b': {'base': '', 'cells': [{}, {}]},
        },
      };
      expect(parseDrafts(jsonEncode(bad), qs), isEmpty);
    });

    test('cleans field types and clamps the active index', () {
      final raw = jsonEncode({
        'v': 1,
        'questions': questionsKey(qs),
        'students': {
          '7': {
            'base': 'x',
            'cells': [
              {'entered': 'yes', 'answer': 3, 'points': 5},
              {'entered': true, 'answer': 'C'},
              {'text': 'hi'},
            ],
            'active': 99,
          },
        },
      });
      expect(parseDrafts(raw, qs), {
        '7': const StudentDraft(base: 'x', cells: [Cell(), Cell(entered: true, answer: 'C'), Cell(text: 'hi')], active: 2),
      });
    });

    test('adds, replaces and removes a student draft without touching the others', () {
      final d = sample();
      final two = withDraft(d, '1002', d['1001']);
      expect(two.keys.toList()..sort(), ['1001', '1002']);
      expect(withDraft(two, '1001', null), {'1002': d['1001']});
      expect(identical(withDraft(d, '9999', null), d), true);
    });

    test('copies cells so later sheet edits do not leak into a stored draft', () {
      final s = updateCell(emptySheet(3), 0, (c) => c.copyWith(entered: true, answer: 'A'));
      final d = makeDraft(s, '', null);
      final later = updateCell(s, 0, (c) => c.copyWith(answer: 'D'));
      expect(later.cells[0].answer, 'D');
      expect(d.cells[0].answer, 'A');
      expect(d.name, '');
    });
  });

  group('server copy of drafts', () {
    final base = sample()['1001']!;
    // through JSON, as the server stores and returns it
    ExamDraftDto dto(String studentNo, StudentDraft d, String updatedAt, [List<ExamQuestion>? layout]) => ExamDraftDto(
        studentNo: studentNo, sheet: jsonDecode(jsonEncode(toServerSheet(layout ?? qs, d))), updatedAt: updatedAt, updatedBy: 'Staff Example');
    final edited = copy(base, cells: [for (var i = 0; i < base.cells.length; i++) i == 1 ? base.cells[i].copyWith(entered: true, answer: 'A') : base.cells[i]]);

    test('the server body has the web client\'s shape', () {
      expect(jsonEncode(toServerSheet(qs, base)),
          '{"v":1,"questions":"[[1,\\"CHOICE\\",\\"ABCD\\"],[2,\\"CHOICE\\",\\"ABCD\\"],[3,\\"OPEN\\",\\"\\"]]","base":"[\\"\\",\\"\\",[null,\\"\\"]]","name":"Ada Example",'
          '"cells":[{"entered":true,"answer":"B","points":"","text":""},{"entered":false,"answer":null,"points":"","text":""},{"entered":false,"answer":null,"points":"7,5","text":"answer"}],"active":1}');
    });

    test('round-trips a draft through the server body, marked as synced', () {
      expect(fromServer(dto('1001', base, 't1'), qs), copy(base, synced: 't1', by: 'Staff Example'));
    });

    test('rejects server drafts of another question layout or shape', () {
      expect(fromServer(dto('1001', base, 't1', [choice(1, 1), choice(2, 2), choice(3, 3)]), qs), isNull);
      expect(fromServer(const ExamDraftDto(studentNo: '1', sheet: 'x', updatedAt: 't'), qs), isNull);
    });

    test('keeps sync markers through local storage', () {
      final d = {'1001': copy(base, synced: 't1', by: 'Staff Example')};
      expect(parseDrafts(serializeDrafts(qs, d), qs), d);
    });

    test('compares content without the active question or sync markers', () {
      expect(sameContent(base, copy(base, active: 0, synced: 'x')), true);
      expect(sameContent(base, edited), false);
      expect(sameContent(null, null), true);
      expect(sameContent(base, null), false);
    });

    test('unsynced local edits win and are pushed', () {
      final m = mergeDrafts({'1001': edited}, [dto('1001', base, 't2')], qs);
      expect(identical(m.drafts['1001'], edited), true);
      expect(m.push, ['1001']);
    });

    test('a synced local draft follows the server', () {
      final local = copy(base, synced: 't1');
      // unchanged on the server
      final same = mergeDrafts({'1001': local}, [dto('1001', base, 't1')], qs);
      expect(identical(same.drafts['1001'], local), true);
      expect(same.push, isEmpty);
      // changed elsewhere
      final m = mergeDrafts({'1001': local}, [dto('1001', edited, 't2')], qs);
      expect(m.drafts['1001'], copy(edited, synced: 't2', by: 'Staff Example'));
      expect(m.push, isEmpty);
      // saved or discarded elsewhere
      final gone = mergeDrafts({'1001': local}, [], qs);
      expect(gone.drafts, isEmpty);
      expect(gone.push, isEmpty);
    });

    test('takes over unknown server drafts and deletes ones of another layout', () {
      final m = mergeDrafts({}, [dto('1002', base, 't3'), dto('1003', base, 't3', [choice(9, 1)])], qs);
      expect(m.drafts.keys, ['1002']);
      expect(m.push, ['1003']);
    });
  });
}

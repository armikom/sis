import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/exam/edit_logic.dart';
import 'package:sis_mobile/features/exam/models.dart';

const o = OptionDraft.new;

void main() {
  group('bulkRows', () {
    test('generates N rows with the given settings', () {
      final rows = bulkRows(count: 25, type: 'CHOICE', labels: 'ABCD', points: 4, topic: ' Türev ');
      expect(rows, hasLength(25));
      expect(rows[0].type, 'CHOICE');
      expect(rows[0].labels, 'ABCD');
      expect(rows[0].maxPoints, 4);
      expect(rows[0].topic, 'Türev');
      expect(rows[0].id, isNull);
      expect(rows.map((r) => r.key).toSet(), hasLength(25));
      expect(totalPoints(rows), 100);
    });
    test('clamps count and falls back to A–D for unusable labels', () {
      expect(bulkRows(count: 999, type: 'OPEN', labels: 'ABCD', points: 1, topic: ''), hasLength(200));
      expect(bulkRows(count: -3, type: 'OPEN', labels: 'ABCD', points: 1, topic: ''), isEmpty);
      expect(bulkRows(count: 1, type: 'CHOICE', labels: 'A', points: 1, topic: '')[0].labels, 'ABCD');
      expect(bulkRows(count: 1, type: 'CHOICE', labels: 'd/y', points: 1, topic: '')[0].labels, 'DY');
    });
  });

  group('labels', () {
    test('normalises typed label sets', () {
      expect(validLabels('a b c'), 'ABC');
      expect(validLabels('T, F'), 'TF');
      expect(validLabels('1/0'), '10');
      expect(validLabels('AAB'), 'ABCD');
      expect(validLabels('ABCDEFGHIJK'), 'ABCD');
    });
    test('reads labels from a loaded question, old servers included', () {
      const base = ExamQuestion(id: 1, position: 1, type: 'CHOICE', maxPoints: 4, choiceCount: 5, correctChoice: 'A');
      expect(fromDto(base).labels, 'ABCDE');
      expect(fromDto(base.copyWith(choiceLabels: 'DY', choiceCount: 2)).labels, 'DY');
      expect(fromDto(base.copyWith(type: 'OPEN')).labels, 'ABCD');
    });
  });

  group('relabel', () {
    test('moves the key and option texts by position when the size stays the same', () {
      expect(relabel('B', 'AB', 'TF'), 'F');
      expect(relabel('C', 'AB', 'TF'), 'C');
      expect(relabel('B', 'ABCD', 'AB'), 'B');
      final r = newRow(labels: 'AB', correctChoice: 'B', options: [o(letter: 'A', text: 'yes'), o(letter: 'B', text: 'no')]);
      final tf = withLabels(r, 't/f');
      expect(tf.correctChoice, 'F');
      expect(tf.options.map((x) => '${x.letter}:${x.text}'), ['T:yes', 'F:no']);
      expect(withLabels(r, 'ABCD').correctChoice, 'B');
      expect(withLabels(r, 'CDEF').correctChoice, isNull);
      expect(withLabels(newRow(labels: 'ABCD', correctChoice: 'D'), 'ABC').correctChoice, isNull);
    });
  });

  group('answer key', () {
    test('parses letters and digits only', () => expect(parseKey('a b,c-d 1 0\nE.'), 'ABCD10E'));
    test('applies in order to CHOICE questions only', () {
      final rows = [newRow(), newRow(type: 'OPEN'), newRow(), newRow(labels: 'DY')];
      final r = applyKey(rows, 'A C Y');
      expect(r.applied, 3);
      expect(r.choiceTotal, 3);
      expect(r.extra, 0);
      expect(r.rows.map((x) => x.correctChoice), ['A', null, 'C', 'Y']);
      expect(keyString(r.rows), 'ACY');
    });
    test('flags out-of-range letters and extras, keeps unreached questions', () {
      final rows = [newRow(labels: 'ABC', correctChoice: 'A'), newRow(correctChoice: 'B'), newRow(correctChoice: 'C')];
      final r = applyKey(rows, 'DB');
      expect(r.outOfRange, [1]);
      expect(r.applied, 1);
      expect(r.rows.map((x) => x.correctChoice), [null, 'B', 'C']);
      expect(applyKey(rows, 'ABCDEF').extra, 3);
    });
    test('shows unset answers with a placeholder', () => expect(keyString([newRow(correctChoice: 'A'), newRow()]), 'A·'));
  });

  group('groups', () {
    const g1 = GroupDraft(key: 'g1', id: 1, text: 'stem');
    test('numbers rows with a group as one printed number', () {
      final rows = [newRow(), newRow(groupKey: 'g1'), newRow(groupKey: 'g1', subLabel: 'x'), newRow()];
      expect(rowLabels(rows), ['1', '2a', '2x', '3']);
      expect(groupOrder(rows), ['g1']);
      expect(groupStarts(rows), {'g1': 1});
    });
    test('detects split groups and gathers them', () {
      final rows = [newRow(groupKey: 'g1'), newRow(), newRow(groupKey: 'g1')];
      expect(splitGroups(rows), ['g1']);
      final fixed = gatherGroup(rows, 'g1');
      expect(fixed.map((r) => r.groupKey), ['g1', 'g1', null]);
      expect(splitGroups(fixed), isEmpty);
      expect(validate('a', rows, [g1]).any((e) => e.contains('ardışık')), true);
    });
    test('validates group references and sub-labels', () {
      expect(validate('a', [newRow(groupKey: 'nope')], [g1]), hasLength(1));
      expect(validate('a', [newRow(groupKey: 'g1', subLabel: 'a'), newRow(groupKey: 'g1', subLabel: 'a')], [g1]), hasLength(1));
      expect(validate('a', [newRow(groupKey: 'g1', subLabel: 'x' * 9)], [g1]), hasLength(1));
      expect(validate('a', [newRow(groupKey: 'g1'), newRow(groupKey: 'g1')], [g1]), isEmpty);
    });
    test('drops groups nobody refers to and sends the rest with refs', () {
      final rows = [newRow(groupKey: 'g1', subLabel: ' b '), newRow(groupKey: 'g1')];
      const groups = [g1, GroupDraft(key: 'n2', html: '<p>x</p>')];
      expect(pruneGroups(rows, groups).map((g) => g.key), ['g1']);
      final req = buildExamRequest('V', '', rows, groups);
      expect(req['groups'], [
        {'id': 1, 'ref': 'g1', 'text': 'stem', 'html': null},
      ]);
      final qs = req['questions'] as List;
      expect(qs[0]['groupRef'], 'g1');
      expect(qs[0]['subLabel'], 'b');
      expect(qs[1]['groupRef'], 'g1');
      expect((qs[1] as Map).containsKey('subLabel'), true);
      expect(qs[1]['subLabel'], isNull);
      expect(buildExamRequest('V', '', [newRow()], groups).containsKey('groups'), false);
    });
    test('loads groups from the exam', () {
      expect(groupsFromDto(const [ExamGroup(id: 7, position: 2, label: '2', html: '<b>x</b>')]), [const GroupDraft(key: 'g7', id: 7, html: '<b>x</b>')]);
      expect(groupsFromDto(const []), isEmpty);
    });
  });

  group('validate', () {
    test('accepts a valid exam', () {
      expect(validate('Vize', [newRow(correctChoice: 'D')]), isEmpty);
      expect(validate('Vize', [newRow(labels: 'DY', correctChoice: 'Y')]), isEmpty);
      expect(validate('Vize', []), isEmpty);
    });
    test('reports each problem', () {
      expect(validate('  ', []), hasLength(1));
      expect(validate('x' * 201, []), hasLength(1));
      expect(validate('a', [newRow(maxPoints: 0)]), hasLength(1));
      expect(validate('a', [newRow(maxPoints: null)]), hasLength(1));
      expect(validate('a', [newRow(maxPoints: 1001)]), hasLength(1));
      expect(validate('a', [newRow(labels: 'AAB')]), hasLength(1));
      expect(validate('a', [newRow(labels: 'ABC', correctChoice: 'D')]), hasLength(1));
      expect(validate('a', [newRow(text: 'x' * 20001)]), hasLength(1));
      expect(validate('a', List.generate(201, (_) => newRow())), hasLength(1));
    });
    test('ignores choice fields on non-CHOICE rows', () {
      expect(validate('a', [newRow(type: 'OPEN', labels: 'Z', correctChoice: 'Z')]), isEmpty);
    });
  });

  group('buildExamRequest', () {
    test('keeps ids, normalises blanks and nulls choice fields for other types', () {
      final req = buildExamRequest(' Vize ', '', [
        newRow(id: 12, topic: ' Türev ', correctChoice: 'B'),
        newRow(type: 'OPEN', text: '  ', labels: 'ABCDE', correctChoice: 'A', maxPoints: 10),
        newRow(labels: 'd y', correctChoice: 'Y', maxPoints: 2),
      ]);
      expect(req['title'], 'Vize');
      expect(req['examDate'], isNull);
      final qs = req['questions'] as List;
      expect(qs[0], {'id': 12, 'type': 'CHOICE', 'text': null, 'topic': 'Türev', 'maxPoints': 4, 'choiceCount': 4, 'choiceLabels': 'ABCD', 'correctChoice': 'B', 'topicIds': <int>[]});
      expect(qs[1], {'type': 'OPEN', 'text': null, 'topic': null, 'maxPoints': 10, 'choiceCount': null, 'choiceLabels': null, 'correctChoice': null, 'topicIds': <int>[]});
      expect(qs[2]['choiceCount'], 2);
      expect(qs[2]['choiceLabels'], 'DY');
      expect(qs[2]['correctChoice'], 'Y');
      expect(buildExamRequest('V', '2026-01-05', [newRow(maxPoints: 2.5)])['examDate'], '2026-01-05');
    });

    test('leaves options, explanation and html out unless the content was opened or already recorded', () {
      final untouched = (buildExamRequest('V', '', [newRow(options: [o(letter: 'A', text: 'x')])])['questions'] as List)[0] as Map;
      expect(untouched.containsKey('options'), false);
      expect(untouched.containsKey('explanation'), false);
      expect(untouched.containsKey('html'), false);

      final opened = (buildExamRequest('V', '', [
        newRow(contentEdited: true, labels: 'AB', explanation: ' ', options: [o(letter: 'A', text: 'yes', rationale: 'because'), o(letter: 'B'), o(letter: 'C', text: 'hidden')]),
      ])['questions'] as List)[0] as Map;
      expect(opened['options'], [
        {'letter': 'A', 'text': 'yes', 'rationale': 'because'},
      ]);
      expect(opened['explanation'], isNull);
      expect(opened['html'], '');

      final open = (buildExamRequest('V', '', [
        newRow(type: 'OPEN', contentEdited: true, explanation: 'Why', html: '<p>h</p>', options: [o(letter: 'A', text: 'x')]),
      ])['questions'] as List)[0] as Map;
      expect(open['options'], isEmpty);
      expect(open['explanation'], 'Why');
      expect(open['html'], '<p>h</p>');
    });

    test('marks loaded questions with content as edited, so a save keeps sending it', () {
      ExamQuestion q({List<ExamOption> options = const [], String? html, int? groupId, String? subLabel}) => ExamQuestion(
          id: 1, position: 1, type: 'CHOICE', maxPoints: 4, choiceCount: 4, correctChoice: 'A', options: options, html: html, groupId: groupId, subLabel: subLabel);
      final withOption = fromDto(q(options: const [ExamOption(letter: 'b', text: 'two')]));
      expect(withOption.contentEdited, true);
      expect(withOption.options, [o(letter: 'B', text: 'two')]);
      expect(fromDto(q()).contentEdited, false);
      final withHtml = fromDto(q(html: '<p>x</p>'));
      expect(withHtml.contentEdited, true);
      expect(withHtml.html, '<p>x</p>');
      final grouped = fromDto(q(groupId: 3, subLabel: 'b'));
      expect(grouped.groupKey, 'g3');
      expect(grouped.subLabel, 'b');
    });
  });

  group('content helpers', () {
    test('shows one option row per label and edits them by letter', () {
      final r = newRow(labels: 'ABC', options: [o(letter: 'B', text: 'b'), o(letter: 'E', text: 'e')]);
      expect(optionRows(r).map((x) => '${x.letter}:${x.text}'), ['A:', 'B:b', 'C:']);
      expect(optionRows(newRow(labels: 'DY')).map((x) => x.letter), ['D', 'Y']);
      expect(setOption(r.options, 'A', rationale: 'r').map((x) => x.letter), ['A', 'B', 'E']);
      expect(hasContent(r), true);
      expect(hasContent(newRow(labels: 'AB', options: [o(letter: 'C', text: 'x')])), false);
      expect(hasContent(newRow(html: '<p>x</p>')), true);
    });
  });

  group('destructiveChanges', () {
    ExamQuestion q(int id, String type) => ExamQuestion(id: id, position: id, type: type, maxPoints: 1);
    test('counts removed and type-changed questions', () {
      final orig = [q(1, 'CHOICE'), q(2, 'CHOICE'), q(3, 'OPEN')];
      final rows = [newRow(id: 1), newRow(id: 3, type: 'CHOICE'), newRow()];
      expect(destructiveChanges(orig, rows), (removed: 1, typeChanged: 1));
    });
  });

  group('moveRow / topics', () {
    test('swaps neighbours and ignores out-of-bounds moves', () {
      expect(moveRow([1, 2, 3], 1, -1), [2, 1, 3]);
      expect(moveRow([1, 2, 3], 2, 1), [1, 2, 3]);
    });
    test('distinct topics in first-use order', () {
      expect(topicsOf([newRow(topic: ' b '), newRow(topic: 'a'), newRow(topic: 'b'), newRow()]), ['b', 'a']);
    });
  });
}

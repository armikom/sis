import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/exam/entry_logic.dart';
import 'package:sis_mobile/features/exam/models.dart';

ExamQuestion choice(int id, int position, [int choiceCount = 4, String? correctChoice, double maxPoints = 4, String? labels]) =>
    ExamQuestion(id: id, position: position, type: 'CHOICE', maxPoints: maxPoints, choiceCount: choiceCount, correctChoice: correctChoice, choiceLabels: labels);
ExamQuestion open(int id, int position, [double maxPoints = 10]) => ExamQuestion(id: id, position: position, type: 'OPEN', maxPoints: maxPoints);
ExamQuestion free(int id, int position, [double maxPoints = 5]) => ExamQuestion(id: id, position: position, type: 'FREE', maxPoints: maxPoints);

ExamResult result(String studentNo, List<ExamAnswer> answers, {String fullName = '', bool complete = false, double totalPoints = 0}) =>
    ExamResult(id: 1, studentNo: studentNo, fullName: fullName, complete: complete, totalPoints: totalPoints, answers: answers);
ExamAnswer a(int questionId, String? answer, double? points) => ExamAnswer(questionId: questionId, answer: answer, points: points);

KeyOutcome press(List<ExamQuestion> qs, Sheet s, String key, {bool ctrl = false, bool meta = false, bool shift = false, bool alt = false}) =>
    reduceKey(qs, s, KeyLike(key, ctrl: ctrl, meta: meta, shift: shift, alt: alt));

Sheet type(List<ExamQuestion> qs, Sheet s, List<String> keys) {
  for (final k in keys) {
    final o = press(qs, s, k);
    if (o.handled) s = o.sheet!;
  }
  return s;
}

Sheet patch(Sheet s, int i, {bool? entered, String? answer, bool blank = false, String? points, String? text}) =>
    updateCell(s, i, (c) => blank ? c.copyWith(entered: entered, answer: null, points: points, text: text) : c.copyWith(entered: entered, answer: answer ?? c.answer, points: points, text: text));

void main() {
  group('points', () {
    test('parses Turkish and dotted decimals', () {
      expect(parsePoints('').isEmpty, true);
      expect(parsePoints('  ').isEmpty, true);
      expect(parsePoints('3').value, 3);
      expect(parsePoints('2,5').value, 2.5);
      expect(parsePoints('0.25').value, 0.25);
      expect(parsePoints(',5').value, 0.5);
      expect(parsePoints('4,').value, 4);
      expect(parsePoints('-1').invalid, true);
      expect(parsePoints('abc').invalid, true);
      expect(parsePoints('1,2,3').invalid, true);
    });
    test('formats with a comma', () {
      expect(formatPoints(2.5), '2,5');
      expect(formatPoints(4), '4');
      expect(formatPoints(1 / 3), '0,33');
    });
    test('validates the range 0..maxPoints', () {
      final q = open(1, 1, 10);
      expect(pointsError(q, ''), isNull);
      expect(pointsError(q, '0'), isNull);
      expect(pointsError(q, '10'), isNull);
      expect(pointsError(q, '10,5'), contains('En fazla'));
      expect(pointsError(q, 'x'), isNotNull);
      expect(pointsError(choice(2, 2), 'x'), isNull);
    });
  });

  group('sheet construction', () {
    test('sorts questions by position and limits letters to choiceCount', () {
      expect(sortQuestions([choice(2, 2), choice(1, 1)]).map((q) => q.id), [1, 2]);
      expect(choice(1, 1, 5).letters, ['A', 'B', 'C', 'D', 'E']);
      expect(choice(1, 1, 6).letters, hasLength(6));
      expect(choice(1, 1, 2, null, 4, 'DY').letters, ['D', 'Y']);
      expect(choice(1, 1, 2, null, 4, '10').letters, ['1', '0']);
    });
    test('pre-fills from a result, distinguishing blanks from missing answers', () {
      final qs = [choice(1, 1), choice(2, 2), choice(3, 3), open(4, 4), free(5, 5)];
      final s = sheetFromResult(qs, result('1', [a(1, 'b', null), a(2, null, null), a(4, 'proof', 7.5), a(5, null, 3)]));
      expect(s.cells[0], const Cell(entered: true, answer: 'B'));
      expect(s.cells[1], const Cell(entered: true));
      expect(s.cells[2], const Cell());
      expect(s.cells[3], const Cell(text: 'proof', points: '7,5'));
      expect(s.cells[4], const Cell(points: '3'));
      expect(s.active, 2); // first not yet entered
      expect(progress(qs, s), (entered: 4, total: 5));
      expect(unenteredChoices(qs, s), [2]);
    });
    test('starts empty at question 1 without a result', () {
      final qs = [choice(1, 1), choice(2, 2)];
      final s = sheetFromResult(qs, null);
      expect(s, emptySheet(2));
      expect(progress(qs, s), (entered: 0, total: 2));
    });
    test('activates question 1 when everything is entered', () {
      expect(sheetFromResult([choice(1, 1)], result('1', [a(1, 'A', 0)])).active, 0);
    });
  });

  group('keyboard reducer', () {
    final qs = [choice(1, 1, 4), choice(2, 2, 2), choice(3, 3, 5)];

    test('a letter fills the active question and advances', () {
      final o = press(qs, emptySheet(3), 'b');
      expect(o.handled, true);
      expect(o.sheet!.cells[0], const Cell(entered: true, answer: 'B'));
      expect(o.sheet!.active, 1);
    });
    test('accepts upper case and shift', () {
      expect(press(qs, emptySheet(3), 'D', shift: true).sheet!.cells[0].answer, 'D');
    });
    test('rejects letters outside choiceCount with a cue and no change', () {
      final s = emptySheet(3).withActive(1); // 2 choices
      final o = press(qs, s, 'c');
      expect(o.handled, true);
      expect(identical(o.sheet, s), true);
      expect(o.rejected, 1);
      expect(press(qs, s, 'z').rejected, 1);
    });
    test('Turkish dotless/dotted i never maps to A–F', () {
      expect(keyLetter('ı'), 'I');
      expect(keyLetter('i'), 'I');
      expect(keyLetter('İ'), isNull);
      expect(keyLetter('ş'), isNull);
      expect(keyLetter('Enter'), isNull);
      expect(press(qs, emptySheet(3), 'ı').rejected, 0);
    });
    test('types a whole sheet and stays on the last question', () {
      final s = type(qs, emptySheet(3), ['a', 'b', 'e']);
      expect(s.cells.map((c) => c.answer), ['A', 'B', 'E']);
      expect(s.active, 2);
      final again = type(qs, s, ['c']);
      expect(again.cells[2].answer, 'C');
      expect(again.active, 2);
    });
    test('Space and - mark an explicit blank and advance', () {
      final s = type(qs, emptySheet(3), [' ', '-']);
      expect(s.cells[0], const Cell(entered: true));
      expect(s.cells[1], const Cell(entered: true));
      expect(s.cells[2].entered, false);
      expect(s.active, 2);
    });
    test('Backspace goes back and clears the previous question', () {
      final s = type(qs, emptySheet(3), ['a', 'b', 'Backspace']);
      expect(s.active, 1);
      expect(s.cells[1], const Cell());
      expect(s.cells[0].answer, 'A');
      final first = type(qs, s, ['Backspace', 'Backspace']);
      expect(first.active, 0);
      expect(first.cells[0].entered, false);
    });
    test('arrows move without changing answers and clamp at the ends', () {
      var s = emptySheet(3);
      s = type(qs, s, ['ArrowLeft']);
      expect(s.active, 0);
      s = type(qs, s, ['ArrowRight', 'ArrowDown']);
      expect(s.active, 2);
      s = type(qs, s, ['ArrowDown']);
      expect(s.active, 2);
      s = type(qs, s, ['ArrowUp']);
      expect(s.active, 1);
      expect(s.cells.every((c) => !c.entered), true);
    });
    test('Tab/Shift+Tab move, but release focus at the ends', () {
      final s = emptySheet(3);
      expect(press(qs, s, 'Tab').sheet!.active, 1);
      expect(press(qs, s, 'Tab', shift: true).handled, false);
      expect(press(qs, s.withActive(2), 'Tab').handled, false);
      expect(press(qs, s.withActive(2), 'Tab', shift: true).sheet!.active, 1);
    });
    test('Enter advances, saves on the last question; Ctrl/⌘+Enter saves anywhere', () {
      final s = emptySheet(3);
      final e = press(qs, s, 'Enter');
      expect(e.sheet!.active, 1);
      expect(e.save, false);
      expect(press(qs, s.withActive(2), 'Enter').save, true);
      expect(press(qs, s, 'Enter', ctrl: true).save, true);
      expect(press(qs, s, 'Enter', meta: true).save, true);
      expect(press(qs, s, 'Enter', shift: true).handled, false);
    });
    test('leaves browser shortcuts and unrelated keys alone', () {
      final s = emptySheet(3);
      expect(press(qs, s, 'r', ctrl: true).handled, false);
      expect(press(qs, s, 'a', meta: true).handled, false);
      expect(press(qs, s, 'a', alt: true).handled, false);
      expect(press(qs, s, 'F5').handled, false);
      expect(press([], s, 'a').handled, false);
    });
    test('digits are labels too: rejected on an A–D question, entered on a 1/0 question', () {
      final s = emptySheet(3);
      final r = press(qs, s, '1');
      expect(identical(r.sheet, s), true);
      expect(r.rejected, 0);
      final binary = [choice(1, 1, 2, '1', 4, '10'), choice(2, 2)];
      final o = press(binary, emptySheet(2), '0');
      expect(o.sheet!.cells[0], const Cell(entered: true, answer: '0'));
      expect(o.sheet!.active, 1);
      final y = press([choice(1, 1, 2, 'D', 4, 'DY')], emptySheet(1), 'y');
      expect(y.sheet!.cells[0].answer, 'Y');
    });
    test('letters are not handled on OPEN/FREE questions; navigation still is', () {
      final mixed = [choice(1, 1), free(2, 2), open(3, 3)];
      final s = emptySheet(3).withActive(1);
      expect(press(mixed, s, 'a').handled, false);
      final sp = press(mixed, patch(s, 1, points: '3'), ' ');
      expect(sp.sheet!.cells[1].points, '');
      expect(sp.sheet!.active, 2);
      final bs = press(mixed, patch(s, 0, entered: true, answer: 'A'), 'Backspace');
      expect(bs.sheet!.active, 0);
      expect(bs.sheet!.cells[0].entered, false);
    });
  });

  group('bubble clicks', () {
    final qs = [choice(1, 1), choice(2, 2), open(3, 3)];
    test('selects and activates, toggling off the selected letter', () {
      var s = clickBubble(qs, emptySheet(3), 1, 'C');
      expect(s.active, 1);
      expect(s.cells[1], const Cell(entered: true, answer: 'C'));
      s = clickBubble(qs, s, 1, 'D');
      expect(s.cells[1].answer, 'D');
      s = clickBubble(qs, s, 1, 'D');
      expect(s.cells[1], const Cell());
    });
    test('ignores letters out of range and non-CHOICE questions', () {
      final s = emptySheet(3);
      expect(identical(clickBubble(qs, s, 0, 'E'), s), true);
      expect(identical(clickBubble(qs, s, 2, 'A'), s), true);
    });
  });

  group('validation, dirty signature and request', () {
    final qs = [choice(1, 1), choice(2, 2), open(3, 3, 10), free(4, 4, 5)];

    test('finds invalid points', () {
      var s = patch(emptySheet(4), 2, points: '11');
      s = patch(s, 3, points: 'x');
      expect(invalidQuestions(qs, s), [2, 3]);
      expect(invalidQuestions(qs, patch(s, 2, points: '9,5')), [3]);
    });
    test('signature reflects meaningful changes only', () {
      final s = emptySheet(4);
      final base = sheetSignature(qs, s);
      expect(base, '["","",[null,""],[null,""]]'); // the web client's JSON.stringify output
      expect(sheetSignature(qs, s.withActive(3)), base);
      final blank = patch(s, 0, entered: true, blank: true);
      expect(sheetSignature(qs, blank), isNot(base));
      expect(sheetSignature(qs, patch(blank, 0, answer: 'A')), isNot(sheetSignature(qs, blank)));
      expect(sheetSignature(qs, patch(s, 2, points: '2,0')), sheetSignature(qs, patch(s, 2, points: '2')));
      expect(sheetSignature(qs, patch(s, 3, text: 'ignored for FREE')), base);
      expect(sheetSignature(qs, patch(patch(s, 0, entered: true, answer: 'B'), 2, points: '7,5', text: ' a "b" ')), '["B","",[7.5,"a \\"b\\""],[null,""]]');
      expect(sheetSignature(qs, patch(s, 3, points: 'x')), '["","",[null,""],["x",""]]');
    });
    test('builds the complete answer set', () {
      var s = patch(emptySheet(4), 0, entered: true, answer: 'B');
      s = patch(s, 2, text: '  essay  ', points: '7,5');
      s = patch(s, 3, points: '');
      expect(buildResultRequest(qs, s, '  Ali  '), {
        'fullName': 'Ali',
        'note': null,
        'answers': [
          {'questionId': 1, 'answer': 'B', 'points': null},
          {'questionId': 2, 'answer': null, 'points': null}, // not entered → blank
          {'questionId': 3, 'answer': 'essay', 'points': 7.5},
          {'questionId': 4, 'answer': null, 'points': null},
        ],
      });
      expect(buildResultRequest(qs, s)['fullName'], isNull);
      expect(buildResultRequest(qs, s, '   ')['fullName'], isNull);
    });
  });

  group('result summary and marks', () {
    final qs = [choice(1, 1, 4, 'A'), choice(2, 2, 4, 'B'), choice(3, 3, 4, 'C'), choice(4, 4, 4), free(5, 5, 10), open(6, 6, 10)];

    test('counts correct / wrong / blank / pending key / ungraded', () {
      final r = result('1', [a(1, 'A', 4), a(2, 'C', 0), a(3, null, 0), a(4, 'D', null), a(5, null, 6)], totalPoints: 10);
      final s = summarize(qs, 50, r);
      expect([s.total, s.max, s.percent], [10, 50, 0.2]);
      expect([s.correct, s.wrong, s.blank, s.pendingKey, s.ungraded, s.choiceCount], [1, 1, 1, 1, 1, 4]);
    });
    test('percent is null for a zero total', () => expect(summarize([], 0, result('1', [])).percent, isNull));
    test('marks bubbles only when a key exists', () {
      const cell = Cell(entered: true, answer: 'C');
      expect(bubbleMark(qs[2], cell, 'C'), BubbleMark.correct);
      expect(bubbleMark(qs[1], cell, 'C'), BubbleMark.wrong);
      expect(bubbleMark(qs[1], cell, 'B'), BubbleMark.key);
      expect(bubbleMark(qs[1], cell, 'A'), isNull);
      expect(bubbleMark(qs[3], cell, 'C'), isNull);
      const blank = Cell();
      expect(bubbleMark(qs[1], blank, 'B'), BubbleMark.key);
      expect(bubbleMark(qs[1], blank, 'A'), isNull);
      expect(bubbleMark(qs[3], blank, 'C'), isNull);
    });
    test('groups consecutive question kinds', () {
      final runs = groupRuns(qs);
      expect(runs.map((r) => r.choice), [true, false]);
      expect(runs.map((r) => r.indices), [
        [0, 1, 2, 3],
        [4, 5],
      ]);
      expect(groupRuns([open(1, 1), choice(2, 2), free(3, 3)]).map((r) => r.choice), [false, true, false]);
    });
  });

  group('students', () {
    const roster = [
      RosterEntry(studentNo: '20210010', fullName: 'Işık Öztürk'),
      RosterEntry(studentNo: '20210002', fullName: 'Ali Veli'),
      RosterEntry(studentNo: '20210003', fullName: 'Can Şahin'),
    ];
    final results = [result('20210002', [], complete: true, totalPoints: 80), result('20219999', [], fullName: 'Misafir')];

    test('merges roster, results and extras sorted by number', () {
      final rows = buildStudentList(roster, results, const [RosterEntry(studentNo: '1', fullName: 'Ek'), RosterEntry(studentNo: '20210003', fullName: 'X')]);
      expect(rows.map((r) => r.studentNo), ['1', '20210002', '20210003', '20210010', '20219999']);
      final guest = rows.firstWhere((r) => r.studentNo == '20219999');
      expect([guest.inRoster, guest.fullName], [false, 'Misafir']);
      final can = rows.firstWhere((r) => r.studentNo == '20210003');
      expect([can.inRoster, can.fullName], [true, 'Can Şahin']);
      expect(rows.map(studentStatus), [StudentStatus.none, StudentStatus.complete, StudentStatus.none, StudentStatus.none, StudentStatus.partial]);
      expect(entryOrder(rows).map((r) => r.studentNo), ['1', '20210003', '20210010', '20210002', '20219999']);
    });
    test('sorts numerically when lengths differ', () {
      final rows = buildStudentList(const [RosterEntry(studentNo: '10'), RosterEntry(studentNo: '9')], []);
      expect(rows.map((r) => r.studentNo), ['9', '10']);
    });
    test('searches by number or Turkish-insensitive name', () {
      final rows = buildStudentList(roster, results);
      expect(foldTr('IŞIK Öztürk'), 'isik ozturk');
      expect(filterStudents(rows, 'isik').map((r) => r.studentNo), ['20210010']);
      expect(filterStudents(rows, 'IŞIK').map((r) => r.studentNo), ['20210010']);
      expect(filterStudents(rows, 'şah').map((r) => r.studentNo), ['20210003']);
      expect(filterStudents(rows, '9999').map((r) => r.studentNo), ['20219999']);
      expect(filterStudents(rows, '  '), hasLength(4));
    });
    test('picks the next roster student without a result, wrapping', () {
      final rows = buildStudentList(roster, results);
      // order: 20210002 (done), 20210003, 20210010, 20219999 (not in roster)
      expect(nextStudent(rows, '20210002')?.studentNo, '20210003');
      expect(nextStudent(rows, '20210003')?.studentNo, '20210010');
      expect(nextStudent(rows, '20210010')?.studentNo, '20210003');
      expect(nextStudent(rows, '20219999')?.studentNo, '20210003');
      expect(nextStudent(rows, null)?.studentNo, '20210003');
      expect(nextStudent(rows, 'unknown')?.studentNo, '20210003');
    });
    test('returns null when every roster student has a result', () {
      final rows = buildStudentList(roster, [for (final r in roster) result(r.studentNo, [])]);
      expect(nextStudent(rows, '20210002'), isNull);
      expect(nextStudent([], null), isNull);
    });
    test('upserts results in order', () {
      final r = upsertResult(results, result('20210001', [], totalPoints: 5));
      expect(r.map((x) => x.studentNo), ['20210001', '20210002', '20219999']);
      final replaced = upsertResult(r, result('20210002', [], totalPoints: 1));
      expect(replaced, hasLength(3));
      expect(replaced.firstWhere((x) => x.studentNo == '20210002').totalPoints, 1);
    });
  });

  group('entryFeedback', () {
    ExamQuestion q(String? correctChoice, [String type = 'CHOICE']) =>
        ExamQuestion(id: 1, position: 1, type: type, maxPoints: 1, choiceCount: 5, correctChoice: correctChoice);
    Cell cell(bool entered, String? answer) => Cell(entered: entered, answer: answer);

    test('returns ok for the key letter (case-insensitive key)', () => expect(entryFeedback(q('c'), const Cell(), cell(true, 'C')), 'ok'));
    test('returns the key letter for a wrong letter or a blank', () {
      expect(entryFeedback(q('B'), const Cell(), cell(true, 'D')), 'B');
      expect(entryFeedback(q('B'), const Cell(), cell(true, null)), 'B');
    });
    test('stays silent without a key, on clearing, on unchanged entries and for non-choice questions', () {
      expect(entryFeedback(q(null), const Cell(), cell(true, 'A')), isNull);
      expect(entryFeedback(q('A'), cell(true, 'A'), const Cell()), isNull);
      expect(entryFeedback(q('A'), cell(true, 'B'), cell(true, 'B')), isNull);
      expect(entryFeedback(q('A', 'OPEN'), const Cell(), cell(true, 'A')), isNull);
      expect(entryFeedback(null, const Cell(), cell(true, 'A')), isNull);
    });
    test('announces again when the answer changes', () => expect(entryFeedback(q('A'), cell(true, 'B'), cell(true, 'A')), 'ok'));
  });

  group('live marking', () {
    final qs = [choice(1, 1, 4, 'B', 5), choice(2, 2, 4, 'C', 5), choice(3, 3, 4, null, 5), free(4, 4, 10)];
    Cell c(bool entered, String? answer, [String points = '']) => Cell(entered: entered, answer: answer, points: points);

    test('marks entered rows only, blank as wrong', () {
      expect(rowMark(qs[0], c(true, 'B')), true);
      expect(rowMark(qs[0], c(true, 'A')), false);
      expect(rowMark(qs[0], c(true, null)), false);
      expect(rowMark(qs[0], c(false, null)), isNull);
      expect(rowMark(qs[2], c(true, 'A')), isNull);
      expect(rowMark(qs[3], c(false, null, '3')), isNull);
    });
    test('summarizes the sheet like the server scores it', () {
      final sheet = Sheet(cells: [c(true, 'B'), c(true, 'A'), c(true, 'D'), c(false, null, '7,5')]);
      final s = sheetSummary(qs, 25, sheet);
      expect(s.total, 12.5);
      expect(s.correct, 1);
      expect(s.wrong, 1);
      expect(s.pendingKey, 1);
      expect(s.ungraded, 0);
      expect(s.percent, 0.5);
    });
  });

  group('searchKey', () {
    StudentRow row(String studentNo) => StudentRow(studentNo: studentNo);
    final rows = [row('100'), row('101'), row('102')];

    test('moves the highlight with arrows, clamped', () {
      expect(searchKey('ArrowDown', -1, rows, ''), const SearchOutcome.highlight(0));
      expect(searchKey('ArrowDown', 2, rows, ''), const SearchOutcome.highlight(2));
      expect(searchKey('ArrowUp', 0, rows, ''), const SearchOutcome.highlight(0));
      expect(searchKey('ArrowUp', 2, rows, ''), const SearchOutcome.highlight(1));
      expect(searchKey('ArrowDown', -1, [], ''), isNull);
    });
    test('opens the highlighted row, a single match or an exact number on Enter', () {
      expect(searchKey('Enter', 1, rows, ''), const SearchOutcome.open('101'));
      expect(searchKey('Enter', -1, [row('7')], '7'), const SearchOutcome.open('7'));
      expect(searchKey('Enter', -1, rows, ' 102 '), const SearchOutcome.open('102'));
    });
    test('highlights the first row on Enter with several matches and nothing chosen', () {
      expect(searchKey('Enter', -1, rows, '10'), const SearchOutcome.highlight(0));
      expect(searchKey('Enter', -1, [], 'x'), isNull);
      expect(searchKey('a', 0, rows, ''), isNull);
    });
  });
}

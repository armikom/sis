import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/exam/models.dart';
import 'package:sis_mobile/features/exam/sheets_logic.dart';

const exam = Exam(
  id: 1, courseId: 1, courseCode: 'C', courseName: 'Course', title: 'Vize', totalPoints: 12, resultCount: 2,
  groups: [ExamGroup(id: 9, position: 2, label: '2', text: 'Common stem', questionIds: [2, 3])],
  questions: [
    ExamQuestion(id: 1, position: 1, label: '1', type: 'CHOICE', maxPoints: 4, choiceCount: 4, choiceLabels: 'ABCD', correctChoice: 'B',
        options: [ExamOption(letter: 'A', text: 'one'), ExamOption(letter: 'B', text: 'two')]),
    ExamQuestion(id: 2, position: 2, label: '2a', groupId: 9, type: 'CHOICE', text: 'True?', maxPoints: 2, choiceCount: 2, choiceLabels: 'DY', correctChoice: 'D'),
    ExamQuestion(id: 3, position: 3, label: '2b', groupId: 9, type: 'CHOICE', maxPoints: 2, choiceCount: 2, choiceLabels: 'DY'),
    ExamQuestion(id: 4, position: 4, label: '3', type: 'OPEN', maxPoints: 4),
  ],
);
ExamResult result(String no, List<ExamAnswer> answers, double total) =>
    ExamResult(id: 1, studentNo: no, fullName: 'Snapshot', totalPoints: total, gradedCount: 3, answers: answers);
ExamAnswer a(int q, String? answer, double? points) => ExamAnswer(questionId: q, answer: answer, points: points);

void main() {
  test('marks each item against the key and counts choice outcomes', () {
    final s = studentSheet(exam, result('2', [a(1, 'A', 0), a(2, 'D', 2), a(3, 'Y', null), a(4, 'free text', 3)], 5), 'Roster Name');
    expect(s.fullName, 'Roster Name');
    expect(s.items.map((i) => i.label), ['1', '2a', '2b', '3']);
    expect(s.items.map((i) => i.status), [ItemStatus.wrong, ItemStatus.right, ItemStatus.ungraded, ItemStatus.partial]);
    expect(s.items[1].groupHead?.id, 9);
    expect(s.items[2].groupHead, isNull);
    expect(s.items[0].options, const [
      SheetOption(letter: 'A', text: 'one', mine: true),
      SheetOption(letter: 'B', text: 'two', correct: true),
      SheetOption(letter: 'C'),
      SheetOption(letter: 'D'),
    ]);
    expect(s.items[1].options.map((o) => o.letter), ['D', 'Y']);
    expect([s.correct, s.wrong, s.blank], [1, 1, 0]);
    expect(s.percent, closeTo(5 / 12, 1e-9));
  });
  test('treats missing choice answers as blank and orders students by number', () {
    final sheets = buildSheets(exam, [result('10', [], 0), result('9', [a(1, null, 0)], 0)], const []);
    expect(sheets.map((s) => s.studentNo), ['9', '10']);
    expect(sheets[0].items[0].status, ItemStatus.blank);
    expect(sheets[0].blank, 3);
    expect(buildSheets(exam, [result('10', [], 0), result('9', [], 0)], const [], '10'), hasLength(1));
  });
  test('status of non-choice items follows the points', () {
    final q = exam.questions[3];
    expect(itemStatus(q, 'x', null), ItemStatus.ungraded);
    expect(itemStatus(q, 'x', 4), ItemStatus.right);
    expect(itemStatus(q, 'x', 0), ItemStatus.wrong);
  });
  test('"only wrong" keeps the group header on the first printed member', () {
    final s = studentSheet(exam, result('2', [a(1, 'B', 4), a(2, 'D', 2), a(3, null, null), a(4, 'x', 4)], 10));
    expect(visibleItems(s).map((i) => i.label), ['1', '2a', '2b', '3']);
    final wrong = visibleItems(s, onlyWrong: true);
    expect(wrong.map((i) => i.label), ['2b']);
    expect(wrong[0].groupHead?.id, 9);
  });
}

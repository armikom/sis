/// Pure logic of the per-student exam printout ("sınav dökümü", port of exam-sheets.logic.ts): for every student with
/// a result, each question (and its group's stem) with the student's answer, the key, right/wrong and the points.
library;

import 'models.dart';

enum ItemStatus { right, wrong, partial, blank, ungraded }

const itemStatusText = {
  ItemStatus.right: 'Doğru',
  ItemStatus.wrong: 'Yanlış',
  ItemStatus.partial: 'Kısmi',
  ItemStatus.blank: 'Boş',
  ItemStatus.ungraded: 'Puanlanmadı',
};

class SheetOption {
  const SheetOption({required this.letter, this.text, this.correct = false, this.mine = false});
  final String letter;
  final String? text;
  final bool correct, mine;

  @override
  bool operator ==(Object other) => other is SheetOption && other.letter == letter && other.text == text && other.correct == correct && other.mine == mine;
  @override
  int get hashCode => Object.hash(letter, text, correct, mine);
  @override
  String toString() => 'SheetOption($letter, $text, correct: $correct, mine: $mine)';
}

class SheetItem {
  const SheetItem({required this.question, required this.label, this.groupHead, this.answer, this.points, required this.status, this.options = const []});
  final ExamQuestion question;

  /// Printed label ("4", "3a").
  final String label;

  /// Group header to print before this item (first question of the group), if any.
  final ExamGroup? groupHead;
  final String? answer;
  final double? points;
  final ItemStatus status;
  final List<SheetOption> options;
}

class StudentSheet {
  const StudentSheet({
    required this.studentNo,
    required this.fullName,
    this.form,
    required this.total,
    required this.max,
    this.percent,
    this.correct = 0,
    this.wrong = 0,
    this.blank = 0,
    this.items = const [],
  });
  final String studentNo, fullName;
  final String? form;
  final double total, max;
  final double? percent;
  final int correct, wrong, blank;
  final List<SheetItem> items;
}

ItemStatus itemStatus(ExamQuestion q, String? answer, double? points) {
  if (q.isChoice) {
    if (answer == null || answer.isEmpty) return ItemStatus.blank;
    final key = q.correctChoice ?? '';
    if (key.isEmpty) return ItemStatus.ungraded;
    return answer.toUpperCase() == key.toUpperCase() ? ItemStatus.right : ItemStatus.wrong;
  }
  if (points == null) return ItemStatus.ungraded;
  if (points >= q.maxPoints) return ItemStatus.right;
  return points > 0 ? ItemStatus.partial : ItemStatus.wrong;
}

/// One student's sheet; roster name preferred over the result's snapshot.
StudentSheet studentSheet(Exam exam, ExamResult result, [String? rosterName]) {
  final groups = {for (final g in exam.groups) g.id: g};
  final byQ = {for (final a in result.answers) a.questionId: a};
  int? prev;
  var correct = 0, wrong = 0, blank = 0;
  final items = <SheetItem>[];
  for (final q in exam.sortedQuestions) {
    final a = byQ[q.id];
    final trimmed = (a?.answer ?? '').trim();
    final answer = q.type == 'FREE' || trimmed.isEmpty ? null : trimmed;
    final points = a?.points;
    final status = itemStatus(q, answer, points);
    if (q.isChoice) {
      if (status == ItemStatus.right) {
        correct++;
      } else if (status == ItemStatus.wrong) {
        wrong++;
      } else if (status == ItemStatus.blank) {
        blank++;
      }
    }
    final gid = q.groupId;
    final groupHead = gid != null && gid != prev ? groups[gid] : null;
    prev = gid;
    final mine = answer?.toUpperCase();
    final key = q.correctChoice?.toUpperCase();
    final texts = {for (final o in q.options) o.letter.toUpperCase(): o.text};
    final options = [
      for (final l in q.letters)
        SheetOption(letter: l, text: (texts[l] ?? '').trim().isNotEmpty ? texts[l] : null, correct: l == key, mine: l == mine),
    ];
    items.add(SheetItem(question: q, label: q.printed, groupHead: groupHead, answer: answer, points: points, status: status, options: options));
  }
  final max = exam.totalPoints;
  return StudentSheet(
    studentNo: result.studentNo,
    fullName: (rosterName ?? '').isNotEmpty ? rosterName! : result.fullName,
    form: result.form,
    total: result.totalPoints,
    max: max,
    percent: max > 0 ? result.totalPoints / max : null,
    correct: correct,
    wrong: wrong,
    blank: blank,
    items: items,
  );
}

/// Sheets of every student with a result, in student-number order (or only the one asked for).
List<StudentSheet> buildSheets(Exam exam, List<ExamResult> results, List<RosterEntry> roster, [String? onlyStudent]) {
  final names = {for (final r in roster) r.studentNo: r.fullName};
  final list = results.where((r) => onlyStudent == null || onlyStudent.isEmpty || r.studentNo == onlyStudent).toList()
    ..sort((a, b) => compareStudentNo(a.studentNo, b.studentNo));
  return [for (final r in list) studentSheet(exam, r, names[r.studentNo])];
}

/// Items to print; with [onlyWrong] (wrong, blank and partial ones) the group header moves to the first printed member.
List<SheetItem> visibleItems(StudentSheet s, {bool onlyWrong = false}) {
  if (!onlyWrong) return s.items;
  final out = <SheetItem>[];
  ExamGroup? pendingHead;
  for (final it in s.items) {
    if (it.groupHead != null) pendingHead = it.groupHead;
    if (it.question.groupId == null) pendingHead = null;
    if (it.status == ItemStatus.right || it.status == ItemStatus.ungraded) continue;
    out.add(pendingHead != null && it.question.groupId != null
        ? SheetItem(question: it.question, label: it.label, groupHead: pendingHead, answer: it.answer, points: it.points, status: it.status, options: it.options)
        : it);
    pendingHead = null;
  }
  return out;
}

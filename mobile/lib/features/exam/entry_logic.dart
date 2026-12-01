/// Pure logic of the fast answer-entry tool (port of exam-entry.logic.ts, docs/11-EXAMS.md §4.2).
/// The screen is a thin layer over these functions.
library;

import 'dart:convert';

import 'models.dart';

export 'models.dart' show formatPoints, foldTr, compareStudentNo;

const _keep = Object();

/// Entry state of one question. [points] is the raw text of the points field (accepts `,` or `.`).
class Cell {
  const Cell({this.entered = false, this.answer, this.points = '', this.text = ''});

  /// CHOICE: true once a letter or an explicit blank was entered.
  final bool entered;

  /// CHOICE: the letter, or null (blank when [entered], not yet entered otherwise).
  final String? answer;

  /// OPEN/FREE: raw points text; '' = not graded.
  final String points;

  /// OPEN: answer text.
  final String text;

  Cell copyWith({bool? entered, Object? answer = _keep, String? points, String? text}) => Cell(
        entered: entered ?? this.entered,
        answer: identical(answer, _keep) ? this.answer : answer as String?,
        points: points ?? this.points,
        text: text ?? this.text,
      );

  Json toJson() => {'entered': entered, 'answer': answer, 'points': points, 'text': text};

  @override
  bool operator ==(Object other) => other is Cell && other.entered == entered && other.answer == answer && other.points == points && other.text == text;
  @override
  int get hashCode => Object.hash(entered, answer, points, text);
  @override
  String toString() => 'Cell($entered, $answer, "$points", "$text")';
}

/// Cells are indexed like the questions list (sorted by position).
class Sheet {
  const Sheet({required this.cells, this.active = 0});
  final List<Cell> cells;
  final int active;

  Sheet withActive(int active) => Sheet(cells: cells, active: active);

  @override
  bool operator ==(Object other) {
    if (other is! Sheet || other.active != active || other.cells.length != cells.length) return false;
    for (var i = 0; i < cells.length; i++) {
      if (cells[i] != other.cells[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(active, Object.hashAll(cells));
}

List<ExamQuestion> sortQuestions(List<ExamQuestion> questions) => [...questions]..sort((a, b) => a.position.compareTo(b.position));

/* ---------- points ---------- */

final _pointsRe = RegExp(r'^\d+([.,]\d*)?$|^[.,]\d+$');

/// Outcome of reading a points field: empty, a number, or not a number.
class Points {
  const Points.empty()
      : value = null,
        invalid = false;
  const Points.of(double this.value) : invalid = false;
  const Points.invalid()
      : value = null,
        invalid = true;
  final double? value;
  final bool invalid;
  bool get isEmpty => value == null && !invalid;
}

/// '' → empty, a non-negative decimal (`,` or `.`) → number, anything else → invalid.
Points parsePoints(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return const Points.empty();
  if (!_pointsRe.hasMatch(s)) return const Points.invalid();
  var t = s.replaceFirst(',', '.');
  if (t.startsWith('.')) t = '0$t';
  if (t.endsWith('.')) t = '${t}0';
  final n = double.tryParse(t);
  return n != null && n.isFinite ? Points.of(n) : const Points.invalid();
}

/// Validation message for a points field, or null when valid (empty = not graded = valid).
String? pointsError(ExamQuestion q, String raw) {
  if (q.isChoice) return null;
  final p = parsePoints(raw);
  if (p.isEmpty) return null;
  if (p.invalid) return 'Geçerli bir sayı girin';
  if (p.value! > q.maxPoints) return 'En fazla ${formatPoints(q.maxPoints)} puan';
  return null;
}

/* ---------- sheet construction ---------- */

Sheet emptySheet(int questionCount) => Sheet(cells: List.filled(questionCount, const Cell()));

/// Pre-fills the sheet from a saved result; the active question is the first one not yet entered.
Sheet sheetFromResult(List<ExamQuestion> questions, ExamResult? result) {
  final byId = {for (final a in result?.answers ?? const <ExamAnswer>[]) a.questionId: a};
  final cells = [
    for (final q in questions)
      () {
        final a = byId[q.id];
        if (a == null) return const Cell();
        final points = a.points == null ? '' : formatPoints(a.points!);
        return switch (q.type) {
          'CHOICE' => Cell(entered: true, answer: (a.answer ?? '').isNotEmpty ? a.answer!.toUpperCase() : null),
          'OPEN' => Cell(text: a.answer ?? '', points: points),
          _ => Cell(points: points),
        };
      }(),
  ];
  var first = -1;
  for (var i = 0; i < questions.length; i++) {
    if (!isEntered(questions[i], cells[i])) {
      first = i;
      break;
    }
  }
  return Sheet(cells: cells, active: first < 0 ? 0 : first);
}

/* ---------- progress / validation ---------- */

bool isEntered(ExamQuestion q, Cell cell) => switch (q.type) {
      'CHOICE' => cell.entered,
      'OPEN' => cell.points.trim().isNotEmpty || cell.text.trim().isNotEmpty,
      _ => cell.points.trim().isNotEmpty,
    };

({int entered, int total}) progress(List<ExamQuestion> questions, Sheet sheet) {
  var entered = 0;
  for (var i = 0; i < questions.length; i++) {
    if (isEntered(questions[i], sheet.cells[i])) entered++;
  }
  return (entered: entered, total: questions.length);
}

/// Indices of CHOICE questions with neither a letter nor an explicit blank.
List<int> unenteredChoices(List<ExamQuestion> questions, Sheet sheet) =>
    [for (var i = 0; i < questions.length; i++) if (questions[i].isChoice && !sheet.cells[i].entered) i];

/// Indices of OPEN/FREE questions whose points field is invalid or out of range.
List<int> invalidQuestions(List<ExamQuestion> questions, Sheet sheet) =>
    [for (var i = 0; i < questions.length; i++) if (pointsError(questions[i], sheet.cells[i].points) != null) i];

/// Stable fingerprint of the user-visible entry state, for dirty tracking. The text is what the web client's
/// `JSON.stringify` produces, so drafts written by either client compare equal.
String sheetSignature(List<ExamQuestion> questions, Sheet sheet) {
  final parts = <String>[];
  for (var i = 0; i < questions.length; i++) {
    final q = questions[i];
    final c = sheet.cells[i];
    if (q.isChoice) {
      parts.add(jsonEncode(c.entered ? (c.answer ?? '-') : ''));
      continue;
    }
    final p = parsePoints(c.points);
    final first = p.invalid ? jsonEncode(c.points) : (p.value == null ? 'null' : jsNumber(p.value!));
    parts.add('[$first,${jsonEncode(q.type == 'OPEN' ? c.text.trim() : '')}]');
  }
  return '[${parts.join(',')}]';
}

/* ---------- mutations (pure) ---------- */

Sheet setActive(Sheet sheet, int index) {
  final max = sheet.cells.length - 1;
  final active = max < 0 ? 0 : index.clamp(0, max);
  return active == sheet.active ? sheet : sheet.withActive(active);
}

Sheet updateCell(Sheet sheet, int index, Cell Function(Cell) patch) {
  if (index < 0 || index >= sheet.cells.length) return sheet;
  final cells = [...sheet.cells];
  cells[index] = patch(cells[index]);
  return Sheet(cells: cells, active: sheet.active);
}

Sheet _clearCell(Sheet sheet, int index) => updateCell(sheet, index, (_) => const Cell());

/// Tap on a bubble: selects the letter and activates the question; tapping the selected letter clears it.
Sheet clickBubble(List<ExamQuestion> questions, Sheet sheet, int index, String letter) {
  if (index < 0 || index >= questions.length) return sheet;
  final q = questions[index];
  if (!q.isChoice || !q.letters.contains(letter)) return sheet;
  final cell = sheet.cells[index];
  final next = cell.entered && cell.answer == letter
      ? _clearCell(sheet, index)
      : updateCell(sheet, index, (c) => c.copyWith(entered: true, answer: letter));
  return next.withActive(index);
}

/* ---------- keyboard contract (§4.2) ---------- */

/// A key press as the web client's `KeyboardEvent`: [key] is "a", " ", "Enter", "ArrowLeft", "Tab", "Backspace"…
class KeyLike {
  const KeyLike(this.key, {this.ctrl = false, this.meta = false, this.alt = false, this.shift = false});
  final String key;
  final bool ctrl, meta, alt, shift;
}

class KeyOutcome {
  const KeyOutcome.unhandled()
      : handled = false,
        sheet = null,
        save = false,
        rejected = null;
  const KeyOutcome(Sheet this.sheet, {this.save = false, this.rejected}) : handled = true;
  final bool handled;
  final Sheet? sheet;
  final bool save;

  /// Index of the question that refused the letter (not one of its labels).
  final int? rejected;
}

/// A single Latin letter A–Z or digit, upper-cased (Turkish 'ı'/'i' become 'I'), else null.
String? keyLetter(String key) {
  if (key.runes.length != 1) return null;
  final u = key.toUpperCase();
  return RegExp(r'^[A-Z0-9]$').hasMatch(u) ? u : null;
}

/// Sheet-level key handling (focus on the sheet, not inside a text/points field).
/// Unhandled keys must keep their default behaviour.
KeyOutcome reduceKey(List<ExamQuestion> questions, Sheet sheet, KeyLike e) {
  final n = questions.length;
  if (n == 0) return const KeyOutcome.unhandled();
  final i = sheet.active.clamp(0, n - 1);
  final q = questions[i];
  final last = i == n - 1;
  final mod = e.ctrl || e.meta;

  if (e.key == 'Enter') {
    if (mod) return KeyOutcome(sheet, save: true);
    if (e.alt || e.shift) return const KeyOutcome.unhandled();
    return last ? KeyOutcome(sheet, save: true) : KeyOutcome(setActive(sheet, i + 1));
  }
  // Leave browser/OS shortcuts (Ctrl+R, ⌘+L, AltGr/Option characters …) alone.
  if (mod || e.alt) return const KeyOutcome.unhandled();

  switch (e.key) {
    case 'ArrowLeft':
    case 'ArrowUp':
      return KeyOutcome(setActive(sheet, i - 1));
    case 'ArrowRight':
    case 'ArrowDown':
      return KeyOutcome(setActive(sheet, i + 1));
    case 'Tab':
      // At the ends let Tab move focus out of the sheet (to the save button etc.).
      if (e.shift) return i == 0 ? const KeyOutcome.unhandled() : KeyOutcome(setActive(sheet, i - 1));
      return last ? const KeyOutcome.unhandled() : KeyOutcome(setActive(sheet, i + 1));
    case 'Backspace':
      final target = i - 1 < 0 ? 0 : i - 1;
      return KeyOutcome(setActive(_clearCell(sheet, target), target));
    case ' ':
    case 'Spacebar':
    case '-':
      final blank = q.isChoice
          ? updateCell(sheet, i, (c) => c.copyWith(entered: true, answer: null))
          : updateCell(sheet, i, (c) => c.copyWith(points: ''));
      return KeyOutcome(setActive(blank, i + 1));
  }

  final letter = keyLetter(e.key);
  if (letter == null || !q.isChoice) return const KeyOutcome.unhandled();
  if (!q.letters.contains(letter)) return KeyOutcome(sheet, rejected: i);
  return KeyOutcome(setActive(updateCell(sheet, i, (c) => c.copyWith(entered: true, answer: letter)), i + 1));
}

/* ---------- save request ---------- */

/// The student's complete answer set (§3.3). CHOICE: letter or null (blank; not-yet-entered is sent as blank),
/// points always null (server computes). OPEN: text + points. FREE: points only.
/// Callers validate first; an invalid points field is sent as null.
List<ExamAnswer> requestAnswers(List<ExamQuestion> questions, Sheet sheet) => [
      for (var i = 0; i < questions.length; i++)
        () {
          final q = questions[i];
          final c = sheet.cells[i];
          final points = parsePoints(c.points).value;
          return switch (q.type) {
            'CHOICE' => ExamAnswer(questionId: q.id, answer: c.entered ? c.answer : null),
            'OPEN' => ExamAnswer(questionId: q.id, answer: c.text.trim().isNotEmpty ? c.text.trim() : null, points: points),
            _ => ExamAnswer(questionId: q.id, points: points),
          };
        }(),
    ];

/// Body of PUT /api/exams/{id}/results/{studentNo}.
Json buildResultRequest(List<ExamQuestion> questions, Sheet sheet, [String? fullName]) {
  final name = (fullName ?? '').trim();
  return {
    'fullName': name.isNotEmpty ? name : null,
    'note': null,
    'answers': [for (final a in requestAnswers(questions, sheet)) a.toJson()],
  };
}

/* ---------- result summary ---------- */

class ResultSummary {
  const ResultSummary({
    required this.total,
    required this.max,
    this.percent,
    this.correct = 0,
    this.wrong = 0,
    this.blank = 0,
    this.pendingKey = 0,
    this.ungraded = 0,
    this.choiceCount = 0,
  });
  final double total, max;

  /// 0..1, null when the exam total is 0.
  final double? percent;
  final int correct, wrong, blank;

  /// CHOICE questions without an answer key (their score is pending).
  final int pendingKey;

  /// OPEN/FREE questions without points.
  final int ungraded;
  final int choiceCount;
}

ResultSummary _summarize(List<ExamQuestion> questions, double examTotal, double total, List<ExamAnswer> answers) {
  final byId = {for (final a in answers) a.questionId: a};
  var correct = 0, wrong = 0, blank = 0, pendingKey = 0, ungraded = 0, choiceCount = 0;
  for (final q in questions) {
    final a = byId[q.id];
    if (!q.isChoice) {
      if (a?.points == null) ungraded++;
      continue;
    }
    choiceCount++;
    final key = q.correctChoice ?? '';
    if (key.isEmpty) pendingKey++;
    final answer = a?.answer ?? '';
    if (answer.isEmpty) {
      blank++;
      continue;
    }
    if (key.isEmpty) continue;
    final right = a!.points != null ? a.points! > 0 : answer.toUpperCase() == key.toUpperCase();
    if (right) {
      correct++;
    } else {
      wrong++;
    }
  }
  return ResultSummary(
    total: total,
    max: examTotal,
    percent: examTotal > 0 ? total / examTotal : null,
    correct: correct,
    wrong: wrong,
    blank: blank,
    pendingKey: pendingKey,
    ungraded: ungraded,
    choiceCount: choiceCount,
  );
}

ResultSummary summarize(List<ExamQuestion> questions, double examTotal, ExamResult result) =>
    _summarize(questions, examTotal, result.totalPoints, result.answers);

enum BubbleMark { correct, wrong, key }

/// Right/wrong marking of one bubble against the answer key (null without a key).
/// The key bubble is always outlined, also before the question is entered, so the key stays visible.
BubbleMark? bubbleMark(ExamQuestion q, Cell cell, String letter) {
  final key = q.correctChoice?.toUpperCase() ?? '';
  if (!q.isChoice || key.isEmpty) return null;
  if (cell.entered && cell.answer == letter) return letter == key ? BubbleMark.correct : BubbleMark.wrong;
  return letter == key ? BubbleMark.key : null;
}

/// Row state of an entered CHOICE question against the key: true = correct, false = wrong (blank counts as wrong);
/// null without key or entry.
bool? rowMark(ExamQuestion q, Cell cell) {
  final key = q.correctChoice?.toUpperCase() ?? '';
  if (!q.isChoice || key.isEmpty || !cell.entered) return null;
  return cell.answer == key;
}

/// Live summary of the sheet as currently entered, scored like the server (ExamMath.choicePoints):
/// correct → maxPoints, wrong/blank → 0, no key → pending. Invalid points fields count as ungraded.
ResultSummary sheetSummary(List<ExamQuestion> questions, double examTotal, Sheet sheet) {
  final req = requestAnswers(questions, sheet);
  var total = 0.0;
  final answers = <ExamAnswer>[];
  for (var i = 0; i < req.length; i++) {
    final q = questions[i];
    final a = req[i];
    var points = a.points;
    if (q.isChoice) {
      final key = q.correctChoice?.toUpperCase() ?? '';
      points = key.isNotEmpty ? (a.answer == key ? q.maxPoints : 0) : null;
    }
    if (points != null) total += points;
    answers.add(ExamAnswer(questionId: a.questionId, answer: a.answer, points: points));
  }
  return _summarize(questions, examTotal, total, answers);
}

/* ---------- question layout ---------- */

/// Consecutive CHOICE questions form a bubble block; OPEN/FREE questions form card blocks.
class Run {
  Run(this.choice, this.indices);
  final bool choice;
  final List<int> indices;
}

List<Run> groupRuns(List<ExamQuestion> questions) {
  final runs = <Run>[];
  for (var i = 0; i < questions.length; i++) {
    final choice = questions[i].isChoice;
    if (runs.isNotEmpty && runs.last.choice == choice) {
      runs.last.indices.add(i);
    } else {
      runs.add(Run(choice, [i]));
    }
  }
  return runs;
}

/* ---------- students ---------- */

class StudentRow {
  StudentRow({required this.studentNo, this.fullName = '', this.inRoster = true, this.result});
  final String studentNo;
  String fullName;
  final bool inRoster;
  ExamResult? result;
}

/// Roster ∪ students with results ∪ manually added numbers, sorted by student number.
List<StudentRow> buildStudentList(List<RosterEntry> roster, List<ExamResult> results, [List<RosterEntry> extras = const []]) {
  final map = <String, StudentRow>{};
  for (final r in roster) {
    map[r.studentNo] = StudentRow(studentNo: r.studentNo, fullName: r.fullName);
  }
  for (final res in results) {
    final row = map[res.studentNo];
    if (row != null) {
      row.result = res;
    } else {
      map[res.studentNo] = StudentRow(studentNo: res.studentNo, fullName: res.fullName, inRoster: false, result: res);
    }
  }
  for (final e in extras) {
    final row = map[e.studentNo];
    if (row == null) {
      map[e.studentNo] = StudentRow(studentNo: e.studentNo, fullName: e.fullName, inRoster: false);
    } else if (row.fullName.isEmpty && e.fullName.isNotEmpty) {
      row.fullName = e.fullName;
    }
  }
  return map.values.toList()..sort((a, b) => compareStudentNo(a.studentNo, b.studentNo));
}

List<StudentRow> filterStudents(List<StudentRow> rows, String query) {
  final q = foldTr(query.trim());
  if (q.isEmpty) return [...rows];
  return rows.where((r) => r.studentNo.contains(q) || foldTr(r.fullName).contains(q)).toList();
}

enum StudentStatus { none, partial, complete }

StudentStatus studentStatus(StudentRow row) => row.result == null ? StudentStatus.none : (row.result!.complete ? StudentStatus.complete : StudentStatus.partial);

const studentStatusLabel = {StudentStatus.none: 'Girilmedi', StudentStatus.partial: 'Eksik', StudentStatus.complete: 'Tamam'};

/// Next roster student without a result after [currentNo] in list order (wrapping); null when none.
StudentRow? nextStudent(List<StudentRow> rows, String? currentNo) {
  final start = currentNo == null ? -1 : rows.indexWhere((r) => r.studentNo == currentNo);
  for (var k = 1; k <= rows.length; k++) {
    final r = rows[(start + k + rows.length) % rows.length];
    if (r.studentNo != currentNo && r.inRoster && r.result == null) return r;
  }
  return null;
}

/// Inserts or replaces a result, keeping the list sorted by student number.
List<ExamResult> upsertResult(List<ExamResult> results, ExamResult r) =>
    [...results.where((x) => x.studentNo != r.studentNo), r]..sort((a, b) => compareStudentNo(a.studentNo, b.studentNo));

/* ---------- live answer-key feedback ---------- */

/// Feedback for a CHOICE entry that just changed [before] → [after]: 'ok' when the entered letter matches the key,
/// else the correct label to announce. Null when the question has no key, nothing new was entered (clearing,
/// re-entering the same value) or the key is not one of the question's labels. A blank entry counts as wrong.
String? entryFeedback(ExamQuestion? q, Cell before, Cell after) {
  if (q == null || !q.isChoice || !after.entered) return null;
  if (before.entered && before.answer == after.answer) return null;
  final key = q.correctChoice?.toUpperCase() ?? '';
  if (key.isEmpty || !q.letters.contains(key)) return null;
  return after.answer == key ? 'ok' : key;
}

/* ---------- student search box keyboard ---------- */

/// Outcome of a key in the student search box: a new highlight or a student to open.
class SearchOutcome {
  const SearchOutcome.highlight(int this.hl) : open = null;
  const SearchOutcome.open(String this.open) : hl = null;
  final int? hl;
  final String? open;

  @override
  bool operator ==(Object other) => other is SearchOutcome && other.hl == hl && other.open == open;
  @override
  int get hashCode => Object.hash(hl, open);
}

/// Keys in the student search box. [hl] is the highlighted index in [rows] (-1 = none).
/// ↑/↓ move the highlight; Enter opens the highlighted row, the only row left, or an exact student number;
/// otherwise Enter highlights the first row. Other keys → null (default behaviour).
SearchOutcome? searchKey(String key, int hl, List<StudentRow> rows, String query) {
  final n = rows.length;
  switch (key) {
    case 'ArrowDown':
      return n > 0 ? SearchOutcome.highlight(hl + 1 > n - 1 ? n - 1 : hl + 1) : null;
    case 'ArrowUp':
      return n > 0 ? SearchOutcome.highlight(hl - 1 < 0 ? 0 : hl - 1) : null;
    case 'Enter':
      if (hl >= 0 && hl < n) return SearchOutcome.open(rows[hl].studentNo);
      if (n == 1) return SearchOutcome.open(rows[0].studentNo);
      final q = query.trim();
      for (final r in rows) {
        if (r.studentNo == q) return SearchOutcome.open(r.studentNo);
      }
      return n > 0 ? const SearchOutcome.highlight(0) : null;
    default:
      return null;
  }
}

/// Display order for entry: students without a result first, then those with one; number order within each group.
List<StudentRow> entryOrder(List<StudentRow> rows) => [...rows.where((r) => r.result == null), ...rows.where((r) => r.result != null)];

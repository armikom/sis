/// Pure logic of the grade export (port of exam-export.logic.ts): selectable CSV columns in a chosen order.
library;

import 'models.dart';

/// One selectable CSV column. Keys are stable across exams so a saved layout can be reused.
class ExportColumn {
  const ExportColumn(this.key, this.label, this.header, this.group);
  final String key;
  final String label;

  /// Header written to the CSV.
  final String header;

  /// student | score | question
  final String group;
}

class ExportOptions {
  const ExportOptions({this.separator = ';', this.includeHeader = true, this.includeMissing = false});

  /// ';' or ','.
  final String separator;
  final bool includeHeader;

  /// Also write roster students that have no result (their score cells stay empty).
  final bool includeMissing;

  ExportOptions copyWith({String? separator, bool? includeHeader, bool? includeMissing}) => ExportOptions(
        separator: separator ?? this.separator,
        includeHeader: includeHeader ?? this.includeHeader,
        includeMissing: includeMissing ?? this.includeMissing,
      );
}

const defaultColumnKeys = ['studentNo', 'fullName', 'points'];
const defaultExportOptions = ExportOptions();

const _baseColumns = [
  ExportColumn('studentNo', 'Öğrenci No', 'OgrenciNo', 'student'),
  ExportColumn('fullName', 'Ad Soyad', 'AdSoyad', 'student'),
  ExportColumn('points', 'Not (toplam puan)', 'Not', 'score'),
  ExportColumn('grade100', "Not (100'lük / yüzde)", 'Not100', 'score'),
  ExportColumn('status', 'Durum', 'Durum', 'score'),
  ExportColumn('correct', 'Doğru sayısı', 'Dogru', 'score'),
  ExportColumn('wrong', 'Yanlış sayısı', 'Yanlis', 'score'),
  ExportColumn('blank', 'Boş sayısı', 'Bos', 'score'),
  ExportColumn('note', 'Açıklama', 'Aciklama', 'score'),
];

/// All columns available for an exam: base columns, then answer + points per question.
List<ExportColumn> availableColumns(Exam exam) {
  final hasChoice = exam.questions.any((q) => q.isChoice);
  final cols = _baseColumns.where((c) => hasChoice || !const ['correct', 'wrong', 'blank'].contains(c.key)).toList();
  for (final q in exam.sortedQuestions) {
    final n = q.printed;
    if (q.type != 'FREE') cols.add(ExportColumn('q${q.position}a', 'S$n cevap', 'S$n', 'question'));
    cols.add(ExportColumn('q${q.position}p', 'S$n puan', 'S$n Puan', 'question'));
  }
  return cols;
}

/// Keeps saved keys that exist for this exam, in saved order; falls back to defaults when nothing survives.
List<String> restoreSelection(List<String>? saved, List<ExportColumn> available) {
  final known = {for (final c in available) c.key};
  final kept = <String>[];
  for (final k in saved ?? const <String>[]) {
    if (known.contains(k) && !kept.contains(k)) kept.add(k);
  }
  return kept.isNotEmpty ? kept : defaultColumnKeys.where(known.contains).toList();
}

/// Moves [key] to [index] in the selection, inserting it if absent. Does not mutate.
List<String> placeColumn(List<String> selected, String key, int index) {
  final from = selected.indexOf(key);
  final next = selected.where((k) => k != key).toList();
  var at = index;
  if (from >= 0 && from < index) at--;
  at = at.clamp(0, next.length);
  next.insert(at, key);
  return next;
}

class ExportRow {
  const ExportRow(this.studentNo, this.fullName, this.result);
  final String studentNo, fullName;
  final ExamResult? result;
}

/// Results (plus roster students without one, if asked), roster name preferred, sorted by student number.
List<ExportRow> exportRows(List<RosterEntry> roster, List<ExamResult> results, bool includeMissing) {
  final names = {for (final r in roster) r.studentNo: r.fullName};
  final rows = <String, ExportRow>{};
  if (includeMissing) {
    for (final r in roster) {
      rows[r.studentNo] = ExportRow(r.studentNo, r.fullName, null);
    }
  }
  for (final res in results) {
    final name = names[res.studentNo] ?? '';
    rows[res.studentNo] = ExportRow(res.studentNo, name.isNotEmpty ? name : res.fullName, res);
  }
  return rows.values.toList()..sort((a, b) => compareStudentNo(a.studentNo, b.studentNo));
}

String _num(num? v, String sep) {
  if (v == null || v.isNaN) return '';
  final s = jsNumber(roundTo2(v));
  return sep == ';' ? s.replaceAll('.', ',') : s;
}

/// Quotes when needed; text cells starting with a formula character are prefixed with ' (same rule as the server CSV).
String escapeCell(String val, String sep, bool text) {
  if (val.isEmpty) return '';
  var v = val;
  var quote = v.contains(sep) || v.contains('"') || v.contains('\n') || v.contains('\r');
  if (text && '=+-@\t\r'.contains(v[0])) {
    v = "'$v";
    quote = true;
  }
  return quote ? '"${v.replaceAll('"', '""')}"' : v;
}

(String, bool) _cell(String key, ExportRow row, Exam exam, Map<int, ExamQuestion> byPos, String sep) {
  final res = row.result;
  (String, bool) t(String? v) => (v ?? '', true);
  (String, bool) n(num? v) => (_num(v, sep), false);
  switch (key) {
    case 'studentNo':
      return t(row.studentNo);
    case 'fullName':
      return t(row.fullName);
    case 'status':
      return t(res == null ? 'Girilmedi' : (res.complete ? 'Tamam' : 'Eksik'));
    case 'note':
      return t(res?.note);
  }
  if (res == null) return n(null);
  final pct = exam.totalPoints > 0 ? res.totalPoints / exam.totalPoints : null;
  switch (key) {
    case 'points':
      return n(res.totalPoints);
    case 'grade100':
      return n(pct == null ? null : pct * 100);
    case 'correct':
    case 'wrong':
    case 'blank':
      return n(_choiceCount(key, res, exam));
  }
  final m = RegExp(r'^q(\d+)([ap])$').firstMatch(key);
  final q = m == null ? null : byPos[int.parse(m[1]!)];
  if (m == null || q == null) return t('');
  ExamAnswer? a;
  for (final x in res.answers) {
    if (x.questionId == q.id) {
      a = x;
      break;
    }
  }
  return m[2] == 'a' ? t(q.type == 'FREE' ? '' : a?.answer) : n(a?.points);
}

int _choiceCount(String key, ExamResult res, Exam exam) {
  final answers = <int, String?>{};
  for (final a in res.answers) {
    answers.putIfAbsent(a.questionId, () => a.answer);
  }
  var c = 0;
  for (final q in exam.questions) {
    if (!q.isChoice) continue;
    final ans = answers[q.id] ?? '';
    if (key == 'blank') {
      if (ans.isEmpty) c++;
      continue;
    }
    final correct = q.correctChoice ?? '';
    if (ans.isEmpty || correct.isEmpty) continue;
    if ((ans == correct) == (key == 'correct')) c++;
  }
  return c;
}

/// CSV text (UTF-8 BOM, CRLF) with exactly the selected columns in the selected order.
String buildCsv(Exam exam, List<RosterEntry> roster, List<ExamResult> results, List<String> keys, ExportOptions opts) {
  final cols = {for (final c in availableColumns(exam)) c.key: c};
  final selected = [for (final k in keys) if (cols[k] != null) cols[k]!];
  final byPos = {for (final q in exam.questions) q.position: q};
  final sep = opts.separator;
  final lines = <String>[];
  if (opts.includeHeader) lines.add(selected.map((c) => escapeCell(c.header, sep, true)).join(sep));
  for (final row in exportRows(roster, results, opts.includeMissing)) {
    lines.add(selected.map((c) {
      final (v, text) = _cell(c.key, row, exam, byPos, sep);
      return escapeCell(v, sep, text);
    }).join(sep));
  }
  return '﻿${lines.map((l) => '$l\r\n').join()}';
}

const _ascii = {
  'ç': 'c', 'Ç': 'C', 'ğ': 'g', 'Ğ': 'G', 'ı': 'i', 'İ': 'I', 'ö': 'o', 'Ö': 'O', 'ş': 's', 'Ş': 'S', 'ü': 'u', 'Ü': 'U',
  'â': 'a', 'Â': 'A', 'î': 'i', 'Î': 'I', 'û': 'u', 'Û': 'U', 'ê': 'e', 'Ê': 'E', 'ô': 'o', 'Ô': 'O',
  'á': 'a', 'à': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'Á': 'A', 'À': 'A', 'Ä': 'A', 'Ã': 'A', 'Å': 'A',
  'é': 'e', 'è': 'e', 'ë': 'e', 'É': 'E', 'È': 'E', 'Ë': 'E', 'í': 'i', 'ì': 'i', 'ï': 'i', 'Í': 'I', 'Ì': 'I', 'Ï': 'I',
  'ó': 'o', 'ò': 'o', 'õ': 'o', 'Ó': 'O', 'Ò': 'O', 'Õ': 'O', 'ú': 'u', 'ù': 'u', 'Ú': 'U', 'Ù': 'U',
  'ñ': 'n', 'Ñ': 'N', 'ý': 'y', 'Ý': 'Y', 'ÿ': 'y',
}; // the web client uses Unicode NFKD; Dart has no normaliser, so the usual Latin letters are mapped by hand

/// ASCII slug of a name for file names ("Vize Sınavı" → "Vize-Sinavi").
String asciiSlug(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    // combining marks of already-decomposed text are dropped
    if (r >= 0x300 && r <= 0x36f) continue;
    b.write(_ascii[ch] ?? ch);
  }
  return b.toString().replaceAll(RegExp('[^A-Za-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
}

/// Safe file name: notlar_`course`_`title`.csv
String exportFilename(Exam exam) {
  final course = asciiSlug(exam.courseCode);
  final title = asciiSlug(exam.title);
  return 'notlar_${course.isNotEmpty ? course : 'ders'}_${title.isNotEmpty ? title : exam.id}.csv';
}

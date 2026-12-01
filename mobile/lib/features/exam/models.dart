/// Typed views of the exam endpoints' answers (ExamDtos on the server, docs/11-EXAMS.md) and the small text helpers
/// the exam screens share. Pure Dart: no widgets, so the logic files and their tests can use it.
library;

import '../../core/api.dart' show Json;
import '../../core/json.dart';
import '../../core/question_labels.dart';
import '../../ui/topics.dart' show Topic;

export '../../core/api.dart' show Json;

const questionTypes = ['CHOICE', 'OPEN', 'FREE'];
const questionTypeLabels = {'CHOICE': 'Seçenekli', 'OPEN': 'Açık uçlu', 'FREE': 'Serbest'};

class ExamOption {
  const ExamOption({required this.letter, this.text, this.rationale});
  factory ExamOption.fromJson(Json j) => ExamOption(letter: j.str('letter'), text: j.strOrNull('text'), rationale: j.strOrNull('rationale'));
  final String letter;
  final String? text;
  final String? rationale;

  Json toJson() => {'letter': letter, 'text': text, 'rationale': rationale};

  @override
  bool operator ==(Object other) => other is ExamOption && other.letter == letter && other.text == text && other.rationale == rationale;
  @override
  int get hashCode => Object.hash(letter, text, rationale);
  @override
  String toString() => 'ExamOption($letter, $text, $rationale)';
}

class ExamQuestion {
  const ExamQuestion({
    required this.id,
    required this.position,
    required this.type,
    this.text,
    this.topic,
    required this.maxPoints,
    this.choiceCount,
    this.correctChoice,
    this.poolQuestionId,
    this.label,
    this.choiceLabels,
    this.html,
    this.groupId,
    this.subLabel,
    this.topicIds = const [],
    this.topics = const [],
    this.options = const [],
    this.explanation,
  });

  factory ExamQuestion.fromJson(Json j) => ExamQuestion(
        id: j.integer('id'),
        position: j.integer('position'),
        type: j.str('type', 'CHOICE'),
        text: j.strOrNull('text'),
        topic: j.strOrNull('topic'),
        maxPoints: j.number('maxPoints'),
        choiceCount: j.intOrNull('choiceCount'),
        correctChoice: j.strOrNull('correctChoice'),
        poolQuestionId: j.intOrNull('poolQuestionId'),
        label: j.strOrNull('label'),
        choiceLabels: j.strOrNull('choiceLabels'),
        html: j.strOrNull('html'),
        groupId: j.intOrNull('groupId'),
        subLabel: j.strOrNull('subLabel'),
        topicIds: [for (final v in (j['topicIds'] as List?) ?? const []) if (v is num) v.toInt()],
        topics: Topic.listFromApi(j['topics']),
        options: [for (final o in j.list('options')) ExamOption.fromJson(o)],
        explanation: j.strOrNull('explanation'),
      );

  final int id;
  final int position;

  /// CHOICE | OPEN | FREE.
  final String type;
  final String? text;
  final String? topic;
  final double maxPoints;
  final int? choiceCount;
  final String? correctChoice;
  final int? poolQuestionId;

  /// Number printed on the paper ("4", "3a"); absent on older servers.
  final String? label;
  final String? choiceLabels;
  final String? html;
  final int? groupId;
  final String? subLabel;
  final List<int> topicIds;
  final List<Topic> topics;
  final List<ExamOption> options;
  final String? explanation;

  bool get isChoice => type == 'CHOICE';

  /// Option labels of a CHOICE question ("A".."D", "D"/"Y", "1"/"0"); empty for other types.
  List<String> get letters => optionLabels(type: type, choiceLabels: choiceLabels, choiceCount: choiceCount);

  /// The label the server sent, or the position for older servers.
  String get printed {
    final l = (label ?? '').trim();
    return l.isNotEmpty ? l : '$position';
  }

  ExamQuestion copyWith({String? type, String? choiceLabels, int? choiceCount, String? correctChoice, double? maxPoints}) => ExamQuestion(
        id: id,
        position: position,
        type: type ?? this.type,
        text: text,
        topic: topic,
        maxPoints: maxPoints ?? this.maxPoints,
        choiceCount: choiceCount ?? this.choiceCount,
        correctChoice: correctChoice ?? this.correctChoice,
        poolQuestionId: poolQuestionId,
        label: label,
        choiceLabels: choiceLabels ?? this.choiceLabels,
        html: html,
        groupId: groupId,
        subLabel: subLabel,
        topicIds: topicIds,
        topics: topics,
        options: options,
        explanation: explanation,
      );
}

/// A group of sub-questions (shared stem). [position] is the number printed.
class ExamGroup {
  const ExamGroup({required this.id, this.position = 0, this.label = '', this.text, this.html, this.questionIds = const []});
  factory ExamGroup.fromJson(Json j) => ExamGroup(
        id: j.integer('id'),
        position: j.integer('position'),
        label: j.str('label'),
        text: j.strOrNull('text'),
        html: j.strOrNull('html'),
        questionIds: [for (final v in (j['questionIds'] as List?) ?? const []) if (v is num) v.toInt()],
      );
  final int id;
  final int position;
  final String label;
  final String? text;
  final String? html;
  final List<int> questionIds;
}

class Exam {
  const Exam({
    required this.id,
    this.courseId = 0,
    this.courseCode = '',
    this.courseName = '',
    required this.title,
    this.examDate,
    this.totalPoints = 0,
    this.resultCount = 0,
    this.questions = const [],
    this.published = false,
    this.groups = const [],
    this.notifiedAt,
    this.notifiedCount,
  });

  factory Exam.fromJson(Json j) => Exam(
        id: j.integer('id'),
        courseId: j.integer('courseId'),
        courseCode: j.str('courseCode'),
        courseName: j.str('courseName'),
        title: j.str('title'),
        examDate: j.strOrNull('examDate'),
        totalPoints: j.number('totalPoints'),
        resultCount: j.integer('resultCount'),
        questions: [for (final q in j.list('questions')) ExamQuestion.fromJson(q)],
        published: j.flag('published'),
        groups: [for (final g in j.list('groups')) ExamGroup.fromJson(g)],
        notifiedAt: j.date('notifiedAt'),
        notifiedCount: j.intOrNull('notifiedCount'),
      );

  final int id;
  final int courseId;
  final String courseCode, courseName, title;

  /// ISO date (yyyy-MM-dd) or null.
  final String? examDate;
  final double totalPoints;
  final int resultCount;
  final List<ExamQuestion> questions;
  final bool published;
  final List<ExamGroup> groups;
  final DateTime? notifiedAt;
  final int? notifiedCount;

  /// Questions in printed order.
  List<ExamQuestion> get sortedQuestions => [...questions]..sort((a, b) => a.position.compareTo(b.position));
}

class ExamAnswer {
  const ExamAnswer({required this.questionId, this.answer, this.points});
  factory ExamAnswer.fromJson(Json j) => ExamAnswer(questionId: j.integer('questionId'), answer: j.strOrNull('answer'), points: j.numOrNull('points'));
  final int questionId;
  final String? answer;
  final double? points;

  Json toJson() => {'questionId': questionId, 'answer': answer, 'points': points};

  @override
  bool operator ==(Object other) => other is ExamAnswer && other.questionId == questionId && other.answer == answer && other.points == points;
  @override
  int get hashCode => Object.hash(questionId, answer, points);
  @override
  String toString() => 'ExamAnswer($questionId, $answer, $points)';
}

class ExamResult {
  const ExamResult({
    this.id = 0,
    required this.studentNo,
    this.fullName = '',
    this.form,
    this.note,
    this.totalPoints = 0,
    this.gradedCount = 0,
    this.complete = false,
    this.updatedAt = '',
    this.answers = const [],
  });

  factory ExamResult.fromJson(Json j) => ExamResult(
        id: j.integer('id'),
        studentNo: j.str('studentNo'),
        fullName: j.str('fullName'),
        form: j.strOrNull('form'),
        note: j.strOrNull('note'),
        totalPoints: j.number('totalPoints'),
        gradedCount: j.integer('gradedCount'),
        complete: j.flag('complete'),
        updatedAt: j.str('updatedAt'),
        answers: [for (final a in j.list('answers')) ExamAnswer.fromJson(a)],
      );

  final int id;
  final String studentNo, fullName;
  final String? form;
  final String? note;
  final double totalPoints;
  final int gradedCount;
  final bool complete;
  final String updatedAt;
  final List<ExamAnswer> answers;
}

class RosterEntry {
  const RosterEntry({required this.studentNo, this.fullName = '', this.email});
  factory RosterEntry.fromJson(Json j) => RosterEntry(studentNo: j.str('studentNo'), fullName: j.str('fullName'), email: j.strOrNull('email'));
  final String studentNo, fullName;
  final String? email;
}

/// Unsaved answer-entry sheet kept on the server; [sheet] is the client's own draft object.
class ExamDraftDto {
  const ExamDraftDto({required this.studentNo, this.sheet, this.updatedAt = '', this.updatedBy = ''});
  factory ExamDraftDto.fromJson(Json j) =>
      ExamDraftDto(studentNo: j.str('studentNo'), sheet: j['sheet'], updatedAt: j.str('updatedAt'), updatedBy: j.str('updatedBy'));
  final String studentNo;
  final dynamic sheet;
  final String updatedAt, updatedBy;
}

/* ---------- text helpers (the web client's Intl calls, without a locale database) ---------- */

/// Turkish lower-casing: I → ı, İ → i.
String trLower(String s) => s.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();

const _trFold = {'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ş': 's', 'ü': 'u', 'â': 'a', 'î': 'i', 'û': 'u'};

/// Turkish-aware case and diacritic folding for search ("IŞIK", "ışık", "isik" all match).
String foldTr(String s) => trLower(s).replaceAllMapped(RegExp('[çğıöşüâîû]'), (m) => _trFold[m[0]] ?? m[0]!);

final _chunk = RegExp(r'\d+|\D+');

/// Student numbers in natural order ("9" before "10"), text parts compared the Turkish way.
int compareStudentNo(String a, String b) {
  final x = _chunk.allMatches(a).map((m) => m[0]!).toList();
  final y = _chunk.allMatches(b).map((m) => m[0]!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final p = x[i], q = y[i];
    final pn = BigInt.tryParse(p), qn = BigInt.tryParse(q);
    int c;
    if (pn != null && qn != null) {
      c = pn.compareTo(qn);
    } else if (pn != null || qn != null) {
      c = pn != null ? -1 : 1;
    } else {
      c = foldTr(p).compareTo(foldTr(q));
      if (c == 0) c = p.compareTo(q);
    }
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

/// A number as JavaScript prints it (`2`, `2.5`): signatures and CSV cells must match the web client's.
String jsNumber(num v) {
  final d = v.toDouble();
  if (d == d.truncateToDouble() && d.abs() < 1e15) return d.toInt().toString();
  return d.toString();
}

double roundTo2(num v) => (v * 100).round() / 100;

/// Points the Turkish way (`2,5`), at most two decimals.
String formatPoints(num n) => jsNumber(roundTo2(n)).replaceAll('.', ',');

/// tr-TR number with at most 2 decimals and thousands dots, or an em dash.
String formatNumber(num? n) {
  if (n == null || n.isNaN) return '—';
  final s = jsNumber(roundTo2(n.abs()));
  final dot = s.indexOf('.');
  var whole = dot < 0 ? s : s.substring(0, dot);
  final frac = dot < 0 ? '' : ',${s.substring(dot + 1)}';
  final b = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write('.');
    b.write(whole[i]);
  }
  whole = b.toString();
  return '${n < 0 && roundTo2(n) != 0 ? '-' : ''}$whole$frac';
}

/// Whole-number percent text for a 0..1 rate, or an em dash.
String formatPercent(num? rate) => rate == null || rate.isNaN ? '—' : '%${formatNumber((rate * 100).round())}';

const _months = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];

/// "12 Mar 2026" for an ISO date; the text itself when it is not a date.
String formatExamDate(String? d) {
  if (d == null || d.isEmpty) return '—';
  final dt = DateTime.tryParse(d.length >= 10 ? d.substring(0, 10) : d);
  return dt == null ? d : '${dt.day} ${_months[dt.month - 1]} ${dt.year}';
}

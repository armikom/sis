/// Typed views of the course-memory endpoints (CourseNoteController and the transfer analysis of ExamController on
/// the server): staff notes of a course and the question-pair transfer analysis of an exam. Pure Dart.
library;

import '../../core/api.dart' show Json;
import '../../core/json.dart';

/// A staff note of a course ("Hoca notları"), optionally tied to a topic, a student and an exam.
class CourseNote {
  const CourseNote({
    required this.id,
    this.courseId = 0,
    this.topic,
    this.studentNo,
    this.fullName,
    this.examId,
    this.examTitle,
    required this.body,
    this.authorName,
    this.createdAt,
    this.updatedAt,
  });

  factory CourseNote.fromJson(Json j) => CourseNote(
        id: j.integer('id'),
        courseId: j.integer('courseId'),
        topic: _blankToNull(j.strOrNull('topic')),
        studentNo: _blankToNull(j.strOrNull('studentNo')),
        fullName: _blankToNull(j.strOrNull('fullName')),
        examId: j.intOrNull('examId'),
        examTitle: _blankToNull(j.strOrNull('examTitle')),
        body: j.str('body'),
        authorName: _blankToNull(j.strOrNull('authorName')),
        createdAt: j.date('createdAt'),
        updatedAt: j.date('updatedAt'),
      );

  final int id;
  final int courseId;
  final String? topic;
  final String? studentNo;
  final String? fullName;
  final int? examId;
  final String? examTitle;
  final String body;
  final String? authorName;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Changed after it was written (more than a second later).
  bool get edited => createdAt != null && updatedAt != null && updatedAt!.difference(createdAt!).inSeconds >= 1;
}

/// Body of POST /api/courses/{id}/notes and PUT /api/notes/{id}; PUT replaces every field.
class NoteRequest {
  const NoteRequest({required this.body, this.topic, this.studentNo, this.examId});
  final String body;
  final String? topic;
  final String? studentNo;
  final int? examId;

  Json toJson() => {
        'body': body.trim(),
        'topic': _blankToNull(topic?.trim()),
        'studentNo': _blankToNull(studentNo?.trim()),
        'examId': examId,
      };
}

String? _blankToNull(String? s) => s == null || s.trim().isEmpty ? null : s;

/* ---------- transfer analysis ---------- */

class TransferThresholds {
  const TransferThresholds({this.drop = 0.15, this.recognition = 0.10, this.studentHigh = 0.90, this.studentLow = 0.50, this.studentRecognition = 3});
  factory TransferThresholds.fromJson(Json? j) => j == null
      ? const TransferThresholds()
      : TransferThresholds(
          drop: j.number('drop', 0.15),
          recognition: j.number('recognition', 0.10),
          studentHigh: j.number('studentHigh', 0.90),
          studentLow: j.number('studentLow', 0.50),
          studentRecognition: j.integer('studentRecognition', 3),
        );
  final double drop, recognition, studentHigh, studentLow;
  final int studentRecognition;
}

class TransferQuestion {
  const TransferQuestion({
    required this.questionId,
    this.position = 0,
    this.label,
    this.topic,
    this.correctChoice,
    this.pairedQuestionId,
    this.pairedExamId,
    this.pairedExamTitle,
    this.pairedLabel,
    this.pairedCorrectChoice,
    this.recognitionChoice,
    this.answered = 0,
    this.rate,
    this.sameStudents = 0,
    this.rateSameStudents,
    this.pairedRate,
    this.pairedRateAll,
    this.drop,
    this.dropFlag = false,
    this.recognitionCount,
    this.recognitionShare,
    this.recognitionFlag = false,
  });

  factory TransferQuestion.fromJson(Json j) => TransferQuestion(
        questionId: j.integer('questionId'),
        position: j.integer('position'),
        label: j.strOrNull('label'),
        topic: _blankToNull(j.strOrNull('topic')),
        correctChoice: _blankToNull(j.strOrNull('correctChoice')),
        pairedQuestionId: j.intOrNull('pairedQuestionId'),
        pairedExamId: j.intOrNull('pairedExamId'),
        pairedExamTitle: j.strOrNull('pairedExamTitle'),
        pairedLabel: j.strOrNull('pairedLabel'),
        pairedCorrectChoice: j.strOrNull('pairedCorrectChoice'),
        recognitionChoice: _blankToNull(j.strOrNull('recognitionChoice')),
        answered: j.integer('answered'),
        rate: j.numOrNull('rate'),
        sameStudents: j.integer('sameStudents'),
        rateSameStudents: j.numOrNull('rateSameStudents'),
        pairedRate: j.numOrNull('pairedRate'),
        pairedRateAll: j.numOrNull('pairedRateAll'),
        drop: j.numOrNull('drop'),
        dropFlag: j.flag('dropFlag'),
        recognitionCount: j.intOrNull('recognitionCount'),
        recognitionShare: j.numOrNull('recognitionShare'),
        recognitionFlag: j.flag('recognitionFlag'),
      );

  final int questionId;
  final int position;
  final String? label;
  final String? topic;
  final String? correctChoice;
  final int? pairedQuestionId;
  final int? pairedExamId;
  final String? pairedExamTitle;
  final String? pairedLabel;
  final String? pairedCorrectChoice;
  final String? recognitionChoice;
  final int answered;
  final double? rate;
  final int sameStudents;
  final double? rateSameStudents;
  final double? pairedRate;
  final double? pairedRateAll;
  final double? drop;
  final bool dropFlag;
  final int? recognitionCount;
  final double? recognitionShare;
  final bool recognitionFlag;

  bool get paired => pairedQuestionId != null;

  /// The number printed on the paper, or the position.
  String get printed => (label ?? '').trim().isNotEmpty ? label!.trim() : '$position';
}

class TransferStudent {
  const TransferStudent({
    required this.studentNo,
    this.fullName = '',
    this.percent,
    this.earlierPercent,
    this.thisRate,
    this.pairedRate,
    this.drop,
    this.recognitionChoices = const [],
    this.flagged = false,
  });

  factory TransferStudent.fromJson(Json j) => TransferStudent(
        studentNo: j.str('studentNo'),
        fullName: j.str('fullName'),
        percent: j.numOrNull('percent'),
        earlierPercent: j.numOrNull('earlierPercent'),
        thisRate: j.numOrNull('thisRate'),
        pairedRate: j.numOrNull('pairedRate'),
        drop: j.numOrNull('drop'),
        recognitionChoices: j.strings('recognitionChoices'),
        flagged: j.flag('flagged'),
      );

  final String studentNo, fullName;
  final double? percent, earlierPercent, thisRate, pairedRate, drop;

  /// "4-C": question 4, option C (the recognition distractor).
  final List<String> recognitionChoices;
  final bool flagged;
}

class CandidateQuestion {
  const CandidateQuestion({required this.id, this.label, this.topic, this.correctChoice, this.text});
  factory CandidateQuestion.fromJson(Json j) => CandidateQuestion(
        id: j.integer('id'),
        label: j.strOrNull('label'),
        topic: _blankToNull(j.strOrNull('topic')),
        correctChoice: _blankToNull(j.strOrNull('correctChoice')),
        text: _blankToNull(j.strOrNull('text')),
      );
  final int id;
  final String? label, topic, correctChoice, text;
}

/// Another exam of the course whose questions can be paired with this exam's.
class CandidateExam {
  const CandidateExam({required this.examId, this.title = '', this.examDate, this.questions = const []});
  factory CandidateExam.fromJson(Json j) => CandidateExam(
        examId: j.integer('examId'),
        title: j.str('title'),
        examDate: j.strOrNull('examDate'),
        questions: [for (final q in j.list('questions')) CandidateQuestion.fromJson(q)],
      );
  final int examId;
  final String title;
  final String? examDate;
  final List<CandidateQuestion> questions;
}

class TransferData {
  const TransferData({
    required this.examId,
    this.title = '',
    this.participants = 0,
    this.pairedQuestions = 0,
    this.average,
    this.earlierAverage,
    this.band,
    this.recognitionPicks,
    this.recognitionOpportunities,
    this.recognitionShare,
    this.studentsWithRecognition = 0,
    this.questions = const [],
    this.students = const [],
    this.candidates = const [],
    this.thresholds = const TransferThresholds(),
  });

  factory TransferData.fromJson(Json j) => TransferData(
        examId: j.integer('examId'),
        title: j.str('title'),
        participants: j.integer('participants'),
        pairedQuestions: j.integer('pairedQuestions'),
        average: j.numOrNull('average'),
        earlierAverage: j.numOrNull('earlierAverage'),
        band: _blankToNull(j.strOrNull('band')),
        recognitionPicks: j.intOrNull('recognitionPicks'),
        recognitionOpportunities: j.intOrNull('recognitionOpportunities'),
        recognitionShare: j.numOrNull('recognitionShare'),
        studentsWithRecognition: j.integer('studentsWithRecognition'),
        questions: [for (final q in j.list('questions')) TransferQuestion.fromJson(q)],
        students: [for (final s in j.list('students')) TransferStudent.fromJson(s)],
        candidates: [for (final c in j.list('candidates')) CandidateExam.fromJson(c)],
        thresholds: TransferThresholds.fromJson(j.obj('thresholds')),
      );

  final int examId;
  final String title;
  final int participants, pairedQuestions;
  final double? average, earlierAverage;

  /// TRANSFER | PARTIAL | RECOGNITION, or null without pairs or results.
  final String? band;
  final int? recognitionPicks, recognitionOpportunities;
  final double? recognitionShare;
  final int studentsWithRecognition;
  final List<TransferQuestion> questions;
  final List<TransferStudent> students;
  final List<CandidateExam> candidates;
  final TransferThresholds thresholds;
}

/// One entry of PUT /api/exams/{id}/pairs.
class PairEdit {
  const PairEdit({required this.questionId, this.pairedQuestionId, this.recognitionChoice});
  final int questionId;
  final int? pairedQuestionId;
  final String? recognitionChoice;

  Json toJson() => {'questionId': questionId, 'pairedQuestionId': pairedQuestionId, 'recognitionChoice': pairedQuestionId == null ? null : recognitionChoice};

  @override
  bool operator ==(Object other) =>
      other is PairEdit && other.questionId == questionId && other.pairedQuestionId == pairedQuestionId && other.recognitionChoice == recognitionChoice;
  @override
  int get hashCode => Object.hash(questionId, pairedQuestionId, recognitionChoice);
  @override
  String toString() => 'PairEdit($questionId, $pairedQuestionId, $recognitionChoice)';
}

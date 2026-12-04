/// Pure logic of the course memory: staff notes on the learning screen and the transfer analysis on the exam screen
/// (band texts, number formats, the pair editor's changes, the note summary of an analysis).
library;

import 'memory_models.dart';
import 'models.dart' show Json, foldTr, formatNumber, formatPercent;

export 'memory_models.dart';

/* ---------- notes ---------- */

/// Distinct non-blank labels, Turkish alphabetical order.
List<String> distinctLabels(Iterable<String?> labels) {
  final seen = <String, String>{};
  for (final l in labels) {
    final t = (l ?? '').trim();
    if (t.isNotEmpty) seen.putIfAbsent(t, () => t);
  }
  return seen.values.toList()..sort((a, b) => foldTr(a).compareTo(foldTr(b)));
}

/// Topic labels a note can be tied to: the topics of the course learning answer (`topics[].topic`).
List<String> learningTopicLabels(Json? learning) => distinctLabels([for (final t in (learning?['topics'] as List?) ?? const []) if (t is Map) t['topic']?.toString()]);

/// [options] plus [current] when it is set and missing (a note tied to a topic that no longer has questions).
List<T> withCurrent<T>(List<T> options, T? current, [bool Function(T a, T b)? same]) {
  if (current == null) return options;
  final eq = same ?? (a, b) => a == b;
  return options.any((o) => eq(o, current)) ? options : [current, ...options];
}

/// Notes of one student (all notes when [studentNo] is null), keeping the server's newest-first order.
List<CourseNote> notesOf(List<CourseNote> notes, String? studentNo) => studentNo == null ? notes : notes.where((n) => n.studentNo == studentNo).toList();

/// Newest first by creation time (the server already sends them so; used after a local insert).
List<CourseNote> sortNotes(Iterable<CourseNote> notes) {
  final list = notes.toList();
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((a, b) {
    final x = a.$2.createdAt, y = b.$2.createdAt;
    if (x != null && y != null && x != y) return y.compareTo(x);
    if (x != y) return x == null ? 1 : -1;
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// "Ad Soyad" or the number when the name is unknown.
String noteStudentLabel(CourseNote n) => (n.fullName ?? '').isNotEmpty ? '${n.studentNo} · ${n.fullName}' : n.studentNo ?? '';

/* ---------- transfer: texts and numbers ---------- */

const bandLabels = {'TRANSFER': 'Transfer', 'PARTIAL': 'Kısmi transfer', 'RECOGNITION': 'Tanıma'};

const bandTexts = {
  'TRANSFER': 'Kavramlar transfer oluyor; çalışma sistemi etkili.',
  'PARTIAL': 'Gerçek öğrenme var, ama önceki sınavdaki başarının bir kısmı soruları tanımaktan geliyor.',
  'RECOGNITION': 'Önceki sınav çoğunlukla soruları tanımayı ölçmüş; bankada eş yapılı varyantlar gerekiyor.',
};

String bandLabel(String? band) => bandLabels[band] ?? '—';
String bandText(String? band) => bandTexts[band] ?? '';

/// Percent with at most one decimal, as in the analysis summary: 0.235 → "%23.5", 0.2 → "%20".
String formatPercent1(num? rate) {
  if (rate == null || rate.isNaN) return '—';
  final v = (rate * 1000).round() / 10;
  return v == v.truncateToDouble() ? '%${v.toInt()}' : '%${v.toStringAsFixed(1)}';
}

/// A drop (0..1 rate difference) in percentage points: 0.37 → "37", −0.05 → "-5", null → "—".
String formatDropPoints(num? drop) => drop == null || drop.isNaN ? '—' : formatNumber((drop * 100).round());

/// The questions that have a pair, in position order.
List<TransferQuestion> pairedQuestions(TransferData t) => [...t.questions.where((q) => q.paired)]..sort((a, b) => a.position.compareTo(b.position));

/// Flagged students first, then by drop descending (missing drops last); otherwise the given order.
List<TransferStudent> sortTransferStudents(List<TransferStudent> students) {
  final indexed = [for (var i = 0; i < students.length; i++) (i, students[i])];
  indexed.sort((a, b) {
    if (a.$2.flagged != b.$2.flagged) return a.$2.flagged ? -1 : 1;
    final x = a.$2.drop, y = b.$2.drop;
    if (x != null && y != null && x != y) return y.compareTo(x);
    if ((x == null) != (y == null)) return x == null ? 1 : -1;
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// The short note written into the course memory from an analysis:
/// "Transfer: Vize 2 ort. %60 (önceki %97), bant RECOGNITION; düşüş > 15: 1, 3, 4; tanıma çeldiricisi oranı %23.5".
String transferNoteText(TransferData t) {
  final b = StringBuffer('Transfer: ${t.title} ort. ${formatPercent(t.average)} (önceki ${formatPercent(t.earlierAverage)})');
  if (t.band != null) b.write(', bant ${t.band}');
  final dropped = [for (final q in pairedQuestions(t)) if (q.dropFlag) q.printed];
  if (dropped.isNotEmpty) b.write('; düşüş > ${formatNumber((t.thresholds.drop * 100).round())}: ${dropped.join(', ')}');
  if (t.recognitionShare != null) b.write('; tanıma çeldiricisi oranı ${formatPercent1(t.recognitionShare)}');
  return b.toString();
}

/* ---------- transfer: pair editor ---------- */

/// The pair of one question as the editor holds it.
typedef PairChoice = ({int? paired, String? recognition});

/// Current pairs by question id, as the server sent them.
Map<int, PairChoice> pairsOf(TransferData t) => {for (final q in t.questions) q.questionId: (paired: q.pairedQuestionId, recognition: q.pairedQuestionId == null ? null : q.recognitionChoice)};

/// Entries for PUT /pairs: only the questions whose pair or recognition option differs from [saved], in [order].
List<PairEdit> changedPairs(Map<int, PairChoice> saved, Map<int, PairChoice> draft, List<int> order) => [
      for (final id in order)
        if (draft.containsKey(id))
          if (_norm(draft[id]!) != _norm(saved[id] ?? (paired: null, recognition: null)))
            PairEdit(questionId: id, pairedQuestionId: draft[id]!.paired, recognitionChoice: _norm(draft[id]!).recognition),
    ];

PairChoice _norm(PairChoice c) => (paired: c.paired, recognition: c.paired == null || (c.recognition ?? '').isEmpty ? null : c.recognition);

/// The options a recognition distractor can be: the question's letters except the correct one.
List<String> wrongLetters(List<String> letters, String? correct) => [for (final l in letters) if (l != correct) l];

/// The candidate question with [id] and its exam, or null.
(CandidateExam, CandidateQuestion)? findCandidate(List<CandidateExam> exams, int? id) {
  if (id == null) return null;
  for (final e in exams) {
    for (final q in e.questions) {
      if (q.id == id) return (e, q);
    }
  }
  return null;
}

/// "Vize 1 · Soru 4".
String candidateLabel(CandidateExam e, CandidateQuestion q) => '${e.title} · Soru ${(q.label ?? '').isEmpty ? '#${q.id}' : q.label}';

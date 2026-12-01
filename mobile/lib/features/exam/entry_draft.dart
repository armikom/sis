/// Drafts of the answer-entry tool (port of exam-entry-draft.ts): unsaved sheets survive a restart, navigating away
/// and (through the server copy) a change of device. One store entry per exam holds the unsaved sheets keyed by
/// student number and is mirrored to `/api/exams/{id}/drafts`; a sheet is removed once it is saved, discarded or no
/// longer differs from the saved result. Pure functions; storage and HTTP access are in the screen.
///
/// The JSON shapes are the web client's, so a draft started in the browser continues in the app and back.
library;

import 'dart:convert';

import '../../core/store.dart' show examDraftPrefix;
import 'entry_logic.dart';
import 'models.dart';

String draftKey(Object examId) => '$examDraftPrefix$examId';

class StudentDraft {
  const StudentDraft({required this.base, this.name = '', required this.cells, this.active = 0, this.synced, this.by});

  /// sheetSignature of the server result the edits started from (detects a result changed elsewhere).
  final String base;

  /// Name shown for students outside the roster, so they are listed again after a reload.
  final String name;
  final List<Cell> cells;
  final int active;

  /// Server `updatedAt` while this draft equals the server copy; null = local edits not yet on the server.
  final String? synced;

  /// Staff member who wrote the server copy, kept while the draft is unchanged since it came from the server.
  final String? by;

  StudentDraft withSync(String? synced, String? by) => StudentDraft(base: base, name: name, cells: cells, active: active, synced: synced, by: by);

  Json toJson() => {
        'base': base,
        'name': name,
        'cells': [for (final c in cells) c.toJson()],
        'active': active,
        if (synced != null) 'synced': synced,
        if (by != null) 'by': by,
      };

  @override
  bool operator ==(Object other) =>
      other is StudentDraft && sameContent(this, other) && other.active == active && other.synced == synced && other.by == by;
  @override
  int get hashCode => Object.hash(base, name, active, synced, by, Object.hashAll(cells));
}

typedef Drafts = Map<String, StudentDraft>;

/// Fingerprint of what the cells are indexed and interpreted by.
String questionsKey(List<ExamQuestion> questions) => jsonEncode([
      for (final q in questions) [q.id, q.type, q.isChoice ? q.letters.join() : ''],
    ]);

StudentDraft makeDraft(Sheet sheet, String base, String? name) => StudentDraft(base: base, name: name ?? '', cells: [...sheet.cells], active: sheet.active);

Sheet draftSheet(StudentDraft d) => Sheet(cells: [...d.cells], active: d.active);

/// [drafts] with one student's draft set (or removed when [d] is null); the same map when nothing changes.
Drafts withDraft(Drafts drafts, String studentNo, StudentDraft? d) {
  if (d != null) return {...drafts, studentNo: d};
  if (!drafts.containsKey(studentNo)) return drafts;
  return {...drafts}..remove(studentNo);
}

/// null = nothing to keep (remove the storage entry).
String? serializeDrafts(List<ExamQuestion> questions, Drafts drafts) {
  if (drafts.isEmpty) return null;
  return jsonEncode({
    'v': 1,
    'questions': questionsKey(questions),
    'students': {for (final e in drafts.entries) e.key: e.value.toJson()},
  });
}

/// Drafts that still fit the exam's questions; anything malformed or from another question layout is dropped.
Drafts parseDrafts(String? raw, List<ExamQuestion> questions) {
  if (raw == null || raw.isEmpty) return {};
  dynamic data;
  try {
    data = jsonDecode(raw);
  } catch (_) {
    return {};
  }
  if (data is! Map || data['v'] != 1 || data['questions'] != questionsKey(questions) || data['students'] is! Map) return {};
  final out = <String, StudentDraft>{};
  (data['students'] as Map).forEach((no, d) {
    final draft = _cleanDraft(d, questions);
    if (no is String && no.isNotEmpty && draft != null) out[no] = draft;
  });
  return out;
}

StudentDraft? _cleanDraft(dynamic d, List<ExamQuestion> questions) {
  if (d is! Map || d['base'] is! String || d['cells'] is! List || (d['cells'] as List).length != questions.length) return null;
  final cells = <Cell>[];
  for (final c in d['cells'] as List) {
    if (c is! Map) return null;
    cells.add(Cell(
      entered: c['entered'] == true,
      answer: c['answer'] is String ? c['answer'] as String : null,
      points: c['points'] is String ? c['points'] as String : '',
      text: c['text'] is String ? c['text'] as String : '',
    ));
  }
  final rawActive = d['active'];
  final a = rawActive is int ? rawActive : (rawActive is double && rawActive == rawActive.truncateToDouble() ? rawActive.toInt() : 0);
  return StudentDraft(
    base: d['base'] as String,
    name: d['name'] is String ? d['name'] as String : '',
    cells: cells,
    active: cells.isEmpty ? 0 : a.clamp(0, cells.length - 1),
    synced: d['synced'] is String ? d['synced'] as String : null,
    by: d['by'] is String ? d['by'] as String : null,
  );
}

/// Same entries and starting point (the active question alone does not count as a change).
bool sameContent(StudentDraft? a, StudentDraft? b) {
  if (a == null || b == null) return a == null && b == null;
  if (a.base != b.base || a.name != b.name || a.cells.length != b.cells.length) return false;
  for (var i = 0; i < a.cells.length; i++) {
    if (a.cells[i] != b.cells[i]) return false;
  }
  return true;
}

/* ---------- server copy ---------- */

/// Body of `PUT /api/exams/{id}/drafts/{studentNo}`: the draft plus the question layout it belongs to.
Json toServerSheet(List<ExamQuestion> questions, StudentDraft d) => {
      'v': 1,
      'questions': questionsKey(questions),
      'base': d.base,
      'name': d.name,
      'cells': [for (final c in d.cells) c.toJson()],
      'active': d.active,
    };

/// A server draft that fits the questions (marked as synced), or null.
StudentDraft? fromServer(ExamDraftDto dto, List<ExamQuestion> questions) {
  final s = dto.sheet;
  if (s is! Map || s['v'] != 1 || s['questions'] != questionsKey(questions)) return null;
  final d = _cleanDraft({'base': s['base'], 'name': s['name'], 'cells': s['cells'], 'active': s['active']}, questions);
  return d?.withSync(dto.updatedAt, dto.updatedBy);
}

/// Local (this device) and server drafts → what the screen starts with. Without client clocks:
/// - unsynced local edits win (they are this device's latest work) and are pushed;
/// - a synced local draft takes the server copy when that changed elsewhere, and is dropped when the server copy is
///   gone (saved or discarded elsewhere);
/// - server drafts this device does not know are taken over; ones from another question layout are deleted.
///
/// `push`: student numbers to send — PUT when a draft is kept, DELETE when not.
({Drafts drafts, List<String> push}) mergeDrafts(Drafts local, List<ExamDraftDto> server, List<ExamQuestion> questions) {
  final drafts = <String, StudentDraft>{};
  final push = <String>{};
  final remote = <String, StudentDraft>{};
  for (final dto in server) {
    final d = fromServer(dto, questions);
    if (d != null) {
      remote[dto.studentNo] = d;
    } else {
      push.add(dto.studentNo);
    }
  }
  local.forEach((no, l) {
    final r = remote[no];
    if (l.synced == null) {
      drafts[no] = l;
      push.add(no);
    } else if (r != null) {
      drafts[no] = r.synced == l.synced ? l : r;
    }
    // synced locally, gone on the server: done elsewhere
  });
  remote.forEach((no, r) {
    if (!local.containsKey(no)) drafts[no] = r;
  });
  push.removeWhere((no) => drafts[no]?.synced != null);
  return (drafts: drafts, push: push.toList()..sort());
}

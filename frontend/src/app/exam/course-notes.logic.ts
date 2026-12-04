import type { CourseNoteDto, CourseNoteRequest } from '../core/api.models';

/** Server limits (CourseNoteService). */
export const NOTE_MAX_BODY = 5000;
export const NOTE_MAX_TOPIC = 120;

/** Editable note fields as the form holds them ("" = not tied; examId as select value). */
export interface NoteForm { body: string; topic: string; studentNo: string; examId: string; }

export interface NoteStudentOption { studentNo: string; fullName: string; }
export interface NoteExamOption { id: number; title: string; }

/** Form values of an existing note, else of the prefill (e.g. the student or exam the form was opened for). */
export function noteFormFrom(note: CourseNoteDto | null, initial: Partial<CourseNoteRequest> | null = null): NoteForm {
  const src = note ?? initial ?? {};
  return {
    body: src.body ?? '',
    topic: src.topic ?? '',
    studentNo: src.studentNo ?? '',
    examId: src.examId == null ? '' : String(src.examId),
  };
}

/** Request body: trimmed, blanks become null (= not tied). */
export function noteRequest(f: NoteForm): CourseNoteRequest {
  const examId = f.examId.trim() ? Number(f.examId) : null;
  return {
    body: f.body.trim(),
    topic: f.topic.trim() || null,
    studentNo: f.studentNo.trim() || null,
    examId: examId != null && Number.isFinite(examId) ? examId : null,
  };
}

/** Turkish validation message, or null when the form can be sent. */
export function noteError(f: NoteForm): string | null {
  const body = f.body.trim();
  if (!body) return 'Not metni boş olamaz.';
  if (body.length > NOTE_MAX_BODY) return `Not en fazla ${NOTE_MAX_BODY} karakter olabilir.`;
  if (f.topic.trim().length > NOTE_MAX_TOPIC) return `Konu en fazla ${NOTE_MAX_TOPIC} karakter olabilir.`;
  return null;
}

/** Client-side filter of a loaded list; "" = any. */
export function filterNotes(notes: CourseNoteDto[], topic: string, studentNo: string): CourseNoteDto[] {
  return notes.filter(n => (!topic || n.topic === topic) && (!studentNo || n.studentNo === studentNo));
}

const byTr = (a: string, b: string) => a.localeCompare(b, 'tr-TR', { numeric: true });

/** Distinct topics of the given labels and of the notes (a note may carry a topic no question has any more). */
export function topicOptions(topics: string[], notes: CourseNoteDto[] = []): string[] {
  const set = new Set<string>();
  for (const t of topics) if (t?.trim()) set.add(t);
  for (const n of notes) if (n.topic) set.add(n.topic);
  return [...set].sort(byTr);
}

/** Students the notes are about, distinct, by name. */
export function noteStudents(notes: CourseNoteDto[]): NoteStudentOption[] {
  const map = new Map<string, string>();
  for (const n of notes) if (n.studentNo) map.set(n.studentNo, n.fullName ?? '');
  return [...map].map(([studentNo, fullName]) => ({ studentNo, fullName }))
    .sort((a, b) => byTr(a.fullName || a.studentNo, b.fullName || b.studentNo));
}

/** Options plus the note's current value when the list no longer has it (so editing does not drop it). */
export function studentsWith(list: NoteStudentOption[], current: NoteStudentOption | null): NoteStudentOption[] {
  if (!current?.studentNo || list.some(s => s.studentNo === current.studentNo)) return list;
  return [current, ...list];
}

export function examsWith(list: NoteExamOption[], current: NoteExamOption | null): NoteExamOption[] {
  if (current?.id == null || list.some(e => e.id === current.id)) return list;
  return [current, ...list];
}

/** Date and time of a note in tr-TR. */
export function formatNoteTime(iso: string | null | undefined): string {
  if (!iso) return '—';
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? iso : d.toLocaleString('tr-TR', { dateStyle: 'medium', timeStyle: 'short' });
}

/** True when the note was edited after it was written (more than a minute apart). */
export function wasEdited(n: Pick<CourseNoteDto, 'createdAt' | 'updatedAt'>): boolean {
  const a = Date.parse(n.createdAt), b = Date.parse(n.updatedAt);
  return Number.isFinite(a) && Number.isFinite(b) && b - a > 60_000;
}

import { describe, it, expect } from 'vitest';
import type { CourseNoteDto } from '../core/api.models';
import {
  examsWith, filterNotes, noteError, noteFormFrom, noteRequest, noteStudents, studentsWith, topicOptions, wasEdited,
} from './course-notes.logic';

const note = (id: number, p: Partial<CourseNoteDto> = {}): CourseNoteDto => ({
  id, courseId: 1, topic: null, studentNo: null, fullName: null, examId: null, examTitle: null, body: 'b' + id,
  authorName: 'Hoca', createdAt: '2026-01-01T10:00:00Z', updatedAt: '2026-01-01T10:00:00Z', ...p,
});

describe('noteFormFrom / noteRequest', () => {
  it('reads a note', () => {
    expect(noteFormFrom(note(1, { topic: 'Döngüler', studentNo: '42', examId: 7 })))
      .toEqual({ body: 'b1', topic: 'Döngüler', studentNo: '42', examId: '7' });
  });
  it('uses the prefill without a note', () => {
    expect(noteFormFrom(null, { studentNo: '9', examId: 3, body: 'x' })).toEqual({ body: 'x', topic: '', studentNo: '9', examId: '3' });
    expect(noteFormFrom(null)).toEqual({ body: '', topic: '', studentNo: '', examId: '' });
  });
  it('trims and turns blanks into null', () => {
    expect(noteRequest({ body: '  hi ', topic: ' ', studentNo: '', examId: '' })).toEqual({ body: 'hi', topic: null, studentNo: null, examId: null });
    expect(noteRequest({ body: 'hi', topic: 'T', studentNo: '5', examId: '12' })).toEqual({ body: 'hi', topic: 'T', studentNo: '5', examId: 12 });
  });
});

describe('noteError', () => {
  it('requires a body', () => expect(noteError({ body: '  ', topic: '', studentNo: '', examId: '' })).toBeTruthy());
  it('limits the body', () => expect(noteError({ body: 'x'.repeat(5001), topic: '', studentNo: '', examId: '' })).toBeTruthy());
  it('accepts a note', () => expect(noteError({ body: 'ok', topic: '', studentNo: '', examId: '' })).toBeNull());
});

describe('filters and options', () => {
  const list = [note(1, { topic: 'A' }), note(2, { topic: 'B', studentNo: '2', fullName: 'Zeynep' }), note(3, { studentNo: '1', fullName: 'Ali' })];
  it('filters by topic and student', () => {
    expect(filterNotes(list, 'A', '').map(n => n.id)).toEqual([1]);
    expect(filterNotes(list, '', '2').map(n => n.id)).toEqual([2]);
    expect(filterNotes(list, '', '').length).toBe(3);
  });
  it('merges topic labels with note topics', () => expect(topicOptions(['B', 'Ç', ''], list)).toEqual(['A', 'B', 'Ç']));
  it('lists note students by name', () => expect(noteStudents(list).map(s => s.studentNo)).toEqual(['1', '2']));
  it('keeps the current value in the options', () => {
    expect(studentsWith([{ studentNo: '1', fullName: 'Ali' }], { studentNo: '9', fullName: 'Eski' }).map(s => s.studentNo)).toEqual(['9', '1']);
    expect(studentsWith([{ studentNo: '1', fullName: 'Ali' }], { studentNo: '1', fullName: 'Ali' }).length).toBe(1);
    expect(examsWith([], { id: 4, title: 'Vize' })).toEqual([{ id: 4, title: 'Vize' }]);
    expect(examsWith([], null)).toEqual([]);
  });
  it('detects edits', () => {
    expect(wasEdited(note(1))).toBe(false);
    expect(wasEdited(note(1, { updatedAt: '2026-01-02T10:00:00Z' }))).toBe(true);
  });
});

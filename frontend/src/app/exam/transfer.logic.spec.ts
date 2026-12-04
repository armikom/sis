import { describe, it, expect } from 'vitest';
import type { QuestionDto, TransferDto, TransferQuestionDto } from '../core/api.models';
import { candidateGroups, formatPoints, formatShare, pairRows, pairsDirty, pairsRequest, transferSummary, wrongChoices } from './transfer.logic';

const tq = (id: number, label: string, p: Partial<TransferQuestionDto> = {}): TransferQuestionDto => ({
  questionId: id, position: id, label, topic: null, correctChoice: 'A', pairedQuestionId: null, pairedExamId: null,
  pairedExamTitle: null, pairedLabel: null, pairedCorrectChoice: null, recognitionChoice: null, answered: 10, rate: 0.5,
  sameStudents: 0, rateSameStudents: null, pairedRate: null, pairedRateAll: null, drop: null, dropFlag: false,
  recognitionCount: null, recognitionShare: null, recognitionFlag: false, choiceCounts: null, ...p,
});

const transfer = (p: Partial<TransferDto> = {}): TransferDto => ({
  examId: 1, title: 'Quiz 2', participants: 10, pairedQuestions: 1, average: 0.58, earlierAverage: 0.91, band: 'RECOGNITION',
  recognitionPicks: 7, recognitionOpportunities: 30, recognitionShare: 0.215, studentsWithRecognition: 3,
  questions: [tq(11, '1', { pairedQuestionId: 101, recognitionChoice: 'C', dropFlag: true }), tq(12, '2'), tq(13, '3', { dropFlag: true })],
  students: [{ studentNo: '1', fullName: 'X', percent: 0.4, earlierPercent: 0.95, thisRate: null, pairedRate: null, drop: null, recognitionChoices: [], flagged: true }],
  candidates: [], thresholds: { drop: 0.15 }, ...p,
});

const q = (id: number, p: Partial<QuestionDto> = {}) => ({ id, position: id, type: 'CHOICE', text: null, topic: null, maxPoints: 1, choiceCount: 4, correctChoice: 'A', ...p }) as QuestionDto;

describe('wrongChoices', () => {
  it('drops the key', () => expect(wrongChoices(q(1))).toEqual(['B', 'C', 'D']));
  it('none for open questions', () => expect(wrongChoices(q(1, { type: 'OPEN' }))).toEqual([]));
  it('none for unknown', () => expect(wrongChoices(undefined)).toEqual([]));
});

describe('pair rows', () => {
  const t = transfer();
  const rows = pairRows(t, [q(11), q(12, { type: 'OPEN' }), q(13)]);
  it('reads current pairs', () => {
    expect(rows.map(r => [r.questionId, r.pairedQuestionId, r.recognitionChoice])).toEqual([[11, 101, 'C'], [12, null, null], [13, null, null]]);
    expect(rows[1].wrongChoices).toEqual([]);
    expect(pairsDirty(rows, t)).toBe(false);
  });
  it('sends every row and clears recognition without a pair', () => {
    const edited = rows.map(r => (r.questionId === 11 ? { ...r, pairedQuestionId: null } : r));
    expect(pairsDirty(edited, t)).toBe(true);
    expect(pairsRequest(edited).pairs).toEqual([
      { questionId: 11, pairedQuestionId: null, recognitionChoice: null },
      { questionId: 12, pairedQuestionId: null, recognitionChoice: null },
      { questionId: 13, pairedQuestionId: null, recognitionChoice: null },
    ]);
  });
});

describe('candidateGroups', () => {
  it('labels options with exam, label and topic or preview', () => {
    const g = candidateGroups([
      { examId: 2, title: 'Midterm 1', examDate: null, questions: [
        { id: 5, label: '15', topic: 'Döngüler', correctChoice: 'A', text: 'x' },
        { id: 6, label: '16', topic: null, correctChoice: 'B', text: 'Bir   dizi\nverildiğinde' },
      ] },
      { examId: 3, title: 'Boş', examDate: null, questions: [] },
    ]);
    expect(g.length).toBe(1);
    expect(g[0].options.map(o => o.text)).toEqual(['Midterm 1 · 15 — Döngüler', 'Midterm 1 · 16 — Bir dizi verildiğinde']);
  });
});

describe('formatting', () => {
  it('formats shares and points', () => {
    expect(formatShare(0.215)).toBe('%21,5');
    expect(formatShare(null)).toBe('—');
    expect(formatPoints(0.37)).toBe('37');
    expect(formatPoints(-0.05)).toBe('-5');
  });
  it('summarises for a note', () => {
    expect(transferSummary(transfer())).toBe(
      'Transfer: Quiz 2 ort. %58 (önceki %91), bant RECOGNITION; düşüş > 15: 1, 3; tanıma çeldiricisi oranı %21,5; işaretli öğrenci: 1');
  });
});

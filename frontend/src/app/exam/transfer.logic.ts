import type {
  CandidateExamDto, PairsRequest, QuestionDto, TransferBand, TransferDto, TransferQuestionDto,
} from '../core/api.models';
import { optionLabels } from '../shared/question-labels';
import { choiceBars, ChoiceBar } from './exam-detail.logic';

export const BAND_LABELS: Record<TransferBand, string> = {
  TRANSFER: 'Transfer', PARTIAL: 'Kısmi transfer', RECOGNITION: 'Tanıma',
};

export const BAND_TEXTS: Record<TransferBand, string> = {
  TRANSFER: 'Kavramlar transfer oluyor; çalışma sistemi etkili.',
  PARTIAL: 'Gerçek öğrenme var, ama önceki sınavdaki başarının bir kısmı soruları tanımaktan geliyor.',
  RECOGNITION: 'Önceki sınav çoğunlukla soruları tanımayı ölçmüş; bankada eş yapılı varyantlar gerekiyor.',
};

/** One row of the pair editor. */
export interface PairRow {
  questionId: number;
  label: string;
  topic: string | null;
  pairedQuestionId: number | null;
  recognitionChoice: string | null;
  /** Wrong options of this question (candidates for the recognition choice); empty for non-choice questions. */
  wrongChoices: string[];
}

/** Option letters of a choice question except the key. */
export function wrongChoices(q: Pick<QuestionDto, 'type' | 'choiceCount' | 'correctChoice'> & { choiceLabels?: string | null } | undefined): string[] {
  if (!q) return [];
  return optionLabels(q).filter(l => l !== q.correctChoice);
}

/** Editor rows from the analysis (current pairs) and the exam's questions (option labels). */
export function pairRows(t: TransferDto, questions: QuestionDto[]): PairRow[] {
  const byId = new Map(questions.map(q => [q.id, q]));
  return t.questions.map(q => ({
    questionId: q.questionId,
    label: q.label,
    topic: q.topic,
    pairedQuestionId: q.pairedQuestionId,
    recognitionChoice: q.pairedQuestionId == null ? null : q.recognitionChoice,
    wrongChoices: wrongChoices(byId.get(q.questionId)),
  }));
}

/** PUT body with every row; an unpaired row clears its recognition choice too. */
export function pairsRequest(rows: PairRow[]): PairsRequest {
  return {
    pairs: rows.map(r => ({
      questionId: r.questionId,
      pairedQuestionId: r.pairedQuestionId,
      recognitionChoice: r.pairedQuestionId == null || !r.recognitionChoice ? null : r.recognitionChoice,
    })),
  };
}

/** True when the rows differ from the saved pairs. */
export function pairsDirty(rows: PairRow[], t: TransferDto): boolean {
  const saved = new Map(t.questions.map(q => [q.questionId, q]));
  return rows.some(r => {
    const s = saved.get(r.questionId);
    return !s || (s.pairedQuestionId ?? null) !== r.pairedQuestionId
      || (s.pairedQuestionId == null ? null : s.recognitionChoice ?? null) !== (r.pairedQuestionId == null ? null : r.recognitionChoice ?? null);
  });
}

export interface CandidateGroup { examId: number; title: string; options: { id: number; text: string }[]; }

function shorten(s: string, max: number): string {
  const one = s.replace(/\s+/g, ' ').trim();
  return one.length > max ? one.slice(0, max - 1) + '…' : one;
}

/** Select options grouped by exam: "Midterm 1 · 15 — topic" (preview of the text when there is no topic). */
export function candidateGroups(candidates: CandidateExamDto[]): CandidateGroup[] {
  return candidates.filter(c => c.questions.length > 0).map(c => ({
    examId: c.examId,
    title: c.title,
    options: c.questions.map(q => {
      const about = q.topic?.trim() || (q.text ? shorten(q.text, 60) : '');
      return { id: q.id, text: `${c.title} · ${q.label}${about ? ' — ' + about : ''}` };
    }),
  }));
}

/** Percent with one decimal ("%23,5"), or an em dash. */
export function formatShare(rate: number | null | undefined): string {
  if (rate == null || Number.isNaN(rate)) return '—';
  return '%' + (Math.round(rate * 1000) / 10).toLocaleString('tr-TR', { maximumFractionDigits: 1 });
}

/** Difference of two rates in percentage points ("37", "-5"), or an em dash. */
export function formatPoints(diff: number | null | undefined): string {
  if (diff == null || Number.isNaN(diff)) return '—';
  return (Math.round(diff * 1000) / 10).toLocaleString('tr-TR', { maximumFractionDigits: 1 });
}

/** Answer distribution of a question in option order, blanks last. */
export function transferChoices(q: TransferQuestionDto, labels: string[]): ChoiceBar[] {
  return choiceBars(q.choiceCounts, q.correctChoice, labels);
}

/** Short text for a course note summarising the analysis. */
export function transferSummary(t: TransferDto): string {
  const pct = (r: number | null) => (r == null ? '—' : '%' + Math.round(r * 100));
  const dropPts = Math.round((t.thresholds?.['drop'] ?? 0.15) * 100);
  const drops = t.questions.filter(q => q.dropFlag).map(q => q.label);
  const parts = [`Transfer: ${t.title} ort. ${pct(t.average)} (önceki ${pct(t.earlierAverage)})`];
  if (t.band) parts[0] += `, bant ${t.band}`;
  parts.push(`düşüş > ${dropPts}: ${drops.length ? drops.join(', ') : 'yok'}`);
  if (t.recognitionShare != null) parts.push(`tanıma çeldiricisi oranı ${formatShare(t.recognitionShare)}`);
  const flagged = t.students.filter(s => s.flagged).length;
  if (flagged) parts.push(`işaretli öğrenci: ${flagged}`);
  return parts.join('; ');
}

import { RosterEntryDto } from '../core/api.models';
import { compareStudentNo, foldTr } from '../exam/exam-entry.logic';

export interface RosterPick extends RosterEntryDto { present: boolean; }

/**
 * Roster suggestions for the manual-attendance dialog: the query matches the student number (substring) or every
 * word of it matches the name (Turkish-folded, so "isik" finds "IŞIK"). Absent students come first, then numbers
 * that start with the query, then by number.
 */
export function rosterMatches(roster: readonly RosterEntryDto[], query: string, present: ReadonlySet<string>,
  limit = 8): RosterPick[] {
  const q = foldTr(query.trim());
  if (!q) return [];
  const words = q.split(/\s+/);
  const hits = roster.filter(r => r.studentNo.includes(q) || words.every(w => foldTr(r.fullName).includes(w)));
  const rank = (r: RosterEntryDto) => (present.has(r.studentNo) ? 2 : 0) + (r.studentNo.startsWith(q) ? 0 : 1);
  return hits
    .sort((a, b) => rank(a) - rank(b) || compareStudentNo(a.studentNo, b.studentNo))
    .slice(0, limit)
    .map(r => ({ ...r, present: present.has(r.studentNo) }));
}

/**
 * Student number to submit for what was typed: an exact roster number, the only roster match, or a bare number
 * not in the roster (students outside the list are still allowed). Null when a name matches none or several.
 */
export function resolveManualNo(roster: readonly RosterEntryDto[], query: string, present: ReadonlySet<string>): string | null {
  const q = query.trim();
  if (!q) return null;
  if (roster.some(r => r.studentNo === q)) return q;
  const hits = rosterMatches(roster, q, present, 2);
  if (hits.length === 1) return hits[0].studentNo;
  return /^\d+$/.test(q) && hits.length === 0 ? q : null;
}

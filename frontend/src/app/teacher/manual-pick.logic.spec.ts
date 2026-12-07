import { describe, it, expect } from 'vitest';
import { resolveManualNo, rosterMatches } from './manual-pick.logic';

const roster = [
  { studentNo: '210201001', fullName: 'Ayşe IŞIK' },
  { studentNo: '210201002', fullName: 'Mehmet Öztürk' },
  { studentNo: '220201010', fullName: 'Ali Işık Demir' },
  { studentNo: '230201002', fullName: 'Zeynep Kaya' },
];

describe('rosterMatches', () => {
  it('finds by name with Turkish folding, all words', () => {
    expect(rosterMatches(roster, 'isik', new Set()).map(r => r.studentNo)).toEqual(['210201001', '220201010']);
    expect(rosterMatches(roster, 'ali ışık', new Set()).map(r => r.studentNo)).toEqual(['220201010']);
    expect(rosterMatches(roster, 'OZTURK', new Set()).map(r => r.fullName)).toEqual(['Mehmet Öztürk']);
  });

  it('finds by number substring; prefix and absent first', () => {
    expect(rosterMatches(roster, '0201002', new Set()).map(r => r.studentNo)).toEqual(['210201002', '230201002']);
    expect(rosterMatches(roster, '2302', new Set()).map(r => r.studentNo)).toEqual(['230201002']);
    const picks = rosterMatches(roster, 'isik', new Set(['210201001']));
    expect(picks.map(r => [r.studentNo, r.present])).toEqual([['220201010', false], ['210201001', true]]);
  });

  it('is empty for a blank query and respects the limit', () => {
    expect(rosterMatches(roster, '  ', new Set())).toEqual([]);
    expect(rosterMatches(roster, '0201', new Set(), 2).length).toBe(2);
  });
});

describe('resolveManualNo', () => {
  it('takes an exact number, a single match, or an unknown bare number', () => {
    expect(resolveManualNo(roster, '210201002', new Set())).toBe('210201002');
    expect(resolveManualNo(roster, 'zeynep', new Set())).toBe('230201002');
    expect(resolveManualNo(roster, '999999999', new Set())).toBe('999999999');
  });

  it('refuses ambiguous or unmatched names', () => {
    expect(resolveManualNo(roster, 'isik', new Set())).toBeNull();
    expect(resolveManualNo(roster, 'nobody', new Set())).toBeNull();
    expect(resolveManualNo(roster, '0201', new Set())).toBeNull();
  });
});

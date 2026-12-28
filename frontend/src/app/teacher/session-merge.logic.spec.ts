import { describe, it, expect } from 'vitest';
import { mergeable, suggestMerge } from './session-merge.logic';

const s = (id: number, openedAt: string, extra = {}) =>
  ({ id, status: 'CLOSED', openedAt, createdAt: '2026-01-01T00:00:00Z', mergedCount: 0, ...extra });

describe('session merge', () => {
  it('offers only closed, not yet merged sessions, newest first', () => {
    const list = [s(1, '2026-11-02T08:00:00Z'), s(2, '2026-11-09T08:00:00Z', { status: 'OPEN' }),
      s(3, '2026-11-16T08:00:00Z', { mergedCount: 2 }), s(4, '2026-11-23T08:00:00Z')];
    expect(mergeable(list).map(x => x.id)).toEqual([4, 1]);
  });

  it('suggests the latest sessions opened within three hours of each other', () => {
    const list = [s(1, '2026-11-02T08:00:00Z'), s(2, '2026-11-02T09:00:00Z'),
      s(3, '2026-11-30T06:47:00Z'), s(4, '2026-11-30T08:27:00Z'), s(5, '2026-12-07T08:05:00Z')];
    expect(suggestMerge(list)).toEqual([4, 3]);
    expect(suggestMerge([s(1, '2026-11-02T08:00:00Z'), s(2, '2026-11-02T11:00:01Z')])).toEqual([]);
  });
});

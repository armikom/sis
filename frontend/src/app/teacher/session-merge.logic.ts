import type { SessionDto } from '../core/api.models';

/** Sessions of one lecture opened again within this time are suggested for merging. */
export const NEAR_MS = 3 * 60 * 60 * 1000;

type Mergeable = Pick<SessionDto, 'id' | 'status' | 'openedAt' | 'createdAt' | 'mergedCount'>;

export const startMs = (s: Mergeable) => new Date(s.openedAt ?? s.createdAt).getTime();

/** Only closed sessions that are not a merge result themselves can be merged (server rule). */
export function mergeable<T extends Mergeable>(sessions: T[]): T[] {
  return sessions.filter(s => s.status === 'CLOSED' && !s.mergedCount).sort((a, b) => startMs(b) - startMs(a));
}

/** Ids of the most recent sessions that follow each other within NEAR_MS; empty when there are none. */
export function suggestMerge(sessions: Mergeable[]): number[] {
  const list = mergeable(sessions);
  for (let i = 0; i + 1 < list.length; i++) {
    let end = i;
    while (end + 1 < list.length && startMs(list[end]) - startMs(list[end + 1]) <= NEAR_MS) end++;
    if (end > i) return list.slice(i, end + 1).map(s => s.id);
  }
  return [];
}

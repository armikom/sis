/// Display timeline helpers (docs/legacy-yoklama/02-PROTOCOL.md §4). Pure, so they can be unit-tested.
class Slot {
  const Slot(this.seq, this.ts, this.progress);

  /// Slot index (= token seq); -1 before the start.
  final int seq;

  /// Planned start of the slot (= token ts), epoch ms.
  final int ts;

  /// 0..1 position inside the slot.
  final double progress;
}

Slot slotAt(num nowMs, int epochStartMs, int refreshMs) {
  if (nowMs < epochStartMs) return Slot(-1, epochStartMs, 0);
  final seq = ((nowMs - epochStartMs) / refreshMs).floor();
  final ts = epochStartMs + seq * refreshMs;
  return Slot(seq, ts, (nowMs - ts) / refreshMs);
}

/// `m:ss` remaining until [untilMs], or '' when past.
String formatRemaining(num nowMs, num untilMs) {
  final rem = untilMs - nowMs;
  if (rem <= 0) return '';
  final totalSec = (rem / 1000).ceil();
  return '${totalSec ~/ 60}:${(totalSec % 60).toString().padLeft(2, '0')}';
}

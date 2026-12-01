/// Display timeline helpers (02 §4). Pure.
class Slot {
  const Slot({required this.seq, required this.ts, required this.progress});

  /// Slot index (= token seq); -1 before the start.
  final int seq;

  /// Planned start of the slot (= token ts), epoch ms.
  final num ts;

  /// 0..1 position inside the slot.
  final double progress;
}

Slot slotAt(num nowMs, num epochStartMs, num refreshMs) {
  if (nowMs < epochStartMs) return Slot(seq: -1, ts: epochStartMs, progress: 0);
  final seq = ((nowMs - epochStartMs) / refreshMs).floor();
  final ts = epochStartMs + seq * refreshMs;
  return Slot(seq: seq, ts: ts, progress: (nowMs - ts) / refreshMs);
}

/// `m:ss` remaining until [untilMs], or '' when past.
String formatRemaining(num nowMs, num untilMs) {
  final rem = untilMs - nowMs;
  if (rem <= 0) return '';
  final totalSec = (rem / 1000).ceil();
  final m = totalSec ~/ 60;
  final s = totalSec % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

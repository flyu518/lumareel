import 'dart:math' as math;

/// Minimum distance between the A and B points of an A-B loop.
const int kMinLoopGapMs = 300;

/// Default loop length offered when entering the inline A-B editor without a
/// complete range.
const int kDefaultLoopLengthMs = 5000;

/// An immutable A/B pair used while editing the loop range on the timeline.
class LoopDraft {
  const LoopDraft({required this.aMs, required this.bMs});

  final int aMs;
  final int bMs;

  int get lengthMs => bMs - aMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LoopDraft && other.aMs == aMs && other.bMs == bMs;

  @override
  int get hashCode => Object.hash(aMs, bMs);
}

/// Clamps an A handle while keeping B fixed and at least [kMinLoopGapMs] away.
int clampLoopA(int aMs, int bMs, int totalMs) {
  final upper = math.max(0, math.min(totalMs, bMs) - kMinLoopGapMs);
  return aMs.clamp(0, upper).toInt();
}

/// Clamps a B handle while keeping A fixed and at least [kMinLoopGapMs] away.
int clampLoopB(int bMs, int aMs, int totalMs) {
  final lower = math.min(totalMs, math.max(0, aMs) + kMinLoopGapMs);
  return bMs.clamp(lower, totalMs).toInt();
}

/// Computes the draft shown when the user opens the inline A-B editor.
///
/// Existing points are preserved. When only A exists, B defaults to five
/// seconds after A. Without existing points, A starts at the current playback
/// position and B five seconds later; near the end of the video the range
/// shifts backwards so both handles remain inside the timeline.
LoopDraft initialLoopDraft({
  required int totalMs,
  required int positionMs,
  int? aMs,
  int? bMs,
}) {
  final total = math.max(kMinLoopGapMs * 2, totalMs);
  final maxA = total - kMinLoopGapMs;
  if (aMs != null && bMs != null) {
    var a = aMs.clamp(0, maxA).toInt();
    var b = clampLoopB(bMs, a, total);
    if (b - a < kMinLoopGapMs) {
      b = math.min(total, a + kMinLoopGapMs);
      a = clampLoopA(a, b, total);
    }
    return LoopDraft(aMs: a, bMs: b);
  }
  if (aMs != null) {
    final a = aMs.clamp(0, maxA).toInt();
    return LoopDraft(
      aMs: a,
      bMs: math.min(total, a + kDefaultLoopLengthMs),
    );
  }
  if (positionMs >= total - kMinLoopGapMs) {
    final b = total;
    return LoopDraft(
      aMs: math.max(0, b - kDefaultLoopLengthMs),
      bMs: b,
    );
  }
  final a = positionMs.clamp(0, maxA).toInt();
  return LoopDraft(
    aMs: a,
    bMs: math.min(total, a + kDefaultLoopLengthMs),
  );
}

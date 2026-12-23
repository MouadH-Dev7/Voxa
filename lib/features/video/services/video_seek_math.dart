/// Duration-aware seek math for the VLC-inspired horizontal seek gesture.
///
/// The seek span is derived from the video duration, then scaled by the
/// horizontal displacement relative to the available gesture area width.
library;

/// Returns the total number of seconds a full-width horizontal swipe may
/// move the playhead.
///
/// - Videos shorter than 15 seconds use a 5 second minimum span.
/// - Longer videos use 15% of their duration, clamped to [20, 300] seconds.
double calculateSeekSpan(Duration duration) {
  final seconds = duration.inSeconds.toDouble();
  if (seconds < 15) return 5.0;
  return (seconds * 0.15).clamp(20.0, 300.0);
}

/// Computes the target position for a horizontal swipe.
///
/// [dx] is the total horizontal displacement from the gesture start.
/// Positive `dx` moves forward (rightward); negative `dx` moves backward.
/// [screenWidth] is the available width of the video gesture area.
Duration calculateSeekTarget({
  required Duration startPosition,
  required Duration duration,
  required double dx,
  required double screenWidth,
}) {
  final span = calculateSeekSpan(duration);
  final deltaSeconds = (dx / screenWidth) * span;
  final deltaMs = (deltaSeconds * 1000).round();
  final target = startPosition + Duration(milliseconds: deltaMs);
  if (target < Duration.zero) return Duration.zero;
  if (target > duration) return duration;
  return target;
}

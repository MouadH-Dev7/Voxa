import 'dart:ui' show Offset;

/// Resolves physical double taps for the VLC-inspired seek gestures.
///
/// The zones are fixed physical zones and are never mirrored by RTL:
/// the left half seeks backward by 10 seconds, the right half forward.
class VideoDoubleTap {
  static const Duration window = Duration(milliseconds: 300);
  static const double leftZone = 0.4;
  static const Duration step = Duration(seconds: 10);

  /// Returns the seek step for a double tap, or `null` when the two taps
  /// do not qualify as a double tap.
  static Duration? resolve({
    required Offset first,
    required Offset second,
    required double screenWidth,
    required Duration elapsed,
  }) {
    if (elapsed > window) return null;
    final isLeft = second.dx < screenWidth * leftZone;
    return isLeft ? -step : step;
  }
}

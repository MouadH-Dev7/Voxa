import 'package:flutter/painting.dart';

/// Sides of the screen used for vertical gestures.
enum GestureSide { brightness, volume }

/// What the current drag is doing.
enum DragMode { none, seek, vertical, pinch }

/// Horizontal zone of a double tap.
enum DoubleTapZone { left, center, right }

/// Tunable constants shared by the player and its tests.
class GestureConstants {
  GestureConstants._();

  /// System back/home gesture edges and notch margins stay dead.
  static const double edgeDeadZone = 24;
  static const double bottomDeadZone = 32;
  static const double topDeadZone = 12;

  /// Movement below this is still a tap, not a drag.
  static const double dragSlop = 12;

  static const double sensitivityLow = 0.6;
  static const double sensitivityNormal = 1.0;
  static const double sensitivityHigh = 1.6;

  /// A full-width swipe covers a quarter of the video, bounded.
  static const double seekSpanFraction = 0.25;
  static const Duration minSeekSpan = Duration(seconds: 60);
  static const Duration maxSeekSpan = Duration(minutes: 10);

  /// Optional live seeking while dragging (0 disables it).
  static const Duration liveSeekThrottle = Duration(milliseconds: 150);

  /// Feedback overlays fade out after release.
  static const Duration overlayHideDelay = Duration(milliseconds: 800);

  static const double longPressSpeed = 2.0;

  /// Accumulated double taps reset after this pause.
  static const Duration doubleTapWindow = Duration(milliseconds: 1200);

  static double sensitivityFactor(String value) => switch (value) {
    'low' => sensitivityLow,
    'high' => sensitivityHigh,
    _ => sensitivityNormal,
  };
}

/// Distance covered by one full-width horizontal swipe.
Duration seekSpan(Duration duration) {
  final ms = (duration.inMilliseconds * GestureConstants.seekSpanFraction)
      .round();
  return Duration(
    milliseconds: ms.clamp(
      GestureConstants.minSeekSpan.inMilliseconds,
      GestureConstants.maxSeekSpan.inMilliseconds,
    ),
  );
}

/// Seek target for a horizontal drag of [dx] pixels over [width].
Duration seekTarget({
  required Duration base,
  required double dx,
  required double width,
  required Duration duration,
  double sensitivity = GestureConstants.sensitivityNormal,
}) {
  if (width <= 0 || duration <= Duration.zero) return base;
  final span = seekSpan(duration);
  final deltaMs = (dx / width) * span.inMilliseconds * sensitivity;
  final target = base.inMilliseconds + deltaMs.round();
  return Duration(milliseconds: target.clamp(0, duration.inMilliseconds));
}

/// Level (0..1) after a vertical drag of [dy] pixels over [height].
double levelFromDrag({
  required double startLevel,
  required double dy,
  required double height,
  double sensitivity = GestureConstants.sensitivityNormal,
}) {
  if (height <= 0) return startLevel.clamp(0.0, 1.0);
  return (startLevel - (dy / height) * sensitivity).clamp(0.0, 1.0);
}

/// Which level a vertical drag controls. Left is brightness by default;
/// [swapped] mirrors it (never the RTL text direction).
GestureSide sideForX(double x, double width, {required bool swapped}) {
  final left = x < width / 2;
  final isBrightness = left != swapped;
  return isBrightness ? GestureSide.brightness : GestureSide.volume;
}

/// True when [point] is inside a system-gesture edge, the bottom edge or the
/// notch/top area of the screen.
bool inDeadZone(
  Offset point,
  Size size, {
  EdgeInsets padding = EdgeInsets.zero,
  bool immersive = true,
}) {
  final left = GestureConstants.edgeDeadZone + padding.left;
  final right = size.width - GestureConstants.edgeDeadZone - padding.right;
  final top = GestureConstants.topDeadZone + padding.top;
  final bottom =
      size.height -
      (immersive
          ? GestureConstants.edgeDeadZone
          : GestureConstants.bottomDeadZone) -
      (immersive ? 0 : padding.bottom);
  return point.dx < left ||
      point.dx > right ||
      point.dy < top ||
      point.dy > bottom;
}

/// Classifies a drag after the slop threshold. [pointerCount] >= 2 is pinch.
DragMode classifyDrag(Offset totalDelta, {required int pointerCount}) {
  if (pointerCount >= 2) return DragMode.pinch;
  if (totalDelta.distance < GestureConstants.dragSlop) return DragMode.none;
  return totalDelta.dx.abs() >= totalDelta.dy.abs()
      ? DragMode.seek
      : DragMode.vertical;
}

DoubleTapZone doubleTapZone(double x, double width) {
  if (width <= 0) return DoubleTapZone.center;
  if (x < width / 3) return DoubleTapZone.left;
  if (x > width * 2 / 3) return DoubleTapZone.right;
  return DoubleTapZone.center;
}

/// Position after a double tap, including taps accumulated in quick succession.
Duration applyDoubleTapSeek({
  required Duration current,
  required Duration accumulated,
  required Duration duration,
  required bool enabled,
}) {
  if (!enabled) return current;
  final target = current.inMilliseconds + accumulated.inMilliseconds;
  return Duration(milliseconds: target.clamp(0, duration.inMilliseconds));
}

/// Direction sign for a double tap zone: -1 left, +1 right, 0 center.
int doubleTapDirection(DoubleTapZone zone) => switch (zone) {
  DoubleTapZone.left => -1,
  DoubleTapZone.right => 1,
  DoubleTapZone.center => 0,
};

/// Neighbor index in a list, or null at either end.
int? neighborIndex(int index, int count, int direction) {
  if (count <= 0) return null;
  final next = index + direction;
  return next >= 0 && next < count ? next : null;
}

/// Sleep timer: fires at [deadline] or when the video ends.
bool sleepTimerExpired(DateTime? deadline, DateTime now) =>
    deadline != null && !now.isBefore(deadline);

/// Formats a duration as mm:ss (or h:mm:ss).
String formatVideoTime(Duration value) {
  final duration = value < Duration.zero ? Duration.zero : value;
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

/// Signed delta label such as +00:23 / -01:05.
String formatDelta(Duration delta) {
  final sign = delta.isNegative ? '-' : '+';
  return '$sign${formatVideoTime(delta.abs())}';
}

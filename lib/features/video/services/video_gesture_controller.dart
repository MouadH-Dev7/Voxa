import 'dart:ui' show Offset, Size;

/// Which side of the player started the gesture.
enum VideoGestureZone { left, right, center }

enum VideoGestureAxis { none, vertical, horizontal }

enum VideoGestureType { brightness, volume, seek, longPress }

/// One incremental update while a gesture is in progress.
class VideoGestureUpdate {
  final VideoGestureType type;
  final double levelDelta;
  final Duration seekDelta;

  const VideoGestureUpdate({
    required this.type,
    this.levelDelta = 0,
    this.seekDelta = Duration.zero,
  });
}

/// Final aggregated result when the pointer is released.
class VideoGestureResult {
  final VideoGestureType type;
  final double levelDelta;
  final Duration seekDelta;

  const VideoGestureResult({
    required this.type,
    this.levelDelta = 0,
    this.seekDelta = Duration.zero,
  });
}

/// Pure, testable gesture recognizer for the video surface.
///
/// Physical zones never follow RTL:
/// - left vertical drag = brightness
/// - right vertical drag = volume
/// - horizontal drag anywhere = seek
///
/// Axis locking prevents a diagonal drag from changing brightness/volume and
/// seeking at the same time.
class VideoGestureController {
  double sensitivity;
  final double axisLockThreshold;
  final double edgeGuard;

  /// Milliseconds of seek per horizontal pixel at sensitivity `1.0`.
  final double seekMsPerPixel;

  /// Brightness/volume fraction per vertical pixel at sensitivity `1.0`.
  final double levelPerPixel;

  VideoGestureController({
    this.sensitivity = 1.0,
    this.axisLockThreshold = 12.0,
    this.edgeGuard = 16.0,
    this.seekMsPerPixel = 5000.0,
    this.levelPerPixel = 0.004,
  }) : assert(sensitivity > 0);

  Offset? _start;
  Offset? _last;
  VideoGestureAxis _axis = VideoGestureAxis.none;
  VideoGestureZone _zone = VideoGestureZone.center;
  bool _enabled = true;
  bool _brightnessEnabled = true;
  bool _volumeEnabled = true;
  bool _seekEnabled = true;
  double _levelDelta = 0;
  double _seekMs = 0;
  VideoGestureType? _resolvedType;

  VideoGestureAxis get axis => _axis;
  VideoGestureZone get zone => _zone;
  bool get isActive => _start != null;
  bool get wasHandled => _resolvedType != null;

  /// Starts tracking a pointer. Disabled gesture types resolve to no action.
  void start(
    Offset position,
    Size size, {
    bool gesturesEnabled = true,
    bool brightnessEnabled = true,
    bool volumeEnabled = true,
    bool seekEnabled = true,
  }) {
    reset();
    _enabled = gesturesEnabled;
    _brightnessEnabled = brightnessEnabled;
    _volumeEnabled = volumeEnabled;
    _seekEnabled = seekEnabled;
    if (!_enabled || size.width <= 0 || size.height <= 0) return;
    // Keep system edge gestures and the controls strip out of the gesture area.
    if (position.dy < edgeGuard || position.dy > size.height - edgeGuard) {
      return;
    }
    _start = position;
    _last = position;
    final x = position.dx / size.width;
    if (x < 0.4) {
      _zone = VideoGestureZone.left;
    } else if (x > 0.6) {
      _zone = VideoGestureZone.right;
    } else {
      _zone = VideoGestureZone.center;
    }
  }

  VideoGestureUpdate? move(Offset position) {
    final start = _start;
    final last = _last;
    if (start == null || last == null) return null;

    if (_axis == VideoGestureAxis.none) {
      final dx = (position.dx - start.dx).abs();
      final dy = (position.dy - start.dy).abs();
      if (dx < axisLockThreshold && dy < axisLockThreshold) return null;
      // Resolve horizontal swipes across the whole video surface, including
      // ordinary diagonal finger movement. The seek math scales against the
      // full surface width, so the user can start at either edge.
      final horizontal = dx > 20 && dx >= 1.25 * dy;
      _axis = horizontal
          ? VideoGestureAxis.horizontal
          : VideoGestureAxis.vertical;
      if (_axis == VideoGestureAxis.horizontal) {
        _resolvedType = _seekEnabled ? VideoGestureType.seek : null;
      } else if (_zone == VideoGestureZone.left) {
        _resolvedType = _brightnessEnabled ? VideoGestureType.brightness : null;
      } else if (_zone == VideoGestureZone.right) {
        _resolvedType = _volumeEnabled ? VideoGestureType.volume : null;
      } else {
        _resolvedType = null;
      }
      if (_resolvedType == null) return null;
    }

    // A vertical drag from the center zone (or a disabled gesture type) still
    // locks its axis, but intentionally has no action. Keep ignoring later
    // updates instead of force-unwrapping the absent type below.
    final resolvedType = _resolvedType;
    if (resolvedType == null) return null;

    final delta = position - last;
    _last = position;
    switch (resolvedType) {
      case VideoGestureType.seek:
        _seekMs += delta.dx * seekMsPerPixel * sensitivity;
        return VideoGestureUpdate(
          type: VideoGestureType.seek,
          seekDelta: Duration(milliseconds: _seekMs.round()),
        );
      case VideoGestureType.brightness:
      case VideoGestureType.volume:
        _levelDelta += -delta.dy * levelPerPixel * sensitivity;
        return VideoGestureUpdate(type: resolvedType, levelDelta: _levelDelta);
      case VideoGestureType.longPress:
        return null;
    }
  }

  /// Returns the final result and ends tracking.
  VideoGestureResult? end() {
    final type = _resolvedType;
    reset();
    if (type == null) return null;
    if (type == VideoGestureType.seek) {
      return VideoGestureResult(
        type: type,
        seekDelta: Duration(milliseconds: _seekMs.round()),
      );
    }
    return VideoGestureResult(type: type, levelDelta: _levelDelta);
  }

  void cancel() => reset();

  void reset() {
    _start = null;
    _last = null;
    _axis = VideoGestureAxis.none;
    _zone = VideoGestureZone.center;
    _levelDelta = 0;
    _seekMs = 0;
    _resolvedType = null;
  }
}

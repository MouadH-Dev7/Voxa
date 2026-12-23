/// Coalesces seeks: at most one is in flight and only the latest target
/// waits behind it (older pending targets are dropped).
class SeekCoalescer {
  Duration? _inFlight;
  Duration? _pending;

  Duration? get inFlight => _inFlight;
  Duration? get pending => _pending;
  bool get isBusy => _inFlight != null;

  /// Returns the target to run now, or null when a seek is already running
  /// (the latest target is kept and returned by [complete]).
  Duration? request(Duration target) {
    if (_inFlight != null) {
      _pending = target;
      return null;
    }
    _inFlight = target;
    return target;
  }

  /// Marks the in-flight seek done and returns the next target, if any.
  Duration? complete() {
    _inFlight = null;
    final next = _pending;
    _pending = null;
    if (next != null) _inFlight = next;
    return next;
  }

  void reset() {
    _inFlight = null;
    _pending = null;
  }
}

/// Optimistic position while a seek is in flight.
///
/// The UI keeps showing the target until the engine reports a position within
/// [tolerance] of it (or [timeout] passes), so the seek bar and time labels
/// never jump back to the old position after release.
class OptimisticSeekPosition {
  static const Duration defaultTolerance = Duration(milliseconds: 750);
  static const Duration defaultTimeout = Duration(milliseconds: 1500);

  final Duration tolerance;
  final Duration timeout;

  Duration? _target;
  DateTime? _startedAt;

  OptimisticSeekPosition({
    this.tolerance = defaultTolerance,
    this.timeout = defaultTimeout,
  });

  Duration? get target => _target;
  bool get isPending => _target != null;

  void begin(Duration target, DateTime now) {
    _target = target;
    _startedAt = now;
  }

  /// Position to display; clears the target once confirmed or timed out.
  Duration resolve(Duration enginePosition, DateTime now) {
    final target = _target;
    final started = _startedAt;
    if (target == null || started == null) return enginePosition;
    final confirmed = (enginePosition - target).abs() <= tolerance;
    if (confirmed || now.difference(started) >= timeout) {
      _target = null;
      _startedAt = null;
      return enginePosition;
    }
    return target;
  }

  void clear() {
    _target = null;
    _startedAt = null;
  }
}

/// True when a live seek should be issued during a drag.
///
/// Only when no seek is in flight, the throttle elapsed and the target moved
/// meaningfully since the last live seek.
bool liveSeekDue({
  required DateTime now,
  required DateTime lastAt,
  required Duration lastTarget,
  required Duration target,
  required bool seekInFlight,
  Duration throttle = const Duration(milliseconds: 150),
  Duration minDelta = const Duration(seconds: 1),
}) {
  if (seekInFlight) return false;
  if (now.difference(lastAt) < throttle) return false;
  return (target - lastTarget).abs() >= minDelta;
}

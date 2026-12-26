import 'package:shared_preferences/shared_preferences.dart';

/// Persists the audio playback speed (0.5x–2x) across sessions.
class PlaybackSpeedStore {
  static const String _key = 'audio_playback_speed_v1';
  static const double minSpeed = 0.5;
  static const double maxSpeed = 2.0;
  static Future<void> _pending = Future<void>.value();

  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((_) {});
    return next;
  }

  static Future<double> load() async {
    await _pending;
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getDouble(_key);
      if (value == null || !value.isFinite) return 1.0;
      if (value < minSpeed) return minSpeed;
      if (value > maxSpeed) return maxSpeed;
      return value;
    } catch (_) {
      return 1.0;
    }
  }

  static Future<void> save(double speed) {
    return _enqueue(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setDouble(_key, speed.clamp(minSpeed, maxSpeed).toDouble());
      } catch (_) {
        // Speed persistence is best effort; playback must not depend on it.
      }
    });
  }
}

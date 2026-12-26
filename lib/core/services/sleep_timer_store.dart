import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Persisted state of the audio sleep timer so an armed timer survives closing
/// and reopening the app.
class SleepTimerSnapshot {
  /// Absolute deadline for a duration-based timer, or null when the timer is
  /// armed for the end of the current track (or inactive).
  final DateTime? end;

  /// Whether playback should stop when the current track finishes.
  final bool atEndOfTrack;

  const SleepTimerSnapshot({this.end, this.atEndOfTrack = false});

  bool get isActive => end != null || atEndOfTrack;
}

class SleepTimerStore {
  static const String _stateKey = 'sleep_timer_state_v1';
  static const String _fadeKey = 'sleep_timer_fade_out_v1';
  static Future<void> _pending = Future<void>.value();

  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((_) {});
    return next;
  }

  /// Loads the saved timer, or null when none is armed.
  static Future<SleepTimerSnapshot?> load() async {
    await _pending;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_stateKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = decoded.cast<String, dynamic>();
      final atEnd = map['atEndOfTrack'] as bool? ?? false;
      final endMs = (map['endMs'] as num?)?.toInt();
      final end = endMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(endMs);
      if (end == null && !atEnd) return null;
      return SleepTimerSnapshot(end: end, atEndOfTrack: atEnd && end == null);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> loadFadeOut() async {
    await _pending;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_fadeKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> save(SleepTimerSnapshot snapshot) {
    return _enqueue(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (!snapshot.isActive) {
          await prefs.remove(_stateKey);
          return;
        }
        await prefs.setString(
          _stateKey,
          jsonEncode({
            'endMs': snapshot.end?.millisecondsSinceEpoch,
            'atEndOfTrack': snapshot.atEndOfTrack,
          }),
        );
      } catch (_) {
        // Timer persistence is best effort; playback must not depend on it.
      }
    });
  }

  static Future<void> saveFadeOut(bool enabled) {
    return _enqueue(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_fadeKey, enabled);
      } catch (_) {}
    });
  }
}

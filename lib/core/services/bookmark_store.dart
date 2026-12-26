import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Persists saved positions ("bookmarks") inside audio files so the listener
/// can jump back to them later, even after switching tracks or restarting.
class BookmarkStore {
  static const String _key = 'audio_track_bookmarks_v1';
  static Future<void> _pending = Future<void>.value();

  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((_) {});
    return next;
  }

  static Future<Map<String, List<int>>> _read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    final map = <String, List<int>>{};
    if (raw == null || raw.isEmpty) return map;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        decoded.forEach((trackKey, value) {
          if (value is! List) return;
          final positions =
              value
                  .whereType<num>()
                  .map((e) => e.toInt())
                  .where((ms) => ms >= 0)
                  .toSet()
                  .toList()
                ..sort();
          if (positions.isNotEmpty) map[trackKey.toString()] = positions;
        });
      }
    } catch (_) {
      // Ignore corrupt bookmark data; the user simply starts with none.
    }
    return map;
  }

  static Future<List<Duration>> load(String trackKey) async {
    await _pending;
    try {
      final map = await _read();
      final positions = map[trackKey] ?? const <int>[];
      return positions
          .map((ms) => Duration(milliseconds: ms))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static Future<void> save(String trackKey, List<Duration> bookmarks) {
    return _enqueue(() async {
      try {
        final map = await _read();
        if (bookmarks.isEmpty) {
          map.remove(trackKey);
        } else {
          final positions =
              bookmarks
                  .map((d) => d.inMilliseconds)
                  .where((ms) => ms >= 0)
                  .toSet()
                  .toList()
                ..sort();
          if (positions.isEmpty) {
            map.remove(trackKey);
          } else {
            map[trackKey] = positions;
          }
        }
        final prefs = await SharedPreferences.getInstance();
        if (map.isEmpty) {
          await prefs.remove(_key);
        } else {
          await prefs.setString(_key, jsonEncode(map));
        }
      } catch (_) {
        // Bookmark persistence is best effort; playback must not depend on it.
      }
    });
  }
}

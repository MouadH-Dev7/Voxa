import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Per-track playback positions so returning to any audio file continues from
/// where the user left it, even after switching tracks or closing the app.
class AudioPositionStore {
  static const String _key = 'audio_track_positions_v1';

  static Map<String, int>? _cache;
  static bool _loaded = false;
  static Future<void>? _loading;
  static Future<void> _pending = Future<void>.value();

  /// Stable key for a track. The URI is preferred because it survives across
  /// library re-scans; the id is only a fallback for URIs that are empty.
  static String keyFor({required int id, required String uri}) {
    final trimmed = uri.trim();
    return trimmed.isNotEmpty ? trimmed : 'id:$id';
  }

  static Future<void> _ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loading ??= () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_key);
        final map = <String, int>{};
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            decoded.forEach((k, v) {
              if (v is num && v > 0) map[k.toString()] = v.toInt();
            });
          }
        }
        _cache = map;
      } catch (_) {
        _cache ??= <String, int>{};
      } finally {
        _loaded = true;
      }
    }();
  }

  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((_) {});
    return next;
  }

  static Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(_cache ?? const <String, int>{}));
    } catch (_) {
      // Position persistence is best effort; playback must not depend on it.
    }
  }

  /// Preloads the saved positions so later loads do not touch platform storage.
  static Future<void> preload() => _ensureLoaded();

  static Future<Duration?> load(String key) async {
    await _ensureLoaded();
    final ms = _cache?[key];
    if (ms == null || ms <= 0) return null;
    return Duration(milliseconds: ms);
  }

  static Future<void> save(String key, Duration position) async {
    final ms = position.inMilliseconds;
    if (ms <= 0) return;
    await _ensureLoaded();
    _cache![key] = ms;
    await _enqueue(_persist);
  }

  static Future<void> clear(String key) async {
    await _ensureLoaded();
    final existed = _cache!.remove(key) != null;
    if (!existed) return;
    await _enqueue(_persist);
  }
}

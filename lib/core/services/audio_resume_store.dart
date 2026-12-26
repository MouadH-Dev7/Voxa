import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Saved audio playback session so the app can continue from where the user
/// stopped after the process is closed and reopened.
class AudioResumeSession {
  final int trackId;
  final String uri;
  final Duration position;
  final List<int> queueIds;
  final int index;
  final bool wasPlaying;

  const AudioResumeSession({
    required this.trackId,
    required this.uri,
    required this.position,
    required this.queueIds,
    required this.index,
    required this.wasPlaying,
  });
}

class AudioResumeStore {
  static const String _key = 'audio_resume_session_v1';
  static Future<void> _pending = Future<void>.value();

  /// Serializes writes so a late save can never overwrite a newer clear (or
  /// vice versa) when lifecycle and queue events fire close together.
  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((_) {});
    return next;
  }

  static Future<AudioResumeSession?> load() async {
    await _pending;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = decoded.cast<String, dynamic>();
      final trackId = (map['trackId'] as num?)?.toInt() ?? -1;
      final uri = (map['uri'] as String?) ?? '';
      if (trackId < 0 && uri.isEmpty) return null;
      final positionMs = (map['positionMs'] as num?)?.toInt() ?? 0;
      final queueIds =
          (map['queueIds'] as List?)
              ?.whereType<num>()
              .map((e) => e.toInt())
              .toList(growable: false) ??
          const <int>[];
      final index = (map['index'] as num?)?.toInt() ?? 0;
      final wasPlaying = map['wasPlaying'] as bool? ?? false;
      return AudioResumeSession(
        trackId: trackId,
        uri: uri,
        position: Duration(milliseconds: positionMs < 0 ? 0 : positionMs),
        queueIds: queueIds,
        index: index < 0 ? 0 : index,
        wasPlaying: wasPlaying,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(AudioResumeSession session) {
    return _enqueue(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _key,
          jsonEncode({
            'trackId': session.trackId,
            'uri': session.uri,
            'positionMs': session.position.inMilliseconds,
            'queueIds': session.queueIds,
            'index': session.index,
            'wasPlaying': session.wasPlaying,
          }),
        );
      } catch (_) {
        // Session persistence is best effort; playback must not depend on it.
      }
    });
  }

  static Future<void> clear() {
    return _enqueue(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_key);
      } catch (_) {}
    });
  }
}

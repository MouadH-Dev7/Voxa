import 'package:shared_preferences/shared_preferences.dart';

/// Persisted preferences of the in-app video player.
class VideoPlayerPreferences {
  static const String _prefix = 'video_player_r17_';
  static const String swapSidesKey = '${_prefix}swap_sides';
  static const String seekStepKey = '${_prefix}seek_step_s';
  static const String doubleTapSeekKey = '${_prefix}double_tap_seek';
  static const String longPress2xKey = '${_prefix}long_press_2x';
  static const String sensitivityKey = '${_prefix}sensitivity';
  static const String defaultAspectKey = '${_prefix}default_aspect';
  static const String rememberPositionKey = '${_prefix}remember_position';
  static const String keepScreenOnKey = '${_prefix}keep_screen_on';
  static const String autoPlayNextKey = '${_prefix}auto_play_next_episode';

  static const List<int> seekSteps = [5, 10, 15, 30];
  static const List<String> sensitivities = ['low', 'normal', 'high'];
  static const List<String> aspects = [
    'fit',
    'fill',
    'crop',
    '16:9',
    '4:3',
    'original',
  ];

  final bool swapSides;
  final int seekStepSeconds;
  final bool doubleTapSeek;
  final bool longPress2x;
  final String sensitivity;
  final String defaultAspect;
  final bool rememberPosition;
  final bool keepScreenOn;
  final bool autoPlayNextEpisode;

  const VideoPlayerPreferences({
    this.swapSides = false,
    this.seekStepSeconds = 10,
    this.doubleTapSeek = true,
    this.longPress2x = true,
    this.sensitivity = 'normal',
    this.defaultAspect = 'fit',
    this.rememberPosition = true,
    this.keepScreenOn = true,
    this.autoPlayNextEpisode = true,
  });

  Duration get seekStep => Duration(seconds: seekStepSeconds);

  VideoPlayerPreferences copyWith({
    bool? swapSides,
    int? seekStepSeconds,
    bool? doubleTapSeek,
    bool? longPress2x,
    String? sensitivity,
    String? defaultAspect,
    bool? rememberPosition,
    bool? keepScreenOn,
    bool? autoPlayNextEpisode,
  }) {
    return VideoPlayerPreferences(
      swapSides: swapSides ?? this.swapSides,
      seekStepSeconds: seekStepSeconds ?? this.seekStepSeconds,
      doubleTapSeek: doubleTapSeek ?? this.doubleTapSeek,
      longPress2x: longPress2x ?? this.longPress2x,
      sensitivity: sensitivity ?? this.sensitivity,
      defaultAspect: defaultAspect ?? this.defaultAspect,
      rememberPosition: rememberPosition ?? this.rememberPosition,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      autoPlayNextEpisode: autoPlayNextEpisode ?? this.autoPlayNextEpisode,
    );
  }

  static Future<VideoPlayerPreferences> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return VideoPlayerPreferences(
        swapSides: prefs.getBool(swapSidesKey) ?? false,
        seekStepSeconds: prefs.getInt(seekStepKey) ?? 10,
        doubleTapSeek: prefs.getBool(doubleTapSeekKey) ?? true,
        longPress2x: prefs.getBool(longPress2xKey) ?? true,
        sensitivity: prefs.getString(sensitivityKey) ?? 'normal',
        defaultAspect: prefs.getString(defaultAspectKey) ?? 'fit',
        rememberPosition: prefs.getBool(rememberPositionKey) ?? true,
        keepScreenOn: prefs.getBool(keepScreenOnKey) ?? true,
        autoPlayNextEpisode: prefs.getBool(autoPlayNextKey) ?? true,
      );
    } catch (_) {
      return const VideoPlayerPreferences();
    }
  }

  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(swapSidesKey, swapSides);
      await prefs.setInt(seekStepKey, seekStepSeconds);
      await prefs.setBool(doubleTapSeekKey, doubleTapSeek);
      await prefs.setBool(longPress2xKey, longPress2x);
      await prefs.setString(sensitivityKey, sensitivity);
      await prefs.setString(defaultAspectKey, defaultAspect);
      await prefs.setBool(rememberPositionKey, rememberPosition);
      await prefs.setBool(keepScreenOnKey, keepScreenOn);
      await prefs.setBool(autoPlayNextKey, autoPlayNextEpisode);
    } catch (_) {
      // Preferences are best effort; playback must not depend on them.
    }
  }

  Future<void> reset() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in [
        swapSidesKey,
        seekStepKey,
        doubleTapSeekKey,
        longPress2xKey,
        sensitivityKey,
        defaultAspectKey,
        rememberPositionKey,
        keepScreenOnKey,
        autoPlayNextKey,
      ]) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }
}

/// Per-video resume positions, keyed by a stable hash of the content URI.
class VideoResumeStore {
  static const String _prefix = 'video_resume_r17_';

  /// In-memory mirror of resume positions. All writers go through this class
  /// (save/clear), so within a process the cache stays authoritative and
  /// repeated reads (library refresh, resume dialog) skip platform lookups.
  /// A `null` value caches a known miss.
  static final Map<String, Duration?> _cache = {};

  /// FNV-1a: stable across runs (String.hashCode is not).
  static String keyFor(String uri) {
    var hash = 0x811c9dc5;
    for (final unit in uri.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return '$_prefix${hash.toRadixString(16)}';
  }

  static Future<Duration?> load(String uri) async {
    if (_cache.containsKey(uri)) return _cache[uri];
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(keyFor(uri));
      if (ms == null || ms <= 0) {
        _cache[uri] = null;
        return null;
      }
      final value = Duration(milliseconds: ms);
      _cache[uri] = value;
      return value;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(String uri, Duration position) async {
    if (position <= Duration.zero) return;
    _cache[uri] = position;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(keyFor(uri), position.inMilliseconds);
    } catch (_) {}
  }

  static Future<void> clear(String uri) async {
    _cache[uri] = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(keyFor(uri));
    } catch (_) {}
  }
}

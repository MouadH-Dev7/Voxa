import 'video_playback_state.dart';

/// Speeds offered by Voxa's player. `1.0` is always the default for a new video.
const videoPlaybackSpeeds = <double>[
  0.25,
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  1.75,
  2.0,
  2.5,
  3.0,
];

/// Persisted player preferences. Video-only: never touches music settings.
///
/// Parsing is deliberately defensive so a corrupted or hand-edited value falls
/// back to a safe default instead of breaking the player at startup.
class VideoPlayerSettings {
  final bool gesturesEnabled;
  final bool brightnessGestureEnabled;
  final bool volumeGestureEnabled;
  final bool seekGestureEnabled;
  final double gestureSensitivity;
  final int controlsHideTimeoutMs;
  final double speed;
  final VideoFitMode fitMode;

  const VideoPlayerSettings({
    this.gesturesEnabled = true,
    this.brightnessGestureEnabled = true,
    this.volumeGestureEnabled = true,
    this.seekGestureEnabled = true,
    this.gestureSensitivity = 1.0,
    this.controlsHideTimeoutMs = 3000,
    this.speed = 1.0,
    this.fitMode = VideoFitMode.contain,
  });

  static bool _bool(Object? value, bool fallback) =>
      value is bool ? value : fallback;

  static double _double(
    Object? value,
    double fallback,
    double min,
    double max,
  ) {
    final parsed = value is num ? value.toDouble() : double.tryParse('$value');
    if (parsed == null || !parsed.isFinite) return fallback;
    return parsed.clamp(min, max).toDouble();
  }

  static int _int(Object? value, int fallback, int min, int max) {
    final parsed = value is num ? value.round() : int.tryParse('$value');
    if (parsed == null) return fallback;
    return parsed.clamp(min, max);
  }

  /// Snaps any stored speed to the nearest supported value.
  static double nearestSpeed(double speed) {
    var best = videoPlaybackSpeeds.first;
    var bestDistance = (speed - best).abs();
    for (final candidate in videoPlaybackSpeeds) {
      final distance = (speed - candidate).abs();
      if (distance < bestDistance) {
        best = candidate;
        bestDistance = distance;
      }
    }
    return best;
  }

  factory VideoPlayerSettings.fromMap(Map<String, dynamic> map) {
    VideoFitMode fit = VideoFitMode.contain;
    final rawFit = map['fitMode'];
    if (rawFit is int && rawFit >= 0 && rawFit < VideoFitMode.values.length) {
      fit = VideoFitMode.values[rawFit];
    } else if (rawFit is String) {
      for (final value in VideoFitMode.values) {
        if (value.name == rawFit) {
          fit = value;
          break;
        }
      }
    }
    return VideoPlayerSettings(
      gesturesEnabled: _bool(map['gesturesEnabled'], true),
      brightnessGestureEnabled: _bool(map['brightnessGestureEnabled'], true),
      volumeGestureEnabled: _bool(map['volumeGestureEnabled'], true),
      seekGestureEnabled: _bool(map['seekGestureEnabled'], true),
      gestureSensitivity: _double(map['gestureSensitivity'], 1.0, 0.25, 3.0),
      controlsHideTimeoutMs: _int(
        map['controlsHideTimeoutMs'],
        3500,
        1000,
        10000,
      ),
      speed: nearestSpeed(_double(map['speed'], 1.0, 0.25, 3.0)),
      fitMode: fit,
    );
  }

  Map<String, dynamic> toMap() => {
    'gesturesEnabled': gesturesEnabled,
    'brightnessGestureEnabled': brightnessGestureEnabled,
    'volumeGestureEnabled': volumeGestureEnabled,
    'seekGestureEnabled': seekGestureEnabled,
    'gestureSensitivity': gestureSensitivity,
    'controlsHideTimeoutMs': controlsHideTimeoutMs,
    'speed': speed,
    'fitMode': fitMode.name,
  };

  VideoPlayerSettings copyWith({
    bool? gesturesEnabled,
    bool? brightnessGestureEnabled,
    bool? volumeGestureEnabled,
    bool? seekGestureEnabled,
    double? gestureSensitivity,
    int? controlsHideTimeoutMs,
    double? speed,
    VideoFitMode? fitMode,
  }) {
    return VideoPlayerSettings(
      gesturesEnabled: gesturesEnabled ?? this.gesturesEnabled,
      brightnessGestureEnabled:
          brightnessGestureEnabled ?? this.brightnessGestureEnabled,
      volumeGestureEnabled: volumeGestureEnabled ?? this.volumeGestureEnabled,
      seekGestureEnabled: seekGestureEnabled ?? this.seekGestureEnabled,
      gestureSensitivity: gestureSensitivity ?? this.gestureSensitivity,
      controlsHideTimeoutMs:
          controlsHideTimeoutMs ?? this.controlsHideTimeoutMs,
      speed: speed ?? this.speed,
      fitMode: fitMode ?? this.fitMode,
    );
  }
}

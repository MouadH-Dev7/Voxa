import 'dart:async';

import '../models/video_track_info.dart';

/// A minimal, synchronous snapshot of the native video engine.
///
/// The player provider turns this into [VideoPlaybackState]. Keeping the
/// boundary as plain data makes it possible to unit-test playback logic with a
/// fake engine and no native plugin.
class VideoEngineSnapshot {
  final bool ready;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final bool playing;
  final bool buffering;
  final bool completed;
  final double rate;
  final double volume;
  final List<VideoAudioTrackInfo> audioTracks;
  final List<VideoSubtitleTrackInfo> subtitleTracks;
  final String? selectedAudioTrackId;
  final String? selectedSubtitleTrackId;
  final int? width;
  final int? height;
  final String? error;

  const VideoEngineSnapshot({
    this.ready = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.playing = false,
    this.buffering = false,
    this.completed = false,
    this.rate = 1.0,
    this.volume = 100.0,
    this.audioTracks = const [],
    this.subtitleTracks = const [],
    this.selectedAudioTrackId,
    this.selectedSubtitleTrackId,
    this.width,
    this.height,
    this.error,
  });

  VideoEngineSnapshot copyWith({
    bool? ready,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    bool? playing,
    bool? buffering,
    bool? completed,
    double? rate,
    double? volume,
    List<VideoAudioTrackInfo>? audioTracks,
    List<VideoSubtitleTrackInfo>? subtitleTracks,
    Object? selectedAudioTrackId = _unset,
    Object? selectedSubtitleTrackId = _unset,
    int? width,
    int? height,
    String? error,
  }) {
    return VideoEngineSnapshot(
      ready: ready ?? this.ready,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      buffered: buffered ?? this.buffered,
      playing: playing ?? this.playing,
      buffering: buffering ?? this.buffering,
      completed: completed ?? this.completed,
      rate: rate ?? this.rate,
      volume: volume ?? this.volume,
      audioTracks: audioTracks ?? this.audioTracks,
      subtitleTracks: subtitleTracks ?? this.subtitleTracks,
      selectedAudioTrackId: identical(selectedAudioTrackId, _unset)
          ? this.selectedAudioTrackId
          : selectedAudioTrackId as String?,
      selectedSubtitleTrackId: identical(selectedSubtitleTrackId, _unset)
          ? this.selectedSubtitleTrackId
          : selectedSubtitleTrackId as String?,
      width: width ?? this.width,
      height: height ?? this.height,
      error: error ?? this.error,
    );
  }

  static const _unset = Object();
}

/// Platform-agnostic boundary around the video playback engine.
///
/// [VideoPlayerEngineImpl] is the production implementation; tests supply a
/// fake. No Flutter/native types leak through this interface except
/// [videoController], which the UI only uses when it is a real controller.
abstract class VideoEngine {
  /// Emits a snapshot whenever the engine state changes.
  Stream<VideoEngineSnapshot> get snapshots;

  /// The latest snapshot (safe to read synchronously).
  VideoEngineSnapshot get snapshot;

  /// The native controller consumed by the video widget.
  /// Returns `null` for fakes, in which case the UI renders a placeholder.
  Object? get videoController;

  /// Opens [uri] and starts playback from [start].
  ///
  /// [uri] is the exact `VideoItem.uri` (`content://...`) resolved by
  /// [VideoSourceResolver]. Implementations must not rewrite it.
  Future<void> open(String uri, {Duration start = Duration.zero});

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Future<void> stop();
  Future<void> dispose();

  /// Sets the player's own output volume (0..100). Never touches Android
  /// ringtone/alarm/notification streams.
  Future<void> setVolume(double volume);

  /// Selects one of the ids exposed in [VideoEngineSnapshot.audioTracks].
  Future<void> selectAudioTrack(String id);

  /// Selects one of the ids exposed in [VideoEngineSnapshot.subtitleTracks],
  /// or `'no'` to disable subtitles.
  Future<void> selectSubtitleTrack(String id);

  /// Loads an external subtitle document supplied by SAF. The original file is
  /// untouched; only decoded text is handed to the engine.
  ///
  /// Returns the id to use with [selectSubtitleTrack].
  Future<String> addExternalSubtitle(String text, {String? title});
}

import 'video_item.dart';
import 'video_track_info.dart';

enum VideoPlayerStatus {
  idle,
  initializing,
  opening,
  playing,
  paused,
  buffering,
  completed,
  error,
}

enum VideoFitMode { contain, cover, fitWidth, fitHeight }

class VideoPlaybackFailure {
  final String userMessage;
  final String? debugMessage;

  const VideoPlaybackFailure(this.userMessage, {this.debugMessage});
}

class VideoPlaybackState {
  final VideoItem? video;
  final VideoPlayerStatus status;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final double volume;
  final double brightness;
  final double speed;
  final bool isFullscreen;
  final bool isOrientationLocked;
  final VideoFitMode fitMode;
  final List<VideoAudioTrackInfo> audioTracks;
  final List<VideoSubtitleTrackInfo> subtitleTracks;
  final String? selectedAudioTrackId;
  final String? selectedSubtitleTrackId;
  final int? width;
  final int? height;
  final VideoPlaybackFailure? failure;

  /// Non-blocking user feedback (e.g. invalid subtitle file).
  final String? notice;

  const VideoPlaybackState({
    this.video,
    this.status = VideoPlayerStatus.idle,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.volume = 100,
    this.brightness = 1.0,
    this.speed = 1.0,
    this.isFullscreen = false,
    this.isOrientationLocked = false,
    this.fitMode = VideoFitMode.contain,
    this.audioTracks = const [],
    this.subtitleTracks = const [],
    this.selectedAudioTrackId,
    this.selectedSubtitleTrackId,
    this.width,
    this.height,
    this.failure,
    this.notice,
  });

  bool get hasVideo => video != null;

  /// Blocking load states only. Buffering keeps controls interactive.
  bool get isLoading =>
      status == VideoPlayerStatus.initializing ||
      status == VideoPlayerStatus.opening;

  /// Non-blocking: shows a small indicator while controls stay usable.
  bool get isBuffering => status == VideoPlayerStatus.buffering;

  bool get isPlaying => status == VideoPlayerStatus.playing;
  bool get isCompleted => status == VideoPlayerStatus.completed;
  bool get hasError => status == VideoPlayerStatus.error;

  double get aspectRatio {
    final w = width ?? video?.width;
    final h = height ?? video?.height;
    if (w == null || h == null || w <= 0 || h <= 0) return 16 / 9;
    return w / h;
  }

  VideoPlaybackState copyWith({
    Object? video = _unset,
    VideoPlayerStatus? status,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    double? volume,
    double? brightness,
    double? speed,
    bool? isFullscreen,
    bool? isOrientationLocked,
    VideoFitMode? fitMode,
    List<VideoAudioTrackInfo>? audioTracks,
    List<VideoSubtitleTrackInfo>? subtitleTracks,
    Object? selectedAudioTrackId = _unset,
    Object? selectedSubtitleTrackId = _unset,
    Object? width = _unset,
    Object? height = _unset,
    Object? failure = _unset,
    Object? notice = _unset,
  }) {
    return VideoPlaybackState(
      video: identical(video, _unset) ? this.video : video as VideoItem?,
      status: status ?? this.status,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      buffered: buffered ?? this.buffered,
      volume: volume ?? this.volume,
      brightness: brightness ?? this.brightness,
      speed: speed ?? this.speed,
      isFullscreen: isFullscreen ?? this.isFullscreen,
      isOrientationLocked: isOrientationLocked ?? this.isOrientationLocked,
      fitMode: fitMode ?? this.fitMode,
      audioTracks: audioTracks ?? this.audioTracks,
      subtitleTracks: subtitleTracks ?? this.subtitleTracks,
      selectedAudioTrackId: identical(selectedAudioTrackId, _unset)
          ? this.selectedAudioTrackId
          : selectedAudioTrackId as String?,
      selectedSubtitleTrackId: identical(selectedSubtitleTrackId, _unset)
          ? this.selectedSubtitleTrackId
          : selectedSubtitleTrackId as String?,
      width: identical(width, _unset) ? this.width : width as int?,
      height: identical(height, _unset) ? this.height : height as int?,
      failure: identical(failure, _unset)
          ? this.failure
          : failure as VideoPlaybackFailure?,
      notice: identical(notice, _unset) ? this.notice : notice as String?,
    );
  }

  static const _unset = Object();
}

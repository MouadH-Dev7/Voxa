import '../models/video_item.dart';

/// Pure Dart helpers for continue-watching selection, episode navigation, and
/// next-episode auto-play countdown state.
class VideoGroupPlayback {
  /// Fraction of duration at which an episode is treated as completed.
  static const double watchedThreshold = 0.92;

  /// Returns `true` if [video] counts as watched either via [watchedUris] or
  /// because its saved resume position is past [watchedThreshold].
  static bool isWatched(
    VideoItem video, {
    required Set<String> watchedUris,
    required Map<String, Duration> resumePositions,
  }) {
    if (watchedUris.contains(video.uri)) return true;
    final resume = resumePositions[video.uri];
    final durationMs = video.durationMs;
    if (resume != null && durationMs != null && durationMs > 0) {
      return (resume.inMilliseconds / durationMs) >= watchedThreshold;
    }
    return false;
  }

  /// Fraction (0..1) watched for a progress bar, or `0` if none.
  static double progressFor(
    VideoItem video, {
    required Set<String> watchedUris,
    required Map<String, Duration> resumePositions,
  }) {
    if (watchedUris.contains(video.uri)) return 1.0;
    final resume = resumePositions[video.uri];
    final durationMs = video.durationMs;
    if (resume == null || durationMs == null || durationMs <= 0) return 0.0;
    return (resume.inMilliseconds / durationMs).clamp(0.0, 1.0);
  }

  /// Counts how many episodes in [orderedEpisodes] have been watched.
  static int watchedCount(
    List<VideoItem> orderedEpisodes, {
    required Set<String> watchedUris,
    required Map<String, Duration> resumePositions,
  }) {
    var count = 0;
    for (final ep in orderedEpisodes) {
      if (isWatched(
        ep,
        watchedUris: watchedUris,
        resumePositions: resumePositions,
      )) {
        count++;
      }
    }
    return count;
  }

  /// Picks the best episode to launch when the user taps "متابعة المشاهدة":
  /// 1. First episode with an in-progress resume position (> 0, not finished).
  /// 2. Otherwise the first unwatched episode.
  /// 3. Otherwise the first episode (replay from start).
  static ({VideoItem video, int index, Duration start})? pickContinueWatching(
    List<VideoItem> orderedEpisodes, {
    required Set<String> watchedUris,
    required Map<String, Duration> resumePositions,
  }) {
    if (orderedEpisodes.isEmpty) return null;

    // 1. Prefer an episode with an active resume position.
    for (var i = 0; i < orderedEpisodes.length; i++) {
      final ep = orderedEpisodes[i];
      if (watchedUris.contains(ep.uri)) continue;
      final resume = resumePositions[ep.uri];
      if (resume != null && resume > Duration.zero) {
        final durationMs = ep.durationMs;
        final finished =
            durationMs != null &&
            durationMs > 0 &&
            (resume.inMilliseconds / durationMs) >= watchedThreshold;
        if (!finished) {
          return (video: ep, index: i, start: resume);
        }
      }
    }

    // 2. First unwatched episode.
    for (var i = 0; i < orderedEpisodes.length; i++) {
      final ep = orderedEpisodes[i];
      if (!isWatched(
        ep,
        watchedUris: watchedUris,
        resumePositions: resumePositions,
      )) {
        return (video: ep, index: i, start: Duration.zero);
      }
    }

    // 3. All watched: restart from episode 1.
    return (video: orderedEpisodes.first, index: 0, start: Duration.zero);
  }

  static int? nextIndex(List<VideoItem> playlist, int currentIndex) {
    if (currentIndex < 0 || currentIndex + 1 >= playlist.length) return null;
    return currentIndex + 1;
  }

  static int? previousIndex(List<VideoItem> playlist, int currentIndex) {
    if (currentIndex <= 0 || currentIndex >= playlist.length) return null;
    return currentIndex - 1;
  }
}

/// Pure countdown state machine for automatic next-episode playback.
class NextEpisodeCountdown {
  static const int defaultSeconds = 5;

  final bool active;
  final bool cancelled;
  final int secondsRemaining;

  const NextEpisodeCountdown({
    this.active = false,
    this.cancelled = false,
    this.secondsRemaining = defaultSeconds,
  });

  /// Starts countdown only when [autoPlayEnabled], [hasNextEpisode], and not
  /// [sleepAtEnd].
  static NextEpisodeCountdown maybeStart({
    required bool autoPlayEnabled,
    required bool hasNextEpisode,
    required bool sleepAtEnd,
    int seconds = defaultSeconds,
  }) {
    if (!autoPlayEnabled || !hasNextEpisode || sleepAtEnd) {
      return const NextEpisodeCountdown();
    }
    return NextEpisodeCountdown(
      active: true,
      cancelled: false,
      secondsRemaining: seconds,
    );
  }

  /// Advances by one second; returns `shouldAdvance = true` when hitting zero.
  ({NextEpisodeCountdown state, bool shouldAdvance}) tick() {
    if (!active || cancelled) return (state: this, shouldAdvance: false);
    final next = secondsRemaining - 1;
    if (next <= 0) {
      return (state: const NextEpisodeCountdown(), shouldAdvance: true);
    }
    return (
      state: NextEpisodeCountdown(
        active: true,
        cancelled: false,
        secondsRemaining: next,
      ),
      shouldAdvance: false,
    );
  }

  NextEpisodeCountdown cancel() => const NextEpisodeCountdown(cancelled: true);
}

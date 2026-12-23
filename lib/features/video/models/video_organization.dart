import 'video_classification.dart';
import 'video_item.dart';

class VideoEpisode {
  final VideoItem video;
  final VideoClassification classification;

  const VideoEpisode({required this.video, required this.classification});

  int? get seasonNumber => classification.seasonNumber;
  int? get episodeNumber => classification.episodeNumber;
}

class VideoSeason {
  final int? seasonNumber;
  final List<VideoEpisode> episodes;

  const VideoSeason({required this.seasonNumber, required this.episodes});

  String get displayTitle {
    if (seasonNumber == null) return 'حلقات غير مرقمة';
    if (seasonNumber == 0) return 'الحلقات الخاصة';
    return 'الموسم $seasonNumber';
  }

  int get episodeCount => episodes.length;

  Duration? get totalDuration {
    var total = Duration.zero;
    var known = false;
    for (final episode in episodes) {
      final duration = episode.video.duration;
      if (duration == null) continue;
      known = true;
      total += duration;
    }
    return known ? total : null;
  }

  /// Episode numbers that appear more than once; the files are all kept.
  Set<int> get duplicateEpisodeNumbers {
    final seen = <int>{};
    final duplicates = <int>{};
    for (final episode in episodes) {
      final number = episode.episodeNumber;
      if (number == null) continue;
      if (!seen.add(number)) duplicates.add(number);
    }
    return duplicates;
  }
}

class VideoSeries {
  final String id;
  final String title;
  final String normalizedTitle;
  final List<VideoSeason> seasons;

  const VideoSeries({
    required this.id,
    required this.title,
    required this.normalizedTitle,
    required this.seasons,
  });

  int get episodeCount =>
      seasons.fold(0, (sum, season) => sum + season.episodeCount);

  int get seasonCount => seasons.where((s) => s.seasonNumber != null).length;

  Duration? get totalDuration {
    var total = Duration.zero;
    var known = false;
    for (final season in seasons) {
      final duration = season.totalDuration;
      if (duration == null) continue;
      known = true;
      total += duration;
    }
    return known ? total : null;
  }

  VideoItem? get coverVideo {
    for (final season in seasons) {
      for (final episode in season.episodes) {
        return episode.video;
      }
    }
    return null;
  }

  VideoSeason? season(int? number) {
    for (final season in seasons) {
      if (season.seasonNumber == number) return season;
    }
    return null;
  }
}

class VideoMovie {
  final VideoItem video;
  final VideoClassification classification;

  const VideoMovie({required this.video, required this.classification});
}

class VideoUnclassifiedItem {
  final VideoItem video;
  final VideoClassification classification;

  const VideoUnclassifiedItem({
    required this.video,
    required this.classification,
  });
}

class VideoOrganizationResult {
  final List<VideoSeries> series;
  final List<VideoMovie> movies;
  final List<VideoUnclassifiedItem> unclassified;
  final Map<String, VideoClassification> byVideoId;

  const VideoOrganizationResult({
    required this.series,
    required this.movies,
    required this.unclassified,
    required this.byVideoId,
  });

  static const empty = VideoOrganizationResult(
    series: [],
    movies: [],
    unclassified: [],
    byVideoId: {},
  );

  int get episodeCount =>
      series.fold(0, (sum, item) => sum + item.episodeCount);

  int get movieCount => movies.length;
  int get seriesCount => series.length;
  int get unclassifiedCount => unclassified.length;

  VideoClassification? classificationFor(String videoId) => byVideoId[videoId];

  VideoSeries? seriesById(String id) {
    for (final item in series) {
      if (item.id == id) return item;
    }
    return null;
  }
}

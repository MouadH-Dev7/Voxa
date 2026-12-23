import '../models/video_classification.dart';
import '../models/video_item.dart';
import '../models/video_organization.dart';
import '../models/video_organization_override.dart';
import 'video_classification_service.dart';
import 'video_name_normalizer.dart';

/// Pure organizer: turns a flat video list plus user overrides into movies,
/// series/seasons/episodes, and unclassified items.
class VideoOrganizationService {
  final VideoClassificationService classifier;

  const VideoOrganizationService({
    this.classifier = const VideoClassificationService(),
  });

  VideoOrganizationResult organize(
    List<VideoItem> videos,
    Map<String, VideoOrganizationOverride> overrides,
  ) {
    final videoById = {for (final video in videos) video.id: video};
    final byVideoId = <String, VideoClassification>{};
    final seriesBuckets = <String, List<VideoClassification>>{};
    final movies = <VideoMovie>[];
    final unclassified = <VideoUnclassifiedItem>[];

    for (final video in videos) {
      final override = overrides[video.id];
      final classification = override == null
          ? classifier.classify(video)
          : _fromOverride(video, override);
      byVideoId[video.id] = classification;

      switch (classification.type) {
        case VideoClassificationType.seriesEpisode:
          final key =
              classification.normalizedSeriesTitle ??
              VideoNameNormalizer.normalizeForMatch(
                classification.seriesTitle ?? classification.displayTitle,
              );
          if (key.isEmpty) {
            unclassified.add(
              VideoUnclassifiedItem(
                video: video,
                classification: classification,
              ),
            );
          } else {
            seriesBuckets.putIfAbsent(key, () => []).add(classification);
          }
        case VideoClassificationType.movie:
          movies.add(VideoMovie(video: video, classification: classification));
        case VideoClassificationType.unclassified:
          unclassified.add(
            VideoUnclassifiedItem(video: video, classification: classification),
          );
      }
    }

    final series = <VideoSeries>[];
    seriesBuckets.forEach((normalizedTitle, episodes) {
      final bySeason = <int?, List<VideoEpisode>>{};
      for (final classification in episodes) {
        final video = videoById[classification.videoId];
        if (video == null) continue;
        bySeason
            .putIfAbsent(classification.seasonNumber, () => [])
            .add(VideoEpisode(video: video, classification: classification));
      }
      final seasons =
          bySeason.entries
              .map(
                (entry) => VideoSeason(
                  seasonNumber: entry.key,
                  episodes: _sortEpisodes(entry.value),
                ),
              )
              .toList(growable: false)
            ..sort(_compareSeasons);
      if (seasons.isEmpty) return;
      final title = _mostCommonTitle(episodes);
      series.add(
        VideoSeries(
          id: 'series:$normalizedTitle',
          title: title,
          normalizedTitle: normalizedTitle,
          seasons: seasons,
        ),
      );
    });
    series.sort((a, b) => a.title.compareTo(b.title));
    movies.sort(
      (a, b) => a.video.effectiveTitle.toLowerCase().compareTo(
        b.video.effectiveTitle.toLowerCase(),
      ),
    );
    unclassified.sort(
      (a, b) => (b.video.dateAdded ?? 0).compareTo(a.video.dateAdded ?? 0),
    );

    return VideoOrganizationResult(
      series: series,
      movies: movies,
      unclassified: unclassified,
      byVideoId: byVideoId,
    );
  }

  VideoClassification _fromOverride(
    VideoItem video,
    VideoOrganizationOverride override,
  ) {
    final fallback = video.effectiveTitle;
    final title = (override.title ?? '').trim();
    switch (override.type) {
      case VideoClassificationType.movie:
        final display = title.isEmpty ? fallback : title;
        final normalized = VideoNameNormalizer.normalizeForMatch(display);
        return VideoClassification(
          videoId: video.id,
          type: VideoClassificationType.movie,
          confidence: 1,
          normalizedTitle: normalized,
          displayTitle: display,
          releaseYear: override.releaseYear,
          evidence: const ['تصنيف يدوي من المستخدم.'],
          source: VideoClassificationSource.manual,
          algorithmVersion: VideoClassificationService.algorithmVersion,
        );
      case VideoClassificationType.seriesEpisode:
        final series = (override.seriesTitle ?? '').trim();
        final display = series.isEmpty
            ? (title.isEmpty ? fallback : title)
            : series;
        final normalized = VideoNameNormalizer.normalizeForMatch(display);
        return VideoClassification(
          videoId: video.id,
          type: VideoClassificationType.seriesEpisode,
          confidence: 1,
          normalizedTitle: normalized,
          displayTitle: display,
          seriesTitle: display,
          normalizedSeriesTitle: normalized,
          seasonNumber: override.seasonNumber,
          episodeNumber: override.episodeNumber,
          episodeTitle: override.episodeTitle,
          evidence: const ['تصنيف يدوي من المستخدم.'],
          source: VideoClassificationSource.manual,
          algorithmVersion: VideoClassificationService.algorithmVersion,
        );
      case VideoClassificationType.unclassified:
        final display = title.isEmpty ? fallback : title;
        final normalized = VideoNameNormalizer.normalizeForMatch(display);
        return VideoClassification(
          videoId: video.id,
          type: VideoClassificationType.unclassified,
          confidence: 1,
          normalizedTitle: normalized,
          displayTitle: display,
          evidence: const ['أُعيد إلى غير مصنف يدويًا.'],
          source: VideoClassificationSource.manual,
          algorithmVersion: VideoClassificationService.algorithmVersion,
        );
    }
  }

  static List<VideoEpisode> _sortEpisodes(List<VideoEpisode> episodes) {
    final sorted = [...episodes];
    sorted.sort((a, b) {
      final aNumber = a.episodeNumber;
      final bNumber = b.episodeNumber;
      if (aNumber == null && bNumber != null) return 1;
      if (aNumber != null && bNumber == null) return -1;
      if (aNumber != null && bNumber != null) {
        final byNumber = aNumber.compareTo(bNumber);
        if (byNumber != 0) return byNumber;
      }
      final byTitle = a.video.effectiveTitle.compareTo(b.video.effectiveTitle);
      if (byTitle != 0) return byTitle;
      return a.video.id.compareTo(b.video.id);
    });
    return sorted;
  }

  static int _compareSeasons(VideoSeason a, VideoSeason b) {
    if (a.seasonNumber == null && b.seasonNumber != null) return 1;
    if (a.seasonNumber != null && b.seasonNumber == null) return -1;
    if (a.seasonNumber != null && b.seasonNumber != null) {
      return a.seasonNumber!.compareTo(b.seasonNumber!);
    }
    return 0;
  }

  static String _mostCommonTitle(List<VideoClassification> episodes) {
    final counts = <String, int>{};
    final display = <String, String>{};
    for (final episode in episodes) {
      final title = (episode.seriesTitle ?? episode.displayTitle).trim();
      if (title.isEmpty) continue;
      final key = episode.normalizedSeriesTitle ?? title.toLowerCase();
      counts[key] = (counts[key] ?? 0) + 1;
      display.putIfAbsent(key, () => title);
    }
    if (counts.isEmpty) return 'مسلسل';
    final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
    return display[best.key] ?? best.key;
  }
}

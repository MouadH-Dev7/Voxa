import 'video_item.dart';

/// Optional metadata from Voxa's persisted import history used strictly as a
/// tie-breaker during automatic grouping.
class VideoGroupMeta {
  final String? author;
  final String? videoId;
  final String? originalTitle;

  const VideoGroupMeta({this.author, this.videoId, this.originalTitle});
}

/// Result of cleaning and parsing a single video's title.
class ParsedVideoTitle {
  final String videoId;
  final String rawTitle;
  final String cleanedDisplay;
  final String normalizedTitle;
  final String seriesKey;
  final String displayName;
  final int? season;
  final int? episode;
  final String? episodeTitle;
  final bool isExtra;
  final double confidence;
  final List<String> reasons;
  final List<String> tokens;

  const ParsedVideoTitle({
    required this.videoId,
    required this.rawTitle,
    required this.cleanedDisplay,
    required this.normalizedTitle,
    required this.seriesKey,
    required this.displayName,
    this.season,
    this.episode,
    this.episodeTitle,
    this.isExtra = false,
    this.confidence = 0,
    this.reasons = const [],
    this.tokens = const [],
  });

  bool get hasEpisodeMarker => episode != null;
  bool get hasSeasonMarker => season != null;
}

/// One logical episode (or item) inside a group season. Multiple files sharing
/// the same series+season+episode are grouped together as [variants].
class VideoGroupEntry {
  final int? seasonNumber;
  final int? episodeNumber;
  final String? episodeTitle;
  final bool isExtra;
  final List<VideoItem> variants;

  const VideoGroupEntry({
    required this.seasonNumber,
    required this.episodeNumber,
    required this.variants,
    this.episodeTitle,
    this.isExtra = false,
  });

  VideoItem get primaryVideo => variants.first;

  bool get hasMultipleCopies => variants.length > 1;

  int get totalSizeBytes =>
      variants.fold(0, (sum, item) => sum + (item.sizeBytes ?? 0));

  String get displayLabel {
    if (isExtra) return primaryVideo.effectiveTitle;
    if (episodeNumber != null) return 'الحلقة $episodeNumber';
    return primaryVideo.effectiveTitle;
  }

  String get subtitle {
    if (isExtra) return '';
    if (episodeNumber == null) return '';
    final explicit = (episodeTitle ?? '').trim();
    if (explicit.isNotEmpty) return explicit;
    return primaryVideo.effectiveTitle;
  }
}

/// One season bucket inside a [VideoGroup].
///
/// [seasonNumber] is `null` for episodes without a season ("بدون موسم"),
/// `0` for specials ("الحلقات الخاصة"), or `1+` for numbered seasons.
/// [isExtras] is `true` for trailers/teasers/season-only clips ("إضافات").
class VideoGroupSeason {
  final int? seasonNumber;
  final bool isExtras;
  final List<VideoGroupEntry> entries;

  const VideoGroupSeason({
    required this.seasonNumber,
    required this.entries,
    this.isExtras = false,
  });

  String get displayTitle {
    if (isExtras) return 'إضافات';
    if (seasonNumber == null) return 'بدون موسم';
    if (seasonNumber == 0) return 'الحلقات الخاصة';
    return 'الموسم $seasonNumber';
  }

  int get videoCount =>
      entries.fold(0, (sum, entry) => sum + entry.variants.length);

  int get totalSizeBytes =>
      entries.fold(0, (sum, entry) => sum + entry.totalSizeBytes);
}

/// A smart automatic (or manually overridden) group of related videos.
class VideoGroup {
  final String id;
  final String seriesKey;
  final String displayName;
  final List<VideoGroupSeason> seasons;
  final bool isManual;

  const VideoGroup({
    required this.id,
    required this.seriesKey,
    required this.displayName,
    required this.seasons,
    this.isManual = false,
  });

  /// All distinct playable videos in canonical watching order (primary copy
  /// first for duplicates, followed by extras).
  List<VideoItem> get orderedVideos {
    final out = <VideoItem>[];
    for (final season in seasons) {
      if (season.isExtras) continue;
      for (final entry in season.entries) {
        out.addAll(entry.variants);
      }
    }
    for (final season in seasons) {
      if (!season.isExtras) continue;
      for (final entry in season.entries) {
        out.addAll(entry.variants);
      }
    }
    return out;
  }

  /// Ordered primary episode list used for next-episode auto-play &
  /// continue-watching (skips duplicate copies of the same episode and extras).
  List<VideoItem> get orderedPrimaryEpisodes {
    final out = <VideoItem>[];
    for (final season in seasons) {
      if (season.isExtras) continue;
      for (final entry in season.entries) {
        out.add(entry.primaryVideo);
      }
    }
    if (out.isEmpty) return orderedVideos;
    return out;
  }

  int get episodeCount => seasons
      .where((s) => !s.isExtras)
      .fold(0, (sum, s) => sum + s.entries.length);

  int get videoCount =>
      seasons.fold(0, (sum, season) => sum + season.videoCount);

  int get seasonCount =>
      seasons.where((s) => !s.isExtras && s.seasonNumber != null).length;

  int get totalSizeBytes =>
      seasons.fold(0, (sum, season) => sum + season.totalSizeBytes);

  int get latestDateAdded {
    var latest = 0;
    for (final season in seasons) {
      for (final entry in season.entries) {
        for (final v in entry.variants) {
          final d = v.dateAdded ?? 0;
          if (d > latest) latest = d;
        }
      }
    }
    return latest;
  }

  Duration? get totalDuration {
    var total = Duration.zero;
    var known = false;
    for (final season in seasons) {
      for (final entry in season.entries) {
        for (final v in entry.variants) {
          final d = v.duration;
          if (d == null) continue;
          known = true;
          total += d;
        }
      }
    }
    return known ? total : null;
  }

  VideoItem? get coverVideo {
    final primary = orderedPrimaryEpisodes;
    if (primary.isNotEmpty) return primary.first;
    final all = orderedVideos;
    return all.isNotEmpty ? all.first : null;
  }

  /// Up to 4 distinct videos for a 2x2 collage cover.
  List<VideoItem> get collageVideos {
    final primary = orderedPrimaryEpisodes;
    if (primary.length >= 4) return primary.take(4).toList(growable: false);
    final all = orderedVideos;
    if (all.length >= 4) return all.take(4).toList(growable: false);
    return primary.isNotEmpty ? [primary.first] : all.take(1).toList();
  }

  /// Formats the summary line: e.g. `"5 حلقات • 2 مواسم"` or `"3 فيديوهات"`.
  String get countsLabel {
    final ep = episodeCount;
    final sc = seasonCount;
    if (sc > 0 && ep > 0) {
      final epLabel = ep == 1 ? 'حلقة واحدة' : '$ep حلقات';
      final scLabel = sc == 1 ? 'موسم واحد' : '$sc مواسم';
      return '$epLabel • $scLabel';
    }
    final count = videoCount;
    if (count == 1) return 'فيديو واحد';
    if (count == 2) return 'فيديوهان';
    return '$count فيديوهات';
  }
}

/// Persisted manual overrides for the smart grouping engine.
///
/// Users never need these for normal browsing; they serve as an escape hatch
/// and always win over automatic grouping.
class VideoGroupOverrides {
  static const String ungroupedSentinel = '__ungrouped__';

  /// Maps `videoId` -> target group name (or [ungroupedSentinel]).
  final Map<String, String> videoMoves;

  /// Maps `groupId` -> custom display name.
  final Map<String, String> groupRenames;

  /// Maps `sourceGroupId` -> `targetGroupId`.
  final Map<String, String> groupMerges;

  const VideoGroupOverrides({
    this.videoMoves = const {},
    this.groupRenames = const {},
    this.groupMerges = const {},
  });

  static const empty = VideoGroupOverrides();

  bool get isEmpty =>
      videoMoves.isEmpty && groupRenames.isEmpty && groupMerges.isEmpty;

  VideoGroupOverrides copyWith({
    Map<String, String>? videoMoves,
    Map<String, String>? groupRenames,
    Map<String, String>? groupMerges,
  }) {
    return VideoGroupOverrides(
      videoMoves: videoMoves ?? this.videoMoves,
      groupRenames: groupRenames ?? this.groupRenames,
      groupMerges: groupMerges ?? this.groupMerges,
    );
  }

  Map<String, dynamic> toMap() => {
    'videoMoves': videoMoves,
    'groupRenames': groupRenames,
    'groupMerges': groupMerges,
  };

  factory VideoGroupOverrides.fromMap(Map<String, dynamic> map) {
    Map<String, String> readStringMap(Object? raw) {
      if (raw is! Map) return const {};
      final out = <String, String>{};
      raw.forEach((k, v) {
        final key = k?.toString().trim() ?? '';
        final value = v?.toString().trim() ?? '';
        if (key.isNotEmpty && value.isNotEmpty) {
          out[key] = value;
        }
      });
      return out;
    }

    return VideoGroupOverrides(
      videoMoves: readStringMap(map['videoMoves']),
      groupRenames: readStringMap(map['groupRenames']),
      groupMerges: readStringMap(map['groupMerges']),
    );
  }
}

/// Complete output of one smart grouping pass.
class VideoGroupingResult {
  final List<VideoGroup> groups;
  final List<VideoItem> ungrouped;
  final Map<String, ParsedVideoTitle> byVideoId;
  final int elapsedMs;

  const VideoGroupingResult({
    required this.groups,
    required this.ungrouped,
    required this.byVideoId,
    this.elapsedMs = 0,
  });

  static const empty = VideoGroupingResult(
    groups: [],
    ungrouped: [],
    byVideoId: {},
  );

  int get totalVideos =>
      ungrouped.length + groups.fold(0, (sum, g) => sum + g.videoCount);

  VideoGroup? groupById(String id) {
    for (final g in groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  VideoGroup? groupContainingVideo(String videoId) {
    for (final g in groups) {
      for (final s in g.seasons) {
        for (final e in s.entries) {
          for (final v in e.variants) {
            if (v.id == videoId) return g;
          }
        }
      }
    }
    return null;
  }

  /// Redacted diagnostic line (no titles, IDs, or paths).
  String get diagnosticLine =>
      'DIAG video_grouping ms=$elapsedMs videos=$totalVideos '
      'groups=${groups.length} ungrouped=${ungrouped.length}';
}

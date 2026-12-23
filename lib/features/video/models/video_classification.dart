enum VideoClassificationType {
  movie('movie'),
  seriesEpisode('series_episode'),
  unclassified('unclassified');

  final String wireName;
  const VideoClassificationType(this.wireName);

  static VideoClassificationType fromWire(Object? raw) {
    for (final value in values) {
      if (value.wireName == raw || value.name == raw) return value;
    }
    return VideoClassificationType.unclassified;
  }
}

enum VideoClassificationSource {
  automatic('automatic'),
  manual('manual');

  final String wireName;
  const VideoClassificationSource(this.wireName);

  static VideoClassificationSource fromWire(Object? raw) {
    return raw == manual.wireName
        ? VideoClassificationSource.manual
        : VideoClassificationSource.automatic;
  }
}

/// Result of classifying one video, with the evidence behind it.
class VideoClassification {
  final String videoId;
  final VideoClassificationType type;
  final double confidence;
  final String normalizedTitle;
  final String displayTitle;
  final String? seriesTitle;
  final String? normalizedSeriesTitle;
  final int? seasonNumber;
  final int? episodeNumber;
  final String? episodeTitle;
  final int? releaseYear;
  final List<String> evidence;
  final VideoClassificationSource source;
  final int algorithmVersion;

  const VideoClassification({
    required this.videoId,
    required this.type,
    required this.confidence,
    required this.normalizedTitle,
    required this.displayTitle,
    this.seriesTitle,
    this.normalizedSeriesTitle,
    this.seasonNumber,
    this.episodeNumber,
    this.episodeTitle,
    this.releaseYear,
    this.evidence = const [],
    this.source = VideoClassificationSource.automatic,
    this.algorithmVersion = 1,
  });

  bool get isMovie => type == VideoClassificationType.movie;
  bool get isEpisode => type == VideoClassificationType.seriesEpisode;
  bool get isUnclassified => type == VideoClassificationType.unclassified;

  Map<String, dynamic> toMap() => {
    'videoId': videoId,
    'type': type.wireName,
    'confidence': confidence,
    'normalizedTitle': normalizedTitle,
    'displayTitle': displayTitle,
    if (seriesTitle != null) 'seriesTitle': seriesTitle,
    if (normalizedSeriesTitle != null)
      'normalizedSeriesTitle': normalizedSeriesTitle,
    if (seasonNumber != null) 'seasonNumber': seasonNumber,
    if (episodeNumber != null) 'episodeNumber': episodeNumber,
    if (episodeTitle != null) 'episodeTitle': episodeTitle,
    if (releaseYear != null) 'releaseYear': releaseYear,
    'evidence': evidence,
    'source': source.wireName,
    'algorithmVersion': algorithmVersion,
  };

  factory VideoClassification.fromMap(Map<String, dynamic> map) {
    int? asInt(Object? value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse('$value');
    }

    final rawEvidence = map['evidence'];
    return VideoClassification(
      videoId: (map['videoId'] ?? '').toString(),
      type: VideoClassificationType.fromWire(map['type']),
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0,
      normalizedTitle: (map['normalizedTitle'] ?? '').toString(),
      displayTitle: (map['displayTitle'] ?? '').toString(),
      seriesTitle: map['seriesTitle'] as String?,
      normalizedSeriesTitle: map['normalizedSeriesTitle'] as String?,
      seasonNumber: asInt(map['seasonNumber']),
      episodeNumber: asInt(map['episodeNumber']),
      episodeTitle: map['episodeTitle'] as String?,
      releaseYear: asInt(map['releaseYear']),
      evidence: rawEvidence is List
          ? rawEvidence.map((e) => e.toString()).toList(growable: false)
          : const [],
      source: VideoClassificationSource.fromWire(map['source']),
      algorithmVersion: asInt(map['algorithmVersion']) ?? 1,
    );
  }
}

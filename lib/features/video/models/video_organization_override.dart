import 'video_classification.dart';

/// A user correction that always wins over automatic classification.
class VideoOrganizationOverride {
  final String videoId;
  final VideoClassificationType type;
  final String? title;
  final String? seriesTitle;
  final int? seasonNumber;
  final int? episodeNumber;
  final String? episodeTitle;
  final int? releaseYear;
  final int updatedAt;

  const VideoOrganizationOverride({
    required this.videoId,
    required this.type,
    this.title,
    this.seriesTitle,
    this.seasonNumber,
    this.episodeNumber,
    this.episodeTitle,
    this.releaseYear,
    this.updatedAt = 0,
  });

  Map<String, dynamic> toMap() => {
    'videoId': videoId,
    'type': type.wireName,
    if (title != null) 'title': title,
    if (seriesTitle != null) 'seriesTitle': seriesTitle,
    if (seasonNumber != null) 'seasonNumber': seasonNumber,
    if (episodeNumber != null) 'episodeNumber': episodeNumber,
    if (episodeTitle != null) 'episodeTitle': episodeTitle,
    if (releaseYear != null) 'releaseYear': releaseYear,
    'updatedAt': updatedAt,
  };

  factory VideoOrganizationOverride.fromMap(Map<String, dynamic> map) {
    int? asInt(Object? value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse('$value');
    }

    return VideoOrganizationOverride(
      videoId: (map['videoId'] ?? '').toString(),
      type: VideoClassificationType.fromWire(map['type']),
      title: map['title'] as String?,
      seriesTitle: map['seriesTitle'] as String?,
      seasonNumber: asInt(map['seasonNumber']),
      episodeNumber: asInt(map['episodeNumber']),
      episodeTitle: map['episodeTitle'] as String?,
      releaseYear: asInt(map['releaseYear']),
      updatedAt: asInt(map['updatedAt']) ?? 0,
    );
  }
}

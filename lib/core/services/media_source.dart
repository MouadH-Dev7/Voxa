import 'import_failure.dart';

/// Classification of media inputs supported by Voxa's import pipeline.
enum MediaSourceType {
  youtubeLink('youtube_link', 'YouTube'),
  directMediaUrl('direct_media_url', 'رابط مباشر'),
  localMediaFile('local_media_file', 'ملف محلي'),
  authorizedMediaProvider('authorized_media_provider', 'مصدر معتمد'),
  unknown('unknown', 'غير معروف');

  final String wireName;
  final String displayLabel;
  const MediaSourceType(this.wireName, this.displayLabel);

  static MediaSourceType fromWireName(String? value) {
    for (final type in values) {
      if (type.wireName == value || type.name == value) return type;
    }
    return MediaSourceType.unknown;
  }
}

/// Download/output container formats offered by the format selector.
enum MediaFormatId {
  mp4('MP4'),
  mp3('MP3'),
  m4a('M4A'),
  webm('WebM'),
  original('Original');

  final String displayLabel;
  const MediaFormatId(this.displayLabel);

  static MediaFormatId fromString(String? value) {
    for (final format in values) {
      if (format.name == value) return format;
    }
    return MediaFormatId.original;
  }
}

/// Kind of tracks contained in a format option.
enum MediaTrackKind {
  audio('صوت'),
  video('فيديو'),
  audioAndVideo('فيديو وصوت');

  final String displayLabel;
  const MediaTrackKind(this.displayLabel);

  static MediaTrackKind fromString(String? value) {
    for (final kind in values) {
      if (kind.name == value) return kind;
    }
    return MediaTrackKind.audio;
  }
}

/// One selectable (or explicitly disabled) format option for a resolved source.
class MediaFormatOption {
  final MediaFormatId id;
  final String label;
  final String extension;
  final MediaTrackKind mediaKind;
  final String? qualityLabel;
  final int? bitrateBps;
  final int? estimatedBytes;
  final bool requiresConversion;
  final bool isSupported;
  final String? unavailableReason;
  final String? downloadUrl;
  final String? mimeType;
  final Map<String, String> headers;

  /// True for DASH video-only streams that must be muxed with a separate
  /// audio-only stream before they can be played.
  final bool needsMux;

  /// True when a video-only stream uses a codec/container the native Android
  /// muxer cannot reliably combine with AAC audio (e.g. VP9/AV1 WebM).
  final bool unsupportedForMux;

  /// Audio stream paired with a [needsMux] video option (M4A/AAC preferred).
  final String? muxAudioUrl;
  final Map<String, String> muxAudioHeaders;
  final int? muxAudioEstimatedBytes;

  /// Short codec name (H.264, HEVC, VP9, AV1, AAC, Opus) when known.
  final String? codec;

  const MediaFormatOption({
    required this.id,
    required this.label,
    required this.extension,
    required this.mediaKind,
    this.qualityLabel,
    this.bitrateBps,
    this.estimatedBytes,
    this.requiresConversion = false,
    this.isSupported = true,
    this.unavailableReason,
    this.downloadUrl,
    this.mimeType,
    this.headers = const {},
    this.needsMux = false,
    this.unsupportedForMux = false,
    this.muxAudioUrl,
    this.muxAudioHeaders = const {},
    this.muxAudioEstimatedBytes,
    this.codec,
  });

  Map<String, dynamic> toMap() => {
    'id': id.name,
    'label': label,
    'extension': extension,
    'mediaKind': mediaKind.name,
    'qualityLabel': qualityLabel,
    'bitrateBps': bitrateBps,
    'estimatedBytes': estimatedBytes,
    'requiresConversion': requiresConversion,
    'isSupported': isSupported,
    'unavailableReason': unavailableReason,
    'downloadUrl': downloadUrl,
    'mimeType': mimeType,
    if (headers.isNotEmpty) 'headers': headers,
    if (needsMux) 'needsMux': needsMux,
    if (unsupportedForMux) 'unsupportedForMux': unsupportedForMux,
    if ((muxAudioUrl ?? '').isNotEmpty) 'muxAudioUrl': muxAudioUrl,
    if (muxAudioHeaders.isNotEmpty) 'muxAudioHeaders': muxAudioHeaders,
    if (muxAudioEstimatedBytes != null)
      'muxAudioEstimatedBytes': muxAudioEstimatedBytes,
    if ((codec ?? '').isNotEmpty) 'codec': codec,
  };

  factory MediaFormatOption.fromMap(Map<String, dynamic> map) {
    final rawHeaders = map['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (k != null && v != null) {
          headers[k.toString()] = v.toString();
        }
      });
    }
    final rawMuxHeaders = map['muxAudioHeaders'];
    final muxHeaders = <String, String>{};
    if (rawMuxHeaders is Map) {
      rawMuxHeaders.forEach((k, v) {
        if (k != null && v != null) {
          muxHeaders[k.toString()] = v.toString();
        }
      });
    }
    return MediaFormatOption(
      id: MediaFormatId.fromString(map['id'] as String?),
      label: (map['label'] ?? 'Original').toString(),
      extension: (map['extension'] ?? 'm4a').toString(),
      mediaKind: MediaTrackKind.fromString(map['mediaKind'] as String?),
      qualityLabel: map['qualityLabel'] as String?,
      bitrateBps: (map['bitrateBps'] as num?)?.toInt(),
      estimatedBytes: (map['estimatedBytes'] as num?)?.toInt(),
      requiresConversion: (map['requiresConversion'] as bool?) ?? false,
      isSupported: (map['isSupported'] as bool?) ?? true,
      unavailableReason: map['unavailableReason'] as String?,
      downloadUrl: map['downloadUrl'] as String?,
      mimeType: map['mimeType'] as String?,
      headers: headers,
      needsMux: (map['needsMux'] as bool?) ?? false,
      unsupportedForMux: (map['unsupportedForMux'] as bool?) ?? false,
      muxAudioUrl: map['muxAudioUrl'] as String?,
      muxAudioHeaders: muxHeaders,
      muxAudioEstimatedBytes: (map['muxAudioEstimatedBytes'] as num?)?.toInt(),
      codec: map['codec'] as String?,
    );
  }
}

/// Result of inspecting an input before any download or conversion begins.
class ResolvedMediaSource {
  final MediaSourceType type;
  final String rawInput;
  final String normalizedUrl;
  final String? videoId;
  final String title;
  final String? author;
  final Duration? duration;
  final String? thumbnailUrl;
  final String? mimeType;
  final String? originalExtension;
  final int? contentLength;
  final bool supportsRange;
  final bool isDownloadable;
  final String? availabilityReason;
  final String? metadataWarning;
  final ImportFailure? resolutionFailure;
  final String? externalOpenUrl;
  final String? providerName;
  final List<MediaFormatOption> formatOptions;

  /// Raw extra formats shown only under "More formats" in the picker.
  final List<MediaFormatOption> moreFormatOptions;

  const ResolvedMediaSource({
    required this.type,
    required this.rawInput,
    required this.normalizedUrl,
    this.videoId,
    required this.title,
    this.author,
    this.duration,
    this.thumbnailUrl,
    this.mimeType,
    this.originalExtension,
    this.contentLength,
    this.supportsRange = false,
    required this.isDownloadable,
    this.availabilityReason,
    this.metadataWarning,
    this.resolutionFailure,
    this.externalOpenUrl,
    this.providerName,
    this.formatOptions = const [],
    this.moreFormatOptions = const [],
  });

  List<MediaFormatOption> get supportedFormats =>
      formatOptions.where((f) => f.isSupported).toList(growable: false);

  List<MediaFormatOption> get audioFormats => formatOptions
      .where((f) => f.mediaKind == MediaTrackKind.audio)
      .toList(growable: false);

  List<MediaFormatOption> get videoFormats => formatOptions
      .where((f) => f.mediaKind != MediaTrackKind.audio)
      .toList(growable: false);

  MediaFormatOption? get defaultFormat {
    for (final f in formatOptions) {
      if (f.isSupported) return f;
    }
    return null;
  }

  String get sourceDisplayName {
    if ((providerName ?? '').trim().isNotEmpty) return providerName!.trim();
    return type.displayLabel;
  }

  String get dedupeKey {
    if (type == MediaSourceType.youtubeLink && videoId != null) {
      return 'yt:$videoId';
    }
    return '${type.wireName}:$normalizedUrl';
  }
}

/// Result of the YouTube format builder: a short recommended list plus the
/// raw pool shown under "More formats".
class YouTubeFormatSections {
  final List<MediaFormatOption> recommended;
  final List<MediaFormatOption> more;

  const YouTubeFormatSections({required this.recommended, required this.more});
}

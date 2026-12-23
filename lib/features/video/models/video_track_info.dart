/// Engine-neutral description of an audio/subtitle track.
///
/// The player UI and tests never import `media_kit` types; the production
/// [VideoEngine] adapter maps its native tracks into these values.
class VideoAudioTrackInfo {
  final String id;
  final String? title;
  final String? language;
  final String? codec;
  final int? channels;
  final bool isExternal;

  const VideoAudioTrackInfo({
    required this.id,
    this.title,
    this.language,
    this.codec,
    this.channels,
    this.isExternal = false,
  });

  String get displayLabel {
    final name = title?.trim() ?? '';
    if (name.isNotEmpty && name != 'auto' && name != 'no') return name;
    final lang = language?.trim() ?? '';
    if (lang.isNotEmpty && lang != 'auto' && lang != 'no') return lang;
    if (isExternal) return 'صوت خارجي';
    if (id == 'no') return 'بدون صوت';
    if (id == 'auto') return 'تلقائي';
    return 'مسار صوتي';
  }

  String get detailLabel {
    final parts = <String>[];
    final lang = language?.trim() ?? '';
    final codecName = codec?.trim() ?? '';
    if (lang.isNotEmpty) parts.add(lang);
    if (codecName.isNotEmpty) parts.add(codecName);
    if (channels != null && channels! > 0) parts.add('$channels قناة');
    return parts.join(' • ');
  }

  @override
  String toString() => 'VideoAudioTrackInfo($id, $displayLabel)';
}

/// Engine-neutral description of an embedded or external subtitle track.
class VideoSubtitleTrackInfo {
  final String id;
  final String? title;
  final String? language;
  final bool isExternal;

  const VideoSubtitleTrackInfo({
    required this.id,
    this.title,
    this.language,
    this.isExternal = false,
  });

  bool get isOff => id == 'no';

  String get displayLabel {
    final name = title?.trim() ?? '';
    if (name.isNotEmpty && name != 'auto' && name != 'no') return name;
    final lang = language?.trim() ?? '';
    if (lang.isNotEmpty && lang != 'auto' && lang != 'no') return lang;
    if (isExternal) return 'ترجمة خارجية';
    if (isOff) return 'إيقاف الترجمة';
    if (id == 'auto') return 'تلقائي';
    return 'ترجمة مدمجة';
  }

  @override
  String toString() => 'VideoSubtitleTrackInfo($id, $displayLabel)';
}

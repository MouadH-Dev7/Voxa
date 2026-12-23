import '../models/video_classification.dart';
import '../models/video_item.dart';
import 'video_filename_parser.dart';
import 'video_name_normalizer.dart';

/// Deterministic, offline classifier for one video.
///
/// Thresholds are explicit constants so confidence behavior is testable and
/// never tuned by scattered magic numbers.
class VideoClassificationService {
  static const int algorithmVersion = 1;
  static const double seriesAutoThreshold = 0.75;
  static const double movieAutoThreshold = 0.80;
  static const double suggestionFloor = 0.50;

  final VideoFilenameParser _parser;

  const VideoClassificationService({VideoFilenameParser? parser})
    : _parser = parser ?? const VideoFilenameParser();

  VideoClassification classify(VideoItem video) {
    final base = video.fileName.isNotEmpty ? video.fileName : video.displayName;
    final parsed = _parser.parse(video);
    final folders = _parser.folderContext(video);

    if (parsed.detected && parsed.episodeNumber != null) {
      return _classifyEpisode(video, parsed, folders);
    }
    return _classifyMovieOrUnknown(video, base, folders);
  }

  VideoClassification _classifyEpisode(
    VideoItem video,
    EpisodeParseResult parsed,
    VideoFolderContext folders,
  ) {
    final evidence = <String>[...parsed.evidence];
    var confidence = parsed.confidenceContribution;

    if (parsed.seasonNumber != null) {
      confidence += 0.12;
      evidence.add('تم التعرف على رقم الموسم.');
    }
    confidence += 0.10;
    evidence.add('تم التعرف على رقم الحلقة.');

    if (parsed.titleCandidate != null) {
      confidence += 0.08;
    }

    final filenameTitle = parsed.titleCandidate;
    final folderTitle = folders.seriesTitle;
    if (folderTitle != null && folderTitle.trim().isNotEmpty) {
      final normalizedFolder = VideoNameNormalizer.normalizeForMatch(
        folderTitle,
      );
      final normalizedFile = filenameTitle == null
          ? ''
          : VideoNameNormalizer.normalizeForMatch(filenameTitle);
      if (filenameTitle == null) {
        confidence += 0.12;
        evidence.add('تم استخدام اسم المجلد لتحديد اسم المسلسل.');
      } else if (normalizedFile == normalizedFolder ||
          normalizedFile.contains(normalizedFolder) ||
          normalizedFolder.contains(normalizedFile)) {
        confidence += 0.08;
        evidence.add('اسم المجلد يطابق اسم الملف.');
      } else {
        confidence -= 0.05;
        evidence.add('تعارض محتمل بين اسم المجلد واسم الملف.');
      }
    }

    if (folders.seasonNumber != null) {
      if (parsed.seasonNumber == null) {
        confidence += 0.08;
        evidence.add('تم استخراج الموسم من اسم المجلد.');
      } else if (folders.seasonNumber == parsed.seasonNumber) {
        confidence += 0.06;
        evidence.add('اسم المجلد يؤكد رقم الموسم.');
      } else {
        confidence -= 0.04;
        evidence.add('رقم الموسم في المجلد يختلف عن اسم الملف.');
      }
      if (folders.seriesTitle != null) {
        confidence += 0.12;
        evidence.add('سياق المجلد يحدد المسلسل والموسم.');
      }
    }

    if (folders.isSeriesFolder) {
      confidence += 0.08;
      evidence.add('المجلد ضمن مكتبة مسلسلات.');
    }

    confidence = confidence.clamp(0.0, 1.0);

    final normalizedSeries =
        _seriesTitleFor(parsed, folders) ??
        VideoNameNormalizer.normalizeForMatch(video.effectiveTitle);
    if (confidence >= seriesAutoThreshold &&
        normalizedSeries.isNotEmpty &&
        !VideoNameNormalizer.isGenericTitle(normalizedSeries)) {
      final display = _displaySeriesTitle(parsed, folders, normalizedSeries);
      return VideoClassification(
        videoId: video.id,
        type: VideoClassificationType.seriesEpisode,
        confidence: confidence,
        normalizedTitle: normalizedSeries,
        displayTitle: display,
        seriesTitle: display,
        normalizedSeriesTitle: normalizedSeries,
        seasonNumber: parsed.seasonNumber ?? folders.seasonNumber,
        episodeNumber: parsed.episodeNumber,
        evidence: evidence,
        algorithmVersion: algorithmVersion,
      );
    }

    evidence.add('الثقة غير كافية لتصنيفه كحلقة مسلسل تلقائيًا.');
    return VideoClassification(
      videoId: video.id,
      type: VideoClassificationType.unclassified,
      confidence: confidence,
      normalizedTitle: normalizedSeries,
      displayTitle: VideoNameNormalizer.prettyTitle(normalizedSeries),
      seasonNumber: parsed.seasonNumber,
      episodeNumber: parsed.episodeNumber,
      evidence: evidence,
      algorithmVersion: algorithmVersion,
    );
  }

  VideoClassification _classifyMovieOrUnknown(
    VideoItem video,
    String base,
    VideoFolderContext folders,
  ) {
    final evidence = <String>[];
    var confidence = 0.0;
    final cleaned = VideoNameNormalizer.cleanTitle(base);
    final year = _extractYear(base);
    final title = _titleWithoutYear(cleaned, year);
    final normalizedTitle = title.isEmpty
        ? VideoNameNormalizer.normalizeForMatch(video.effectiveTitle)
        : VideoNameNormalizer.normalizeForMatch(title);

    if (folders.isMoviesFolder) {
      confidence += 0.55;
      evidence.add('الملف موجود داخل مجلد أفلام.');
    }
    if (year != null) {
      confidence += 0.20;
      evidence.add('تم العثور على سنة إصدار محتملة: $year.');
    }
    if (normalizedTitle.isNotEmpty &&
        !VideoNameNormalizer.isGenericTitle(normalizedTitle)) {
      confidence += 0.10;
    }
    if (folders.isSeriesFolder) {
      confidence -= 0.35;
      evidence.add('المجلد يبدو مخصصًا للمسلسلات.');
    }
    confidence = confidence.clamp(0.0, 1.0);

    if (confidence >= movieAutoThreshold && normalizedTitle.isNotEmpty) {
      return VideoClassification(
        videoId: video.id,
        type: VideoClassificationType.movie,
        confidence: confidence,
        normalizedTitle: normalizedTitle,
        displayTitle: VideoNameNormalizer.prettyTitle(normalizedTitle),
        releaseYear: year,
        evidence: evidence,
        algorithmVersion: algorithmVersion,
      );
    }

    if (evidence.isEmpty) {
      evidence.add('لم توجد أدلة كافية لتحديد نوع الفيديو.');
    } else {
      evidence.add('الثقة غير كافية لتصنيفه كفيلم تلقائيًا.');
    }
    return VideoClassification(
      videoId: video.id,
      type: VideoClassificationType.unclassified,
      confidence: confidence,
      normalizedTitle: normalizedTitle,
      displayTitle: VideoNameNormalizer.prettyTitle(normalizedTitle),
      releaseYear: year,
      evidence: evidence,
      algorithmVersion: algorithmVersion,
    );
  }

  static String? _seriesTitleFor(
    EpisodeParseResult parsed,
    VideoFolderContext folders,
  ) {
    final filename = parsed.titleCandidate?.trim();
    final folder = folders.seriesTitle?.trim();
    if (filename != null &&
        filename.isNotEmpty &&
        !VideoNameNormalizer.isGenericTitle(filename)) {
      return VideoNameNormalizer.normalizeForMatch(filename);
    }
    if (folder != null &&
        folder.isNotEmpty &&
        !VideoNameNormalizer.isGenericTitle(folder)) {
      return VideoNameNormalizer.normalizeForMatch(folder);
    }
    return null;
  }

  static String _displaySeriesTitle(
    EpisodeParseResult parsed,
    VideoFolderContext folders,
    String normalized,
  ) {
    final folder = folders.seriesTitle?.trim();
    if (parsed.titleCandidate == null &&
        folder != null &&
        folder.isNotEmpty &&
        !VideoNameNormalizer.isGenericTitle(folder)) {
      return folder;
    }
    return VideoNameNormalizer.prettyTitle(normalized);
  }

  static int? _extractYear(String raw) {
    final text = VideoNameNormalizer.toAsciiDigits(raw);
    final excluded = {240, 360, 480, 540, 576, 720, 1080, 1440, 2160, 4320};
    final maxYear = DateTime.now().year + 1;
    for (final match in RegExp(r'\b(19\d{2}|20\d{2})\b').allMatches(text)) {
      final value = int.tryParse(match.group(1) ?? '');
      if (value == null) continue;
      if (excluded.contains(value)) continue;
      if (value < 1900 || value > maxYear) continue;
      return value;
    }
    return null;
  }

  static String _titleWithoutYear(String cleaned, int? year) {
    if (year == null) return cleaned;
    return cleaned
        .replaceAll(RegExp('\\b$year\\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

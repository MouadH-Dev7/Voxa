import '../models/video_item.dart';
import 'video_name_normalizer.dart';

enum EpisodePatternType {
  sxxexx,
  nxnn,
  seasonEpisode,
  saisonEpisode,
  arabicSeasonEpisode,
  sEp,
  episodeOnly,
  arabicEpisodeOnly,
  eOnly,
  none,
}

class EpisodeParseResult {
  final bool detected;
  final String? titleCandidate;
  final int? seasonNumber;
  final int? episodeNumber;
  final EpisodePatternType patternType;
  final double confidenceContribution;
  final List<String> evidence;
  final bool ambiguous;

  const EpisodeParseResult({
    required this.detected,
    this.titleCandidate,
    this.seasonNumber,
    this.episodeNumber,
    this.patternType = EpisodePatternType.none,
    this.confidenceContribution = 0,
    this.evidence = const [],
    this.ambiguous = false,
  });

  static const none = EpisodeParseResult(detected: false);
}

class VideoFolderContext {
  final List<String> folders;
  final String? seriesTitle;
  final int? seasonNumber;
  final bool isMoviesFolder;
  final bool isSeriesFolder;

  const VideoFolderContext({
    this.folders = const [],
    this.seriesTitle,
    this.seasonNumber,
    this.isMoviesFolder = false,
    this.isSeriesFolder = false,
  });
}

/// Recognizes season/episode information from filenames and folder names.
///
/// Numbers are only treated as episodes when an explicit pattern (or a clear
/// series/season folder context) supports it.
class VideoFilenameParser {
  const VideoFilenameParser();

  static const Map<String, String> _seasonOrdinals = {
    'الأول': '1',
    'الاول': '1',
    'الثاني': '2',
    'الثالث': '3',
    'الرابع': '4',
    'الخامس': '5',
    'السادس': '6',
    'السابع': '7',
    'الثامن': '8',
    'التاسع': '9',
    'العاشر': '10',
  };

  static const Map<String, String> _episodeOrdinals = {
    'الأولى': '1',
    'الاولى': '1',
    'الثانية': '2',
    'الثالثة': '3',
    'الرابعة': '4',
    'الخامسة': '5',
    'السادسة': '6',
    'السابعة': '7',
    'الثامنة': '8',
    'التاسعة': '9',
    'العاشرة': '10',
  };

  static const Set<String> _genericFolders = {
    'camera',
    'dcim',
    'download',
    'downloads',
    'whatsapp',
    'telegram',
    'video',
    'videos',
    'movies',
    'films',
    'series',
    'tv',
    'shows',
    'storage',
    'emulated',
    '0',
    'sdcard',
    'internal storage',
    'الكاميرا',
    'التنزيلات',
    'ملفات الفيديو',
    'مسلسلات',
    'افلام',
    'أفلام',
    'فيديو',
  };

  EpisodeParseResult parse(VideoItem item) {
    final base = VideoNameNormalizer.stripVideoExtension(
      item.fileName.isNotEmpty ? item.fileName : item.displayName,
    );
    final searchable = _searchable(base);
    if (searchable.isEmpty) return EpisodeParseResult.none;

    final patterns = <_Pattern>[
      _Pattern(
        RegExp(r'\bs\s*(\d{1,2})\s*e\s*(\d{1,4})\b'),
        EpisodePatternType.sxxexx,
        0.62,
        'تم التعرف على الحلقة من النمط SxxExx.',
      ),
      _Pattern(
        RegExp(r'\b(\d{1,2})\s*x\s*(\d{1,4})\b'),
        EpisodePatternType.nxnn,
        0.58,
        'تم التعرف على الحلقة من النمط NxNN.',
      ),
      _Pattern(
        RegExp(r'\bseason\s*(\d{1,2})\s*episode\s*(\d{1,4})\b'),
        EpisodePatternType.seasonEpisode,
        0.56,
        'تم التعرف على الموسم والحلقة من النص الإنجليزي.',
      ),
      _Pattern(
        RegExp(r'\bsaison\s*(\d{1,2})\s*(?:episode|épisode|ep)\s*(\d{1,4})\b'),
        EpisodePatternType.saisonEpisode,
        0.56,
        'تم التعرف على الموسم والحلقة من النص الفرنسي.',
      ),
      _Pattern(
        RegExp(r'الموسم\s*(\d{1,2})\s*الحلقة\s*(\d{1,4})'),
        EpisodePatternType.arabicSeasonEpisode,
        0.56,
        'تم التعرف على الموسم والحلقة من النص العربي.',
      ),
      _Pattern(
        RegExp(r'\bs\s*(\d{1,2})\s*ep?\s*(\d{1,4})\b'),
        EpisodePatternType.sEp,
        0.52,
        'تم التعرف على الحلقة من النمط Sxx EpNN.',
      ),
      _Pattern(
        RegExp(r'\bepisode\s*(\d{1,4})\b'),
        EpisodePatternType.episodeOnly,
        0.3,
        'تم العثور على رقم حلقة بدون رقم موسم.',
        hasSeason: false,
      ),
      _Pattern(
        RegExp(r'\bep\s*(\d{1,4})\b'),
        EpisodePatternType.episodeOnly,
        0.26,
        'تم العثور على اختصار حلقة بدون رقم موسم.',
        hasSeason: false,
      ),
      _Pattern(
        RegExp(r'\be\s*(\d{1,4})\b'),
        EpisodePatternType.eOnly,
        0.22,
        'تم العثور على رقم حلقة مختصر بدون موسم.',
        hasSeason: false,
      ),
      _Pattern(
        RegExp(r'الحلقة\s*(\d{1,4})'),
        EpisodePatternType.arabicEpisodeOnly,
        0.3,
        'تم العثور على رقم حلقة عربي بدون رقم موسم.',
        hasSeason: false,
      ),
      _Pattern(
        RegExp(r'حلقة\s*(\d{1,4})'),
        EpisodePatternType.arabicEpisodeOnly,
        0.28,
        'تم العثور على رقم حلقة عربي بدون رقم موسم.',
        hasSeason: false,
      ),
    ];

    for (final pattern in patterns) {
      final match = pattern.expression.firstMatch(searchable);
      if (match == null) continue;
      final season = pattern.hasSeason
          ? int.tryParse(match.group(1) ?? '')
          : null;
      final episode = int.tryParse(
        match.group(pattern.hasSeason ? 2 : 1) ?? '',
      );
      if (episode == null) continue;
      final title = _titleBefore(searchable, match.start);
      final evidence = [pattern.evidence];
      if (title != null) evidence.add('تم استخراج اسم المسلسل من اسم الملف.');
      return EpisodeParseResult(
        detected: true,
        titleCandidate: title,
        seasonNumber: season,
        episodeNumber: episode,
        patternType: pattern.type,
        confidenceContribution: pattern.contribution,
        evidence: evidence,
        ambiguous: title == null || !pattern.hasSeason,
      );
    }

    // A bare episode number is only meaningful inside a season/series folder.
    final bare = RegExp(r'^(\d{1,4})$').firstMatch(searchable);
    if (bare != null) {
      final folders = folderContext(item);
      final episode = int.tryParse(bare.group(1) ?? '');
      if (episode != null &&
          folders.seasonNumber != null &&
          folders.seriesTitle != null) {
        return EpisodeParseResult(
          detected: true,
          seasonNumber: folders.seasonNumber,
          episodeNumber: episode,
          patternType: EpisodePatternType.episodeOnly,
          confidenceContribution: 0.35,
          evidence: const [
            'تم استخراج رقم الحلقة من اسم الملف الصغير.',
            'تم استخدام مجلد الموسم والمسلسل لتأكيد الحلقة.',
          ],
        );
      }
    }
    return EpisodeParseResult.none;
  }

  VideoFolderContext folderContext(VideoItem item) {
    final rawFolders = <String>[];
    final relative = (item.relativePath ?? '').trim();
    if (relative.isNotEmpty) {
      rawFolders.addAll(relative.split(RegExp(r'[\\/]')));
    } else if ((item.path ?? '').trim().isNotEmpty) {
      final parts = item.path!.trim().split(RegExp(r'[\\/]'));
      if (parts.isNotEmpty) rawFolders.addAll(parts.take(parts.length - 1));
    }
    if (rawFolders.isEmpty && (item.folderName ?? '').trim().isNotEmpty) {
      rawFolders.add(item.folderName!.trim());
    }
    final folders = rawFolders
        .map((f) => f.trim())
        .where((f) => f.isNotEmpty)
        .toList(growable: false);

    int? season;
    String? seriesTitle;
    var movies = false;
    var series = false;
    int? seasonIndex;

    for (var i = folders.length - 1; i >= 0; i--) {
      final folder = folders[i];
      final normalized = VideoNameNormalizer.normalizeForMatch(folder);
      if (normalized.isEmpty) continue;
      if (_genericFolders.contains(normalized)) {
        if (normalized == 'movies' ||
            normalized == 'films' ||
            normalized == 'افلام' ||
            normalized == 'أفلام') {
          movies = true;
        }
        if (normalized == 'series' ||
            normalized == 'tv' ||
            normalized == 'shows' ||
            normalized == 'مسلسلات') {
          series = true;
        }
        continue;
      }
      final seasonMatch = _seasonInFolder(normalized);
      if (seasonMatch != null) {
        season ??= seasonMatch;
        seasonIndex ??= i;
        continue;
      }
      seriesTitle ??= folder.trim();
    }

    // A folder directly above a detected season folder is the strongest
    // series-title evidence.
    if (seasonIndex != null && seasonIndex > 0) {
      final parent = folders[seasonIndex - 1].trim();
      final normalized = VideoNameNormalizer.normalizeForMatch(parent);
      if (normalized.isNotEmpty && !_genericFolders.contains(normalized)) {
        seriesTitle = parent;
        series = true;
      }
    }

    return VideoFolderContext(
      folders: folders,
      seriesTitle: seriesTitle,
      seasonNumber: season,
      isMoviesFolder: movies,
      isSeriesFolder: series,
    );
  }

  static int? _seasonInFolder(String normalized) {
    final patterns = [
      RegExp(r'\bseason\s*(\d{1,2})\b'),
      RegExp(r'\bsaison\s*(\d{1,2})\b'),
      RegExp(r'الموسم\s*(\d{1,2})'),
      RegExp(r'^s\s*(\d{1,2})$'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(normalized);
      if (match != null) return int.tryParse(match.group(1) ?? '');
    }
    return null;
  }

  static String _searchable(String raw) {
    var text = VideoNameNormalizer.toAsciiDigits(raw);
    text = text.replaceAll(
      RegExp(r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]'),
      '',
    );
    text = text.replaceAll('\u0640', '');
    text = text.replaceAll(RegExp(r'[أإآٱ]'), 'ا');
    // Explicit, tested ordinal mappings only.
    _seasonOrdinals.forEach((word, number) {
      text = text.replaceAll(RegExp('(الموسم)\\s+$word'), 'الموسم $number');
    });
    _episodeOrdinals.forEach((word, number) {
      text = text.replaceAll(RegExp('(الحلقة)\\s+$word'), 'الحلقة $number');
    });
    text = text.replaceAll(RegExp(r'[._\-–—\[\]\(\)\{\}]+'), ' ');
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.toLowerCase();
  }

  static String? _titleBefore(String searchable, int end) {
    var title = searchable.substring(0, end).trim();
    title = title.replaceAll(RegExp(r'[\s\-–—]+$'), '').trim();
    title = title
        .replaceAll(
          RegExp(r'\b(season|saison|episode|الموسم|الحلقة|حلقة)\s*$'),
          '',
        )
        .trim();
    if (title.isEmpty) return null;
    if (VideoNameNormalizer.isGenericTitle(title)) return null;
    return title;
  }
}

class _Pattern {
  final RegExp expression;
  final EpisodePatternType type;
  final double contribution;
  final String evidence;
  final bool hasSeason;

  const _Pattern(
    this.expression,
    this.type,
    this.contribution,
    this.evidence, {
    this.hasSeason = true,
  });
}

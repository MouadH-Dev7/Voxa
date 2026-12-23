/// Deterministic, multilingual filename/folder normalization.
///
/// This never touches the real file name; it only produces comparison text.
class VideoNameNormalizer {
  static const Set<String> videoExtensions = {
    'mp4',
    'mkv',
    'webm',
    'mov',
    'm4v',
    'avi',
    '3gp',
    'ts',
    'flv',
    'wmv',
    'mpg',
    'mpeg',
    'ogv',
  };

  static const Set<String> _technicalTokens = {
    'webdl',
    'webrip',
    'bluray',
    'brrip',
    'bdrip',
    'hdrip',
    'dvdrip',
    'hdtv',
    'remux',
    'x264',
    'x265',
    'h264',
    'h265',
    'hevc',
    'avc',
    'aac',
    'ac3',
    'eac3',
    'dts',
    'opus',
    'hdr',
    'hdr10',
    'sdr',
    '10bit',
    '8bit',
    'yts',
    'yify',
    'rarbg',
    'uhd',
    '4k',
  };

  static final RegExp _extensionPattern = RegExp(r'\.([a-z0-9]{2,5})$');
  static final RegExp _diacritics = RegExp(
    r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]',
  );
  static final RegExp _separators = RegExp(r'[._\-–—\[\]\(\)\{\}]+');
  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _resolutionToken = RegExp(r'^\d{3,4}p$');

  static String stripVideoExtension(String name) {
    final match = _extensionPattern.firstMatch(name.trim());
    if (match == null) return name.trim();
    final ext = match.group(1)!.toLowerCase();
    if (!videoExtensions.contains(ext)) return name.trim();
    return name.trim().substring(0, match.start);
  }

  static String toAsciiDigits(String input) {
    const arabicIndic = '٠١٢٣٤٥٦٧٨٩';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final char = String.fromCharCode(rune);
      final arabicIndex = arabicIndic.indexOf(char);
      if (arabicIndex >= 0) {
        buffer.write(arabicIndex);
        continue;
      }
      final persianIndex = persian.indexOf(char);
      if (persianIndex >= 0) {
        buffer.write(persianIndex);
        continue;
      }
      buffer.write(char);
    }
    return buffer.toString();
  }

  static String normalizeArabic(String input) {
    var text = input.replaceAll(_diacritics, '').replaceAll('\u0640', '');
    text = text
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي');
    return text;
  }

  static const Map<String, String> _latinFolding = {
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ä': 'a',
    'î': 'i',
    'ï': 'i',
    'í': 'i',
    'ô': 'o',
    'ö': 'o',
    'ó': 'o',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ú': 'u',
    'ç': 'c',
    'ñ': 'n',
  };

  static String normalizeLatin(String input) {
    var text = input;
    _latinFolding.forEach((from, to) {
      text = text.replaceAll(from, to);
      text = text.replaceAll(from.toUpperCase(), to);
    });
    return text;
  }

  /// Comparison form: extension and technical separators removed, digits and
  /// Arabic/French letters folded, lowercase, single-spaced.
  static String normalizeForMatch(String raw) {
    var text = stripVideoExtension(raw);
    text = toAsciiDigits(text);
    text = normalizeArabic(text);
    text = normalizeLatin(text).toLowerCase();
    text = text.replaceAll(_separators, ' ');
    text = text.replaceAll(_spaces, ' ').trim();
    return text;
  }

  /// Removes release/quality noise from a comparison title while keeping
  /// meaningful words. Years are retained; callers may extract them.
  static String cleanTitle(String raw) {
    final normalized = normalizeForMatch(raw);
    if (normalized.isEmpty) return '';
    final tokens = normalized.split(' ');
    final kept = <String>[];
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      final next = i + 1 < tokens.length ? tokens[i + 1] : null;
      // Only drop "web"/"blu" when they are part of a release tag pair.
      if ((token == 'web' && (next == 'dl' || next == 'rip')) ||
          (token == 'blu' && next == 'ray')) {
        i++;
        continue;
      }
      if (_technicalTokens.contains(token)) continue;
      if (_resolutionToken.hasMatch(token)) continue;
      kept.add(token);
    }
    return kept.join(' ').trim();
  }

  /// Human-readable form of a normalized comparison title. Arabic is kept
  /// as-is; Latin words get a leading capital.
  static String prettyTitle(String normalized) {
    return normalized
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((word) {
          if (RegExp(r'[\u0600-\u06FF]').hasMatch(word)) return word;
          return '${word[0].toUpperCase()}${word.substring(1)}';
        })
        .join(' ');
  }

  static bool isGenericTitle(String title) {
    const generic = {
      'video',
      'videos',
      'movie',
      'film',
      'episode',
      'clip',
      'media',
      'فيديو',
      'مقطع',
      'حلقة',
      'فيلم',
      'مسلسل',
      'موسم',
      'غير معروف',
    };
    final normalized = normalizeForMatch(title);
    if (normalized.isEmpty) return true;
    return generic.contains(normalized);
  }
}

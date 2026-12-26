/// Pure helpers for finding and normalizing YouTube video URLs.
///
/// Kept free of Flutter and platform imports so both the share-intent service
/// and unit tests can use it without a device.
class YouTubeUrlUtils {
  YouTubeUrlUtils._();

  static final RegExp _anyUrl = RegExp(
    r'''https?://[^\s<>"')}\]]+''',
    caseSensitive: false,
  );
  static final RegExp _bareVideoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
  static final RegExp _trailingPunctuation = RegExp(r'[.,;:!?]+$');

  /// Returns the canonical watch URL for the first YouTube video found in
  /// [text], or `null` when the text does not contain a valid YouTube link.
  static String? extractUrl(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    for (final match in _anyUrl.allMatches(trimmed)) {
      final candidate = _cleanCandidate(match.group(0)!);
      final id = videoIdFromUrl(candidate);
      if (id != null) return canonicalUrl(id);
    }

    // Also accept a URL without a scheme, or a bare 11-character video id.
    final id = videoIdFromUrl(trimmed);
    return id == null ? null : canonicalUrl(id);
  }

  /// Returns the cleaned original YouTube URL found in [text] (preserving
  /// scheme/host/params when present), or the canonical watch URL for bare IDs.
  static String? extractOriginalUrl(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    for (final match in _anyUrl.allMatches(trimmed)) {
      final candidate = _cleanCandidate(match.group(0)!);
      final id = videoIdFromUrl(candidate);
      if (id != null) return candidate;
    }

    final id = videoIdFromUrl(trimmed);
    if (id == null) return null;
    if (_bareVideoId.hasMatch(trimmed)) return canonicalUrl(id);
    final cleaned = _cleanCandidate(trimmed);
    return cleaned.startsWith('http://') || cleaned.startsWith('https://')
        ? cleaned
        : 'https://$cleaned';
  }

  /// Returns the first HTTP/HTTPS URL found in arbitrary shared [text], or
  /// `null` when none exists.
  static String? extractAnyHttpUrl(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    for (final match in _anyUrl.allMatches(trimmed)) {
      final candidate = _cleanCandidate(match.group(0)!);
      final uri = Uri.tryParse(candidate);
      if (uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty) {
        return uri.toString();
      }
    }

    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return uri.toString();
    }
    return null;
  }

  /// Extracts a YouTube video id from a URL or a bare video id.
  static String? videoIdFromUrl(String raw) {
    final input = _cleanCandidate(raw);
    if (input.isEmpty) return null;
    if (_bareVideoId.hasMatch(input)) return input;

    final withScheme =
        input.startsWith('http://') || input.startsWith('https://')
        ? input
        : 'https://$input';
    final uri = Uri.tryParse(withScheme);
    if (uri == null) return null;

    final host = uri.host.toLowerCase();
    if (host == 'youtu.be') {
      if (uri.pathSegments.isEmpty) return null;
      return _validId(uri.pathSegments.first);
    }

    if (host != 'youtube.com' && !host.endsWith('.youtube.com')) {
      return null;
    }
    if (uri.pathSegments.isEmpty) return null;

    final first = uri.pathSegments.first.toLowerCase();
    if (first == 'watch') {
      return _validId(uri.queryParameters['v']);
    }
    if (first == 'shorts' || first == 'embed' || first == 'live') {
      if (uri.pathSegments.length < 2) return null;
      return _validId(uri.pathSegments[1]);
    }
    return null;
  }

  /// Normalizes any accepted input to the canonical watch URL.
  static String? normalize(String input) {
    final id = videoIdFromUrl(input);
    return id == null ? null : canonicalUrl(id);
  }

  static String canonicalUrl(String videoId) =>
      'https://www.youtube.com/watch?v=$videoId';

  /// Returns alternate `googlevideo.com` mirror URIs advertised in the link's
  /// `mn=` query parameter (for example `rr1---sn-a.googlevideo.com` with
  /// `mn=sn-a,sn-b` yields `rr1---sn-b.googlevideo.com`).
  ///
  /// The host is not part of the signed `sparams`, so rotating to an alternate
  /// edge server recovers from dead, throttled, or ISP-blocked caches without
  /// re-resolving the video page.
  static List<Uri> alternateGoogleVideoUris(Uri uri) {
    final host = uri.host.toLowerCase();
    if (!host.endsWith('.googlevideo.com')) return const [];
    final separator = host.indexOf('---');
    if (separator <= 0) return const [];
    final mnRaw = (uri.queryParameters['mn'] ?? '').trim();
    if (mnRaw.isEmpty) return const [];

    final prefix = host.substring(0, separator);
    final currentServer = host
        .substring(separator + 3)
        .replaceFirst(RegExp(r'\.googlevideo\.com$'), '');
    final seen = <String>{currentServer};
    final alternates = <Uri>[];
    for (final rawServer in mnRaw.split(',')) {
      final server = rawServer.trim().toLowerCase();
      if (server.isEmpty ||
          seen.contains(server) ||
          !RegExp(r'^[a-z0-9-]+$').hasMatch(server)) {
        continue;
      }
      seen.add(server);
      alternates.add(uri.replace(host: '$prefix---$server.googlevideo.com'));
    }
    return alternates;
  }

  static String? _validId(String? value) {
    if (value == null) return null;
    final id = value.trim();
    return _bareVideoId.hasMatch(id) ? id : null;
  }

  static String _cleanCandidate(String value) {
    var v = value.trim();
    // Shared text commonly wraps links in punctuation/quotes.
    while (v.isNotEmpty && '"\'(<[{'.contains(v[0])) {
      v = v.substring(1).trimLeft();
    }
    while (v.isNotEmpty && '"\')>]}'.contains(v[v.length - 1])) {
      v = v.substring(0, v.length - 1).trimRight();
    }
    return v.replaceFirst(_trailingPunctuation, '');
  }
}

/// What kind of URL is about to be handed to yt-dlp.
///
/// Only [youtubePage] URLs may be passed to the yt-dlp video engine; direct
/// media hosts such as googlevideo are fed to the HTTP downloader instead.
enum YtDlpUrlKind { youtubePage, googlevideo, other }

/// Builds and classifies the URL given to yt-dlp without ever exposing it.
///
/// Log output only carries the kind and a redacted host family so signed
/// googlevideo query strings never reach the device log.
class YouTubeVideoPageUrl {
  YouTubeVideoPageUrl._();

  /// Builds `https://www.youtube.com/watch?v=<id>` from an already known
  /// [videoId] first, then from [candidateUrl] (watch / youtu.be / shorts /
  /// live / embed / bare id). Returns `null` when neither holds a valid id.
  static String? build({String? videoId, String? candidateUrl}) {
    final knownId = YouTubeUrlUtils.videoIdFromUrl((videoId ?? '').trim());
    if (knownId != null) return YouTubeUrlUtils.canonicalUrl(knownId);
    final parsedId = YouTubeUrlUtils.videoIdFromUrl(
      (candidateUrl ?? '').trim(),
    );
    return parsedId == null ? null : YouTubeUrlUtils.canonicalUrl(parsedId);
  }

  /// Classifies [rawUrl]: YouTube video page, googlevideo media host, or other.
  static YtDlpUrlKind classify(String? rawUrl) {
    final trimmed = (rawUrl ?? '').trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return YtDlpUrlKind.other;
    }
    final host = uri.host.toLowerCase();
    if (host.endsWith('.googlevideo.com') || host == 'googlevideo.com') {
      return YtDlpUrlKind.googlevideo;
    }
    final isYouTubeHost =
        host == 'youtube.com' ||
        host.endsWith('.youtube.com') ||
        host == 'youtu.be';
    if (!isYouTubeHost) return YtDlpUrlKind.other;
    final id = YouTubeUrlUtils.videoIdFromUrl(trimmed);
    return id == null ? YtDlpUrlKind.other : YtDlpUrlKind.youtubePage;
  }

  /// True only for a YouTube page URL yt-dlp's YouTube extractor can open.
  static bool isYouTubePage(String? rawUrl) =>
      classify(rawUrl) == YtDlpUrlKind.youtubePage;

  /// Redacted, log-safe description: kind + host family, never the full URL.
  static String describe(String? rawUrl) {
    final kind = classify(rawUrl);
    final uri = Uri.tryParse((rawUrl ?? '').trim());
    final host = (uri?.host ?? '').toLowerCase();
    final hostLabel = switch (kind) {
      YtDlpUrlKind.youtubePage => host.isEmpty ? 'youtube' : host,
      YtDlpUrlKind.googlevideo => 'googlevideo',
      YtDlpUrlKind.other => host.isEmpty ? 'none' : 'other',
    };
    return 'kind=${kind.name} host=$hostLabel';
  }
}

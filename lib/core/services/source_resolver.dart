import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'import_failure.dart';
import 'import_logger.dart';
import 'media_source.dart';
import 'youtube_stream_resolver.dart';
import 'youtube_url_utils.dart';

/// Metadata returned for a YouTube link (metadata-only; never stream URLs).
class YouTubeVideoMetadata {
  final String title;
  final String author;
  final Duration? duration;
  final String thumbnailUrl;

  const YouTubeVideoMetadata({
    required this.title,
    required this.author,
    this.duration,
    required this.thumbnailUrl,
  });
}

/// Abstraction for fetching YouTube video metadata (for testability).
abstract class YouTubeMetadataClient {
  Future<YouTubeVideoMetadata> fetchMetadata(String videoId);
}

/// Uses `youtube_explode_dart` strictly for metadata (`videos.get(id)`),
/// never calling `streams.getManifest` or `streams.getHttpLiveStreamUrl`.
/// Falls back to YouTube's public oEmbed endpoint if `videos.get` fails.
class ExplodeYouTubeMetadataClient implements YouTubeMetadataClient {
  final YoutubeExplode _youtube;
  final http.Client _http;
  final Duration timeout;

  ExplodeYouTubeMetadataClient({
    YoutubeExplode? youtube,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 12),
  }) : _youtube = youtube ?? YoutubeExplode(),
       _http = httpClient ?? http.Client();

  @override
  Future<YouTubeVideoMetadata> fetchMetadata(String videoId) async {
    try {
      final video = await _youtube.videos.get(videoId).timeout(timeout);
      final title = video.title.trim().isEmpty
          ? 'فيديو يوتيوب'
          : video.title.trim();
      final author = video.author.trim().isEmpty
          ? 'YouTube'
          : video.author.trim();
      return YouTubeVideoMetadata(
        title: title,
        author: author,
        duration: video.duration,
        thumbnailUrl: video.thumbnails.highResUrl,
      );
    } catch (primaryError, primaryStack) {
      ImportLogger.logError(
        stage: 'resolving',
        operation: 'youtube_metadata_primary',
        sourceType: MediaSourceType.youtubeLink.wireName,
        error: primaryError,
        stackTrace: primaryStack,
      );
      // Fallback to official public oEmbed endpoint (no PO tokens required).
      try {
        final oembedUri = Uri.https('www.youtube.com', '/oembed', {
          'url': YouTubeUrlUtils.canonicalUrl(videoId),
          'format': 'json',
        });
        final response = await _http.get(oembedUri).timeout(timeout);
        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            final title = (decoded['title'] ?? '').toString().trim();
            final author = (decoded['author_name'] ?? '').toString().trim();
            final thumb = (decoded['thumbnail_url'] ?? '').toString().trim();
            return YouTubeVideoMetadata(
              title: title.isEmpty ? 'فيديو يوتيوب' : title,
              author: author.isEmpty ? 'YouTube' : author,
              thumbnailUrl: thumb.isNotEmpty
                  ? thumb
                  : 'https://img.youtube.com/vi/$videoId/hqdefault.jpg',
            );
          }
        }
      } catch (fallbackError, fallbackStack) {
        ImportLogger.logError(
          stage: 'resolving',
          operation: 'youtube_metadata_oembed',
          sourceType: MediaSourceType.youtubeLink.wireName,
          error: fallbackError,
          stackTrace: fallbackStack,
        );
      }

      if (primaryError is TimeoutException) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.connectionTimeout,
            stage: 'resolving',
            userMessage: 'انتهت مهلة جلب معلومات الفيديو من YouTube.',
            debugMessage: primaryError.toString(),
            originalExceptionType: primaryError.runtimeType.toString(),
            isRetryable: true,
            stackTrace: primaryStack.toString(),
          ),
        );
      }
      if (primaryError is SocketException ||
          primaryError is HandshakeException ||
          primaryError is http.ClientException) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.networkUnavailable,
            stage: 'resolving',
            userMessage: 'تعذر الوصول إلى YouTube. تحقق من الاتصال بالإنترنت.',
            debugMessage: primaryError.toString(),
            originalExceptionType: primaryError.runtimeType.toString(),
            isRetryable: true,
            stackTrace: primaryStack.toString(),
          ),
        );
      }
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.metadataResolutionFailed,
          stage: 'resolving',
          userMessage: 'تعذر جلب معلومات هذا الفيديو من YouTube.',
          debugMessage: primaryError.toString(),
          originalExceptionType: primaryError.runtimeType.toString(),
          isRetryable: true,
          stackTrace: primaryStack.toString(),
        ),
      );
    }
  }
}

/// Extension point for official/licensed media providers.
abstract class AuthorizedMediaProvider {
  String get name;
  bool canHandle(Uri uri);
  Future<ResolvedMediaSource?> resolve(Uri uri);
}

/// Resolves any shared or pasted input into a [ResolvedMediaSource] with
/// verified capabilities and honest download availability before downloading.
class SourceResolver {
  static const String youtubeUnavailableMessage =
      'YouTube لا يوفّر تنزيلًا مباشرًا داخل Voxa.\nيمكنك فتح الفيديو في YouTube.';

  final http.Client _http;
  final YouTubeMetadataClient _youtubeMetadata;
  final YouTubeStreamResolver _youtubeStreamResolver;
  final List<AuthorizedMediaProvider> authorizedProviders;
  final Duration timeout;
  final bool Function() _canExtractM4a;
  final bool Function() _isYoutubeDownloadEnabled;

  SourceResolver({
    http.Client? httpClient,
    YouTubeMetadataClient? youtubeMetadataClient,
    YouTubeStreamResolver? youtubeStreamResolver,
    this.authorizedProviders = const [],
    this.timeout = const Duration(seconds: 15),
    bool Function()? canExtractM4a,
    bool Function()? isYoutubeDownloadEnabled,
  }) : _http = httpClient ?? http.Client(),
       _youtubeMetadata =
           youtubeMetadataClient ?? ExplodeYouTubeMetadataClient(),
       _youtubeStreamResolver =
           youtubeStreamResolver ??
           CompositeYouTubeStreamResolver.standard(httpClient: httpClient),
       _canExtractM4a = canExtractM4a ?? (() => Platform.isAndroid),
       _isYoutubeDownloadEnabled = isYoutubeDownloadEnabled ?? (() => true);

  /// Inspects [rawInput] and classifies it as YouTube, Direct Media URL,
  /// Local Media File, or Authorized Provider.
  Future<ResolvedMediaSource> resolve(
    String rawInput, {
    String? hintMimeType,
  }) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.invalidUrl,
          stage: 'validating',
          userMessage: 'أدخل رابط وسائط أو اختر ملفًا محليًا أولاً.',
          debugMessage: 'Empty input passed to SourceResolver.resolve',
          originalExceptionType: 'FormatException',
          isRetryable: false,
        ),
      );
    }

    // 1. Local file path, file:// URI, or content:// URI.
    if (_looksLikeLocalInput(trimmed)) {
      return _resolveLocalFile(trimmed, hintMimeType: hintMimeType);
    }

    // 2. YouTube link (watch, youtu.be, m.youtube, music.youtube, shorts, live, embed, or bare ID).
    final canonicalYt = YouTubeUrlUtils.extractUrl(trimmed);
    final videoId = canonicalYt == null
        ? null
        : YouTubeUrlUtils.videoIdFromUrl(canonicalYt);
    if (canonicalYt != null && videoId != null) {
      final originalYt =
          YouTubeUrlUtils.extractOriginalUrl(trimmed) ?? canonicalYt;
      return _resolveYouTube(
        rawInput: trimmed,
        canonicalUrl: canonicalYt,
        originalUrl: originalYt,
        videoId: videoId,
      );
    }

    // 3. Direct HTTP/HTTPS URL or Authorized Media Provider.
    final extractedUrl = YouTubeUrlUtils.extractAnyHttpUrl(trimmed) ?? trimmed;
    final uri = Uri.tryParse(extractedUrl);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.invalidUrl,
          stage: 'validating',
          userMessage:
              'الرابط غير صالح. تأكد من كتابة رابط كامل يبدأ بـ https://.',
          debugMessage: 'Invalid URI: ${ImportLogger.redactText(trimmed)}',
          originalExceptionType: 'FormatException',
          isRetryable: false,
        ),
      );
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unsupportedSource,
          stage: 'validating',
          userMessage: 'بروتوكول الرابط (${uri.scheme}) غير مدعوم.',
          debugMessage: 'Unsupported URI scheme: ${uri.scheme}',
          originalExceptionType: 'UnsupportedError',
          isRetryable: false,
        ),
      );
    }

    for (final provider in authorizedProviders) {
      if (provider.canHandle(uri)) {
        final resolved = await provider.resolve(uri);
        if (resolved != null) return resolved;
      }
    }

    return _resolveDirectUrl(trimmed, uri);
  }

  Future<ResolvedMediaSource> _resolveYouTube({
    required String rawInput,
    required String canonicalUrl,
    required String originalUrl,
    required String videoId,
  }) async {
    String title = 'فيديو يوتيوب';
    String author = 'YouTube';
    Duration? duration;
    String thumbnailUrl = 'https://img.youtube.com/vi/$videoId/hqdefault.jpg';
    String? metadataWarning;

    // When the experimental YouTube download toggle is OFF, behave as Round 4
    // (honest metadata preview + "Open in YouTube").
    if (_isYoutubeDownloadEnabled()) {
      try {
        final resolvedStreams = await _youtubeStreamResolver.resolve(
          videoId: videoId,
          url: canonicalUrl,
        );
        final sections = buildYouTubeFormatSections(
          resolvedStreams,
          canExtractM4a: _canExtractM4a(),
        );
        final formats = sections.recommended;
        if (formats.any((f) => f.isSupported)) {
          return ResolvedMediaSource(
            type: MediaSourceType.youtubeLink,
            rawInput: rawInput,
            normalizedUrl: canonicalUrl,
            videoId: videoId,
            title: resolvedStreams.title.isNotEmpty
                ? resolvedStreams.title
                : title,
            author: resolvedStreams.author.isNotEmpty
                ? resolvedStreams.author
                : author,
            duration: resolvedStreams.durationMs != null
                ? Duration(milliseconds: resolvedStreams.durationMs!)
                : null,
            thumbnailUrl: (resolvedStreams.thumbnailUrl ?? '').trim().isNotEmpty
                ? resolvedStreams.thumbnailUrl
                : thumbnailUrl,
            originalExtension: formats.first.extension,
            contentLength: formats.first.estimatedBytes,
            supportsRange: true,
            isDownloadable: true,
            externalOpenUrl: originalUrl,
            providerName: 'YouTube',
            formatOptions: formats,
            moreFormatOptions: sections.more,
          );
        }
      } on ImportException catch (e) {
        ImportLogger.logFailure(
          e.failure,
          sourceType: MediaSourceType.youtubeLink.wireName,
          operation: 'resolve_youtube_streams',
        );
        return _buildYouTubeFallbackPreview(
          rawInput: rawInput,
          canonicalUrl: canonicalUrl,
          originalUrl: originalUrl,
          videoId: videoId,
          availabilityReason: e.failure.userMessage,
          resolutionFailure: e.failure,
        );
      } catch (e, st) {
        final failure = ImportFailure(
          code: ImportErrorCode.metadataResolutionFailed,
          stage: 'resolving',
          userMessage: 'تعذر استخراج روابط التنزيل من YouTube حاليًا. يمكنك فتح الفيديو في YouTube.',
          debugMessage: ImportLogger.redactText(e.toString()),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        );
        ImportLogger.logFailure(
          failure,
          sourceType: MediaSourceType.youtubeLink.wireName,
          operation: 'resolve_youtube_streams',
        );
        return _buildYouTubeFallbackPreview(
          rawInput: rawInput,
          canonicalUrl: canonicalUrl,
          originalUrl: originalUrl,
          videoId: videoId,
          availabilityReason: failure.userMessage,
          resolutionFailure: failure,
        );
      }
    }

    try {
      final meta = await _youtubeMetadata.fetchMetadata(videoId);
      title = meta.title;
      author = meta.author;
      duration = meta.duration;
      thumbnailUrl = meta.thumbnailUrl;
    } on ImportException catch (e) {
      ImportLogger.logFailure(
        e.failure,
        sourceType: MediaSourceType.youtubeLink.wireName,
        operation: 'resolve_youtube_preview',
      );
      metadataWarning = e.failure.userMessage;
    } catch (e, st) {
      final failure = ImportFailure(
        code: ImportErrorCode.metadataResolutionFailed,
        stage: 'resolving',
        userMessage: 'تعذر جلب تفاصيل الفيديو؛ يمكنك فتحه مباشرة في YouTube.',
        debugMessage: e.toString(),
        originalExceptionType: e.runtimeType.toString(),
        isRetryable: true,
        stackTrace: st.toString(),
      );
      ImportLogger.logFailure(
        failure,
        sourceType: MediaSourceType.youtubeLink.wireName,
        operation: 'resolve_youtube_preview',
      );
      metadataWarning = failure.userMessage;
    }

    return ResolvedMediaSource(
      type: MediaSourceType.youtubeLink,
      rawInput: rawInput,
      normalizedUrl: canonicalUrl,
      videoId: videoId,
      title: title,
      author: author,
      duration: duration,
      thumbnailUrl: thumbnailUrl,
      isDownloadable: false,
      availabilityReason: youtubeUnavailableMessage,
      metadataWarning: metadataWarning,
      externalOpenUrl: originalUrl,
      providerName: 'YouTube',
      formatOptions: const [],
    );
  }

  Future<ResolvedMediaSource> _buildYouTubeFallbackPreview({
    required String rawInput,
    required String canonicalUrl,
    required String originalUrl,
    required String videoId,
    required String availabilityReason,
    required ImportFailure resolutionFailure,
  }) async {
    String title = 'فيديو يوتيوب';
    String author = 'YouTube';
    Duration? duration;
    String thumbnailUrl = 'https://img.youtube.com/vi/$videoId/hqdefault.jpg';
    String? metadataWarning;

    try {
      final meta = await _youtubeMetadata.fetchMetadata(videoId);
      title = meta.title;
      author = meta.author;
      duration = meta.duration;
      thumbnailUrl = meta.thumbnailUrl;
    } catch (e, st) {
      ImportLogger.logError(
        stage: 'resolving',
        operation: 'youtube_fallback_metadata',
        sourceType: MediaSourceType.youtubeLink.wireName,
        error: e,
        stackTrace: st,
      );
      metadataWarning =
          'تعذر جلب التفاصيل الكاملة؛ يمكنك فتح الفيديو في YouTube.';
    }

    return ResolvedMediaSource(
      type: MediaSourceType.youtubeLink,
      rawInput: rawInput,
      normalizedUrl: canonicalUrl,
      videoId: videoId,
      title: title,
      author: author,
      duration: duration,
      thumbnailUrl: thumbnailUrl,
      isDownloadable: false,
      availabilityReason: availabilityReason,
      metadataWarning: metadataWarning,
      resolutionFailure: resolutionFailure,
      externalOpenUrl: originalUrl,
      providerName: 'YouTube',
      formatOptions: const [],
    );
  }

  /// Builds the short recommended format list and the raw "more formats" pool.
  static YouTubeFormatSections buildYouTubeFormatSections(
    YouTubeResolutionResult resolved, {
    required bool canExtractM4a,
  }) {
    final audioStreams = YouTubeResolutionResult.sortAudioStreams(
      resolved.audioStreams,
    );
    final hasM4a = audioStreams.any((s) => s.isM4a);
    final videoStreams = YouTubeResolutionResult.sortVideoStreams(
      resolved.videoStreams,
    );
    final muxedVideos = videoStreams.where((v) => !v.isVideoOnly).toList();

    // Highest-bitrate AAC stream paired with DASH video-only streams.
    YouTubeAudioStreamOption? bestMuxAudio;
    for (final audio in audioStreams) {
      if (!audio.isM4a) continue;
      if (bestMuxAudio == null ||
          (audio.bitrateKbps ?? 0) > (bestMuxAudio.bitrateKbps ?? 0)) {
        bestMuxAudio = audio;
      }
    }

    final recommended = <MediaFormatOption>[];
    final recommendedAudioUrls = <String>{};
    final recommendedVideoUrls = <String>{};

    // --- Audio: best M4A, one lower M4A, best Opus -------------------------
    final m4aStreams = audioStreams.where((s) => s.isM4a).toList();
    final opusStreams = audioStreams.where((s) => !s.isM4a).toList();

    if (!hasM4a && muxedVideos.isNotEmpty) {
      // No audio-only M4A: allow extracting it from the muxed MP4 track.
      final sourceMp4 = muxedVideos.first;
      recommended.add(
        MediaFormatOption(
          id: MediaFormatId.m4a,
          label: 'M4A (استخراج الصوت)',
          extension: 'm4a',
          mediaKind: MediaTrackKind.audio,
          qualityLabel: 'استخراج AAC من MP4',
          estimatedBytes: sourceMp4.approxBytes != null
              ? (sourceMp4.approxBytes! ~/ 4)
              : null,
          requiresConversion: true,
          isSupported: canExtractM4a,
          unavailableReason: canExtractM4a
              ? null
              : 'استخراج M4A من الفيديو متاح على أجهزة Android فقط.',
          downloadUrl: sourceMp4.url,
          mimeType: 'audio/mp4',
          headers: sourceMp4.headers,
          codec: 'AAC',
        ),
      );
      recommendedAudioUrls.add(sourceMp4.url);
    }
    if (m4aStreams.isNotEmpty) {
      recommended.add(
        _audioOption(m4aStreams[0], label: 'أفضل جودة صوت (M4A/AAC)'),
      );
      recommendedAudioUrls.add(m4aStreams[0].url);
      if (m4aStreams.length > 1) {
        recommended.add(_audioOption(m4aStreams[1]));
        recommendedAudioUrls.add(m4aStreams[1].url);
      }
    }
    if (opusStreams.isNotEmpty) {
      recommended.add(_audioOption(opusStreams[0]));
      recommendedAudioUrls.add(opusStreams[0].url);
    }

    // --- Video: one row per resolution -------------------------------------
    final allVideoOptions = <MediaFormatOption>[];
    for (final video in videoStreams) {
      final option = _videoOption(video, bestMuxAudio);
      if (option != null) allVideoOptions.add(option);
    }
    final bestByHeight = <int, MediaFormatOption>{};
    for (final option in allVideoOptions) {
      final height = _heightOf(option);
      final current = bestByHeight[height];
      if (current == null || _preferVideoOption(option, current)) {
        bestByHeight[height] = option;
      }
    }
    final orderedHeights = bestByHeight.keys.toList()
      ..sort((a, b) => b.compareTo(a));
    for (final height in orderedHeights) {
      final option = bestByHeight[height]!;
      recommended.add(option);
      if ((option.downloadUrl ?? '').isNotEmpty) {
        recommendedVideoUrls.add(option.downloadUrl!);
      }
    }

    // --- More formats: everything not shown above -------------------------
    final more = <MediaFormatOption>[];
    final seenMoreUrls = <String>{};
    for (final audio in audioStreams) {
      if (recommendedAudioUrls.contains(audio.url)) continue;
      if (!seenMoreUrls.add(audio.url)) continue;
      more.add(_audioOption(audio));
    }
    for (final video in videoStreams) {
      final option = _videoOption(video, bestMuxAudio);
      if (option == null) continue;
      final url = option.downloadUrl ?? '';
      if (recommendedVideoUrls.contains(url)) continue;
      if (url.isNotEmpty && !seenMoreUrls.add(url)) continue;
      more.add(option);
    }

    return YouTubeFormatSections(recommended: recommended, more: more);
  }

  /// Short recommended list only (kept for existing callers/tests).
  static List<MediaFormatOption> buildYouTubeFormatOptions(
    YouTubeResolutionResult resolved, {
    required bool canExtractM4a,
  }) => buildYouTubeFormatSections(
    resolved,
    canExtractM4a: canExtractM4a,
  ).recommended;

  static MediaFormatOption _audioOption(
    YouTubeAudioStreamOption audio, {
    String? label,
  }) {
    final formatId = audio.isM4a ? MediaFormatId.m4a : MediaFormatId.webm;
    final codec = audio.isM4a ? 'AAC' : 'Opus';
    return MediaFormatOption(
      id: formatId,
      label: label ?? (audio.isM4a ? 'M4A (AAC)' : 'WebM (Opus)'),
      extension: audio.isM4a ? 'm4a' : 'webm',
      mediaKind: MediaTrackKind.audio,
      qualityLabel: audio.bitrateKbps != null
          ? '${audio.bitrateKbps} kbps'
          : (audio.isM4a ? 'جودة AAC' : 'جودة Opus'),
      bitrateBps: audio.bitrateKbps != null ? audio.bitrateKbps! * 1000 : null,
      estimatedBytes: audio.approxBytes,
      requiresConversion: false,
      isSupported: true,
      downloadUrl: audio.url,
      mimeType: audio.mimeType,
      headers: audio.headers,
      codec: codec,
    );
  }

  static MediaFormatOption? _videoOption(
    YouTubeVideoStreamOption video,
    YouTubeAudioStreamOption? bestMuxAudio,
  ) {
    final height = video.heightP ?? 0;
    final needsMux = video.isVideoOnly;
    final unsupportedForMux = video.unsupportedForMux;
    final isWebm = video.containerKey == 'webm';
    final audioBytes = bestMuxAudio?.approxBytes;
    final combinedBytes = needsMux
        ? ((video.approxBytes ?? 0) > 0 && (audioBytes ?? 0) > 0
              ? video.approxBytes! + audioBytes!
              : video.approxBytes)
        : video.approxBytes;
    final supported = !needsMux || (video.isMuxable && bestMuxAudio != null);
    final codecText = video.codecs.trim().toLowerCase();
    final codec = codecText.startsWith('avc1')
        ? 'H.264'
        : (codecText.startsWith('hev1') || codecText.startsWith('hvc1'))
        ? 'HEVC'
        : codecText.startsWith('vp9')
        ? 'VP9'
        : codecText.startsWith('av01')
        ? 'AV1'
        : null;
    return MediaFormatOption(
      id: isWebm ? MediaFormatId.webm : MediaFormatId.mp4,
      label: isWebm
          ? (height > 0 ? 'WebM (${height}p)' : 'WebM')
          : (height > 0 ? 'MP4 (${height}p)' : 'MP4'),
      extension: isWebm ? 'webm' : 'mp4',
      mediaKind: MediaTrackKind.audioAndVideo,
      qualityLabel: height > 0 ? '${height}p' : 'جودة قياسية',
      bitrateBps: video.bitrateKbps != null ? video.bitrateKbps! * 1000 : null,
      estimatedBytes: combinedBytes,
      requiresConversion: false,
      isSupported: supported,
      unavailableReason: supported
          ? null
          : (unsupportedForMux
                ? 'صيغة الفيديو هذه غير مدعومة للدمج على هذا الجهاز'
                : 'لا يتوفر مسار صوتي AAC لهذا الفيديو للدمج.'),
      downloadUrl: video.url,
      mimeType: video.mimeType,
      headers: video.headers,
      needsMux: needsMux,
      unsupportedForMux: unsupportedForMux,
      muxAudioUrl: needsMux && !unsupportedForMux ? bestMuxAudio?.url : null,
      muxAudioHeaders: needsMux && !unsupportedForMux
          ? (bestMuxAudio?.headers ?? const {})
          : const {},
      muxAudioEstimatedBytes: needsMux && !unsupportedForMux
          ? audioBytes
          : null,
      codec: codec,
    );
  }

  static int _heightOf(MediaFormatOption option) {
    final match = RegExp(r'(\d+)\s*p')
        .firstMatch('${option.qualityLabel ?? ''} ${option.label}');
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }

  /// Picks the single recommended row for one resolution.
  ///
  /// A supported stream always beats an unsupported one, then a muxed
  /// progressive stream (no merge step) beats DASH video-only, then MP4/H.264
  /// wins over other containers/codecs, then the higher bitrate.
  static bool _preferVideoOption(
    MediaFormatOption candidate,
    MediaFormatOption current,
  ) {
    if (candidate.isSupported != current.isSupported) {
      return candidate.isSupported;
    }
    if (candidate.needsMux != current.needsMux) return !candidate.needsMux;
    if ((candidate.id == MediaFormatId.mp4) !=
        (current.id == MediaFormatId.mp4)) {
      return candidate.id == MediaFormatId.mp4;
    }
    if ((candidate.codec == 'H.264') != (current.codec == 'H.264')) {
      return candidate.codec == 'H.264';
    }
    return (candidate.bitrateBps ?? 0) > (current.bitrateBps ?? 0);
  }

  Future<ResolvedMediaSource> _resolveLocalFile(
    String rawInput, {
    String? hintMimeType,
  }) async {
    final parsed = Uri.tryParse(rawInput);
    if (parsed != null && parsed.scheme == 'content') {
      final ext =
          _extensionFromName(parsed.path) ??
          _extensionFromMime(hintMimeType) ??
          'm4a';
      final mime = hintMimeType ?? _mimeFromExtension(ext);
      final name = parsed.pathSegments.isNotEmpty
          ? _stripExtension(parsed.pathSegments.last)
          : 'ملف صوتي مشترك';
      final formats = buildFormatOptions(
        extension: ext,
        mimeType: mime,
        contentLength: null,
        downloadUrl: rawInput,
        canExtractM4a: _canExtractM4a(),
      );
      return ResolvedMediaSource(
        type: MediaSourceType.localMediaFile,
        rawInput: rawInput,
        normalizedUrl: rawInput,
        title: name.isEmpty ? 'ملف وسائط محلي' : name,
        author: 'ملف محلي',
        mimeType: mime,
        originalExtension: ext,
        isDownloadable: formats.any((f) => f.isSupported),
        providerName: 'ملف محلي',
        formatOptions: formats,
      );
    }

    final filePath = parsed != null && parsed.scheme == 'file'
        ? parsed.toFilePath()
        : rawInput;
    final file = File(filePath);
    if (!await file.exists()) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.invalidShare,
          stage: 'resolving',
          userMessage: 'تعذر العثور على الملف المشارك على الجهاز.',
          debugMessage: 'Local file does not exist: $filePath',
          originalExceptionType: 'FileSystemException',
          isRetryable: false,
        ),
      );
    }
    final size = await file.length();
    if (size <= 0) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.corruptedMedia,
          stage: 'resolving',
          userMessage: 'الملف المشارك فارغ أو تالف (الحجم 0 بايت).',
          debugMessage: 'Local file is 0 bytes: $filePath',
          originalExceptionType: 'FormatException',
          isRetryable: false,
        ),
      );
    }

    final fileName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : filePath.split(Platform.pathSeparator).last;
    final ext =
        _extensionFromName(fileName) ?? _extensionFromMime(hintMimeType) ?? '';
    final mime = hintMimeType ?? _mimeFromExtension(ext);
    if (!_isSupportedMediaExtension(ext) && !_isMediaMime(mime)) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unsupportedFormat,
          stage: 'resolving',
          userMessage: 'صيغة الملف المحلي غير مدعومة للاستيراد.',
          debugMessage: 'Unsupported local file ext=$ext mime=$mime',
          originalExceptionType: 'UnsupportedError',
          isRetryable: false,
        ),
      );
    }

    final effectiveExt = ext.isEmpty
        ? (_extensionFromMime(mime) ?? 'm4a')
        : ext;
    final formats = buildFormatOptions(
      extension: effectiveExt,
      mimeType: mime,
      contentLength: size,
      downloadUrl: filePath,
      canExtractM4a: _canExtractM4a(),
    );
    final title = _stripExtension(fileName);

    return ResolvedMediaSource(
      type: MediaSourceType.localMediaFile,
      rawInput: rawInput,
      normalizedUrl: filePath,
      title: title.isEmpty ? 'ملف وسائط محلي' : title,
      author: 'ملف محلي',
      mimeType: mime,
      originalExtension: effectiveExt,
      contentLength: size,
      isDownloadable: formats.any((f) => f.isSupported),
      providerName: 'ملف محلي',
      formatOptions: formats,
    );
  }

  Future<ResolvedMediaSource> _resolveDirectUrl(
    String rawInput,
    Uri initialUri,
  ) async {
    try {
      final probe = await _probeWithRedirects(initialUri);
      final status = probe.statusCode;
      if (status >= 400) {
        throw ImportException(_httpStatusFailure(status, stage: 'resolving'));
      }

      final contentType = _cleanMimeType(probe.headers['content-type']);
      if (_isHtmlOrTextPage(contentType, probe.bodyPrefix)) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.unsupportedSource,
            stage: 'resolving',
            userMessage:
                'الرابط يشير إلى صفحة ويب (HTML) وليس إلى ملف وسائط مباشر.',
            debugMessage:
                'Rejected HTML/text response from ${ImportLogger.redactUrl(probe.finalUri.toString())} '
                '(Content-Type: $contentType)',
            originalExceptionType: 'FormatException',
            httpStatus: status,
            isRetryable: false,
          ),
        );
      }

      final dispositionName = _filenameFromDisposition(
        probe.headers['content-disposition'],
      );
      final pathName = probe.finalUri.pathSegments.isNotEmpty
          ? Uri.decodeComponent(probe.finalUri.pathSegments.last)
          : '';
      final rawName = (dispositionName ?? pathName).trim();
      final extFromMime = _extensionFromMime(contentType);
      final extFromName = _extensionFromName(rawName);
      final ext = extFromMime ?? extFromName ?? '';

      if (!_isMediaMime(contentType) && !_isSupportedMediaExtension(ext)) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.unsupportedFormat,
            stage: 'resolving',
            userMessage: 'الرابط لا يوفّر ملف صوت أو فيديو بصيغة مدعومة.',
            debugMessage:
                'Unsupported media probe contentType=$contentType ext=$ext '
                'url=${ImportLogger.redactUrl(probe.finalUri.toString())}',
            originalExceptionType: 'UnsupportedError',
            httpStatus: status,
            isRetryable: false,
          ),
        );
      }

      final effectiveExt = ext.isNotEmpty ? ext : 'm4a';
      final effectiveMime = contentType ?? _mimeFromExtension(effectiveExt);
      final contentLength = _parseContentLength(probe.headers);
      final acceptRanges =
          (probe.headers['accept-ranges'] ?? '').toLowerCase().contains(
            'bytes',
          ) ||
          status == 206;

      final title = _stripExtension(rawName).isNotEmpty
          ? _stripExtension(rawName)
          : probe.finalUri.host;

      final formats = buildFormatOptions(
        extension: effectiveExt,
        mimeType: effectiveMime,
        contentLength: contentLength,
        downloadUrl: probe.finalUri.toString(),
        canExtractM4a: _canExtractM4a(),
      );

      return ResolvedMediaSource(
        type: MediaSourceType.directMediaUrl,
        rawInput: rawInput,
        normalizedUrl: probe.finalUri.toString(),
        title: title,
        author: probe.finalUri.host,
        mimeType: effectiveMime,
        originalExtension: effectiveExt,
        contentLength: contentLength,
        supportsRange: acceptRanges,
        isDownloadable: formats.any((f) => f.isSupported),
        externalOpenUrl: probe.finalUri.toString(),
        providerName: 'رابط مباشر',
        formatOptions: formats,
      );
    } on ImportException {
      rethrow;
    } on TimeoutException catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.connectionTimeout,
          stage: 'resolving',
          userMessage: 'انتهت مهلة الاتصال أثناء فحص الرابط.',
          debugMessage: e.toString(),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        ),
      );
    } on SocketException catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.networkUnavailable,
          stage: 'resolving',
          userMessage: 'تعذر الوصول إلى المصدر. تحقق من الاتصال.',
          debugMessage: e.toString(),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        ),
      );
    } on HandshakeException catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.networkUnavailable,
          stage: 'resolving',
          userMessage: 'فشل التحقق من أمان الاتصال (TLS/SSL) مع المصدر.',
          debugMessage: e.toString(),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: false,
          stackTrace: st.toString(),
        ),
      );
    } on http.ClientException catch (e, st) {
      final msg = e.message.toLowerCase();
      final isCleartext = msg.contains('cleartext');
      throw ImportException(
        ImportFailure(
          code: isCleartext
              ? ImportErrorCode.unsupportedSource
              : ImportErrorCode.networkUnavailable,
          stage: 'resolving',
          userMessage: isCleartext
              ? 'الرابط يستخدم HTTP غير المشفّر؛ يُرجى استخدام رابط HTTPS آمن.'
              : 'تعذر الوصول إلى المصدر. تحقق من الاتصال.',
          debugMessage: e.toString(),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: !isCleartext,
          stackTrace: st.toString(),
        ),
      );
    } catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unknownError,
          stage: 'resolving',
          userMessage: 'تعذر فحص رابط الوسائط. تحقق من صحته وحاول مجددًا.',
          debugMessage: e.toString(),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        ),
      );
    }
  }

  Future<_ProbeResult> _probeWithRedirects(Uri startUri) async {
    var currentUri = startUri;
    for (var hop = 0; hop < 5; hop++) {
      final headReq = http.Request('HEAD', currentUri)..followRedirects = false;
      final headStreamed = await _http.send(headReq).timeout(timeout);
      await headStreamed.stream.drain<void>();

      if (_isRedirect(headStreamed.statusCode)) {
        final location = headStreamed.headers['location'];
        if (location == null || location.trim().isEmpty) {
          return _ProbeResult(
            finalUri: currentUri,
            statusCode: headStreamed.statusCode,
            headers: headStreamed.headers,
          );
        }
        currentUri = currentUri.resolve(location.trim());
        continue;
      }

      final headMime = _cleanMimeType(headStreamed.headers['content-type']);
      final needBodySniff =
          headStreamed.statusCode == 405 ||
          headStreamed.statusCode == 501 ||
          headMime == null ||
          headMime == 'application/octet-stream' ||
          headMime == 'binary/octet-stream';

      if (!needBodySniff) {
        return _ProbeResult(
          finalUri: currentUri,
          statusCode: headStreamed.statusCode,
          headers: headStreamed.headers,
        );
      }

      // Perform a bounded ranged GET to inspect status, Content-Type, and first bytes.
      final getReq = http.Request('GET', currentUri)
        ..followRedirects = false
        ..headers['Range'] = 'bytes=0-1023';
      final getStreamed = await _http.send(getReq).timeout(timeout);

      if (_isRedirect(getStreamed.statusCode)) {
        await getStreamed.stream.drain<void>();
        final location = getStreamed.headers['location'];
        if (location == null || location.trim().isEmpty) {
          return _ProbeResult(
            finalUri: currentUri,
            statusCode: getStreamed.statusCode,
            headers: getStreamed.headers,
          );
        }
        currentUri = currentUri.resolve(location.trim());
        continue;
      }

      final prefix = await _readPrefixBytes(getStreamed.stream, maxBytes: 1024);
      return _ProbeResult(
        finalUri: currentUri,
        statusCode: getStreamed.statusCode,
        headers: getStreamed.headers,
        bodyPrefix: prefix,
      );
    }

    throw ImportException(
      ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: 'resolving',
        userMessage: 'تجاوز الرابط الحد الأقصى لإعادة التوجيه.',
        debugMessage:
            'Too many redirects from ${ImportLogger.redactUrl(startUri.toString())}',
        originalExceptionType: 'HttpException',
        isRetryable: false,
      ),
    );
  }

  static Future<List<int>> _readPrefixBytes(
    Stream<List<int>> stream, {
    required int maxBytes,
  }) async {
    final collected = <int>[];
    final sub = stream.listen(null);
    final completer = Completer<List<int>>();
    sub.onData((chunk) {
      for (final b in chunk) {
        if (collected.length >= maxBytes) break;
        collected.add(b);
      }
      if (collected.length >= maxBytes && !completer.isCompleted) {
        completer.complete(collected);
        unawaited(sub.cancel());
      }
    });
    sub.onDone(() {
      if (!completer.isCompleted) completer.complete(collected);
    });
    sub.onError((Object e, StackTrace st) {
      if (!completer.isCompleted) completer.completeError(e, st);
    });
    return completer.future;
  }

  /// Dynamically builds format options strictly matching what the source
  /// genuinely supports (never advertising fake MP3 or video-only-missing MP4).
  static List<MediaFormatOption> buildFormatOptions({
    required String extension,
    required String? mimeType,
    required int? contentLength,
    required String downloadUrl,
    required bool canExtractM4a,
  }) {
    final ext = extension.toLowerCase();
    final isVideo =
        ext == 'mp4' ||
        ext == 'webm' && (mimeType?.startsWith('video/') ?? false) ||
        ext == 'mov' ||
        ext == 'mkv' ||
        ext == 'm4v';

    if (ext == 'mp3') {
      return [
        MediaFormatOption(
          id: MediaFormatId.mp3,
          label: 'MP3',
          extension: 'mp3',
          mediaKind: MediaTrackKind.audio,
          qualityLabel: 'جودة المصدر الأصلية',
          estimatedBytes: contentLength,
          requiresConversion: false,
          isSupported: true,
          downloadUrl: downloadUrl,
          mimeType: mimeType ?? 'audio/mpeg',
        ),
        MediaFormatOption(
          id: MediaFormatId.original,
          label: 'Original (MP3)',
          extension: 'mp3',
          mediaKind: MediaTrackKind.audio,
          qualityLabel: 'الملف الأصلي دون تحويل',
          estimatedBytes: contentLength,
          requiresConversion: false,
          isSupported: true,
          downloadUrl: downloadUrl,
          mimeType: mimeType ?? 'audio/mpeg',
        ),
      ];
    }

    if (ext == 'm4a' || ext == 'aac') {
      return [
        MediaFormatOption(
          id: MediaFormatId.m4a,
          label: 'M4A',
          extension: ext,
          mediaKind: MediaTrackKind.audio,
          qualityLabel: 'جودة المصدر (AAC)',
          estimatedBytes: contentLength,
          requiresConversion: false,
          isSupported: true,
          downloadUrl: downloadUrl,
          mimeType: mimeType ?? 'audio/mp4',
        ),
        MediaFormatOption(
          id: MediaFormatId.original,
          label: 'Original (${ext.toUpperCase()})',
          extension: ext,
          mediaKind: MediaTrackKind.audio,
          qualityLabel: 'الملف الأصلي دون تحويل',
          estimatedBytes: contentLength,
          requiresConversion: false,
          isSupported: true,
          downloadUrl: downloadUrl,
          mimeType: mimeType ?? 'audio/mp4',
        ),
      ];
    }

    if (ext == 'mp4' || ext == 'm4v' || ext == 'mov') {
      return [
        MediaFormatOption(
          id: MediaFormatId.m4a,
          label: 'M4A (صوت فقط)',
          extension: 'm4a',
          mediaKind: MediaTrackKind.audio,
          qualityLabel: 'استخراج مسار الصوت AAC دون فقدان جودة',
          estimatedBytes: contentLength != null ? (contentLength ~/ 4) : null,
          requiresConversion: true,
          isSupported: canExtractM4a,
          unavailableReason: canExtractM4a
              ? null
              : 'استخراج M4A من الفيديو متاح على أجهزة Android فقط.',
          downloadUrl: downloadUrl,
          mimeType: 'audio/mp4',
        ),
        MediaFormatOption(
          id: MediaFormatId.mp4,
          label: 'MP4',
          extension: 'mp4',
          mediaKind: MediaTrackKind.audioAndVideo,
          qualityLabel: 'فيديو + صوت بجودة المصدر',
          estimatedBytes: contentLength,
          requiresConversion: false,
          isSupported: true,
          downloadUrl: downloadUrl,
          mimeType: mimeType ?? 'video/mp4',
        ),
        MediaFormatOption(
          id: MediaFormatId.original,
          label: 'Original (${ext.toUpperCase()})',
          extension: ext,
          mediaKind: isVideo
              ? MediaTrackKind.audioAndVideo
              : MediaTrackKind.audio,
          qualityLabel: 'الملف الأصلي دون تحويل',
          estimatedBytes: contentLength,
          requiresConversion: false,
          isSupported: true,
          downloadUrl: downloadUrl,
          mimeType: mimeType ?? 'video/mp4',
        ),
      ];
    }

    if (ext == 'webm') {
      return [
        MediaFormatOption(
          id: MediaFormatId.webm,
          label: 'WebM',
          extension: 'webm',
          mediaKind: isVideo
              ? MediaTrackKind.audioAndVideo
              : MediaTrackKind.audio,
          qualityLabel: 'جودة المصدر الأصلية',
          estimatedBytes: contentLength,
          requiresConversion: false,
          isSupported: true,
          downloadUrl: downloadUrl,
          mimeType: mimeType ?? (isVideo ? 'video/webm' : 'audio/webm'),
        ),
        MediaFormatOption(
          id: MediaFormatId.original,
          label: 'Original (WebM)',
          extension: 'webm',
          mediaKind: isVideo
              ? MediaTrackKind.audioAndVideo
              : MediaTrackKind.audio,
          qualityLabel: 'الملف الأصلي دون تحويل',
          estimatedBytes: contentLength,
          requiresConversion: false,
          isSupported: true,
          downloadUrl: downloadUrl,
          mimeType: mimeType ?? (isVideo ? 'video/webm' : 'audio/webm'),
        ),
        if (isVideo)
          const MediaFormatOption(
            id: MediaFormatId.m4a,
            label: 'M4A (صوت فقط)',
            extension: 'm4a',
            mediaKind: MediaTrackKind.audio,
            qualityLabel: 'غير متاح لمصدر WebM',
            requiresConversion: true,
            isSupported: false,
            unavailableReason: 'حاوية WebM تستخدم Opus/Vorbis ولا يمكن تحويلها إلى M4A بدون ترميز إضافي.',
          ),
      ];
    }

    // Other supported audio containers (FLAC, WAV, OGG, OPUS, etc.).
    return [
      MediaFormatOption(
        id: MediaFormatId.original,
        label: 'Original (${ext.toUpperCase()})',
        extension: ext,
        mediaKind: isVideo
            ? MediaTrackKind.audioAndVideo
            : MediaTrackKind.audio,
        qualityLabel: 'الملف الأصلي دون تحويل',
        estimatedBytes: contentLength,
        requiresConversion: false,
        isSupported: true,
        downloadUrl: downloadUrl,
        mimeType: mimeType ?? _mimeFromExtension(ext),
      ),
    ];
  }

  static ImportFailure _httpStatusFailure(int status, {required String stage}) {
    if (status == 404) {
      return ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: stage,
        httpStatus: status,
        userMessage: 'الملف غير موجود على الخادم (404).',
        debugMessage: 'HTTP 404 Not Found',
        originalExceptionType: 'HttpException',
        isRetryable: false,
      );
    }
    if (status == 403) {
      return ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: stage,
        httpStatus: status,
        userMessage: 'تم رفض الوصول من المصدر (403). قد يتطلب تصريحًا أو انتهت صلاحية الرابط.',
        debugMessage: 'HTTP 403 Forbidden',
        originalExceptionType: 'HttpException',
        isRetryable: false,
      );
    }
    if (status == 401) {
      return ImportFailure(
        code: ImportErrorCode.permissionDenied,
        stage: stage,
        httpStatus: status,
        userMessage: 'يتطلب المصدر تسجيل الدخول أو تصريح وصول (401).',
        debugMessage: 'HTTP 401 Unauthorized',
        originalExceptionType: 'HttpException',
        isRetryable: false,
      );
    }
    if (status == 429) {
      return ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: stage,
        httpStatus: status,
        userMessage: 'الخادم يقيّد الطلبات مؤقتًا (429). حاول بعد قليل.',
        debugMessage: 'HTTP 429 Too Many Requests',
        originalExceptionType: 'HttpException',
        isRetryable: true,
      );
    }
    if (status >= 500) {
      return ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: stage,
        httpStatus: status,
        userMessage: 'حدث خطأ مؤقت في الخادم ($status). حاول لاحقًا.',
        debugMessage: 'HTTP $status Server Error',
        originalExceptionType: 'HttpException',
        isRetryable: true,
      );
    }
    return ImportFailure(
      code: ImportErrorCode.remoteHttpError,
      stage: stage,
      httpStatus: status,
      userMessage: 'فشل الطلب برمز استجابة HTTP $status.',
      debugMessage: 'HTTP $status',
      originalExceptionType: 'HttpException',
      isRetryable: false,
    );
  }

  static bool _looksLikeLocalInput(String input) {
    if (input.startsWith('file://') || input.startsWith('content://')) {
      return true;
    }
    if (input.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(input)) {
      return true;
    }
    return false;
  }

  static bool _isRedirect(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;

  static String? _cleanMimeType(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return raw.split(';').first.trim().toLowerCase();
  }

  static bool _isHtmlOrTextPage(String? contentType, List<int> prefix) {
    if (contentType == 'text/html' ||
        contentType == 'application/xhtml+xml' ||
        contentType == 'text/plain' ||
        contentType == 'application/json') {
      return true;
    }
    if (prefix.isNotEmpty) {
      final head = utf8
          .decode(prefix, allowMalformed: true)
          .trimLeft()
          .toLowerCase();
      if (head.startsWith('<!doctype') ||
          head.startsWith('<html') ||
          head.startsWith('<head') ||
          head.startsWith('<body') ||
          head.startsWith('<?xml')) {
        return true;
      }
    }
    return false;
  }

  static bool _isMediaMime(String? mime) {
    if (mime == null) return false;
    return mime.startsWith('audio/') || mime.startsWith('video/');
  }

  static const Set<String> _supportedMediaExtensions = {
    'mp3',
    'm4a',
    'aac',
    'wav',
    'flac',
    'ogg',
    'opus',
    'mp4',
    'm4v',
    'mov',
    'webm',
    'mkv',
  };

  static bool _isSupportedMediaExtension(String ext) =>
      _supportedMediaExtensions.contains(ext.toLowerCase());

  static String? _extensionFromMime(String? mime) {
    switch (mime) {
      case 'audio/mpeg':
      case 'audio/mp3':
        return 'mp3';
      case 'audio/mp4':
      case 'audio/m4a':
      case 'audio/x-m4a':
        return 'm4a';
      case 'audio/aac':
        return 'aac';
      case 'audio/wav':
      case 'audio/x-wav':
      case 'audio/wave':
        return 'wav';
      case 'audio/flac':
      case 'audio/x-flac':
        return 'flac';
      case 'audio/ogg':
      case 'application/ogg':
        return 'ogg';
      case 'audio/opus':
        return 'opus';
      case 'audio/webm':
      case 'video/webm':
        return 'webm';
      case 'video/mp4':
        return 'mp4';
      case 'video/quicktime':
        return 'mov';
      case 'video/x-matroska':
        return 'mkv';
      default:
        return null;
    }
  }

  static String _mimeFromExtension(String ext) {
    switch (ext.toLowerCase()) {
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
        return 'audio/mp4';
      case 'aac':
        return 'audio/aac';
      case 'wav':
        return 'audio/wav';
      case 'flac':
        return 'audio/flac';
      case 'ogg':
        return 'audio/ogg';
      case 'opus':
        return 'audio/opus';
      case 'webm':
        return 'audio/webm';
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'mkv':
        return 'video/x-matroska';
      default:
        return 'application/octet-stream';
    }
  }

  static String? _extensionFromName(String name) {
    final clean = name.split('?').first.split('#').first.trim();
    final dot = clean.lastIndexOf('.');
    if (dot < 0 || dot == clean.length - 1) return null;
    return clean.substring(dot + 1).toLowerCase();
  }

  static String _stripExtension(String name) {
    final clean = name.trim();
    final dot = clean.lastIndexOf('.');
    if (dot <= 0) return clean;
    return clean.substring(0, dot);
  }

  static String? _filenameFromDisposition(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    final utf8Match = RegExp(r"filename\*\s*=\s*(?:UTF-8''|utf-8'')([^;]+)")
        .firstMatch(header);
    if (utf8Match != null) {
      return Uri.decodeComponent(
        utf8Match.group(1)!.trim().replaceAll('"', ''),
      );
    }
    final plainMatch = RegExp(r'filename\s*=\s*"?([^";]+)"?')
        .firstMatch(header);
    return plainMatch?.group(1)?.trim();
  }

  static int? _parseContentLength(Map<String, String> headers) {
    final contentRange = headers['content-range'];
    if (contentRange != null) {
      final slash = contentRange.lastIndexOf('/');
      if (slash >= 0) {
        final total = int.tryParse(contentRange.substring(slash + 1).trim());
        if (total != null && total > 0) return total;
      }
    }
    final raw = headers['content-length'];
    if (raw == null) return null;
    final parsed = int.tryParse(raw.trim());
    return (parsed != null && parsed > 0) ? parsed : null;
  }
}

class _ProbeResult {
  final Uri finalUri;
  final int statusCode;
  final Map<String, String> headers;
  final List<int> bodyPrefix;

  const _ProbeResult({
    required this.finalUri,
    required this.statusCode,
    required this.headers,
    this.bodyPrefix = const [],
  });
}

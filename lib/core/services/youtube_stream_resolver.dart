import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'import_failure.dart';
import 'import_logger.dart';
import 'youtube_backend_options.dart';

const String defaultStreamUserAgent =
    'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36';

String _containerForMimeType(String mimeType) {
  return mimeType.toLowerCase().contains('webm') ? 'webm' : 'mp4';
}

bool _isMuxableVideoCodec(String codecs) {
  final normalized = codecs.trim().toLowerCase();
  return normalized.startsWith('avc1') ||
      normalized.startsWith('hev1') ||
      normalized.startsWith('hvc1');
}

int _videoCodecRank(String codecs) {
  final normalized = codecs.trim().toLowerCase();
  if (normalized.startsWith('avc1')) return 0;
  if (normalized.startsWith('hev1') || normalized.startsWith('hvc1')) return 1;
  return 2;
}

Map<String, String> _parseHeaders(Object? raw) {
  final out = <String, String>{};
  if (raw is Map) {
    raw.forEach((k, v) {
      if (k != null && v != null) {
        final key = k.toString().trim();
        final value = v.toString().trim();
        if (key.isNotEmpty && value.isNotEmpty) {
          out[key] = value;
        }
      }
    });
  }
  return out;
}

/// Audio stream candidate extracted for a YouTube video.
class YouTubeAudioStreamOption {
  final String url;
  final String mimeType;
  final int? bitrateKbps;
  final int? approxBytes;
  final bool isM4a;
  final String label;
  final Map<String, String> headers;

  const YouTubeAudioStreamOption({
    required this.url,
    required this.mimeType,
    this.bitrateKbps,
    this.approxBytes,
    required this.isM4a,
    required this.label,
    this.headers = const {},
  });

  String get containerKey => isM4a ? 'm4a' : 'webm';

  factory YouTubeAudioStreamOption.fromMap(Map<String, dynamic> map) {
    final mime = (map['mimeType'] ?? 'audio/mp4').toString();
    final container = (map['container'] ?? '').toString().toLowerCase();
    final isM4a =
        (map['isM4a'] as bool?) ??
        (container == 'm4a' ||
            mime.toLowerCase().contains('mp4') ||
            mime.toLowerCase().contains('aac'));
    final bitrate = (map['bitrateKbps'] as num?)?.toInt();
    final label = (map['label'] ?? '').toString().trim();
    final headers = _parseHeaders(map['headers']);
    return YouTubeAudioStreamOption(
      url: (map['url'] ?? '').toString(),
      mimeType: mime,
      bitrateKbps: bitrate,
      approxBytes: (map['approxBytes'] as num?)?.toInt(),
      isM4a: isM4a,
      label: label.isNotEmpty
          ? label
          : (isM4a ? 'M4A' : 'WebM') +
                (bitrate != null && bitrate > 0 ? ' • $bitrate kbps' : ''),
      headers: headers,
    );
  }
}

/// Video stream candidate extracted for a YouTube video.
class YouTubeVideoStreamOption {
  final String url;
  final String mimeType;
  final int? heightP;
  final int? fps;
  final int? bitrateKbps;
  final int? approxBytes;
  final bool isVideoOnly;
  final String codec;
  final String codecs;
  final bool? _isMuxable;
  final String label;
  final Map<String, String> headers;

  const YouTubeVideoStreamOption({
    required this.url,
    required this.mimeType,
    this.heightP,
    this.fps,
    this.bitrateKbps,
    this.approxBytes,
    this.isVideoOnly = false,
    this.codec = '',
    this.codecs = '',
    bool? isMuxable,
    required this.label,
    this.headers = const {},
    // ignore: prefer_initializing_formals
  }) : _isMuxable = isMuxable;

  String get containerKey => _containerForMimeType(mimeType);

  String get _rawCodecs {
    final explicit = codecs.trim();
    return explicit.isNotEmpty ? explicit : codec.trim();
  }

  /// True only for MP4 H.264/HEVC video streams that the native MediaMuxer
  /// can reliably combine with AAC audio. When older payloads omit codec
  /// metadata, preserve the legacy MP4 assumption.
  bool get isMuxable {
    final explicit = _isMuxable;
    if (explicit != null) return explicit;
    final raw = _rawCodecs;
    if (raw.isNotEmpty) {
      return containerKey == 'mp4' && _isMuxableVideoCodec(raw);
    }
    return containerKey == 'mp4';
  }

  /// Video-only streams whose codec/container cannot be muxed by the native
  /// Android muxer are marked unsupported instead of failing after download.
  bool get unsupportedForMux => isVideoOnly && !isMuxable;

  factory YouTubeVideoStreamOption.fromMap(Map<String, dynamic> map) {
    final heightP = (map['heightP'] as num?)?.toInt();
    final bitrateKbps = (map['bitrateKbps'] as num?)?.toInt();
    final label = (map['label'] ?? '').toString().trim();
    final headers = _parseHeaders(map['headers']);
    final mime = (map['mimeType'] ?? 'video/mp4').toString();
    final rawCodec = (map['codecs'] ?? map['codec'] ?? '').toString().trim();
    final explicitMuxable = map['isMuxable'];
    bool? isMuxable;
    if (explicitMuxable is bool) {
      isMuxable = explicitMuxable;
    } else if (map.containsKey('codecs') || map.containsKey('codec')) {
      isMuxable =
          _containerForMimeType(mime) == 'mp4' &&
          _isMuxableVideoCodec(rawCodec);
    }
    return YouTubeVideoStreamOption(
      url: (map['url'] ?? '').toString(),
      mimeType: mime,
      heightP: heightP,
      fps: (map['fps'] as num?)?.toInt(),
      bitrateKbps: bitrateKbps,
      approxBytes: (map['approxBytes'] as num?)?.toInt(),
      isVideoOnly: (map['isVideoOnly'] as bool?) ?? false,
      codec: rawCodec,
      codecs: rawCodec,
      isMuxable: isMuxable,
      label: label.isNotEmpty
          ? label
          : (heightP != null ? 'MP4 • ${heightP}p' : 'MP4'),
      headers: headers,
    );
  }
}

/// Resolved metadata + downloadable streams for a YouTube video.
class YouTubeResolutionResult {
  final String title;
  final String author;
  final int? durationMs;
  final String? thumbnailUrl;
  final List<YouTubeAudioStreamOption> audioStreams;
  final List<YouTubeVideoStreamOption> videoStreams;
  final String resolverBackend;

  const YouTubeResolutionResult({
    required this.title,
    required this.author,
    this.durationMs,
    this.thumbnailUrl,
    required this.audioStreams,
    required this.videoStreams,
    this.resolverBackend = 'newpipe',
  });

  bool get hasDownloadableStreams =>
      audioStreams.isNotEmpty || videoStreams.isNotEmpty;

  /// Applies metadata from a secondary extractor without replacing streams.
  YouTubeResolutionResult withMetadataFrom(YouTubeResolutionResult metadata) {
    final titleNeedsFallback = title.trim().isEmpty || title == 'فيديو يوتيوب';
    final authorNeedsFallback = author.trim().isEmpty || author == 'YouTube';
    return YouTubeResolutionResult(
      title: titleNeedsFallback ? metadata.title : title,
      author: authorNeedsFallback ? metadata.author : author,
      durationMs: durationMs ?? metadata.durationMs,
      thumbnailUrl: thumbnailUrl ?? metadata.thumbnailUrl,
      audioStreams: audioStreams,
      videoStreams: videoStreams,
      resolverBackend: resolverBackend,
    );
  }

  /// Keeps every distinct audio bitrate, grouped as M4A/AAC first then
  /// WebM/Opus, each group sorted by descending bitrate.
  static List<YouTubeAudioStreamOption> sortAudioStreams(
    Iterable<YouTubeAudioStreamOption> raw,
  ) {
    final seenUrls = <String>{};
    final out = <YouTubeAudioStreamOption>[];
    for (final stream in raw) {
      if (stream.url.isEmpty) continue;
      if (!seenUrls.add(stream.url)) continue;
      out.add(stream);
    }
    out.sort((a, b) {
      if (a.isM4a != b.isM4a) return a.isM4a ? -1 : 1;
      return (b.bitrateKbps ?? 0).compareTo(a.bitrateKbps ?? 0);
    });
    return out;
  }

  /// Keeps one stream per `(container, heightP, isVideoOnly)` combination so
  /// every resolution is listed while identical rows are avoided. Muxed streams
  /// stay first, then muxable video-only streams (H.264/HEVC in MP4), then
  /// unsupported video-only streams (VP9/AV1/WebM). Within each tier the
  /// highest resolution and most compatible codec win.
  static List<YouTubeVideoStreamOption> sortVideoStreams(
    Iterable<YouTubeVideoStreamOption> raw,
  ) {
    final bestByKey = <String, YouTubeVideoStreamOption>{};
    for (final stream in raw) {
      if (stream.url.isEmpty) continue;
      final key =
          '${stream.containerKey}:${stream.heightP ?? 0}:${stream.isVideoOnly}';
      final current = bestByKey[key];
      if (current == null || _isBetterVideo(stream, current)) {
        bestByKey[key] = stream;
      }
    }
    final out = bestByKey.values.toList();
    out.sort((a, b) {
      final byTier = _videoSortTier(a).compareTo(_videoSortTier(b));
      if (byTier != 0) return byTier;
      final byHeight = (b.heightP ?? 0).compareTo(a.heightP ?? 0);
      if (byHeight != 0) return byHeight;
      final byCodec = _videoCodecRank(a._rawCodecs)
          .compareTo(_videoCodecRank(b._rawCodecs));
      if (byCodec != 0) return byCodec;
      if (a.isVideoOnly != b.isVideoOnly) return a.isVideoOnly ? 1 : -1;
      return (b.bitrateKbps ?? 0).compareTo(a.bitrateKbps ?? 0);
    });
    return out;
  }

  static int _videoSortTier(YouTubeVideoStreamOption stream) {
    if (!stream.isVideoOnly) return 0;
    if (stream.isMuxable) return 1;
    return 2;
  }

  static bool _isBetterVideo(
    YouTubeVideoStreamOption candidate,
    YouTubeVideoStreamOption current,
  ) {
    if (candidate.isMuxable != current.isMuxable) {
      return candidate.isMuxable;
    }
    final candidateRank = _videoCodecRank(candidate._rawCodecs);
    final currentRank = _videoCodecRank(current._rawCodecs);
    if (candidateRank != currentRank) return candidateRank < currentRank;
    final cBitrate = candidate.bitrateKbps ?? 0;
    final curBitrate = current.bitrateKbps ?? 0;
    if (cBitrate != curBitrate) return cBitrate > curBitrate;
    return (candidate.approxBytes ?? 0) > (current.approxBytes ?? 0);
  }

  factory YouTubeResolutionResult.fromNativeMap(Map<String, dynamic> map) {
    final rawAudio = (map['audioStreams'] as List?) ?? const [];
    final rawVideo = (map['videoStreams'] as List?) ?? const [];

    final audio = sortAudioStreams(
      rawAudio.whereType<Map>().map(
        (e) => YouTubeAudioStreamOption.fromMap(e.cast<String, dynamic>()),
      ),
    );
    final video = sortVideoStreams(
      rawVideo.whereType<Map>().map(
        (e) => YouTubeVideoStreamOption.fromMap(e.cast<String, dynamic>()),
      ),
    );
    _logResolvedCounts(audio, video);

    return YouTubeResolutionResult(
      title: (map['title'] ?? 'فيديو يوتيوب').toString().trim(),
      author: (map['author'] ?? 'YouTube').toString().trim(),
      durationMs: (map['durationMs'] as num?)?.toInt(),
      thumbnailUrl: map['thumbnailUrl'] as String?,
      audioStreams: audio,
      videoStreams: video,
      resolverBackend: (map['resolverBackend'] ?? 'newpipe').toString(),
    );
  }

  factory YouTubeResolutionResult.fromPipedJson(
    Map<String, dynamic> json, {
    required String videoId,
  }) {
    final durationSec = (json['duration'] as num?)?.toInt();
    final rawAudio = (json['audioStreams'] as List?) ?? const [];
    final rawVideo = (json['videoStreams'] as List?) ?? const [];
    const pipedHeaders = {'User-Agent': defaultStreamUserAgent};

    final audioRawList = <YouTubeAudioStreamOption>[];
    for (final item in rawAudio.whereType<Map>()) {
      final m = item.cast<String, dynamic>();
      final url = (m['url'] ?? '').toString();
      if (url.isEmpty) continue;
      final mime = (m['mimeType'] ?? 'audio/mp4').toString();
      final isM4a =
          mime.toLowerCase().contains('mp4') ||
          mime.toLowerCase().contains('aac') ||
          (m['codec'] ?? '').toString().toLowerCase().contains('mp4a');
      final rawBitrate = (m['bitrate'] as num?)?.toInt();
      final bitrateKbps = rawBitrate != null && rawBitrate > 1000
          ? (rawBitrate / 1000).round()
          : rawBitrate;
      final contentLength = (m['contentLength'] as num?)?.toInt();
      final approxBytes = (contentLength != null && contentLength > 0)
          ? contentLength
          : (bitrateKbps != null && durationSec != null && durationSec > 0
                ? (bitrateKbps * 1000 * durationSec) ~/ 8
                : null);
      final extLabel = isM4a ? 'M4A' : 'WebM';
      audioRawList.add(
        YouTubeAudioStreamOption(
          url: url,
          mimeType: mime,
          bitrateKbps: bitrateKbps,
          approxBytes: approxBytes,
          isM4a: isM4a,
          label: bitrateKbps != null
              ? '$extLabel • $bitrateKbps kbps'
              : extLabel,
          headers: pipedHeaders,
        ),
      );
    }

    final videoRawList = <YouTubeVideoStreamOption>[];
    for (final item in rawVideo.whereType<Map>()) {
      final m = item.cast<String, dynamic>();
      final url = (m['url'] ?? '').toString();
      final videoOnly = (m['videoOnly'] as bool?) ?? false;
      if (url.isEmpty) continue;
      final mime = (m['mimeType'] ?? 'video/mp4').toString();
      final container = _containerForMimeType(mime);
      final rawCodec = (m['codecs'] ?? m['codec'] ?? '').toString().trim();
      final height = (m['height'] as num?)?.toInt();
      final quality = (m['quality'] ?? '').toString();
      final parsedHeight =
          height ??
          int.tryParse(RegExp(r'(\d+)').firstMatch(quality)?.group(1) ?? '');
      final contentLength = (m['contentLength'] as num?)?.toInt();
      final bitrate = (m['bitrate'] as num?)?.toInt();
      final bitrateKbps = bitrate != null && bitrate > 1000
          ? (bitrate / 1000).round()
          : bitrate;
      final approxBytes = (contentLength != null && contentLength > 0)
          ? contentLength
          : (bitrate != null && durationSec != null && durationSec > 0
                ? (bitrate * durationSec) ~/ 8
                : null);
      final labelPrefix = container == 'webm' ? 'WebM' : 'MP4';
      final resLabel = parsedHeight != null ? '${parsedHeight}p' : labelPrefix;
      final bool isMuxable = rawCodec.isEmpty
          ? (container == 'mp4')
          : (container == 'mp4' && _isMuxableVideoCodec(rawCodec));
      videoRawList.add(
        YouTubeVideoStreamOption(
          url: url,
          mimeType: mime,
          heightP: parsedHeight,
          bitrateKbps: bitrateKbps,
          approxBytes: approxBytes,
          isVideoOnly: videoOnly,
          codec: rawCodec,
          codecs: rawCodec,
          isMuxable: isMuxable,
          label: '$labelPrefix • $resLabel',
          headers: pipedHeaders,
        ),
      );
    }

    final title = (json['title'] ?? '').toString().trim();
    final author = (json['uploader'] ?? '').toString().trim();
    final thumb = (json['thumbnailUrl'] ?? '').toString().trim();

    final audio = sortAudioStreams(audioRawList);
    final video = sortVideoStreams(videoRawList);
    _logResolvedCounts(audio, video);

    return YouTubeResolutionResult(
      title: title.isEmpty ? 'فيديو يوتيوب' : title,
      author: author.isEmpty ? 'YouTube' : author,
      durationMs: durationSec != null && durationSec > 0
          ? durationSec * 1000
          : null,
      thumbnailUrl: thumb.isNotEmpty
          ? thumb
          : 'https://img.youtube.com/vi/$videoId/hqdefault.jpg',
      audioStreams: audio,
      videoStreams: video,
      resolverBackend: 'piped',
    );
  }

  static void _logResolvedCounts(
    List<YouTubeAudioStreamOption> audio,
    List<YouTubeVideoStreamOption> video,
  ) {
    final muxed = video.where((v) => !v.isVideoOnly).length;
    final videoOnly = video.length - muxed;
    debugPrint(
      'YT_RESOLVE: audio=${audio.length} video=${video.length} '
      'muxed=$muxed videoOnly=$videoOnly',
    );
  }
}

/// Resolves YouTube formats through the Android yt-dlp engine or fallback API.
abstract class YouTubeStreamResolver {
  Future<YouTubeResolutionResult> resolve({
    required String videoId,
    required String url,
  });
}

/// Native Android resolver backed by NewPipeExtractor (primary) with yt-dlp
/// fallback, over [MethodChannel].
///
/// Successful resolutions are cached per video id for [cacheTtl] so sharing
/// the same link again shows formats instantly.
class YouTubeNativeResolver implements YouTubeStreamResolver {
  static const MethodChannel _channel = MethodChannel(
    'com.example.melo/youtube_resolver',
  );
  static const Duration cacheTtl = Duration(minutes: 30);
  static final Map<String, _CachedResolution> _cache = {};

  final Duration timeout;

  // A cold yt-dlp fallback may initialize Python and extract formats; the
  // device measured ~27 s. NewPipe has its own 15 s native timeout.
  const YouTubeNativeResolver({this.timeout = const Duration(minutes: 2)});

  static void clearCache() => _cache.clear();

  @override
  Future<YouTubeResolutionResult> resolve({
    required String videoId,
    required String url,
  }) async {
    final cached = _cache[videoId];
    if (cached != null && DateTime.now().difference(cached.at) < cacheTtl) {
      ImportLogger.logInfo(
        stage: 'resolving',
        operation: 'youtube_resolve_cache_hit',
        sourceType: 'youtube_link',
        message:
            'videoIdPresent=true age_s=${DateTime.now().difference(cached.at).inSeconds}',
      );
      return cached.result;
    }
    final debug = await YouTubeBackendOptions.load();
    try {
      final raw = await _channel
          .invokeMethod<dynamic>('resolve', {
            'videoId': videoId,
            'url': url,
            if (kDebugMode) 'backend': debug.backend,
            if (kDebugMode) 'ytdlpClient': debug.ytDlpClient,
          })
          .timeout(timeout);

      if (raw is! Map) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.metadataResolutionFailed,
            stage: 'resolving',
            userMessage: 'استجابة غير متوقعة من محرك استخراج YouTube.',
            debugMessage: 'Native youtube_resolver returned non-map response',
            originalExceptionType: 'FormatException',
            isRetryable: true,
          ),
        );
      }

      final map = raw.cast<String, dynamic>();
      final errorCode = map['errorCode'] as String?;
      if (errorCode != null && errorCode.isNotEmpty) {
        if (map['metadataOnly'] == true) {
          // Keep the NewPipe metadata while Composite tries Piped for formats.
          return YouTubeResolutionResult.fromNativeMap(map);
        }
        final errorMessage = (map['errorMessage'] ?? '').toString();
        throw ImportException(_mapNativeError(errorCode, errorMessage));
      }

      final parsed = YouTubeResolutionResult.fromNativeMap(map);
      ImportLogger.logInfo(
        stage: 'resolving',
        operation: 'youtube_resolve_backend',
        sourceType: 'youtube_link',
        message:
            'backend=${parsed.resolverBackend} audio=${parsed.audioStreams.length} '
            'video=${parsed.videoStreams.length} '
            'debugBackend=${debug.backend} '
            'client=${debug.ytDlpClient.isEmpty ? "default" : debug.ytDlpClient}',
      );
      if (!parsed.hasDownloadableStreams) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.unsupportedSource,
            stage: 'resolving',
            userMessage: 'لم يتم العثور على مسارات صوت أو فيديو قابلة للتنزيل.',
            debugMessage:
                'yt-dlp returned audio=${parsed.audioStreams.length} '
                'video=${parsed.videoStreams.length} (no_video_streams)',
            originalExceptionType: 'StateError',
            isRetryable: true,
          ),
        );
      }
      if (parsed.videoStreams.isEmpty) {
        debugPrint('YT_RESOLVE: video=0 (no_video_streams)');
      }
      _cache[videoId] = _CachedResolution(parsed, DateTime.now());
      return parsed;
    } on ImportException {
      rethrow;
    } on TimeoutException catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.connectionTimeout,
          stage: 'resolving',
          userMessage: 'انتهت مهلة تحليل الفيديو من YouTube.',
          debugMessage: ImportLogger.redactText(e.toString()),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        ),
      );
    } on MissingPluginException catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unsupportedSource,
          stage: 'resolving',
          userMessage: 'محرك استخراج YouTube غير متاح على هذه المنصة.',
          debugMessage: e.toString(),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: false,
          stackTrace: st.toString(),
        ),
      );
    } on PlatformException catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.metadataResolutionFailed,
          stage: 'resolving',
          userMessage: 'تعذر تحليل مسارات YouTube.',
          debugMessage: ImportLogger.redactText('${e.code}: ${e.message}'),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        ),
      );
    }
  }

  static ImportFailure _mapNativeError(String code, String rawMessage) {
    final safeDebug = ImportLogger.redactText(rawMessage);
    return switch (code) {
      'live_stream' => ImportFailure(
        code: ImportErrorCode.unsupportedSource,
        stage: 'resolving',
        userMessage: 'البث المباشر غير مدعوم للتنزيل داخل Voxa.',
        debugMessage: safeDebug,
        originalExceptionType: 'LiveStreamException',
        isRetryable: false,
      ),
      'age_restricted' => ImportFailure(
        code: ImportErrorCode.permissionDenied,
        stage: 'resolving',
        userMessage: 'الفيديو مقيّد بالعمر ويتطلب تسجيل الدخول في YouTube.',
        debugMessage: safeDebug,
        originalExceptionType: 'AgeRestrictedContentException',
        isRetryable: false,
      ),
      'region_blocked' => ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: 'resolving',
        userMessage: 'الفيديو محجوب في منطقتك الجغرافية.',
        debugMessage: safeDebug,
        originalExceptionType: 'GeographicRestrictionException',
        isRetryable: false,
      ),
      'paid_content' || 'private_content' || 'unavailable' => ImportFailure(
        code: ImportErrorCode.unsupportedSource,
        stage: 'resolving',
        userMessage: rawMessage.isNotEmpty
            ? rawMessage
            : 'الفيديو غير متاح للتنزيل.',
        debugMessage: safeDebug,
        originalExceptionType: 'ContentNotAvailableException',
        isRetryable: false,
      ),
      'rate_limited' => ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: 'resolving',
        httpStatus: 429,
        userMessage: 'قيّد YouTube الطلبات مؤقتًا (429). يمكنك فتح الفيديو في YouTube أو المحاولة لاحقًا.',
        debugMessage: safeDebug,
        originalExceptionType: 'ReCaptchaException',
        isRetryable: true,
      ),
      'network_error' => ImportFailure(
        code: ImportErrorCode.networkUnavailable,
        stage: 'resolving',
        userMessage: 'تعذر الاتصال بـ YouTube. تحقق من شبكة الإنترنت.',
        debugMessage: safeDebug,
        originalExceptionType: 'IOException',
        isRetryable: true,
      ),
      'no_video_streams' => ImportFailure(
        code: ImportErrorCode.unsupportedSource,
        stage: 'resolving',
        userMessage: 'لم يتم العثور على مسارات فيديو قابلة للتنزيل.',
        debugMessage: safeDebug.isEmpty ? 'no_video_streams' : safeDebug,
        originalExceptionType: 'StreamExtractException',
        isRetryable: false,
      ),
      'timeout' => ImportFailure(
        code: ImportErrorCode.connectionTimeout,
        stage: 'resolving',
        userMessage: 'انتهت مهلة تحليل الفيديو من YouTube.',
        debugMessage: safeDebug.isEmpty ? 'newpipe_timeout' : safeDebug,
        originalExceptionType: 'TimeoutException',
        isRetryable: true,
      ),
      _ => ImportFailure(
        code: ImportErrorCode.metadataResolutionFailed,
        stage: 'resolving',
        userMessage: 'تعذر استخراج روابط التنزيل من YouTube حاليًا. يمكنك فتح الفيديو في YouTube.',
        debugMessage: safeDebug,
        originalExceptionType: 'ExtractionException',
        isRetryable: true,
      ),
    };
  }
}

/// One successful native resolution kept for [YouTubeNativeResolver.cacheTtl].
class _CachedResolution {
  final YouTubeResolutionResult result;
  final DateTime at;

  const _CachedResolution(this.result, this.at);
}

/// Optional Piped API fallback resolver in Dart using `http.Client`.
class PipedYouTubeFallbackResolver implements YouTubeStreamResolver {
  static const List<String> defaultInstances = ['https://pipedapi.kavin.rocks'];

  final http.Client _http;
  final List<String> instances;
  final Duration timeout;

  PipedYouTubeFallbackResolver({
    http.Client? httpClient,
    this.instances = defaultInstances,
    this.timeout = const Duration(seconds: 12),
  }) : _http = httpClient ?? http.Client();

  @override
  Future<YouTubeResolutionResult> resolve({
    required String videoId,
    required String url,
  }) async {
    Object? lastError;
    StackTrace? lastStack;

    for (final base in instances) {
      final cleanBase = base.endsWith('/')
          ? base.substring(0, base.length - 1)
          : base;
      final endpoint = Uri.parse('$cleanBase/streams/$videoId');
      try {
        final response = await _http.get(endpoint).timeout(timeout);
        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            if (decoded['livestream'] == true) {
              throw ImportException(
                ImportFailure(
                  code: ImportErrorCode.unsupportedSource,
                  stage: 'resolving',
                  userMessage: 'البث المباشر غير مدعوم للتنزيل داخل Voxa.',
                  debugMessage: 'Piped reported livestream=true',
                  originalExceptionType: 'LiveStreamException',
                  isRetryable: false,
                ),
              );
            }
            final result = YouTubeResolutionResult.fromPipedJson(
              decoded,
              videoId: videoId,
            );
            if (result.hasDownloadableStreams) {
              return result;
            }
          }
        } else if (response.statusCode == 403 || response.statusCode == 429) {
          lastError = ImportException(
            ImportFailure(
              code: ImportErrorCode.remoteHttpError,
              stage: 'resolving',
              httpStatus: response.statusCode,
              userMessage: 'تم رفض طلب الاستخراج (${response.statusCode}).',
              debugMessage:
                  'Piped HTTP ${response.statusCode} at ${ImportLogger.redactUrl(endpoint.toString())}',
              originalExceptionType: 'HttpException',
              isRetryable: response.statusCode == 429,
            ),
          );
        }
      } on ImportException catch (e, st) {
        if (!e.failure.isRetryable) rethrow;
        lastError = e;
        lastStack = st;
      } catch (e, st) {
        lastError = e;
        lastStack = st;
      }
    }

    if (lastError is ImportException) throw lastError;
    throw ImportException(
      ImportFailure(
        code: ImportErrorCode.metadataResolutionFailed,
        stage: 'resolving',
        userMessage: 'تعذر استخراج روابط التنزيل من YouTube حاليًا.',
        debugMessage: ImportLogger.redactText(
          'Piped fallback failed: $lastError',
        ),
        originalExceptionType: (lastError ?? StateError('')).runtimeType
            .toString(),
        isRetryable: true,
        stackTrace: lastStack?.toString(),
      ),
    );
  }
}

/// Tries native yt-dlp first, then Piped when extraction failed or returned
/// metadata only. NewPipe metadata from the native result is retained.
class CompositeYouTubeStreamResolver implements YouTubeStreamResolver {
  final YouTubeStreamResolver primary;
  final YouTubeStreamResolver? fallback;

  const CompositeYouTubeStreamResolver({required this.primary, this.fallback});

  factory CompositeYouTubeStreamResolver.standard({http.Client? httpClient}) {
    return CompositeYouTubeStreamResolver(
      primary: const YouTubeNativeResolver(),
      fallback: PipedYouTubeFallbackResolver(httpClient: httpClient),
    );
  }

  static const Set<ImportErrorCode> _terminalCodes = {
    ImportErrorCode.permissionDenied, // age-restricted
    ImportErrorCode.invalidUrl,
  };

  @override
  Future<YouTubeResolutionResult> resolve({
    required String videoId,
    required String url,
  }) async {
    YouTubeResolutionResult primaryResult;
    try {
      primaryResult = await primary.resolve(videoId: videoId, url: url);
    } on ImportException catch (primaryError) {
      final fb = fallback;
      final shouldTryFallback =
          fb != null &&
          !_terminalCodes.contains(primaryError.failure.code) &&
          primaryError.failure.userMessage.contains('البث المباشر') == false &&
          primaryError.failure.userMessage.contains('محجوب') == false;

      if (!shouldTryFallback) rethrow;

      ImportLogger.logFailure(
        primaryError.failure,
        sourceType: 'youtube_link',
        operation: 'youtube_primary_failed_trying_fallback',
      );
      try {
        final fallbackResult = await fb.resolve(videoId: videoId, url: url);
        _logResolved(fallbackResult);
        return fallbackResult;
      } catch (fallbackError, fallbackStack) {
        ImportLogger.logError(
          stage: 'resolving',
          operation: 'youtube_fallback_failed',
          sourceType: 'youtube_link',
          error: fallbackError,
          stackTrace: fallbackStack,
        );
        throw primaryError;
      }
    }

    if (primaryResult.hasDownloadableStreams) {
      _logResolved(primaryResult);
      return primaryResult;
    }
    final fb = fallback;
    if (fb == null) return primaryResult;
    final fallbackResult = await fb.resolve(videoId: videoId, url: url);
    final merged = fallbackResult.withMetadataFrom(primaryResult);
    _logResolved(merged);
    return merged;
  }

  static void _logResolved(YouTubeResolutionResult result) {
    final sampleUa =
        result.audioStreams.firstOrNull?.headers['User-Agent'] ??
        result.videoStreams.firstOrNull?.headers['User-Agent'] ??
        defaultStreamUserAgent;
    ImportLogger.logInfo(
      stage: 'resolving',
      operation: 'youtube_streams_resolved',
      sourceType: 'youtube_link',
      message:
          'backend=${result.resolverBackend} audio=${result.audioStreams.length} '
          'video=${result.videoStreams.length} ua=$sampleUa',
    );
  }
}

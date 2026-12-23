import 'media_download_service.dart';

export 'media_download_service.dart'
    show DownloadCancelledException, MediaFileNameUtils;

/// Legacy compatibility shim for filename sanitization helpers.
///
/// YouTube stream extraction (`streams.getManifest` / `streams.get`) has been
/// removed; YouTube links are resolved for metadata preview only via
/// [SourceResolver] and opened externally in YouTube.
class YouTubeDownloadService {
  YouTubeDownloadService._();

  static String sanitizeFileName(
    String input, {
    String fallback = 'youtube_audio',
  }) => MediaFileNameUtils.sanitizeFileName(input, fallback: fallback);

  static String buildFileName({
    required String title,
    required String videoId,
    required String extension,
    Set<String> existing = const {},
  }) => MediaFileNameUtils.buildFileName(
    title: title,
    sourceId: videoId,
    extension: extension,
    existing: existing,
  );
}

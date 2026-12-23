import '../models/video_item.dart';
import 'video_library_service.dart';

/// Lazily loads small video thumbnails and caches only their file paths.
///
/// The native side writes a compressed JPEG into the app cache directory, so
/// Flutter never holds full-resolution video frames or raw thumbnail bytes in
/// memory.
class VideoThumbnailService {
  static const int _maxCachedEntries = 1500;

  Future<String?> Function(VideoItem item, int size)? _loader;
  final Map<String, Future<String?>> _cache = {};

  VideoThumbnailService({
    Future<String?> Function(VideoItem item, int size)? loader,
  }) {
    _loader = loader;
  }

  Future<String?> thumbnailFor(VideoItem item, {int size = 320}) {
    final key = '${item.id}|${item.dateModified ?? 0}|$size';
    if (_cache.length >= _maxCachedEntries) _cache.clear();
    return _cache.putIfAbsent(key, () => _load(item, size));
  }

  Future<String?> _load(VideoItem item, int size) async {
    final loader = _loader;
    if (loader != null) return loader(item, size);
    try {
      return await VideoLibraryService.channel.invokeMethod<String>(
        'loadThumbnail',
        {
          'uri': item.uri,
          'cacheKey': '${item.id}_${item.dateModified ?? 0}',
          'size': size,
        },
      );
    } catch (_) {
      return null;
    }
  }

  void clear() => _cache.clear();

  /// Drops cached thumbnails of one video (after it was deleted).
  void invalidate(String id) {
    _cache.removeWhere((key, _) => key.startsWith('${id}_'));
  }
}

import 'package:flutter/foundation.dart';

import '../../../core/services/storage_service.dart';
import '../models/video_item.dart';
import '../services/video_library_service.dart';
import '../services/video_name_normalizer.dart';
import '../services/video_thumbnail_service.dart';
import '../utils/video_sorting.dart';

enum VideoLibraryStatus {
  idle,
  loading,
  ready,
  permissionDenied,
  permissionPermanentlyDenied,
  error,
}

/// Independent reactive state for the video library.
///
/// Nothing here is shared with `LibraryProvider` or `PlayerProvider`.
class VideoLibraryProvider extends ChangeNotifier {
  final StorageService _storage;
  final VideoLibrarySource _source;
  final VideoThumbnailService _thumbnails;

  VideoLibraryProvider(this._storage, this._source, this._thumbnails)
    : _viewMode = VideoViewMode.fromWire(_storage.getVideoViewMode()),
      _sortMode = VideoSortMode.fromWire(_storage.getVideoSortMode()),
      _favoriteIds = _storage.getVideoFavoriteIds();

  final Set<String> _favoriteIds;
  List<VideoItem> _all = const [];
  VideoLibraryStatus _status = VideoLibraryStatus.idle;
  VideoViewMode _viewMode;
  VideoSortMode _sortMode;
  String _query = '';
  String? _errorMessage;
  bool _hasLimitedAccess = false;
  bool _disposed = false;

  List<VideoItem> get allVideos => _all;
  VideoLibraryStatus get status => _status;
  VideoViewMode get viewMode => _viewMode;
  VideoSortMode get sortMode => _sortMode;
  String get query => _query;
  String? get errorMessage => _errorMessage;
  bool get hasLimitedAccess => _hasLimitedAccess;
  bool get isLoading => _status == VideoLibraryStatus.loading;
  bool isFavorite(String videoId) => _favoriteIds.contains(videoId);
  int get totalCount => _all.length;

  List<VideoItem> get videos {
    // Arabic/Latin folding keeps diacritics, digits, and French accents
    // searchable without changing the stored metadata.
    final q = VideoNameNormalizer.normalizeForMatch(_query);
    final filtered = q.isEmpty
        ? _all
        : _all
              .where((v) {
                return VideoNameNormalizer.normalizeForMatch(v.effectiveTitle)
                        .contains(q) ||
                    VideoNameNormalizer.normalizeForMatch(v.fileName)
                        .contains(q) ||
                    VideoNameNormalizer.normalizeForMatch(v.displayName)
                        .contains(q) ||
                    VideoNameNormalizer.normalizeForMatch(v.folderName ?? '')
                        .contains(q);
              })
              .toList(growable: false);
    final withFavorites = filtered
        .map((v) => v.withFavorite(_favoriteIds.contains(v.id)))
        .toList(growable: false);
    return sortVideos(withFavorites, _sortMode);
  }

  /// Requests permission and loads only when the screen is first opened.
  Future<void> ensureLoaded() async {
    if (_status == VideoLibraryStatus.idle ||
        _status == VideoLibraryStatus.error) {
      await load();
    }
  }

  Future<void> load() async {
    if (_status == VideoLibraryStatus.loading) return;
    _status = VideoLibraryStatus.loading;
    _errorMessage = null;
    _notify();
    try {
      final permission = await _source.ensurePermission();
      switch (permission) {
        case VideoPermissionState.denied:
          _status = VideoLibraryStatus.permissionDenied;
          return;
        case VideoPermissionState.permanentlyDenied:
          _status = VideoLibraryStatus.permissionPermanentlyDenied;
          return;
        case VideoPermissionState.granted:
        case VideoPermissionState.limited:
          _hasLimitedAccess = permission == VideoPermissionState.limited;
      }
      final items = await _source.queryVideos();
      final seen = <String>{};
      _all = items
          .where((v) => v.id.isNotEmpty && seen.add(v.id))
          .toList(growable: false);
      if (!_hasLimitedAccess) await _pruneFavorites();
      _status = VideoLibraryStatus.ready;
    } on VideoLibraryException catch (e) {
      _status = VideoLibraryStatus.error;
      _errorMessage = e.message;
    } catch (e) {
      _status = VideoLibraryStatus.error;
      _errorMessage = 'تعذر قراءة مكتبة الفيديو. حاول مجددًا.';
      debugPrint('Video library load failed: $e');
    } finally {
      _notify();
    }
  }

  Future<void> refresh() => load();

  Future<void> requestPermission() => load();

  Future<void> openSettings() async {
    await _source.openSettings();
  }

  void setQuery(String value) {
    if (_query == value) return;
    _query = value;
    _notify();
  }

  void setViewMode(VideoViewMode mode) {
    if (_viewMode == mode) return;
    _viewMode = mode;
    _notify();
    _storage.setVideoViewMode(mode.wireName);
  }

  void setSortMode(VideoSortMode mode) {
    if (_sortMode == mode) return;
    _sortMode = mode;
    _notify();
    _storage.setVideoSortMode(mode.wireName);
  }

  Future<void> toggleFavorite(VideoItem item) async {
    if (!_favoriteIds.remove(item.id)) {
      _favoriteIds.add(item.id);
    }
    _notify();
    await _storage.setVideoFavoriteIds(_favoriteIds);
  }

  Future<String?> thumbnailFor(VideoItem item, {int size = 320}) =>
      _thumbnails.thumbnailFor(item, size: size);

  /// Removes a deleted video from thumbnail cache, favorites and the list.
  Future<void> invalidateDeletedVideo(String id) async {
    _thumbnails.invalidate(id);
    _favoriteIds.remove(id);
    await load();
  }

  /// Removes a batch of deleted videos from thumbnail cache, favorites and
  /// refreshes the library once.
  Future<void> invalidateDeletedVideos(Iterable<String> ids) async {
    final list = ids.toList(growable: false);
    if (list.isEmpty) return;
    for (final id in list) {
      _thumbnails.invalidate(id);
      _favoriteIds.remove(id);
    }
    await _storage.setVideoFavoriteIds(_favoriteIds);
    await load();
  }

  Future<void> _pruneFavorites() async {
    final available = _all.map((v) => v.id).toSet();
    final stale = _favoriteIds.where((id) => !available.contains(id)).toList();
    if (stale.isEmpty) return;
    _favoriteIds.removeAll(stale);
    await _storage.setVideoFavoriteIds(_favoriteIds);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

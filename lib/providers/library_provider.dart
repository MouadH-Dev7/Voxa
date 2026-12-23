import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/services/media_storage_service.dart';
import '../core/services/music_scanner_service.dart';
import '../core/services/storage_service.dart';
import '../data/models/models.dart';

typedef TrackFileDeleter = Future<bool> Function(String uriOrPath);

/// Outcome of adding an imported file to the Voxa library.
enum LibraryIndexOutcome {
  /// A new library entry was created and persisted.
  added,

  /// The library already contained the same track; nothing was added.
  alreadyExists,
}

class LibraryProvider extends ChangeNotifier {
  final MusicScannerService _scanner;
  final StorageService _storage;
  final TrackFileDeleter _deleteFile;

  LibraryProvider(this._scanner, this._storage, {TrackFileDeleter? deleteFile})
    : _deleteFile = deleteFile ?? AndroidMediaStorage.deleteTrackLocation;

  List<Track> tracks = [];
  bool loading = false;
  bool permissionDenied = false;
  bool permissionPermanentlyDenied = false;
  String? error;
  DateTime? lastScan;

  Future<void>? _refreshInFlight;
  Map<int, Track>? _idIndex;
  List<String>? _artistsCache;
  List<String>? _albumsCache;
  List<Track> _importedTracks = [];
  bool _importedDirty = false;

  static const Set<String> _genericTitles = {
    '',
    'ملف صوتي',
    'فيديو يوتيوب',
    'ملف وسائط',
    'ملف وسائط محلي',
  };

  static const Set<String> _genericArtists = {
    '',
    'فنان غير معروف',
    'YouTube',
    '<unknown>',
    'unknown',
    'ملف محلي',
  };

  static const Set<String> _genericAlbums = {
    '',
    'ألبوم غير معروف',
    'مستوردات Voxa',
    '<unknown>',
    'unknown',
  };

  void _setTracks(List<Track> value) {
    tracks = value;
    _idIndex = null;
    _artistsCache = null;
    _albumsCache = null;
  }

  Future<void> init() async {
    // Keep files imported from YouTube alongside the MediaStore scan; they live
    // in app-private or MediaStore storage and may not be in the local index.
    final storedImported = _storage.getImportedTracks();
    final kept = <Track>[];
    final pruned = <Track>[];
    for (final track in storedImported) {
      if (await _trackStillExists(track)) {
        kept.add(track);
      } else {
        pruned.add(track);
      }
    }
    _importedTracks = kept;
    if (pruned.isNotEmpty) {
      await _storage.saveImportedTracks(_importedTracks);
    }
    // The cached index is decoded on a background isolate, so the first frame
    // renders immediately while the library is being restored.
    var cached = await _storage.loadCachedTracksAsync();
    if (pruned.isNotEmpty) {
      cached = cached
          .where((t) => !pruned.any((p) => _isSameTrack(t, p)))
          .toList();
      await _storage.saveCachedTracks(cached);
    }
    final merged = _mergeImported(cached);
    _setTracks(merged);
    if (_importedDirty) {
      await _persistImportedIfDirty();
      await _storage.saveCachedTracks(tracks);
    }
    notifyListeners();
    if (tracks.isEmpty) {
      await refresh();
    } else {
      await refreshAutomatically();
    }
  }

  static Future<bool> _trackStillExists(Track track) async {
    if ((track.mediaStoreUri ?? '').trim().isNotEmpty) return true;
    final uri = track.uri.trim();
    if (uri.startsWith('content://')) return true;
    final candidates = <String>{
      if (uri.isNotEmpty && _pathFromLocation(uri) != null)
        _canonicalizePath(_pathFromLocation(uri))!,
      if ((track.filePath ?? '').trim().isNotEmpty)
        ?_canonicalizePath(_pathFromLocation(track.filePath!)),
    };
    if (candidates.isEmpty) return true;
    return candidates.any((path) => File(path).existsSync());
  }

  /// Canonical identity key for a track: prefer MediaStore URI, then canonical
  /// file path, then title + durationMs + fileSize.
  static String _trackIdentityKey(Track track) {
    final mediaUri = (track.mediaStoreUri ?? '').trim();
    if (mediaUri.isNotEmpty) return 'uri:$mediaUri';
    final uri = track.uri.trim();
    if (uri.startsWith('content://')) return 'uri:$uri';
    final path = _canonicalPathOfTrack(track);
    if (path != null && path.isNotEmpty) return 'path:$path';
    final title = _normalizeTitle(track.title);
    final durationMs = track.duration.inMilliseconds;
    final size = track.fileSizeBytes;
    return 'meta:$title:$durationMs:${size ?? ''}';
  }

  static String _normalizeTitle(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String? _pathFromLocation(String location) {
    final value = location.trim();
    if (value.isEmpty || value.startsWith('content://')) return null;
    if (value.startsWith('file://')) {
      try {
        return Uri.parse(value).toFilePath();
      } catch (_) {
        return value;
      }
    }
    if (value.contains('://')) return null;
    return value;
  }

  static String? _canonicalizePath(String? raw) {
    if (raw == null) return null;
    var path = raw.trim();
    if (path.isEmpty) return null;
    path = path.replaceAll('\\', '/');
    if (path.startsWith('file://')) {
      try {
        path = Uri.parse(path).toFilePath().replaceAll('\\', '/');
      } catch (_) {}
    }
    path = path.replaceAll(RegExp(r'/+'), '/');
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  static String? _canonicalPathOfTrack(Track track) {
    final filePath = track.filePath;
    if (filePath != null && filePath.trim().isNotEmpty) {
      final canonical = _canonicalizePath(_pathFromLocation(filePath));
      if (canonical != null) return canonical;
    }
    return _canonicalizePath(_pathFromLocation(track.uri));
  }

  /// True when two tracks represent the same underlying file: same identity
  /// key, same canonical path, or same title with duration within ±500 ms and
  /// exact matching file size.
  static bool _isSameTrack(Track a, Track b) {
    if (_trackIdentityKey(a) == _trackIdentityKey(b)) return true;
    final pathA = _canonicalPathOfTrack(a);
    final pathB = _canonicalPathOfTrack(b);
    if (pathA != null && pathA == pathB) return true;
    final titleA = _normalizeTitle(a.title);
    final titleB = _normalizeTitle(b.title);
    if (titleA.isEmpty || titleA != titleB) return false;
    final diff = (a.duration.inMilliseconds - b.duration.inMilliseconds).abs();
    if (diff > 500) return false;
    final sizeA = a.fileSizeBytes;
    final sizeB = b.fileSizeBytes;
    // If both sizes are known they must match exactly; an older persisted
    // imported track may lack a size, so accept the title+duration match then.
    if (sizeA != null && sizeB != null) return sizeA == sizeB;
    return true;
  }

  static String _chooseTitle(String primary, String scanned) {
    final p = primary.trim();
    final s = scanned.trim();
    if (!_genericTitles.contains(p)) return p;
    if (!_genericTitles.contains(s)) return s;
    return p.isNotEmpty ? p : s;
  }

  static String _chooseArtist(String primary, String scanned) {
    final p = primary.trim();
    final s = scanned.trim();
    if (!_genericArtists.contains(p)) return p;
    if (!_genericArtists.contains(s)) return s;
    return p.isNotEmpty ? p : s;
  }

  static String _chooseAlbum(String primary, String scanned) {
    final p = primary.trim();
    final s = scanned.trim();
    if (!_genericAlbums.contains(s)) return s;
    if (!_genericAlbums.contains(p)) return p;
    return p.isNotEmpty ? p : s;
  }

  /// Merges a duplicated imported/scanned pair, keeping the imported identity
  /// and fields while preferring richer scanned metadata when available.
  static Track _mergeDuplicate(Track primary, Track scanned) {
    final uri = scanned.uri.trim().isNotEmpty ? scanned.uri : primary.uri;
    final scannedMedia = (scanned.mediaStoreUri ?? '').trim();
    final primaryMedia = (primary.mediaStoreUri ?? '').trim();
    final mediaStoreUri = scannedMedia.isNotEmpty
        ? scannedMedia
        : (primaryMedia.isNotEmpty
              ? primaryMedia
              : (scanned.uri.startsWith('content://')
                    ? scanned.uri
                    : (primary.uri.startsWith('content://')
                          ? primary.uri
                          : null)));
    final primaryFilePath = (primary.filePath ?? '').trim();
    final scannedFilePath = (scanned.filePath ?? '').trim();
    final filePath = primaryFilePath.isNotEmpty
        ? primaryFilePath
        : (scannedFilePath.isNotEmpty
              ? scannedFilePath
              : (_pathFromLocation(primary.uri) ??
                    _pathFromLocation(scanned.uri)));
    final duration = primary.duration.inMilliseconds > 0
        ? primary.duration
        : scanned.duration;
    final fileSize = primary.fileSizeBytes ?? scanned.fileSizeBytes;
    return Track(
      id: primary.id,
      title: _chooseTitle(primary.title, scanned.title),
      artist: _chooseArtist(primary.artist, scanned.artist),
      album: _chooseAlbum(primary.album, scanned.album),
      albumArt: scanned.albumArt ?? primary.albumArt,
      uri: uri,
      duration: duration,
      genre: (scanned.genre ?? '').trim().isNotEmpty
          ? scanned.genre
          : primary.genre,
      dateAdded: primary.dateAdded ?? scanned.dateAdded,
      mediaStoreUri: mediaStoreUri,
      filePath: filePath,
      fileSizeBytes: fileSize,
      videoId: primary.videoId ?? scanned.videoId,
      formatLabel: primary.formatLabel ?? scanned.formatLabel,
      mediaType: primary.mediaType,
    );
  }

  static bool _sameTrackFields(Track a, Track b) =>
      a.id == b.id &&
      a.title == b.title &&
      a.artist == b.artist &&
      a.album == b.album &&
      a.albumArt == b.albumArt &&
      a.uri == b.uri &&
      a.duration == b.duration &&
      a.genre == b.genre &&
      a.dateAdded == b.dateAdded &&
      a.mediaStoreUri == b.mediaStoreUri &&
      a.filePath == b.filePath &&
      a.fileSizeBytes == b.fileSizeBytes &&
      a.videoId == b.videoId &&
      a.formatLabel == b.formatLabel &&
      a.mediaType == b.mediaType;

  Future<void> _persistImportedIfDirty() async {
    if (!_importedDirty) return;
    _importedDirty = false;
    await _storage.saveImportedTracks(_importedTracks);
  }

  /// Merges imported tracks with the scanned/cached library. Scanned tracks
  /// that match an imported track are folded into it (keeping the imported
  /// identity and persisting any newly discovered MediaStore/path metadata).
  /// Files under `Music/Voxa/` are only hidden when they match an imported
  /// track; user-added files there remain visible.
  List<Track> _mergeImported(List<Track> base) {
    _importedDirty = false;
    if (_importedTracks.isEmpty) return base;

    final mergedImported = List<Track?>.filled(_importedTracks.length, null);
    final matched = List<bool>.filled(_importedTracks.length, false);
    final resultBase = <Track>[];

    for (final track in base) {
      // Collapse duplicate scanned entries that share the same identity key.
      final duplicateIndex = resultBase.indexWhere(
        (existing) => _trackIdentityKey(existing) == _trackIdentityKey(track),
      );
      if (duplicateIndex >= 0) {
        resultBase[duplicateIndex] = _mergeDuplicate(
          resultBase[duplicateIndex],
          track,
        );
        continue;
      }

      var matchedIndex = -1;
      for (var i = 0; i < _importedTracks.length; i++) {
        if (matched[i]) continue;
        if (_isSameTrack(track, _importedTracks[i])) {
          matchedIndex = i;
          break;
        }
      }
      if (matchedIndex >= 0) {
        final merged = _mergeDuplicate(_importedTracks[matchedIndex], track);
        matched[matchedIndex] = true;
        mergedImported[matchedIndex] = merged;
        resultBase.add(merged);
      } else {
        resultBase.add(track);
      }
    }

    final nextImported = <Track>[];
    final extra = <Track>[];
    for (var i = 0; i < _importedTracks.length; i++) {
      final original = _importedTracks[i];
      final merged = matched[i] ? mergedImported[i]! : original;
      if (!_sameTrackFields(original, merged)) {
        _importedDirty = true;
      }
      nextImported.add(merged);
      if (!matched[i] && merged.mediaType == TrackMediaType.audio) {
        extra.add(merged);
      }
    }
    _importedTracks = nextImported;
    if (extra.isEmpty) return resultBase;
    return [...extra, ...resultBase];
  }

  /// Adds a downloaded audio file to the local library and persists it so it
  /// survives library rescans and app restarts.
  ///
  /// [filePath] may be a filesystem path or an already-formed URI such as a
  /// MediaStore `content://` location.
  ///
  /// Returns `true` only when a new library entry was added and `false` when
  /// an equivalent entry already exists. Failures are reported by throwing;
  /// `false` never means "indexing failed".
  Future<bool> addImportedTrack({
    required String filePath,
    required String title,
    String? artist,
    int? durationMs,
    String? mediaStoreUri,
    String? videoId,
    String? formatLabel,
    int? fileSizeBytes,
    bool? isVideo,
  }) async {
    final outcome = await indexImportedTrack(
      filePath: filePath,
      title: title,
      artist: artist,
      durationMs: durationMs,
      mediaStoreUri: mediaStoreUri,
      videoId: videoId,
      formatLabel: formatLabel,
      fileSizeBytes: fileSizeBytes,
      isVideo: isVideo,
    );
    return outcome == LibraryIndexOutcome.added;
  }

  /// Typed variant of [addImportedTrack] distinguishing a fresh insertion from
  /// an already-existing library entry. Errors still propagate to the caller.
  Future<LibraryIndexOutcome> indexImportedTrack({
    required String filePath,
    required String title,
    String? artist,
    int? durationMs,
    String? mediaStoreUri,
    String? videoId,
    String? formatLabel,
    int? fileSizeBytes,
    bool? isVideo,
  }) async {
    final rawLocation = filePath.trim();
    final uriFromLocation = rawLocation.isEmpty
        ? ''
        : _locationToUri(rawLocation);
    final rawMediaUri = (mediaStoreUri ?? '').trim();
    final resolvedMediaUri = rawMediaUri.isNotEmpty
        ? rawMediaUri
        : (rawLocation.startsWith('content://') ? rawLocation : null);
    final resolvedFilePath =
        _pathFromLocation(rawLocation) ??
        _pathFromLocation(resolvedMediaUri ?? '');
    final resolvedUri = resolvedMediaUri ?? uriFromLocation;
    final cleanedTitle = title.trim().isEmpty ? 'ملف صوتي' : title.trim();
    final cleanedArtist = (artist ?? '').trim().isEmpty
        ? 'فنان غير معروف'
        : artist!.trim();
    final duration = Duration(milliseconds: durationMs ?? 0);

    final provisional = Track(
      id: 0,
      title: cleanedTitle,
      artist: cleanedArtist,
      album: 'مستوردات Voxa',
      albumArt: null,
      uri: resolvedUri,
      duration: duration,
      mediaStoreUri: resolvedMediaUri,
      filePath: resolvedFilePath,
      fileSizeBytes: fileSizeBytes,
      videoId: videoId,
      formatLabel: formatLabel,
      mediaType: isVideo == true ? TrackMediaType.video : TrackMediaType.audio,
    );
    if (_importedTracks.any((t) => _isSameTrack(t, provisional)) ||
        tracks.any((t) => _isSameTrack(t, provisional))) {
      return LibraryIndexOutcome.alreadyExists;
    }

    final mediaTag =
        _extractVideoFormatTag(resolvedUri) ??
        _extractVideoFormatTag(resolvedFilePath ?? '');
    if (mediaTag != null) {
      bool hasTag(Track t) {
        return _extractVideoFormatTag(t.uri) == mediaTag ||
            _extractVideoFormatTag(t.mediaStoreUri ?? '') == mediaTag ||
            _extractVideoFormatTag(t.filePath ?? '') == mediaTag;
      }

      if (_importedTracks.any(hasTag) || tracks.any(hasTag)) {
        return LibraryIndexOutcome.alreadyExists;
      }
    }

    final identityKey = _trackIdentityKey(provisional);
    final track = Track(
      id: _stableTrackId(identityKey),
      title: cleanedTitle,
      artist: cleanedArtist,
      album: 'مستوردات Voxa',
      albumArt: null,
      uri: resolvedUri,
      duration: duration,
      genre: null,
      dateAdded: DateTime.now().millisecondsSinceEpoch,
      mediaStoreUri: resolvedMediaUri,
      filePath: resolvedFilePath,
      fileSizeBytes: fileSizeBytes,
      videoId: videoId,
      formatLabel: formatLabel,
      mediaType: isVideo == true ? TrackMediaType.video : TrackMediaType.audio,
    );
    _importedTracks = [track, ..._importedTracks];
    if (isVideo != true) _setTracks([track, ...tracks]);
    notifyListeners();

    // Keep the small imported-list cache up to date immediately. Shared
    // Preferences updates its in-memory cache synchronously, so this is cheap
    // and does not block the import job on disk/platform durability.
    unawaited(
      _storage.saveImportedTracks(List<Track>.of(_importedTracks)).catchError((
        Object e,
        StackTrace st,
      ) {
        debugPrint('LibraryProvider: saveImportedTracks failed: $e');
      }),
    );

    // Re-encoding the whole library cache can be expensive for large
    // libraries; defer it so ImportProvider marks the job completed right
    // after the track is visible in the imported list.
    final cachedSnapshot = List<Track>.of(tracks);
    unawaited(
      Future<void>(() async {
        try {
          await _storage.saveCachedTracks(cachedSnapshot);
        } catch (e) {
          debugPrint('LibraryProvider: saveCachedTracks failed: $e');
        }
      }),
    );
    return LibraryIndexOutcome.added;
  }

  /// Removes an imported file from the library when its history entry (and
  /// underlying file) is deleted.
  Future<void> removeImportedFile(String filePath) async {
    final nextImported = _importedTracks
        .where((t) => !_matchesLocation(t, filePath))
        .toList();
    final nextTracks = tracks
        .where((t) => !_matchesLocation(t, filePath))
        .toList();
    final importedChanged = nextImported.length != _importedTracks.length;
    final tracksChanged = nextTracks.length != tracks.length;
    if (!importedChanged && !tracksChanged) return;
    _importedTracks = nextImported;
    if (importedChanged) await _storage.saveImportedTracks(_importedTracks);
    if (tracksChanged) {
      _setTracks(nextTracks);
      await _storage.saveCachedTracks(tracks);
      notifyListeners();
    }
  }

  /// Deletes the underlying audio file for [track] and removes it from the
  /// local library, imported list, and recents.
  ///
  /// Returns `false` if the user cancelled OS confirmation or deletion failed.
  Future<bool> deleteTrack(Track track) async {
    final location = track.uri.trim().isNotEmpty
        ? track.uri
        : (track.mediaStoreUri ?? track.filePath ?? '');
    final deleted = await _deleteFile(location);
    if (!deleted) return false;

    bool sameEntry(Track t) {
      if (t.id == track.id) return true;
      if (_trackIdentityKey(t) == _trackIdentityKey(track)) return true;
      final uri = t.uri.trim();
      return uri.isNotEmpty && uri == track.uri.trim();
    }

    final nextImported = _importedTracks.where((t) => !sameEntry(t)).toList();
    final nextTracks = tracks.where((t) => !sameEntry(t)).toList();
    final importedChanged = nextImported.length != _importedTracks.length;
    final tracksChanged = nextTracks.length != tracks.length;

    _importedTracks = nextImported;
    if (importedChanged) {
      await _storage.saveImportedTracks(_importedTracks);
    }
    if (tracksChanged) {
      _setTracks(nextTracks);
      await _storage.saveCachedTracks(tracks);
      notifyListeners();
    }
    await _storage.removeRecentId(track.id);
    return true;
  }

  /// Looks up a track in the library by its filesystem path or URI.
  Track? trackForLocation(String filePath) {
    for (final t in tracks) {
      if (_matchesLocation(t, filePath)) return t;
    }
    return null;
  }

  static bool _matchesLocation(Track track, String location) {
    final trimmed = location.trim();
    if (trimmed.isEmpty) return false;
    final uriCandidate = _locationToUri(trimmed);
    final pathCandidate = _canonicalizePath(_pathFromLocation(trimmed));
    bool matches(String? value) {
      if (value == null) return false;
      final v = value.trim();
      if (v.isEmpty) return false;
      if (v == trimmed || v == uriCandidate) return true;
      final p = _canonicalizePath(_pathFromLocation(v));
      return pathCandidate != null && p != null && p == pathCandidate;
    }

    if (matches(track.uri) ||
        matches(track.mediaStoreUri) ||
        matches(track.filePath)) {
      return true;
    }
    final trackPath = _canonicalPathOfTrack(track);
    return pathCandidate != null &&
        trackPath != null &&
        trackPath == pathCandidate;
  }

  static final RegExp _videoTagPattern = RegExp(r'\[([A-Za-z0-9_-]{11})\]');
  static final RegExp _trailingExtensionPattern = RegExp(r'\.([A-Za-z0-9]+)$');

  /// Extracts the Voxa media tag from a raw filename, path, or URI string.
  ///
  /// The raw text is scanned directly with [_videoTagPattern] (no `Uri.parse`
  /// or percent-decoding), so Arabic titles and characters such as `%`, `!`
  /// or `#` can never raise [ArgumentError] or [FormatException]. The last
  /// bracketed 11-character id wins because Voxa appends the real video id at
  /// the end of the filename, while a title may contain its own bracketed tag.
  ///
  /// Returns `<videoId>:<extension>` (the existing tag format used for
  /// duplicate detection), just `<videoId>` when no extension follows the tag,
  /// or `null` when no valid id is present. Never throws.
  static String? _extractVideoFormatTag(String uriOrPath) {
    try {
      final raw = uriOrPath.trim();
      if (raw.isEmpty) return null;
      final matches = _videoTagPattern.allMatches(raw).toList(growable: false);
      if (matches.isEmpty) return null;
      final last = matches.last;
      final videoId = last.group(1);
      if (videoId == null || videoId.isEmpty) return null;
      final tail = raw.substring(last.end);
      final extMatch = _trailingExtensionPattern.firstMatch(tail);
      if (extMatch == null) return videoId;
      return '$videoId:${extMatch.group(1)!.toLowerCase()}';
    } catch (_) {
      return null;
    }
  }

  /// Test-facing wrapper for [_extractVideoFormatTag].
  @visibleForTesting
  static String? extractVideoFormatTagForTest(String raw) =>
      _extractVideoFormatTag(raw);

  /// Accepts both plain paths and already-formed URIs (`content://`, `file://`).
  static String _locationToUri(String location) {
    final value = location.trim();
    if (value.contains('://')) return value;
    return Uri.file(value).toString();
  }

  int _stableTrackId(String value) {
    // Positive 31-bit FNV-1a hash so imported files get stable ids without
    // colliding with MediaStore's small positive ids in practice.
    var hash = 0x811c9dc5;
    for (final code in value.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  /// Coalesces concurrent refresh requests so only one MediaStore scan can
  /// run at a time (e.g. pull-to-refresh while the initial scan is running).
  Future<void> refresh() => _refresh();

  /// Refresh in the background without repeatedly asking for permission.
  Future<void> refreshAutomatically() async {
    if (!await _scanner.hasPermission()) return;
    await _refresh(silent: true);
  }

  Future<void> _refresh({bool silent = false}) {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;
    final future = _doRefresh(silent: silent);
    _refreshInFlight = future;
    future.whenComplete(() {
      if (identical(_refreshInFlight, future)) _refreshInFlight = null;
    }).ignore();
    return future;
  }

  Future<void> _doRefresh({bool silent = false}) async {
    if (!silent) loading = true;
    error = null;
    permissionDenied = false;
    permissionPermanentlyDenied = false;
    if (!silent) notifyListeners();
    try {
      final perm = silent
          ? PermissionState.granted
          : await _scanner.ensurePermission();
      if (perm == PermissionState.denied) {
        permissionDenied = true;
        return;
      }
      if (perm == PermissionState.permanentlyDenied) {
        permissionPermanentlyDenied = true;
        return;
      }
      final scanned = await _scanner.scan();
      final merged = _mergeImported(scanned);
      _setTracks(merged);
      if (_importedDirty) {
        await _persistImportedIfDirty();
      }
      lastScan = DateTime.now();
      await _storage.saveCachedTracks(tracks);
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Map<int, Track> get _idMap => _idIndex ??= {for (final t in tracks) t.id: t};

  Track? byId(int id) => _idMap[id];

  List<Track> byIds(List<int> ids) {
    final map = _idMap;
    return ids.map((id) => map[id]).whereType<Track>().toList();
  }

  List<String> _names(String Function(Track) keyOf) {
    final s = <String>{};
    for (final t in tracks) {
      s.add(keyOf(t));
    }
    return s.toList()..sort((a, b) => a.compareTo(b));
  }

  List<String> get artists =>
      _artistsCache ??= _names((t) => t.artistOrUnknown);

  List<String> get albums => _albumsCache ??= _names((t) => t.albumOrUnknown);

  List<Track> tracksForArtist(String artist) =>
      tracks.where((t) => t.artistOrUnknown == artist).toList();
  List<Track> tracksForAlbum(String album) =>
      tracks.where((t) => t.albumOrUnknown == album).toList();

  List<Track> get recentlyAdded => tracks.take(20).toList();

  List<String> get folders {
    final s = <String>{};
    for (final t in tracks) {
      final uri = t.uri;
      // content uri doesn't expose folder; fallback to album/unknown grouping.
      // For real file paths we could parse; keep simple: use album as "folder-like" group not ideal.
      // We'll extract last path segment if it's a file path.
      if (uri.startsWith('/')) {
        final parts = uri.split('/');
        if (parts.length > 1) {
          s.add(parts[parts.length - 2]);
          continue;
        }
      }
      s.add(t.albumOrUnknown);
    }
    final list = s.toList()..sort();
    return list;
  }

  List<Track> tracksForFolder(String folder) {
    return tracks.where((t) {
      final uri = t.uri;
      if (uri.startsWith('/')) {
        final parts = uri.split('/');
        if (parts.length > 1) return parts[parts.length - 2] == folder;
      }
      return t.albumOrUnknown == folder;
    }).toList();
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/models.dart';

/// Decodes the cached library JSON off the main isolate.
List<Track> _decodeCachedTracks(String raw) {
  final list = (jsonDecode(raw) as List).cast<dynamic>();
  return list
      .map((e) => Track.fromMap((e as Map).cast<String, dynamic>()))
      .toList();
}

String _encodeTrackList(List<Track> tracks) =>
    jsonEncode(tracks.map((t) => t.toMap()).toList());

List<Map<String, dynamic>> _decodeImportHistory(String raw) {
  final list = jsonDecode(raw) as List;
  return list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
}

String _encodeImportHistory(List<Map<String, dynamic>> items) =>
    jsonEncode(items);

/// Decoded JSON char length above which async decode/encode moves off the
/// main isolate via [compute].
const int _kOffloadChars = 32 * 1024;

/// Track count above which saving a track list encodes off the main isolate.
/// Roughly corresponds to a payload above [_kOffloadChars].
const int _kOffloadTrackCount = 400;

/// History entry count above which saving import history encodes off the main
/// isolate.
const int _kOffloadHistoryCount = 150;

class StorageService {
  static const _kFavorites = 'favorites';
  static const _kPlaylists = 'playlists';
  static const _kRecents = 'recents';
  static const _kRecentSearches = 'recent_searches';
  static const _kSettings = 'settings';
  static const _kLibraryCache = 'library_cache';

  late final SharedPreferences _prefs;

  // Raw-string-keyed in-memory caches of decoded objects. A persisted value
  // that changes produces a different raw string and therefore a cache miss;
  // on-disk keys and JSON formats are unchanged.
  String? _playlistsRaw;
  List<Playlist>? _playlistsCache;
  String? _libraryRaw;
  List<Track>? _libraryCache;
  String? _importHistoryRaw;
  List<Map<String, dynamic>>? _importHistoryCache;
  String? _importedTracksRaw;
  List<Track>? _importedTracksCache;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  // Favorites
  Set<int> getFavoriteIds() {
    final list = _prefs.getStringList(_kFavorites) ?? const [];
    return list.map((e) => int.tryParse(e)).whereType<int>().toSet();
  }

  Future<void> setFavoriteIds(Set<int> ids) async {
    await _prefs.setStringList(_kFavorites, ids.map((e) => '$e').toList());
  }

  // Playlists
  List<Playlist> getPlaylists() {
    final raw = _prefs.getString(_kPlaylists);
    if (raw == null || raw.isEmpty) return [];
    final cached = _playlistsCache;
    if (raw == _playlistsRaw && cached != null) {
      return [for (final p in cached) _copyPlaylist(p)];
    }
    try {
      final list = (jsonDecode(raw) as List).cast<dynamic>();
      final decoded = list
          .map((e) => Playlist.fromMap((e as Map).cast<String, dynamic>()))
          .toList();
      _playlistsRaw = raw;
      _playlistsCache = decoded;
      return [for (final p in decoded) _copyPlaylist(p)];
    } catch (_) {
      return [];
    }
  }

  static Playlist _copyPlaylist(Playlist p) => Playlist(
    id: p.id,
    name: p.name,
    trackIds: List<int>.of(p.trackIds),
    createdAt: p.createdAt,
  );

  Future<void> savePlaylists(List<Playlist> playlists) async {
    final raw = jsonEncode(playlists.map((p) => p.toMap()).toList());
    await _prefs.setString(_kPlaylists, raw);
    _playlistsRaw = raw;
    _playlistsCache = [for (final p in playlists) _copyPlaylist(p)];
  }

  // Recents (track ids, newest first)
  List<int> getRecentIds() {
    final list = _prefs.getStringList(_kRecents) ?? const [];
    return list.map((e) => int.tryParse(e)).whereType<int>().toList();
  }

  Future<void> pushRecent(int id, {int max = 30}) async {
    final ids = getRecentIds().where((e) => e != id).toList();
    ids.insert(0, id);
    if (ids.length > max) ids.removeRange(max, ids.length);
    await _prefs.setStringList(_kRecents, ids.map((e) => '$e').toList());
  }

  Future<void> removeRecentId(int id) async {
    final ids = getRecentIds();
    final next = ids.where((e) => e != id).toList();
    if (next.length == ids.length) return;
    await _prefs.setStringList(_kRecents, next.map((e) => '$e').toList());
  }

  // Recent searches
  List<String> getRecentSearches() =>
      _prefs.getStringList(_kRecentSearches) ?? [];
  Future<void> addRecentSearch(String q, {int max = 10}) async {
    final v = q.trim();
    if (v.isEmpty) return;
    final list = getRecentSearches().where((e) => e != v).toList();
    list.insert(0, v);
    if (list.length > max) list.removeRange(max, list.length);
    await _prefs.setStringList(_kRecentSearches, list);
  }

  Future<void> clearRecentSearches() async => _prefs.remove(_kRecentSearches);

  // Settings
  AppSettings getSettings() {
    final raw = _prefs.getString(_kSettings);
    if (raw == null || raw.isEmpty) return AppSettings();
    try {
      return AppSettings.fromMap(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      return AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings s) async {
    await _prefs.setString(_kSettings, jsonEncode(s.toMap()));
  }

  // Library cache
  /// Parses the cached library on a background isolate so startup is not
  /// blocked by JSON decoding a large track list.
  Future<List<Track>> loadCachedTracksAsync() async {
    final raw = _prefs.getString(_kLibraryCache);
    if (raw == null || raw.isEmpty) return [];
    final cached = _libraryCache;
    if (raw == _libraryRaw && cached != null) return List<Track>.of(cached);
    try {
      final decoded = raw.length >= _kOffloadChars
          ? await compute(_decodeCachedTracks, raw)
          : _decodeCachedTracks(raw);
      _libraryRaw = raw;
      _libraryCache = decoded;
      return List<Track>.of(decoded);
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedTracks(List<Track> tracks) async {
    // Keep cache reasonably small; store metadata only. Large lists are
    // encoded off the main isolate.
    final raw = tracks.length >= _kOffloadTrackCount
        ? await compute(_encodeTrackList, List<Track>.of(tracks))
        : _encodeTrackList(tracks);
    await _prefs.setString(_kLibraryCache, raw);
    _libraryRaw = raw;
    _libraryCache = List<Track>.of(tracks);
  }

  Future<void> clearLibraryCache() async => _prefs.remove(_kLibraryCache);

  // Import history (versioned key; stored as a JSON list of job maps).
  static const _kImportHistory = 'melo_import_history_v1';

  List<Map<String, dynamic>> getImportHistory() {
    final raw = _prefs.getString(_kImportHistory);
    if (raw == null || raw.isEmpty) return const [];
    final cached = _importHistoryCache;
    if (raw == _importHistoryRaw && cached != null) {
      return [for (final m in cached) Map<String, dynamic>.of(m)];
    }
    try {
      final decoded = _decodeImportHistory(raw);
      _importHistoryRaw = raw;
      _importHistoryCache = decoded;
      return [for (final m in decoded) Map<String, dynamic>.of(m)];
    } catch (_) {
      return const [];
    }
  }

  /// Async variant used by startup: large persisted history decodes on a
  /// background isolate; small payloads use the cached main-isolate path.
  Future<List<Map<String, dynamic>>> loadImportHistoryAsync() async {
    final raw = _prefs.getString(_kImportHistory);
    if (raw == null || raw.isEmpty) return const [];
    if (raw.length < _kOffloadChars) return getImportHistory();
    final cached = _importHistoryCache;
    if (raw == _importHistoryRaw && cached != null) {
      return [for (final m in cached) Map<String, dynamic>.of(m)];
    }
    try {
      final decoded = await compute(_decodeImportHistory, raw);
      _importHistoryRaw = raw;
      _importHistoryCache = decoded;
      return [for (final m in decoded) Map<String, dynamic>.of(m)];
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveImportHistory(List<Map<String, dynamic>> items) async {
    final snapshot = [for (final m in items) Map<String, dynamic>.of(m)];
    final raw = snapshot.length >= _kOffloadHistoryCount
        ? await compute(_encodeImportHistory, snapshot)
        : _encodeImportHistory(snapshot);
    await _prefs.setString(_kImportHistory, raw);
    _importHistoryRaw = raw;
    _importHistoryCache = snapshot;
  }

  // Imported tracks (files under voxa_imports, added to the local library).
  static const _kImportedTracks = 'melo_imported_tracks_v1';

  List<Track> getImportedTracks() {
    final raw = _prefs.getString(_kImportedTracks);
    if (raw == null || raw.isEmpty) return const [];
    final cached = _importedTracksCache;
    if (raw == _importedTracksRaw && cached != null) {
      return List<Track>.of(cached);
    }
    try {
      final decoded = _decodeCachedTracks(raw);
      _importedTracksRaw = raw;
      _importedTracksCache = decoded;
      return List<Track>.of(decoded);
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveImportedTracks(List<Track> tracks) async {
    final raw = tracks.length >= _kOffloadTrackCount
        ? await compute(_encodeTrackList, List<Track>.of(tracks))
        : _encodeTrackList(tracks);
    await _prefs.setString(_kImportedTracks, raw);
    _importedTracksRaw = raw;
    _importedTracksCache = List<Track>.of(tracks);
  }

  // Video library preferences. Versioned keys so they can evolve without
  // touching the existing audio persistence.
  static const _kVideoViewMode = 'melo_video_view_mode_v1';
  static const _kVideoSortMode = 'melo_video_sort_mode_v1';
  static const _kVideoFavorites = 'melo_video_favorites_v1';

  String? getVideoViewMode() => _prefs.getString(_kVideoViewMode);

  Future<void> setVideoViewMode(String mode) async {
    await _prefs.setString(_kVideoViewMode, mode);
  }

  String? getVideoSortMode() => _prefs.getString(_kVideoSortMode);

  Future<void> setVideoSortMode(String mode) async {
    await _prefs.setString(_kVideoSortMode, mode);
  }

  Set<String> getVideoFavoriteIds() =>
      (_prefs.getStringList(_kVideoFavorites) ?? const []).toSet();

  Future<void> setVideoFavoriteIds(Set<String> ids) async {
    await _prefs.setStringList(_kVideoFavorites, ids.toList());
  }

  // Versioned virtual organization records (manual corrections only).
  static const _kVideoOrganization = 'melo_video_organization_overrides_v1';

  String? getVideoOrganizationJson() => _prefs.getString(_kVideoOrganization);

  Future<void> setVideoOrganizationJson(String raw) async {
    await _prefs.setString(_kVideoOrganization, raw);
  }

  // Round 19: smart grouping toggle, manual group overrides, watched URIs.
  static const _kVideoAutoGroup = 'melo_video_auto_group_v1';
  static const _kVideoGroupOverrides = 'melo_video_group_overrides_v1';
  static const _kVideoWatchedUris = 'melo_video_watched_uris_v1';

  bool getVideoAutoGroupEnabled() => _prefs.getBool(_kVideoAutoGroup) ?? true;

  Future<void> setVideoAutoGroupEnabled(bool enabled) async {
    await _prefs.setBool(_kVideoAutoGroup, enabled);
  }

  String? getVideoGroupOverridesJson() =>
      _prefs.getString(_kVideoGroupOverrides);

  Future<void> setVideoGroupOverridesJson(String raw) async {
    await _prefs.setString(_kVideoGroupOverrides, raw);
  }

  Set<String> getVideoWatchedUris() =>
      (_prefs.getStringList(_kVideoWatchedUris) ?? const []).toSet();

  Future<void> setVideoWatchedUris(Set<String> uris) async {
    await _prefs.setStringList(_kVideoWatchedUris, uris.toList());
  }

  // Round 5: video player preferences. Separate from AppSettings so video
  // gestures/speed never touch the independent music player settings.
  static const _kVideoPlayerSettings = 'melo_video_player_settings_v1';

  String? getVideoPlayerSettingsJson() =>
      _prefs.getString(_kVideoPlayerSettings);

  Future<void> setVideoPlayerSettingsJson(String raw) async {
    await _prefs.setString(_kVideoPlayerSettings, raw);
  }
}

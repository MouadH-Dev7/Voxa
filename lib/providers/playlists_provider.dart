import 'package:flutter/material.dart';

import '../core/services/storage_service.dart';
import '../data/models/models.dart';

class PlaylistsProvider extends ChangeNotifier {
  final StorageService _storage;
  PlaylistsProvider(this._storage);

  List<Playlist> playlists = [];
  Set<int> favorites = {};

  void load() {
    playlists = _storage.getPlaylists();
    favorites = _storage.getFavoriteIds();
    notifyListeners();
  }

  bool isFavorite(int trackId) => favorites.contains(trackId);

  Future<void> toggleFavorite(int trackId) async {
    if (favorites.contains(trackId)) {
      favorites.remove(trackId);
    } else {
      favorites.add(trackId);
    }
    await _storage.setFavoriteIds(favorites);
    notifyListeners();
  }

  Future<Playlist> create(String name) async {
    final p = Playlist(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name.trim().isEmpty ? 'قائمة جديدة' : name.trim(),
      trackIds: [],
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    playlists.insert(0, p);
    await _storage.savePlaylists(playlists);
    notifyListeners();
    return p;
  }

  Future<void> rename(String id, String name) async {
    final p = playlists.where((e) => e.id == id).firstOrNull;
    if (p == null) return;
    p.name = name.trim().isEmpty ? p.name : name.trim();
    await _storage.savePlaylists(playlists);
    notifyListeners();
  }

  Future<void> delete(String id) async {
    playlists.removeWhere((e) => e.id == id);
    await _storage.savePlaylists(playlists);
    notifyListeners();
  }

  Future<void> addTrack(String playlistId, int trackId) async {
    final p = playlists.where((e) => e.id == playlistId).firstOrNull;
    if (p == null) return;
    if (!p.trackIds.contains(trackId)) {
      p.trackIds.add(trackId);
      await _storage.savePlaylists(playlists);
      notifyListeners();
    }
  }

  Future<void> removeTrack(String playlistId, int trackId) async {
    final p = playlists.where((e) => e.id == playlistId).firstOrNull;
    if (p == null) return;
    p.trackIds.remove(trackId);
    await _storage.savePlaylists(playlists);
    notifyListeners();
  }

  /// Transfers favorites and playlist membership from one track id to
  /// another. Used when duplicate library entries are merged into a keeper.
  Future<void> replaceTrackId(int oldId, int newId) async {
    if (oldId == newId) return;
    var changed = false;
    if (favorites.remove(oldId)) {
      favorites.add(newId);
      changed = true;
    }
    var playlistsChanged = false;
    for (final p in playlists) {
      final index = p.trackIds.indexOf(oldId);
      if (index < 0) continue;
      p.trackIds.removeWhere((id) => id == oldId);
      if (!p.trackIds.contains(newId)) {
        p.trackIds.insert(
          index > p.trackIds.length ? p.trackIds.length : index,
          newId,
        );
      }
      playlistsChanged = true;
    }
    if (changed) {
      await _storage.setFavoriteIds(favorites);
      if (playlistsChanged) await _storage.savePlaylists(playlists);
      notifyListeners();
    } else if (playlistsChanged) {
      await _storage.savePlaylists(playlists);
      notifyListeners();
    }
  }

  /// Removes a deleted track from favorites and every playlist.
  Future<void> purgeTrack(int trackId) async {
    var changed = false;
    if (favorites.remove(trackId)) {
      await _storage.setFavoriteIds(favorites);
      changed = true;
    }
    var playlistsChanged = false;
    for (final p in playlists) {
      if (p.trackIds.remove(trackId)) {
        playlistsChanged = true;
      }
    }
    if (playlistsChanged) {
      await _storage.savePlaylists(playlists);
      changed = true;
    }
    if (changed) notifyListeners();
  }

  Future<void> reorder(String playlistId, int oldIndex, int newIndex) async {
    final p = playlists.where((e) => e.id == playlistId).firstOrNull;
    if (p == null) return;
    // `newIndex` comes from ReorderableList.onReorderItem, which already
    // accounts for the removed item at `oldIndex`.
    final id = p.trackIds.removeAt(oldIndex);
    p.trackIds.insert(newIndex, id);
    await _storage.savePlaylists(playlists);
    notifyListeners();
  }

  Playlist? byId(String id) => playlists.where((e) => e.id == id).firstOrNull;
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/services/storage_service.dart';
import '../models/video_player_settings.dart';

/// Persists Round 5 player preferences using Voxa's existing StorageService.
///
/// Video-only key: the music player's settings are never read or written here.
class VideoPlayerSettingsProvider extends ChangeNotifier {
  final StorageService? _storage;
  VideoPlayerSettings _settings;

  VideoPlayerSettingsProvider([this._storage])
    : _settings = const VideoPlayerSettings();

  VideoPlayerSettings get settings => _settings;

  Future<void> load() async {
    final raw = _storage?.getVideoPlayerSettingsJson();
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      _settings = VideoPlayerSettings.fromMap(decoded.cast<String, dynamic>());
    } catch (_) {
      // Corrupted preferences must never break the player.
      _settings = const VideoPlayerSettings();
    }
    notifyListeners();
  }

  Future<void> update(VideoPlayerSettings settings) async {
    _settings = settings;
    notifyListeners();
    final storage = _storage;
    if (storage != null) {
      // StorageService writes are fast; keep the UI responsive by not awaiting.
      unawaited(
        storage.setVideoPlayerSettingsJson(jsonEncode(settings.toMap())),
      );
    }
  }

  /// Writes defaults on first run so a restart reads an explicit, valid value.
  Future<void> ensurePersisted() async {
    final storage = _storage;
    if (storage == null || storage.getVideoPlayerSettingsJson() != null) {
      return;
    }
    await storage.setVideoPlayerSettingsJson(jsonEncode(_settings.toMap()));
  }
}

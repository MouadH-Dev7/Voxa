import 'package:flutter/material.dart';

import '../core/services/storage_service.dart';
import '../data/models/models.dart';

class SettingsProvider extends ChangeNotifier {
  final StorageService _storage;
  SettingsProvider(this._storage);

  AppSettings settings = AppSettings();

  void load() {
    settings = _storage.getSettings();
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    settings.themeMode = mode;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    if (!const {'ar', 'en', 'fr', 'system'}.contains(code)) return;
    if (settings.languageCode == code) return;
    settings.languageCode = code;
    notifyListeners();
    await _storage.saveSettings(settings);
  }

  Future<void> setAccent(String accent) async {
    settings.accent = accent;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setGapless(bool v) async {
    settings.gapless = v;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setCrossfade(int seconds) async {
    settings.crossfadeSeconds = seconds;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setReplayGain(bool v) async {
    settings.replayGain = v;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setImportAutoStartOnShare(bool v) async {
    settings.importAutoStartOnShare = v;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setImportSaveToSharedMusic(bool v) async {
    settings.importSaveToSharedMusic = v;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setImportEnableYoutubeDownload(bool v) async {
    settings.importEnableYoutubeDownload = v;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setImportWifiOnly(bool v) async {
    settings.importWifiOnly = v;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setImportDefaultQuality(String quality) async {
    settings.importDefaultQuality = quality;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setImportMaxConcurrentVideos(int value) async {
    settings.importMaxConcurrentVideos = value.clamp(1, 4).toInt();
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setImportMaxConcurrentAudios(int value) async {
    settings.importMaxConcurrentAudios = value.clamp(1, 3).toInt();
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setHapticsEnabled(bool v) async {
    settings.hapticsEnabled = v;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setReduceAnimations(bool v) async {
    settings.reduceAnimations = v;
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setAmoled(bool v) async {
    settings.amoled = v;
    if (v && settings.themeMode == ThemeMode.light) {
      settings.themeMode = ThemeMode.dark;
    }
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  /// Selects one of the four user-facing visual modes.
  Future<void> setAppearanceMode(String mode) async {
    switch (mode) {
      case 'light':
        settings.themeMode = ThemeMode.light;
        settings.amoled = false;
      case 'amoled':
        settings.themeMode = ThemeMode.dark;
        settings.amoled = true;
      case 'system':
        settings.themeMode = ThemeMode.system;
        settings.amoled = false;
      case 'dark':
      default:
        settings.themeMode = ThemeMode.dark;
        settings.amoled = false;
    }
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  String get appearanceMode {
    if (settings.themeMode == ThemeMode.light) return 'light';
    if (settings.themeMode == ThemeMode.system) return 'system';
    return settings.amoled ? 'amoled' : 'dark';
  }

  /// Restores every app setting to its default without touching media,
  /// library, playlists, favorites, or import history.
  Future<void> resetToDefaults() async {
    settings = AppSettings();
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  Locale? get locale {
    if (settings.languageCode == 'system') return null;
    return Locale(
      const {'ar', 'en', 'fr'}.contains(settings.languageCode)
          ? settings.languageCode
          : 'ar',
    );
  }
}

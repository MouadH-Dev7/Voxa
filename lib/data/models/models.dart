import 'package:flutter/material.dart';

enum TrackMediaType { audio, video }

class Track {
  final int id;
  final String title;
  final String artist;
  final String album;
  final String? albumArt;
  final String uri;
  final Duration duration;
  final String? genre;
  final int? dateAdded;

  /// MediaStore `content://` URI when available (preferred identity/playback).
  final String? mediaStoreUri;

  /// Canonical filesystem path when available.
  final String? filePath;

  /// Real folder path containing the file, when the scanner/SAF resolved one.
  final String? folderPath;

  /// File size in bytes when known (used for duplicate detection).
  final int? fileSizeBytes;

  /// Source YouTube video id for imported tracks when available.
  final String? videoId;

  /// Human-readable selected format label for imported tracks.
  final String? formatLabel;

  /// Imported media kind. Missing values in old persisted maps default to audio.
  final TrackMediaType mediaType;

  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumArt,
    required this.uri,
    required this.duration,
    this.genre,
    this.dateAdded,
    this.mediaStoreUri,
    this.filePath,
    this.folderPath,
    this.fileSizeBytes,
    this.videoId,
    this.formatLabel,
    this.mediaType = TrackMediaType.audio,
  });

  String get artistOrUnknown =>
      artist.trim().isEmpty ? 'فنان غير معروف' : artist;
  String get albumOrUnknown => album.trim().isEmpty ? 'ألبوم غير معروف' : album;
  String get titleOrUnknown => title.trim().isEmpty ? 'ملف صوتي' : title;

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'artist': artist,
    'album': album,
    'albumArt': albumArt,
    'uri': uri,
    'durationMs': duration.inMilliseconds,
    'genre': genre,
    'dateAdded': dateAdded,
    if ((mediaStoreUri ?? '').isNotEmpty) 'mediaStoreUri': mediaStoreUri,
    if ((filePath ?? '').isNotEmpty) 'filePath': filePath,
    if ((folderPath ?? '').isNotEmpty) 'folderPath': folderPath,
    if (fileSizeBytes != null) 'fileSizeBytes': fileSizeBytes,
    if ((videoId ?? '').isNotEmpty) 'videoId': videoId,
    if ((formatLabel ?? '').isNotEmpty) 'formatLabel': formatLabel,
    'mediaType': mediaType.name,
  };

  factory Track.fromMap(Map<String, dynamic> m) => Track(
    id: m['id'] as int,
    title: (m['title'] ?? '') as String,
    artist: (m['artist'] ?? '') as String,
    album: (m['album'] ?? '') as String,
    albumArt: m['albumArt'] as String?,
    uri: (m['uri'] ?? '') as String,
    duration: Duration(milliseconds: (m['durationMs'] ?? 0) as int),
    genre: m['genre'] as String?,
    dateAdded: m['dateAdded'] as int?,
    mediaStoreUri: m['mediaStoreUri'] as String?,
    filePath: m['filePath'] as String?,
    folderPath: m['folderPath'] as String?,
    fileSizeBytes: (m['fileSizeBytes'] as num?)?.toInt(),
    videoId: m['videoId'] as String?,
    formatLabel: m['formatLabel'] as String?,
    mediaType: TrackMediaType.values.firstWhere(
      (value) => value.name == m['mediaType'],
      orElse: () => TrackMediaType.audio,
    ),
  );
}

class Playlist {
  final String id;
  String name;
  final List<int> trackIds;
  final int createdAt;

  Playlist({
    required this.id,
    required this.name,
    required this.trackIds,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'trackIds': trackIds,
    'createdAt': createdAt,
  };

  factory Playlist.fromMap(Map<String, dynamic> m) => Playlist(
    id: m['id'] as String,
    name: (m['name'] ?? 'قائمة تشغيل') as String,
    trackIds: ((m['trackIds'] ?? []) as List).cast<int>(),
    createdAt: (m['createdAt'] ?? 0) as int,
  );
}

class AppSettings {
  ThemeMode themeMode;
  String accent;
  String languageCode; // 'ar', 'en', 'fr', or 'system'
  bool gapless;
  int crossfadeSeconds;
  bool replayGain;
  bool showMiniPlayer;
  bool importAutoStartOnShare;
  bool importSaveToSharedMusic;
  bool importEnableYoutubeDownload;
  bool importWifiOnly;
  String importDefaultQuality;

  /// Maximum number of downloads that may run at the same time per media type.
  int importMaxConcurrentVideos;
  int importMaxConcurrentAudios;

  // Appearance / accessibility (Round 22).
  bool hapticsEnabled;
  bool reduceAnimations;

  /// When true, [themeMode] dark renders the pure-black AMOLED palette.
  bool amoled;

  AppSettings({
    this.themeMode = ThemeMode.dark,
    this.accent = 'violet',
    this.languageCode = 'system',
    this.gapless = true,
    this.crossfadeSeconds = 0,
    this.replayGain = false,
    this.showMiniPlayer = true,
    this.importAutoStartOnShare = true,
    this.importSaveToSharedMusic = true,
    this.importEnableYoutubeDownload = true,
    this.importWifiOnly = false,
    this.importDefaultQuality = 'best_audio',
    this.importMaxConcurrentVideos = 1,
    this.importMaxConcurrentAudios = 1,
    this.hapticsEnabled = true,
    this.reduceAnimations = false,
    this.amoled = false,
  });

  Map<String, dynamic> toMap() => {
    'themeMode': themeMode.name,
    'accent': accent,
    'languageCode': languageCode,
    'gapless': gapless,
    'crossfadeSeconds': crossfadeSeconds,
    'replayGain': replayGain,
    'showMiniPlayer': showMiniPlayer,
    'import_auto_start_on_share': importAutoStartOnShare,
    'import_save_to_shared_music': importSaveToSharedMusic,
    'import_enable_youtube_download': importEnableYoutubeDownload,
    'import_wifi_only': importWifiOnly,
    'import_default_quality': importDefaultQuality,
    'import_max_concurrent_videos': importMaxConcurrentVideos,
    'import_max_concurrent_audios': importMaxConcurrentAudios,
    'haptics_enabled': hapticsEnabled,
    'reduce_animations': reduceAnimations,
    'amoled': amoled,
  };

  factory AppSettings.fromMap(Map<String, dynamic> m) => AppSettings(
    themeMode: ThemeMode.values.firstWhere(
      (e) => e.name == m['themeMode'],
      orElse: () => ThemeMode.dark,
    ),
    accent: (m['accent'] ?? 'violet') as String,
    languageCode: (m['languageCode'] ?? 'system') as String,
    gapless: (m['gapless'] ?? true) as bool,
    crossfadeSeconds: (m['crossfadeSeconds'] ?? 0) as int,
    replayGain: (m['replayGain'] ?? false) as bool,
    showMiniPlayer: (m['showMiniPlayer'] ?? true) as bool,
    importAutoStartOnShare: (m['import_auto_start_on_share'] ?? true) as bool,
    importSaveToSharedMusic: (m['import_save_to_shared_music'] ?? true) as bool,
    importEnableYoutubeDownload:
        (m['import_enable_youtube_download'] ?? true) as bool,
    importWifiOnly: (m['import_wifi_only'] ?? false) as bool,
    importDefaultQuality:
        (m['import_default_quality'] ?? 'best_audio') as String,
    importMaxConcurrentVideos:
        ((m['import_max_concurrent_videos'] as num?)?.toInt() ?? 1)
            .clamp(1, 4)
            .toInt(),
    importMaxConcurrentAudios:
        ((m['import_max_concurrent_audios'] as num?)?.toInt() ?? 1)
            .clamp(1, 3)
            .toInt(),
    hapticsEnabled: (m['haptics_enabled'] ?? true) as bool,
    reduceAnimations: (m['reduce_animations'] ?? false) as bool,
    amoled: (m['amoled'] ?? false) as bool,
  );
}

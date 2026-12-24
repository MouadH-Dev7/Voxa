import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:audio_service/audio_service.dart';

import 'app/app.dart';
import 'core/services/audio_handler.dart';
import 'core/services/foreground_import_notifications.dart';
import 'core/services/media_download_service.dart';
import 'core/services/music_scanner_service.dart';
import 'core/services/network_info.dart';
import 'core/services/share_coordinator.dart';
import 'core/services/share_intent_service.dart';
import 'core/services/source_resolver.dart';
import 'core/services/storage_service.dart';
import 'providers/import_provider.dart';
import 'providers/library_provider.dart';
import 'providers/player_provider.dart';
import 'providers/playlists_provider.dart';
import 'providers/settings_provider.dart';
import 'features/video/providers/video_library_provider.dart';
import 'features/video/providers/video_organization_provider.dart';
import 'features/video/providers/video_player_provider.dart';
import 'features/video/providers/video_player_settings_provider.dart';
import 'features/video/services/video_subtitle_service.dart';
import 'features/video/services/video_audio_coordinator.dart';
import 'features/video/services/video_library_service.dart';
import 'features/video/services/video_thumbnail_service.dart';

late VoxaAudioHandler audioHandler;

/// Redacted timing diagnostics: active in debug and profile, silent in release.
void _diag(String message) {
  if (!kReleaseMode) debugPrint(message);
}

Future<void> main() async {
  final mainClock = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  final storage = StorageService();
  // Start loading persisted data while the audio service is being set up.
  final storageReady = storage.init();

  audioHandler = await AudioService.init(
    builder: () => VoxaAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.example.melo.playback',
      androidNotificationChannelName: 'تشغيل Voxa',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      androidNotificationIcon: 'drawable/ic_stat_voxa',
    ),
  );

  await storageReady;

  final scanner = MusicScannerService();
  final settings = SettingsProvider(storage)..load();
  final library = LibraryProvider(scanner, storage);

  // Foreground download notification: its own channel/service id so it can
  // coexist with audio_service's playback notification.
  ForegroundImportNotifications.initialize();
  // Single shared instance so the share coordinator can queue imports before
  // the first frame and the UI observes the same provider.
  final importProvider = ImportProvider(
    storage,
    RealMediaImporter(),
    resolver: SourceResolver(
      isYoutubeDownloadEnabled: () =>
          settings.settings.importEnableYoutubeDownload,
    ),
    notifications: ForegroundImportNotifications(),
    networkInfo: ConnectivityNetworkInfo(),
    saveToSharedMusic: () => settings.settings.importSaveToSharedMusic,
    maxConcurrentAudioDownloads: () =>
        settings.settings.importMaxConcurrentAudios,
    maxConcurrentVideoDownloads: () =>
        settings.settings.importMaxConcurrentVideos,
  );
  importProvider.onMissingFile = library.removeImportedFile;
  importProvider.onTrackImported = library.addImportedTrack;
  unawaited(() async {
    // The library must be ready before load() can report missing imported files.
    final libraryClock = Stopwatch()..start();
    await library.init();
    final libraryMs = libraryClock.elapsedMilliseconds;
    final importClock = Stopwatch()..start();
    await importProvider.load();
    _diag('DIAG library_init_ms=$libraryMs');
    _diag('DIAG import_load_ms=${importClock.elapsedMilliseconds}');
    // Time-to-interactive: the first frame rendered after both providers are
    // ready. scheduleFrame() guarantees the callback runs even if no widget
    // marked itself dirty after the providers finished loading.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _diag('DIAG time_to_interactive_ms=${mainClock.elapsedMilliseconds}');
    });
    WidgetsBinding.instance.scheduleFrame();
  }());

  final navigatorKey = GlobalKey<NavigatorState>();
  final messengerKey = GlobalKey<ScaffoldMessengerState>();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider<LibraryProvider>.value(value: library),
        ChangeNotifierProvider(
          create: (_) => PlaylistsProvider(storage)..load(),
        ),
        ChangeNotifierProvider(
          create: (_) => VideoLibraryProvider(
            storage,
            VideoLibraryService(),
            VideoThumbnailService(),
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => VideoOrganizationProvider(storage),
        ),
        ChangeNotifierProvider(
          create: (_) => VideoPlayerSettingsProvider(storage)
            ..load()
            ..ensurePersisted(),
        ),
        ChangeNotifierProvider(
          create: (context) => VideoPlayerProvider(
            audio: DefaultVideoAudioCoordinator(
              playing: () => audioHandler.player.playing,
              pause: audioHandler.pause,
            ),
            settingsProvider: context.read<VideoPlayerSettingsProvider>(),
            subtitleService: VideoSubtitleService(
              picker: const SafExternalSubtitlePicker(),
            ),
          ),
        ),
        ChangeNotifierProvider<ImportProvider>.value(value: importProvider),
        ChangeNotifierProxyProvider2<
          LibraryProvider,
          PlaylistsProvider,
          PlayerProvider
        >(
          create: (_) => PlayerProvider(audioHandler, storage),
          update: (_, lib, playlists, player) {
            player ??= PlayerProvider(audioHandler, storage);
            player.bindLibrary(lib);
            player.bindPlaylists(playlists);
            return player;
          },
        ),
      ],
      child: VoxaApp(
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: messengerKey,
      ),
    ),
  );

  _diag('DIAG startup_main_ms=${mainClock.elapsedMilliseconds}');

  WidgetsBinding.instance.addPostFrameCallback((_) {
    _diag('DIAG first_frame_ms=${mainClock.elapsedMilliseconds}');
    ShareIntentCoordinator(
      service: ShareIntentService(),
      imports: importProvider,
      settings: settings,
      navigatorKey: navigatorKey,
      messengerKey: messengerKey,
    ).start();
  });
}

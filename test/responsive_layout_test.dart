// Regression test: every main screen, tab, sheet and menu must render on a
// narrow 320x640 phone in French (the longest labels) at a 2x accessibility
// text scale without RenderFlex overflow. Arabic (RTL) and English pass too;
// change `lang`/`textScale` below to audit other combinations.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/app/app.dart';
import 'package:voxa/core/services/media_download_service.dart';
import 'package:voxa/core/services/media_source.dart';
import 'package:voxa/core/services/music_scanner_service.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/features/import/screens/import_center_screen.dart';
import 'package:voxa/features/import/widgets/format_selector_sheet.dart';
import 'package:voxa/features/library/screens/duplicate_tracks_screen.dart';
import 'package:voxa/features/library/screens/folder_management_screen.dart';
import 'package:voxa/features/library/screens/library_screen.dart';
import 'package:voxa/features/player/screens/listening_tools_screen.dart';
import 'package:voxa/features/player/screens/now_playing_screen.dart';
import 'package:voxa/features/playlists/screens/playlists_screen.dart';
import 'package:voxa/features/queue/screens/queue_screen.dart';
import 'package:voxa/features/settings/screens/settings_screen.dart';
import 'package:voxa/features/sleep_timer/screens/sleep_timer_screen.dart';
import 'package:voxa/features/splash/screens/splash_screen.dart';
import 'package:voxa/features/video/models/video_item.dart';
import 'package:voxa/features/video/models/video_playback_state.dart';
import 'package:voxa/features/video/models/video_player_settings.dart';
import 'package:voxa/features/video/models/video_track_info.dart';
import 'package:voxa/features/video/services/video_gesture_controller.dart';
import 'package:voxa/features/video/widgets/video_gesture_overlay.dart';
import 'package:voxa/features/video/widgets/video_player_controls.dart';
import 'package:voxa/features/video/widgets/video_selection_sheets.dart';
import 'package:voxa/features/video/providers/video_library_provider.dart';
import 'package:voxa/features/video/providers/video_organization_provider.dart';
import 'package:voxa/features/video/screens/video_library_screen.dart';
import 'package:voxa/features/video/services/video_library_service.dart';
import 'package:voxa/features/video/services/video_organization_service.dart';
import 'package:voxa/features/video/services/video_thumbnail_service.dart';
import 'package:voxa/providers/import_provider.dart';
import 'package:voxa/providers/library_provider.dart';
import 'package:voxa/providers/player_provider.dart';
import 'package:voxa/providers/playlists_provider.dart';
import 'package:voxa/providers/settings_provider.dart';

class _FakePlayer extends ChangeNotifier implements PlayerProvider {
  @override
  final StorageService storage;
  _FakePlayer(this.storage);
  @override
  Track? current;
  @override
  List<Track> queue = [];
  @override
  Duration position = Duration.zero;
  @override
  Duration duration = Duration.zero;
  @override
  bool playing = false;
  @override
  bool shuffle = false;
  @override
  LoopMode loopMode = LoopMode.off;
  @override
  Duration? sleepRemaining;
  @override
  bool sleepAtEndOfTrack = false;
  @override
  bool sleepFadeOut = true;
  @override
  double speed = 1.0;
  @override
  Duration? abStart;
  @override
  Duration? abEnd;
  @override
  bool get abRepeatActive => abStart != null && abEnd != null;
  @override
  List<Duration> bookmarks = const [];
  @override
  Future<void> setSpeed(double value) async {
    speed = value.clamp(PlayerProvider.minSpeed, PlayerProvider.maxSpeed);
  }

  @override
  Future<bool> addBookmark() async => false;
  @override
  Future<void> removeBookmark(Duration position) async {}
  @override
  Future<void> jumpToBookmark(Duration position) async {}
  @override
  bool setAbStart() {
    abStart = position;
    return true;
  }

  @override
  bool setAbEnd() {
    if (abStart == null || position <= abStart!) return false;
    abEnd = position;
    return true;
  }

  @override
  void clearAbRepeat() {
    abStart = null;
    abEnd = null;
  }

  @override
  Future<void> togglePlay() async {}
  @override
  Future<void> next() async {}
  @override
  Future<void> previous() async {}
  @override
  Future<void> seek(Duration d) async {}
  @override
  Future<void> toggleShuffle() async {}
  @override
  Future<void> cycleLoop() async {}
  @override
  void setSleepTimer(Duration d) {
    sleepRemaining = d;
    sleepAtEndOfTrack = false;
  }

  @override
  void setSleepAtEndOfTrack() {
    sleepRemaining = null;
    sleepAtEndOfTrack = true;
  }

  @override
  void setSleepFadeOut(bool enabled) => sleepFadeOut = enabled;
  @override
  void cancelSleepTimer() {
    sleepRemaining = null;
    sleepAtEndOfTrack = false;
  }

  @override
  String formatDuration(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  @override
  Future<void> clearQueue() async {}
  @override
  Future<void> removeFromQueue(int index) async {}
  @override
  Future<void> moveQueue(int oldIndex, int newIndex) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopImporter implements MediaImporter {
  @override
  Future<bool> fileExists(String path) async => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SampleScanner extends MusicScannerService {
  final List<Track> tracks;
  _SampleScanner(this.tracks);
  @override
  Future<PermissionState> ensurePermission() async => PermissionState.granted;
  @override
  Future<List<Track>> scan() async => tracks;
}

class _FakeVideoSource implements VideoLibrarySource {
  List<VideoItem> videos = const [];
  @override
  Future<VideoPermissionState> ensurePermission() async =>
      VideoPermissionState.granted;
  @override
  Future<List<VideoItem>> queryVideos() async => videos;
  @override
  Future<bool> openSettings() async => true;
}

Track _track(int id) => Track(
  id: id,
  title: 'Titre très long avec beaucoup de mots pour tester le débordement $id',
  artist: 'Artiste au nom interminable numéro $id',
  album: 'Album avec un titre vraiment très long $id',
  albumArt: null,
  uri: 'content://audio/$id',
  duration: const Duration(minutes: 4, seconds: 12),
);

List<Track> _organizationTracks() => [
  Track(
    id: 1,
    title: 'Titre très long en double pour tester le débordement',
    artist: 'Artiste avec un nom très long',
    album: 'Album partagé',
    albumArt: null,
    uri: 'content://media/external/audio/media/1',
    mediaStoreUri: 'content://media/external/audio/media/1',
    filePath: '/storage/emulated/0/Music/Rock/Titre très long en double pour tester le débordement.mp3',
    folderPath: '/storage/emulated/0/Music/Rock',
    duration: const Duration(minutes: 4, seconds: 12),
    dateAdded: 5,
    fileSizeBytes: 4194304,
  ),
  Track(
    id: 2,
    title: 'Titre très long en double pour tester le débordement',
    artist: 'Artiste avec un nom très long',
    album: 'Album partagé',
    albumArt: null,
    uri: 'content://media/external/audio/media/2',
    mediaStoreUri: 'content://media/external/audio/media/2',
    filePath: '/storage/emulated/0/Music/Jazz/Titre très long en double pour tester le débordement.mp3',
    folderPath: '/storage/emulated/0/Music/Jazz',
    duration: const Duration(minutes: 4, seconds: 12),
    dateAdded: 4,
    fileSizeBytes: 4194304,
  ),
  Track(
    id: 3,
    title: 'Une autre chanson avec un titre interminable',
    artist: 'Artiste au nom interminable',
    album: 'Album partagé',
    albumArt: null,
    uri: 'content://media/external/audio/media/3',
    mediaStoreUri: 'content://media/external/audio/media/3',
    filePath: '/storage/emulated/0/Music/Rock/Autre chanson.flac',
    folderPath: '/storage/emulated/0/Music/Rock',
    duration: const Duration(minutes: 7),
    dateAdded: 3,
    fileSizeBytes: 10485760,
  ),
  Track(
    id: 4,
    title: 'Piste sans dossier réel',
    artist: 'Artiste',
    album: 'Album partagé',
    albumArt: null,
    uri: 'content://media/external/audio/media/4',
    mediaStoreUri: 'content://media/external/audio/media/4',
    duration: const Duration(minutes: 2),
    dateAdded: 2,
  ),
];

VideoItem _video(
  String id, {
  String? title,
  String? fileName,
  int dateAdded = 1,
}) => VideoItem(
  id: id,
  uri: 'content://video/$id',
  displayName: fileName ?? 'video_$id.mp4',
  title: title ?? 'Titre de vidéo vraiment très long numéro $id',
  fileName: fileName ?? 'video_$id.mp4',
  durationMs: 120000,
  sizeBytes: 5000000,
  width: 1920,
  height: 1080,
  dateAdded: dateAdded,
);

MediaFormatOption _fmt({
  required String id,
  required String label,
  required String ext,
  required MediaTrackKind kind,
  String? quality,
}) => MediaFormatOption(
  id: MediaFormatId.values.firstWhere((v) => v.name == id),
  label: label,
  extension: ext,
  mediaKind: kind,
  qualityLabel: quality,
  bitrateBps: kind == MediaTrackKind.audio ? 128000 : null,
  estimatedBytes: 15000000,
  downloadUrl: 'https://example.com/file.$ext',
);

ImportJob _historyJob(
  String id, {
  String ext = 'm4a',
  ImportStatus status = ImportStatus.completed,
  bool indexingFailed = false,
  double? progress,
}) => ImportJob(
  id: id,
  sourceUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
  createdAt: DateTime.now(),
  sourceType: MediaSourceType.youtubeLink,
  videoId: 'dQw4w9WgXcQ',
  title: 'Titre de média sauvegardé très long numéro $id',
  artist: 'Artiste avec un nom très long',
  durationMs: 245000,
  status: status,
  progress: progress,
  bytesReceived: 1024 * 1024,
  bytesPerSecond: 1024 * 200,
  estimatedRemaining: const Duration(seconds: 30),
  error: status == ImportStatus.failed
      ? 'Une erreur de téléchargement très détaillée avec beaucoup de texte'
      : null,
  filePath: status == ImportStatus.completed ? '/tmp/saved_$id.$ext' : null,
  extension: ext,
  selectedFormat: _fmt(
    id: ext == 'mp4' ? 'mp4' : 'm4a',
    label: ext == 'mp4' ? 'MP4 (1080p)' : 'M4A (AAC)',
    ext: ext,
    kind: ext == 'mp4' ? MediaTrackKind.audioAndVideo : MediaTrackKind.audio,
    quality: ext == 'mp4' ? '1080p' : '128 kbps',
  ),
  completedAt: status == ImportStatus.completed ? DateTime.now() : null,
  totalBytes: status == ImportStatus.completed ? 15000000 : null,
  libraryIndexingFailed: indexingFailed,
);

class _Ctx {
  final StorageService storage;
  final ImportProvider imports;
  final LibraryProvider library;
  final PlayerProvider player;
  final PlaylistsProvider playlists;
  final SettingsProvider settings;
  final VideoLibraryProvider video;
  final VideoOrganizationProvider organization;
  _Ctx({
    required this.storage,
    required this.imports,
    required this.library,
    required this.player,
    required this.playlists,
    required this.settings,
    required this.video,
    required this.organization,
  });
}

Future<_Ctx> _ctx({
  String lang = 'en',
  List<ImportJob> jobs = const [],
  List<Track>? tracks,
}) async {
  SharedPreferences.setMockInitialValues({});
  final storage = StorageService();
  await storage.init();
  final songTracks = tracks ?? [for (var i = 1; i <= 4; i++) _track(i)];
  final imports = ImportProvider(storage, _NoopImporter(), notifications: null);
  await imports.load();
  imports.jobs.addAll(jobs);
  final library = LibraryProvider(_SampleScanner(songTracks), storage);
  await library.refresh();
  final playlists = PlaylistsProvider(storage)..load();
  final playlist = await playlists.create('Liste de lecture au nom très long');
  for (var i = 1; i <= 4; i++) {
    await playlists.addTrack(playlist.id, i);
  }
  await playlists.toggleFavorite(1);
  final settings = SettingsProvider(storage)..load();
  await settings.setLanguage(lang);
  final player = _FakePlayer(storage)
    ..current = songTracks.first
    ..queue = songTracks
    ..position = const Duration(seconds: 30)
    ..duration = const Duration(seconds: 252);
  final source = _FakeVideoSource()
    ..videos = [
      _video(
        '1',
        title: 'Breaking Bad S01E01',
        fileName: 'Breaking.Bad.S01E01.mkv',
        dateAdded: 5,
      ),
      _video(
        '2',
        title: 'Breaking Bad S01E02',
        fileName: 'Breaking.Bad.S01E02.mkv',
        dateAdded: 4,
      ),
      _video(
        '3',
        title:
            'Un film au titre interminable avec énormément de mots pour tester',
        fileName: 'Film.2010.mp4',
        dateAdded: 3,
      ),
      _video('4', dateAdded: 2),
      _video('5', dateAdded: 1),
    ];
  final video = VideoLibraryProvider(
    storage,
    source,
    VideoThumbnailService(loader: (_, _) async => null),
  );
  await video.load();
  final organization = VideoOrganizationProvider(
    storage,
    runner: (videos, overrides) async =>
        VideoOrganizationService().organize(videos, overrides),
  );
  organization.syncVideos(video.videos);
  return _Ctx(
    storage: storage,
    imports: imports,
    library: library,
    player: player,
    playlists: playlists,
    settings: settings,
    video: video,
    organization: organization,
  );
}

Widget _wrap(_Ctx c, Widget home, {double textScale = 1.0}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ImportProvider>.value(value: c.imports),
      ChangeNotifierProvider<LibraryProvider>.value(value: c.library),
      ChangeNotifierProvider<PlayerProvider>.value(value: c.player),
      ChangeNotifierProvider<PlaylistsProvider>.value(value: c.playlists),
      ChangeNotifierProvider<SettingsProvider>.value(value: c.settings),
      ChangeNotifierProvider<VideoLibraryProvider>.value(value: c.video),
      ChangeNotifierProvider<VideoOrganizationProvider>.value(
        value: c.organization,
      ),
    ],
    child: VoxaApp(
      key: UniqueKey(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: home,
        ),
      ),
    ),
  );
}

Future<void> _audit(
  WidgetTester tester,
  String name,
  Widget Function(_Ctx c) screen, {
  Future<void> Function(WidgetTester tester, _Ctx c)? interact,
  Future<void> Function(_Ctx c)? setup,
  List<ImportJob> jobs = const [],
  List<Track>? tracks,
  String lang = 'fr',
  double textScale = 2.0,
  ui.Size size = const ui.Size(320, 640),
}) async {
  final c = await _ctx(lang: lang, jobs: jobs, tracks: tracks);
  addTearDown(c.imports.dispose);
  addTearDown(c.library.dispose);
  addTearDown(c.playlists.dispose);
  addTearDown(c.settings.dispose);
  addTearDown(c.player.dispose);
  addTearDown(c.video.dispose);
  addTearDown(c.organization.dispose);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  if (setup != null) await setup(c);

  final errors = <String>[];
  final oldOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    errors.add('[$name] ${details.exceptionAsString()}');
    // ignore: avoid_print
    print(details.toString());
  };
  void collect(String where) {
    Object? e;
    while ((e = tester.takeException()) != null) {
      errors.add('[$name/$where] $e');
    }
  }

  try {
    await tester.pumpWidget(_wrap(c, screen(c), textScale: textScale));
    await tester.pumpAndSettle();
    collect('initial');
    if (interact != null) {
      await interact(tester, c);
      collect('interact');
    }
  } finally {
    FlutterError.onError = oldOnError;
  }
  expect(errors, isEmpty);
}

void main() {
  testWidgets('landscape short height', (tester) async {
    const size = ui.Size(640, 320);
    await _audit(
      tester,
      'landscape-library',
      (_) => const LibraryScreen(),
      size: size,
      textScale: 1.0,
    );
    await _audit(
      tester,
      'landscape-nowplaying',
      (_) => const NowPlayingScreen(),
      size: size,
      textScale: 1.0,
    );
    await _audit(
      tester,
      'landscape-settings',
      (_) => const SettingsScreen(),
      size: size,
      textScale: 1.0,
    );
  });

  testWidgets('splash entrance', (tester) async {
    await _audit(
      tester,
      'splash',
      (_) => const SplashScreen(),
      interact: (tester, c) async {
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('settings', (tester) async {
    await _audit(
      tester,
      'settings',
      (_) => const SettingsScreen(),
      interact: (tester, c) async {
        final scroll = find.byType(Scrollable).last;
        for (var i = 0; i < 8; i++) {
          await tester.drag(scroll, const Offset(0, -300));
          await tester.pumpAndSettle();
        }
      },
    );
  });

  testWidgets('sleep timer active', (tester) async {
    await _audit(tester, 'sleep', (c) {
      c.player.sleepRemaining = const Duration(minutes: 12, seconds: 30);
      return const SleepTimerScreen();
    });
  });

  testWidgets('sleep timer end of track', (tester) async {
    await _audit(tester, 'sleep-end', (c) {
      c.player.sleepAtEndOfTrack = true;
      return const SleepTimerScreen();
    });
  });

  testWidgets('listening tools', (tester) async {
    await _audit(tester, 'listening-tools', (c) {
      c.player
        ..speed = 1.25
        ..position = const Duration(seconds: 42)
        ..abStart = const Duration(seconds: 12)
        ..abEnd = const Duration(seconds: 45)
        ..bookmarks = const [
          Duration(seconds: 5),
          Duration(seconds: 75),
          Duration(minutes: 3),
        ];
      return const ListeningToolsScreen();
    });
  });

  testWidgets('library', (tester) async {
    await _audit(
      tester,
      'library',
      (_) => const LibraryScreen(),
      interact: (tester, c) async {
        for (final label in ['Albums', 'Artistes', 'Dossiers']) {
          if (find.text(label).evaluate().isEmpty) continue;
          await tester.ensureVisible(find.text(label).first);
          await tester.tap(find.text(label).first, warnIfMissed: false);
          await tester.pumpAndSettle();
        }
      },
    );
    await _audit(
      tester,
      'library-selection',
      (_) => const LibraryScreen(),
      interact: (tester, c) async {
        final song = find.textContaining('Titre très long');
        await tester.scrollUntilVisible(
          song.first,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.longPress(song.first);
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('library organization screens', (tester) async {
    await _audit(
      tester,
      'folder-management-rules',
      (_) => const FolderManagementScreen(),
      tracks: _organizationTracks(),
      setup: (c) async {
        await c.library.addIncludedFolder('/storage/emulated/0/Music/Rock');
        await c.library.addExcludedFolder('/storage/emulated/0/Music/Jazz');
      },
      interact: (tester, c) async {
        final scrollables = find.byType(Scrollable);
        if (scrollables.evaluate().isNotEmpty) {
          await tester.drag(scrollables.first, const Offset(0, -300));
          await tester.pumpAndSettle();
        }
      },
    );
    await _audit(
      tester,
      'duplicate-tracks',
      (_) => const DuplicateTracksScreen(),
      tracks: _organizationTracks(),
      interact: (tester, c) async {
        final scrollables = find.byType(Scrollable);
        if (scrollables.evaluate().isNotEmpty) {
          await tester.drag(scrollables.first, const Offset(0, -250));
          await tester.pumpAndSettle();
        }
      },
    );
    await _audit(
      tester,
      'library-filter-sheet',
      (_) => const LibraryScreen(),
      tracks: _organizationTracks(),
      interact: (tester, c) async {
        await tester.tap(find.text('Filtrer'));
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('playlists', (tester) async {
    await _audit(tester, 'playlists', (_) => const PlaylistsScreen());
    await _audit(
      tester,
      'playlist-menu',
      (_) => const PlaylistsScreen(),
      interact: (tester, c) async {
        await tester.longPress(find.text('Liste de lecture au nom très long'));
        await tester.pumpAndSettle();
      },
    );
    await _audit(
      tester,
      'playlist-detail',
      (_) => const PlaylistsScreen(),
      interact: (tester, c) async {
        await tester.tap(find.text('Liste de lecture au nom très long'));
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('queue', (tester) async {
    await _audit(tester, 'queue', (_) => const QueueScreen());
  });

  testWidgets('now playing', (tester) async {
    await _audit(tester, 'nowplaying', (_) => const NowPlayingScreen());
  });

  testWidgets('import center with history', (tester) async {
    await _audit(
      tester,
      'import',
      (_) => const ImportCenterScreen(),
      jobs: [
        _historyJob('h1'),
        _historyJob('h2', ext: 'mp4', indexingFailed: true),
        _historyJob('h3', status: ImportStatus.failed),
        _historyJob(
          'h4',
          status: ImportStatus.downloading,
          ext: 'mp4',
          progress: 0.42,
        ),
        _historyJob('h5', status: ImportStatus.saving, progress: 0.72),
      ],
      interact: (tester, c) async {
        final scroll = find.byType(Scrollable).first;
        for (var i = 0; i < 6; i++) {
          await tester.drag(scroll, const Offset(0, -300));
          await tester.pumpAndSettle();
        }
      },
    );
  });

  testWidgets('video library list grid group', (tester) async {
    await _audit(
      tester,
      'video-grid',
      (_) => const VideoLibraryScreen(),
      interact: (tester, c) async {
        final scroll = find.byType(Scrollable).last;
        for (var i = 0; i < 5; i++) {
          await tester.drag(scroll, const Offset(0, -250));
          await tester.pumpAndSettle();
        }
      },
    );
    await _audit(
      tester,
      'video-list',
      (_) => const VideoLibraryScreen(),
      interact: (tester, c) async {
        await tester.tap(find.byIcon(Icons.view_list_rounded));
        await tester.pumpAndSettle();
      },
    );
    await _audit(
      tester,
      'video-details',
      (_) => const VideoLibraryScreen(),
      interact: (tester, c) async {
        await tester.tap(find.byType(PopupMenuButton<String>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(PopupMenuItem<String>).at(1));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
        await tester.pumpAndSettle();
      },
    );
    await _audit(
      tester,
      'video-classification',
      (_) => const VideoLibraryScreen(),
      interact: (tester, c) async {
        await tester.tap(find.byType(PopupMenuButton<String>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(PopupMenuItem<String>).at(2));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
        await tester.pumpAndSettle();
      },
    );
    await _audit(
      tester,
      'video-group',
      (_) => const VideoLibraryScreen(),
      interact: (tester, c) async {
        await tester.tap(find.text('Breaking Bad'));
        await tester.pumpAndSettle();
        final scroll = find.byType(Scrollable).last;
        for (var i = 0; i < 4; i++) {
          await tester.drag(scroll, const Offset(0, -250));
          await tester.pumpAndSettle();
        }
      },
    );
  });

  testWidgets('video controls and gesture overlays', (tester) async {
    await _audit(
      tester,
      'video-controls',
      (_) => Scaffold(
        backgroundColor: Colors.black,
        body: VideoPlayerControls(
          state: VideoPlaybackState(
            video: _video('1'),
            status: VideoPlayerStatus.playing,
            position: const Duration(minutes: 12, seconds: 34),
            duration: const Duration(hours: 2, minutes: 5),
          ),
          onClose: () {},
          onTogglePlay: () {},
          onToggleFullscreen: () {},
          onToggleOrientationLock: () {},
          onSeek: (_) {},
          onSkipBack: () {},
          onSkipForward: () {},
          onOpenMore: () {},
          onShowSettings: () {},
        ),
      ),
    );
    for (final type in VideoGestureType.values) {
      await _audit(
        tester,
        'gesture-${type.name}',
        (_) => Scaffold(
          backgroundColor: Colors.black,
          body: VideoGestureOverlay(
            type: type,
            level: 0.6,
            from: const Duration(minutes: 3),
            to: const Duration(minutes: 4),
          ),
        ),
      );
    }
  });

  testWidgets('video selection sheets', (tester) async {
    await _audit(
      tester,
      'speed-sheet',
      (_) =>
          Scaffold(body: PlaybackSpeedSheet(selected: 1.0, onSelected: (_) {})),
    );
    await _audit(
      tester,
      'audio-sheet',
      (_) => Scaffold(
        body: AudioTrackSelectionSheet(
          tracks: const [
            VideoAudioTrackInfo(
              id: 'a1',
              title: 'Piste audio française avec un nom très long',
              language: 'Français',
              codec: 'AAC',
              channels: 2,
              isExternal: true,
            ),
          ],
          selectedId: 'a1',
          onSelected: (_) {},
        ),
      ),
    );
    await _audit(
      tester,
      'subtitle-sheet',
      (_) => Scaffold(
        body: SubtitleSelectionSheet(
          tracks: const [
            VideoSubtitleTrackInfo(
              id: 's1',
              title: 'Sous-titres français complets avec un nom très long',
              language: 'Français',
              isExternal: true,
            ),
          ],
          selectedId: 's1',
          onSelected: (_) {},
          onImport: () {},
        ),
      ),
    );
    await _audit(
      tester,
      'settings-sheet',
      (_) => Scaffold(
        body: VideoSettingsSheet(
          settings: const VideoPlayerSettings(),
          onChanged: (_) {},
        ),
      ),
    );
  });

  testWidgets('format selector sheet', (tester) async {
    final source = ResolvedMediaSource(
      type: MediaSourceType.youtubeLink,
      rawInput: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      videoId: 'dQw4w9WgXcQ',
      title: 'Titre de la vidéo avec un nom extrêmement long pour tester la mise en page',
      author: 'Artiste avec un nom très long',
      duration: const Duration(minutes: 4, seconds: 12),
      isDownloadable: true,
      formatOptions: [
        _fmt(
          id: 'm4a',
          label: 'M4A (AAC)',
          ext: 'm4a',
          kind: MediaTrackKind.audio,
          quality: '128 kbps',
        ),
        _fmt(
          id: 'mp3',
          label: 'MP3',
          ext: 'mp3',
          kind: MediaTrackKind.audio,
          quality: '320 kbps',
        ),
        _fmt(
          id: 'webm',
          label: 'WebM (Opus)',
          ext: 'webm',
          kind: MediaTrackKind.audio,
          quality: '160 kbps',
        ),
        _fmt(
          id: 'mp4',
          label: 'MP4 (1080p)',
          ext: 'mp4',
          kind: MediaTrackKind.audioAndVideo,
          quality: '1080p',
        ),
        _fmt(
          id: 'mp4',
          label: 'MP4 (720p)',
          ext: 'mp4',
          kind: MediaTrackKind.audioAndVideo,
          quality: '720p',
        ),
      ],
    );
    await _audit(
      tester,
      'format',
      (_) => Scaffold(body: FormatSelectorSheet(source: source)),
    );
  });
}

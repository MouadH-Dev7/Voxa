import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/app/app.dart';
import 'package:voxa/core/services/media_download_service.dart';
import 'package:voxa/core/services/music_scanner_service.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/features/home/screens/home_shell.dart';
import 'package:voxa/features/import/screens/import_center_screen.dart';
import 'package:voxa/features/video/providers/video_library_provider.dart';
import 'package:voxa/features/video/providers/video_organization_provider.dart';
import 'package:voxa/features/video/services/video_library_service.dart';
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
  Duration position = Duration.zero;

  @override
  Duration duration = Duration.zero;

  @override
  bool playing = false;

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
  Future<void> togglePlay() async {}

  @override
  Future<void> next() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopImporter implements MediaImporter {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoScanMusicScanner extends MusicScannerService {
  @override
  Future<PermissionState> ensurePermission() async => PermissionState.granted;

  @override
  Future<List<Track>> scan() async => const [];
}

Future<
  ({
    ImportProvider imports,
    LibraryProvider library,
    PlayerProvider player,
    PlaylistsProvider playlists,
    SettingsProvider settings,
    VideoLibraryProvider video,
    VideoOrganizationProvider organization,
  })
>
_buildProviders() async {
  SharedPreferences.setMockInitialValues({});
  final storage = StorageService();
  await storage.init();
  final imports = ImportProvider(storage, _NoopImporter(), notifications: null);
  await imports.load();
  final library = LibraryProvider(_NoScanMusicScanner(), storage);
  final playlists = PlaylistsProvider(storage)..load();
  final settings = SettingsProvider(storage)..load();
  final player = _FakePlayer(storage);
  final video = VideoLibraryProvider(
    storage,
    VideoLibraryService(),
    VideoThumbnailService(loader: (_, _) async => null),
  );
  final organization = VideoOrganizationProvider(storage);
  return (
    imports: imports,
    library: library,
    player: player,
    playlists: playlists,
    settings: settings,
    video: video,
    organization: organization,
  );
}

Widget _appWith(
  ({
    ImportProvider imports,
    LibraryProvider library,
    PlayerProvider player,
    PlaylistsProvider playlists,
    SettingsProvider settings,
    VideoLibraryProvider video,
    VideoOrganizationProvider organization,
  })
  p,
) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ImportProvider>.value(value: p.imports),
      ChangeNotifierProvider<LibraryProvider>.value(value: p.library),
      ChangeNotifierProvider<PlayerProvider>.value(value: p.player),
      ChangeNotifierProvider<PlaylistsProvider>.value(value: p.playlists),
      ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
      ChangeNotifierProvider<VideoLibraryProvider>.value(value: p.video),
      ChangeNotifierProvider<VideoOrganizationProvider>.value(
        value: p.organization,
      ),
    ],
    child: const VoxaApp(home: HomeShell()),
  );
}

void main() {
  testWidgets('app opens on the sound library, not the import center', (
    tester,
  ) async {
    final providers = await _buildProviders();
    addTearDown(providers.imports.dispose);
    await tester.pumpWidget(_appWith(providers));
    await tester.pumpAndSettle();

    // The sound library is the first destination; Import stays a later tab.
    expect(find.text('مكتبة الأصوات'), findsWidgets);
    expect(find.text('الاستيراد'), findsOneWidget);
    expect(find.text('الرئيسية'), findsNothing);
    expect(find.byType(ImportCenterScreen), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    // Opening the app must not start any download.
    expect(providers.imports.activeJobs, isEmpty);
  });

  testWidgets('mini-player sits above the bottom navigation', (tester) async {
    final providers = await _buildProviders();
    addTearDown(providers.imports.dispose);
    providers.player.current = const Track(
      id: 7,
      title: 'عنوان التشغيل',
      artist: 'فنان',
      album: 'ألبوم',
      albumArt: null,
      uri: 'content://audio/7',
      duration: Duration(minutes: 3),
    );
    await tester.pumpWidget(_appWith(providers));
    await tester.pumpAndSettle();

    final miniBottom = tester.getBottomLeft(find.text('عنوان التشغيل')).dy;
    final navTop = tester.getTopLeft(find.text('الاستيراد')).dy;

    expect(miniBottom, lessThan(navTop));
  });

  testWidgets('Library tab hosts the sections moved from the old Home tab', (
    tester,
  ) async {
    final providers = await _buildProviders();
    addTearDown(providers.imports.dispose);
    await tester.pumpWidget(_appWith(providers));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.library_music_rounded));
    await tester.pumpAndSettle();

    expect(find.text('شُغّلت مؤخراً'), findsOneWidget);
    expect(find.text('قوائم التشغيل الخاصة بك'), findsOneWidget);
  });

  testWidgets('small screen keeps the import action visible without overflow', (
    tester,
  ) async {
    final providers = await _buildProviders();
    addTearDown(providers.imports.dispose);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_appWith(providers));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('الاستيراد'), findsOneWidget);
  });
}

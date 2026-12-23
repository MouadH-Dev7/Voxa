import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/app/app.dart';
import 'package:voxa/app/localization/app_strings.dart';
import 'package:voxa/core/services/media_download_service.dart';
import 'package:voxa/core/services/music_scanner_service.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/features/home/screens/home_shell.dart';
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

void main() {
  testWidgets('navigation and library tabs follow the selected language', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    await storage.init();
    final imports = ImportProvider(
      storage,
      _NoopImporter(),
      notifications: null,
    );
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
    addTearDown(imports.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ImportProvider>.value(value: imports),
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<PlaylistsProvider>.value(value: playlists),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<VideoLibraryProvider>.value(value: video),
          ChangeNotifierProvider<VideoOrganizationProvider>.value(
            value: organization,
          ),
        ],
        child: const VoxaApp(home: HomeShell()),
      ),
    );
    await tester.pumpAndSettle();

    // Arabic (default): library tabs and navigation.
    expect(find.text('الأصوات'), findsOneWidget);
    expect(find.text('الألبومات'), findsOneWidget);
    expect(find.text('الفنانون'), findsOneWidget);
    expect(find.text('المجلدات'), findsOneWidget);
    expect(find.text('مكتبة الأصوات'), findsWidgets);
    expect(find.text('الفيديو'), findsOneWidget);
    expect(find.text('الإعدادات'), findsOneWidget);

    // Switch to English at runtime.
    await settings.setLanguage('en');
    await tester.pumpAndSettle();

    expect(find.text('Sounds'), findsOneWidget);
    expect(find.text('Albums'), findsOneWidget);
    expect(find.text('Artists'), findsOneWidget);
    expect(find.text('Folders'), findsOneWidget);
    expect(find.text('Sound library'), findsWidgets);
    expect(find.text('Import'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('الأصوات'), findsNothing);
    expect(find.text('المجلدات'), findsNothing);

    // Switch back to Arabic.
    await settings.setLanguage('ar');
    await tester.pumpAndSettle();
    expect(find.text('الأصوات'), findsOneWidget);
    expect(find.text('الألبومات'), findsOneWidget);
    expect(find.text('مكتبة الأصوات'), findsWidgets);
  });

  test('sound wording is localized and never uses songs', () {
    expect(AppStrings.translate('الأصوات', 'en'), 'Sounds');
    expect(AppStrings.translate('الأصوات', 'fr'), 'Sons');
    expect(AppStrings.translate('مكتبة الأصوات', 'en'), 'Sound library');
    expect(AppStrings.translate('${3} صوت محلي', 'en'), '3 local sounds');
  });
}

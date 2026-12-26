import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/app/app.dart';
import 'package:voxa/core/services/media_storage_service.dart';
import 'package:voxa/core/services/music_scanner_service.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/features/home/screens/home_shell.dart';
import 'package:voxa/providers/library_provider.dart';
import 'package:voxa/providers/player_provider.dart';
import 'package:voxa/providers/playlists_provider.dart';
import 'package:voxa/providers/settings_provider.dart';

class _FakePlayerProvider extends ChangeNotifier implements PlayerProvider {
  final List<Track> removedTracks = [];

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
  Future<void> removeTrackFromQueue(Track track) async {
    removedTracks.add(track);
  }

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
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('melo_delete_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'AndroidMediaStorage.deleteTrackLocation deletes real file:// and path',
    () async {
      final file1 = File('${tempDir.path}/song1.m4a')
        ..writeAsBytesSync([1, 2, 3]);
      final file2 = File('${tempDir.path}/song2.mp3')
        ..writeAsBytesSync([4, 5, 6]);

      final ok1 = await AndroidMediaStorage.deleteTrackLocation(
        Uri.file(file1.path).toString(),
      );
      final ok2 = await AndroidMediaStorage.deleteTrackLocation(file2.path);
      final okMissing = await AndroidMediaStorage.deleteTrackLocation(
        '${tempDir.path}/does_not_exist.m4a',
      );

      expect(ok1, isTrue);
      expect(ok2, isTrue);
      expect(okMissing, isTrue);
      expect(await file1.exists(), isFalse);
      expect(await file2.exists(), isFalse);
    },
  );

  test('LibraryProvider.deleteTrack removes track, cache, imported entry, and recent', () async {
    final storage = StorageService();
    await storage.init();

    final file = File('${tempDir.path}/demo_track.m4a')
      ..writeAsBytesSync([10, 20, 30, 40]);

    final library = LibraryProvider(_NoScanMusicScanner(), storage);
    await library.addImportedTrack(
      filePath: file.path,
      title: 'أغنية محلية',
      artist: 'فنان',
      durationMs: 120000,
    );
    expect(library.tracks, hasLength(1));
    final track = library.tracks.first;
    await storage.pushRecent(track.id);
    expect(storage.getRecentIds(), contains(track.id));

    final deleted = await library.deleteTrack(track);
    expect(deleted, isTrue);
    expect(await file.exists(), isFalse);
    expect(library.tracks, isEmpty);
    expect(storage.getImportedTracks(), isEmpty);
    expect(await storage.loadCachedTracksAsync(), isEmpty);
    expect(storage.getRecentIds(), isNot(contains(track.id)));
  });

  test(
    'LibraryProvider.deleteTrack keeps track when OS/deleter denies or cancels',
    () async {
      final storage = StorageService();
      await storage.init();

      final library = LibraryProvider(
        _NoScanMusicScanner(),
        storage,
        deleteFile: (_) async => false,
      );
      await library.addImportedTrack(
        filePath: '${tempDir.path}/protected.m4a',
        title: 'ملف محمي',
        artist: 'فنان',
      );
      final track = library.tracks.first;
      await storage.pushRecent(track.id);

      final deleted = await library.deleteTrack(track);
      expect(deleted, isFalse);
      expect(library.tracks, hasLength(1));
      expect(storage.getImportedTracks(), hasLength(1));
      expect(storage.getRecentIds(), contains(track.id));
    },
  );

  test('PlaylistsProvider.purgeTrack removes deleted track from favorites and playlists', () async {
    final storage = StorageService();
    await storage.init();

    final playlists = PlaylistsProvider(storage)..load();
    await playlists.toggleFavorite(101);
    await playlists.toggleFavorite(202);
    final p1 = await playlists.create('المفضلة الخاصة');
    await playlists.addTrack(p1.id, 101);
    await playlists.addTrack(p1.id, 202);

    await playlists.purgeTrack(101);

    expect(playlists.isFavorite(101), isFalse);
    expect(playlists.isFavorite(202), isTrue);
    expect(playlists.byId(p1.id)?.trackIds, equals([202]));
  });

  testWidgets(
    'showTrackOptions confirms deletion and purges track on confirm',
    (tester) async {
      final storage = StorageService();
      await storage.init();

      final library = LibraryProvider(
        _NoScanMusicScanner(),
        storage,
        deleteFile: (_) async => true,
      );
      await library.addImportedTrack(
        filePath: '${tempDir.path}/ui_song.m4a',
        title: 'أغنية للحذف',
        artist: 'فنان',
      );
      final track = library.tracks.first;

      final playlists = PlaylistsProvider(storage)..load();
      await playlists.toggleFavorite(track.id);
      final p = await playlists.create('قائمة');
      await playlists.addTrack(p.id, track.id);

      final settings = SettingsProvider(storage)..load();
      final fakePlayer = _FakePlayerProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlaylistsProvider>.value(value: playlists),
            ChangeNotifierProvider<PlayerProvider>.value(value: fakePlayer),
          ],
          child: VoxaApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showTrackOptions(context, track),
                  child: const Text('خيارات'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open bottom sheet and cancel dialog first.
      await tester.tap(find.text('خيارات'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('حذف الملف من الجهاز'));
      expect(find.text('حذف الملف من الجهاز'), findsOneWidget);

      await tester.tap(find.text('حذف الملف من الجهاز'));
      await tester.pumpAndSettle();
      expect(find.text('حذف الملف الصوتي؟'), findsOneWidget);

      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(library.tracks, hasLength(1));
      expect(fakePlayer.removedTracks, isEmpty);

      // Re-open bottom sheet and confirm deletion.
      await tester.tap(find.text('خيارات'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('حذف الملف من الجهاز'));
      await tester.tap(find.text('حذف الملف من الجهاز'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف'));
      await tester.pumpAndSettle();

      expect(library.tracks, isEmpty);
      expect(playlists.isFavorite(track.id), isFalse);
      expect(playlists.byId(p.id)?.trackIds, isEmpty);
      expect(fakePlayer.removedTracks, hasLength(1));
      expect(find.text('تم حذف "أغنية للحذف"'), findsOneWidget);
    },
  );
}

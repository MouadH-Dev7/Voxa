import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/core/services/library_organization_store.dart';
import 'package:voxa/core/services/music_scanner_service.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/providers/library_provider.dart';
import 'package:voxa/providers/playlists_provider.dart';

class _FakeScanner extends MusicScannerService {
  List<Track> tracks = [];
  int scans = 0;

  @override
  Future<PermissionState> ensurePermission() async => PermissionState.granted;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<List<Track>> scan() async {
    scans++;
    return List<Track>.of(tracks);
  }
}

Track _track({
  required int id,
  required String title,
  String artist = 'Artist',
  String album = 'Album',
  String? uri,
  String? mediaStoreUri,
  String? filePath,
  String? folderPath,
  Duration duration = const Duration(seconds: 100),
  int? fileSizeBytes,
  int? dateAdded,
  String? genre,
}) => Track(
  id: id,
  title: title,
  artist: artist,
  album: album,
  albumArt: null,
  uri: uri ?? 'content://media/external/audio/media/$id',
  mediaStoreUri: mediaStoreUri ?? 'content://media/external/audio/media/$id',
  filePath: filePath,
  folderPath: folderPath,
  duration: duration,
  fileSizeBytes: fileSizeBytes,
  dateAdded: dateAdded,
  genre: genre,
);

Track _pathTrack({
  required int id,
  required String title,
  required String folder,
  String? fileName,
  String extension = 'mp3',
  int fileSizeBytes = 1000,
  int durationMs = 100000,
}) {
  final name = fileName ?? 'track$id.$extension';
  final filePath = '$folder/$name';
  return _track(
    id: id,
    title: title,
    uri: 'content://media/external/audio/media/$id',
    mediaStoreUri: 'content://media/external/audio/media/$id',
    filePath: filePath,
    folderPath: folder,
    fileSizeBytes: fileSizeBytes,
    duration: Duration(milliseconds: durationMs),
  );
}

void main() {
  late StorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = StorageService();
    await storage.init();
  });

  test(
    'folders only expose real folder paths and resolve by path URI',
    () async {
      final scanner = _FakeScanner()
        ..tracks = [
          _track(
            id: 1,
            title: 'Rock One',
            album: 'Shared Album',
            filePath: '/storage/emulated/0/Music/Rock/a.mp3',
          ),
          _track(
            id: 2,
            title: 'Jazz One',
            album: 'Shared Album',
            folderPath: '/storage/emulated/0/Music/Jazz',
          ),
          _track(id: 3, title: 'Opaque', album: 'Shared Album'),
          _track(
            id: 4,
            title: 'Rock Two',
            album: 'Shared Album',
            uri: 'file:///storage/emulated/0/Music/Rock/b.flac',
            mediaStoreUri: null,
          ),
        ];
      final library = LibraryProvider(scanner, storage);
      addTearDown(library.dispose);
      await library.refresh();

      expect(library.folders, [
        '/storage/emulated/0/Music/Jazz',
        '/storage/emulated/0/Music/Rock',
      ]);
      expect(library.folders, isNot(contains('Shared Album')));

      final rock = library.tracksForFolder(
        'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FRock',
      );
      expect(rock.map((t) => t.id), [1, 4]);
      expect(
        library
            .tracksForFolder('/storage/emulated/0/Music/Rock/')
            .map((t) => t.id),
        [1, 4],
      );
      expect(
        library.tracksForFolder('/storage/emulated/0/Music/Jazz').single.id,
        2,
      );
      expect(library.tracksForFolder('Shared Album'), isEmpty);
      expect(
        library.tracksForFolder('content://media/external/audio/media/3'),
        isEmpty,
      );

      final cached = await storage.loadCachedTracksAsync();
      expect(
        cached.firstWhere((t) => t.id == 2).folderPath,
        '/storage/emulated/0/Music/Jazz',
      );
    },
  );

  test('folder rules filter tracks, keep imports, persist and rescan', () async {
    final excludedFolder = '/storage/emulated/0/Music/Excluded';
    final keptFolder = '/storage/emulated/0/Music/Kept';
    final otherFolder = '/storage/emulated/0/Music/Other';
    final scanner = _FakeScanner()
      ..tracks = [
        _pathTrack(id: 10, title: 'Kept', folder: keptFolder),
        _pathTrack(id: 11, title: 'Excluded', folder: excludedFolder),
        _pathTrack(
          id: 12,
          title: 'Excluded Sub',
          folder: '$excludedFolder/Sub',
        ),
        _pathTrack(id: 13, title: 'Other', folder: otherFolder),
        _track(id: 14, title: 'Opaque Device'),
      ];
    final library = LibraryProvider(scanner, storage);
    addTearDown(library.dispose);
    await library.refresh();
    await library.addImportedTrack(
      filePath: '/storage/emulated/0/Music/Imports/imported.m4a',
      title: 'Imported Track',
      formatLabel: 'M4A',
      durationMs: 5000,
    );
    final importedId = library.tracks
        .firstWhere((t) => t.title == 'Imported Track')
        .id;
    expect(library.tracks, hasLength(6));

    await library.addExcludedFolder(
      'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FExcluded',
    );
    expect(library.excludedFolders, {excludedFolder});
    List<int> currentIds() => library.tracks.map((t) => t.id).toList();
    expect(currentIds(), containsAll([10, 13, 14, importedId]));
    expect(currentIds(), isNot(contains(11)));
    expect(currentIds(), isNot(contains(12)));
    final rules = await LibraryOrganizationStore.loadFolderRules();
    expect(rules.included, isEmpty);
    expect(rules.excluded, [excludedFolder]);

    // A fresh provider loads persisted rules and applies them on the next scan.
    final freshLibrary = LibraryProvider(
      _FakeScanner()..tracks = scanner.tracks,
      storage,
    );
    addTearDown(freshLibrary.dispose);
    await freshLibrary.refresh();
    expect(freshLibrary.tracks.map((t) => t.id), [10, 13, 14]);

    await library.addIncludedFolder(keptFolder);
    expect(library.includedFolders, {keptFolder});
    expect(currentIds(), containsAll([10, importedId]));
    expect(currentIds(), isNot(contains(13)));
    expect(currentIds(), isNot(contains(14)));
    expect(currentIds(), isNot(contains(11)));
    final bothRules = await LibraryOrganizationStore.loadFolderRules();
    expect(bothRules.included, [keptFolder]);
    expect(bothRules.excluded, [excludedFolder]);

    await library.clearIncludedFolders();
    expect(library.includedFolders, isEmpty);
    expect(currentIds(), containsAll([10, 13, 14, importedId]));
    expect(currentIds(), isNot(contains(11)));
    expect(currentIds(), isNot(contains(12)));

    await library.removeExcludedFolder(excludedFolder);
    expect(library.excludedFolders, isEmpty);
    expect(currentIds(), containsAll([10, 11, 12, 13, 14, importedId]));
    final clearedRules = await LibraryOrganizationStore.loadFolderRules();
    expect(clearedRules.included, isEmpty);
    expect(clearedRules.excluded, isEmpty);

    await library.addExcludedFolder(excludedFolder);
    await library.setIncludedFolderOnly(excludedFolder);
    expect(library.includedFolders, {excludedFolder});
    expect(library.excludedFolders, isEmpty);
    expect(currentIds(), containsAll([11, 12, importedId]));
    expect(currentIds(), isNot(contains(10)));
    expect(currentIds(), isNot(contains(13)));

    await library.addIncludedFolder(keptFolder);
    expect(library.includedFolders, {excludedFolder, keptFolder});
    expect(currentIds(), containsAll([10, 11, 12, importedId]));
    expect(currentIds(), isNot(contains(13)));

    await library.removeIncludedFolder(excludedFolder);
    expect(library.includedFolders, {keptFolder});
    expect(currentIds(), containsAll([10, importedId]));
    expect(currentIds(), isNot(contains(11)));
  });

  test(
    'pickAndAddFolder normalizes picked URIs and rejects opaque picks',
    () async {
      String? nextPick;
      final folderA = '/storage/emulated/0/Music/A';
      final folderB = '/storage/emulated/0/Music/B';
      final scanner = _FakeScanner()
        ..tracks = [
          _pathTrack(id: 1, title: 'A Song', folder: folderA),
          _pathTrack(id: 2, title: 'B Song', folder: folderB),
          _track(id: 3, title: 'Opaque'),
        ];
      final library = LibraryProvider(
        scanner,
        storage,
        pickDirectory: () async => nextPick,
      );
      addTearDown(library.dispose);
      await library.refresh();

      nextPick = 'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FA';
      expect(await library.pickAndAddFolder(excluded: false), folderA);
      expect(library.includedFolders, {folderA});
      expect(library.tracks.map((t) => t.id), [1]);

      nextPick = 'file:///storage/emulated/0/Music/B';
      expect(await library.pickAndAddFolder(excluded: true), folderB);
      expect(library.excludedFolders, {folderB});
      expect(library.tracks.map((t) => t.id), [1]);

      // Excluding an included folder moves it out of the include list.
      nextPick = 'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FA';
      expect(await library.pickAndAddFolder(excluded: true), folderA);
      expect(library.includedFolders, isEmpty);
      expect(library.excludedFolders, {folderA, folderB});
      expect(library.tracks.map((t) => t.id), [3]);

      final scansBefore = scanner.scans;
      nextPick = 'content://media/external/audio/media/99';
      expect(await library.pickAndAddFolder(excluded: false), isNull);
      nextPick = null;
      expect(await library.pickAndAddFolder(excluded: true), isNull);
      expect(scanner.scans, scansBefore);
      expect(library.includedFolders, isEmpty);
      expect(library.excludedFolders, {folderA, folderB});

      final rules = await LibraryOrganizationStore.loadFolderRules();
      expect(rules.included, isEmpty);
      expect(rules.excluded, [folderA, folderB]);
    },
  );

  test(
    'detects duplicates, merges into the keeper and suppresses on rescan',
    () async {
      final scanner = _FakeScanner()
        ..tracks = [
          _pathTrack(
            id: 1,
            title: 'Duplicate Song',
            folder: '/storage/emulated/0/Music/One',
            fileName: 'Duplicate Song.mp3',
            fileSizeBytes: 2048,
            durationMs: 180000,
          ),
          _pathTrack(
            id: 2,
            title: 'Duplicate Song',
            folder: '/storage/emulated/0/Music/Two',
            fileName: 'Duplicate Song.mp3',
            fileSizeBytes: 2048,
            durationMs: 180300,
          ),
          _pathTrack(
            id: 3,
            title: 'Unique Song',
            folder: '/storage/emulated/0/Music/Three',
            fileName: 'Unique Song.mp3',
            fileSizeBytes: 4096,
            durationMs: 240000,
          ),
        ];
      final library = LibraryProvider(scanner, storage);
      addTearDown(library.dispose);
      await library.refresh();

      expect(library.duplicateGroups, hasLength(1));
      final group = library.duplicateGroups.single;
      expect(group.tracks.map((t) => t.id), [1, 2]);

      final keeper = library.byId(2)!;
      final merged = await library.mergeDuplicateGroup(group, keep: keeper);
      expect(merged, isNotNull);
      expect(merged!.id, 2);
      expect(merged.uri, keeper.uri);
      expect(merged.mediaStoreUri, keeper.mediaStoreUri);
      expect(merged.filePath, keeper.filePath);
      expect(merged.folderPath, keeper.folderPath);
      expect(library.tracks.map((t) => t.id), [2, 3]);
      expect(library.duplicateGroups, isEmpty);

      final suppressed =
          await LibraryOrganizationStore.loadSuppressedDuplicates();
      expect(
        suppressed,
        contains('uri:content://media/external/audio/media/1'),
      );
      final cached = await storage.loadCachedTracksAsync();
      expect(cached.map((t) => t.id), [2, 3]);

      final freshLibrary = LibraryProvider(
        _FakeScanner()..tracks = scanner.tracks,
        storage,
      );
      addTearDown(freshLibrary.dispose);
      await freshLibrary.refresh();
      expect(freshLibrary.tracks.map((t) => t.id), [2, 3]);
      expect(freshLibrary.duplicateGroups, isEmpty);
    },
  );

  test('mergeAllDuplicateGroups collapses every group and persists', () async {
    final scanner = _FakeScanner()
      ..tracks = [
        _pathTrack(
          id: 1,
          title: 'Alpha',
          folder: '/storage/emulated/0/Music/A1',
          fileSizeBytes: 1000,
          durationMs: 100000,
        ),
        _pathTrack(
          id: 2,
          title: 'Alpha',
          folder: '/storage/emulated/0/Music/A2',
          fileSizeBytes: 1000,
          durationMs: 100000,
        ),
        _pathTrack(
          id: 3,
          title: 'Beta',
          folder: '/storage/emulated/0/Music/B1',
          fileSizeBytes: 2000,
          durationMs: 200000,
        ),
        _pathTrack(
          id: 4,
          title: 'Beta',
          folder: '/storage/emulated/0/Music/B2',
          fileSizeBytes: 2000,
          durationMs: 200000,
        ),
        _pathTrack(
          id: 5,
          title: 'Gamma',
          folder: '/storage/emulated/0/Music/C',
          fileSizeBytes: 3000,
          durationMs: 300000,
        ),
      ];
    final library = LibraryProvider(scanner, storage);
    addTearDown(library.dispose);
    await library.refresh();
    expect(library.duplicateGroups, hasLength(2));

    expect(await library.mergeAllDuplicateGroups(), 2);
    expect(library.tracks.map((t) => t.id), [1, 3, 5]);
    expect(library.duplicateGroups, isEmpty);

    final freshLibrary = LibraryProvider(
      _FakeScanner()..tracks = scanner.tracks,
      storage,
    );
    addTearDown(freshLibrary.dispose);
    await freshLibrary.refresh();
    expect(freshLibrary.tracks.map((t) => t.id), [1, 3, 5]);
  });

  test(
    'imported tracks persist folderPath derived from path or file URI',
    () async {
      final library = LibraryProvider(_FakeScanner(), storage);
      addTearDown(library.dispose);

      await library.addImportedTrack(
        filePath: '/storage/emulated/0/Music/Imports/Song.m4a',
        title: 'Song',
        artist: 'Artist',
        durationMs: 1000,
        formatLabel: 'M4A',
        fileSizeBytes: 1234,
      );
      await library.addImportedTrack(
        filePath: 'file:///storage/emulated/0/Music/Imports/Other%20Song.mp3',
        title: 'Other Song',
        durationMs: 2000,
        formatLabel: 'MP3',
      );

      expect(library.tracks, hasLength(2));
      expect(
        library.tracks.every(
          (t) => t.folderPath == '/storage/emulated/0/Music/Imports',
        ),
        isTrue,
      );
      final imported = storage.getImportedTracks();
      expect(imported, hasLength(2));
      expect(
        imported.every(
          (t) => t.folderPath == '/storage/emulated/0/Music/Imports',
        ),
        isTrue,
      );

      await library.refresh();
      final cached = await storage.loadCachedTracksAsync();
      expect(cached, hasLength(2));
      expect(
        cached.every(
          (t) => t.folderPath == '/storage/emulated/0/Music/Imports',
        ),
        isTrue,
      );
    },
  );

  test(
    'PlaylistsProvider.replaceTrackId transfers favorites and playlists',
    () async {
      final playlists = PlaylistsProvider(storage)..load();
      addTearDown(playlists.dispose);
      final first = await playlists.create('First');
      await playlists.addTrack(first.id, 1);
      await playlists.addTrack(first.id, 3);
      final second = await playlists.create('Second');
      await playlists.addTrack(second.id, 1);
      await playlists.addTrack(second.id, 2);
      await playlists.toggleFavorite(1);

      await playlists.replaceTrackId(1, 2);

      expect(playlists.favorites, {2});
      expect(playlists.playlists.firstWhere((p) => p.id == first.id).trackIds, [
        2,
        3,
      ]);
      expect(
        playlists.playlists.firstWhere((p) => p.id == second.id).trackIds,
        [2],
      );

      final reloaded = PlaylistsProvider(storage)..load();
      addTearDown(reloaded.dispose);
      expect(reloaded.favorites, {2});
      expect(reloaded.playlists.firstWhere((p) => p.id == first.id).trackIds, [
        2,
        3,
      ]);
      expect(reloaded.playlists.firstWhere((p) => p.id == second.id).trackIds, [
        2,
      ]);
      expect(storage.getFavoriteIds(), {2});
    },
  );
}

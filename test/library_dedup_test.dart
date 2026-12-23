import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/core/services/music_scanner_service.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/providers/library_provider.dart';

class _FakeMusicScanner extends MusicScannerService {
  List<Track> tracks = [];

  @override
  Future<PermissionState> ensurePermission() async => PermissionState.granted;

  @override
  Future<List<Track>> scan() async => tracks;
}

void main() {
  late StorageService storage;
  late _FakeMusicScanner scanner;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = StorageService();
    await storage.init();
    scanner = _FakeMusicScanner();
  });

  test('dedups scanned track with the same MediaStore URI and persists enriched fields', () async {
    final library = LibraryProvider(scanner, storage);
    await library.addImportedTrack(
      filePath: '/storage/emulated/0/Music/Voxa/Song [dQw4w9WgXcQ].m4a',
      title: 'Song',
      artist: 'Artist',
      durationMs: 120000,
      mediaStoreUri: 'content://media/external/audio/media/42',
      videoId: 'dQw4w9WgXcQ',
      formatLabel: 'M4A (AAC) • 128 kbps',
      fileSizeBytes: 1000,
    );
    final importedId = library.tracks.single.id;
    expect(
      await library.addImportedTrack(
        filePath: '/storage/emulated/0/Music/Voxa/Song [dQw4w9WgXcQ].m4a',
        title: 'Song',
        durationMs: 120000,
        mediaStoreUri: 'content://media/external/audio/media/42',
      ),
      isFalse,
    );

    scanner.tracks = [
      Track(
        id: 7,
        title: 'Song',
        artist: 'Artist',
        album: 'My Album',
        albumArt: 'content://art/1',
        uri: 'content://media/external/audio/media/42',
        duration: const Duration(milliseconds: 120000),
        genre: 'Pop',
        dateAdded: 123,
        mediaStoreUri: 'content://media/external/audio/media/42',
        filePath: '/storage/emulated/0/Music/Voxa/Song [dQw4w9WgXcQ].m4a',
        fileSizeBytes: 1000,
      ),
    ];
    await library.refresh();

    expect(library.tracks, hasLength(1));
    final merged = library.tracks.single;
    expect(merged.id, importedId);
    expect(merged.title, 'Song');
    expect(merged.artist, 'Artist');
    expect(merged.album, 'My Album');
    expect(merged.albumArt, 'content://art/1');
    expect(merged.genre, 'Pop');
    expect(merged.uri, 'content://media/external/audio/media/42');
    expect(merged.mediaStoreUri, 'content://media/external/audio/media/42');
    expect(merged.videoId, 'dQw4w9WgXcQ');
    expect(merged.formatLabel, 'M4A (AAC) • 128 kbps');

    final persisted = storage.getImportedTracks().single;
    expect(persisted.id, importedId);
    expect(persisted.album, 'My Album');
    expect(persisted.genre, 'Pop');
    expect(persisted.mediaStoreUri, 'content://media/external/audio/media/42');
    expect(persisted.videoId, 'dQw4w9WgXcQ');
    expect(persisted.formatLabel, 'M4A (AAC) • 128 kbps');
  });

  test('dedups same title and duration without a shared URI or size', () async {
    final library = LibraryProvider(scanner, storage);
    await library.addImportedTrack(
      filePath: '/data/melo_imports/Song No Uri.m4a',
      title: 'Song No Uri',
      artist: 'Artist',
      durationMs: 200000,
    );
    final importedId = library.tracks.single.id;

    scanner.tracks = [
      Track(
        id: 9,
        title: 'Song No Uri',
        artist: 'Artist',
        album: 'Scanned Album',
        albumArt: null,
        uri: '/storage/emulated/0/Music/Voxa/Song No Uri.mp3',
        duration: const Duration(milliseconds: 200400),
        genre: 'Rock',
        dateAdded: 456,
        filePath: '/storage/emulated/0/Music/Voxa/Song No Uri.mp3',
        fileSizeBytes: 5000,
      ),
    ];
    await library.refresh();

    expect(library.tracks, hasLength(1));
    final merged = library.tracks.single;
    expect(merged.id, importedId);
    expect(merged.title, 'Song No Uri');
    expect(merged.album, 'Scanned Album');
    expect(merged.fileSizeBytes, 5000);
    expect(storage.getImportedTracks().single.fileSizeBytes, 5000);
  });

  test('keeps both when title matches but duration differs', () async {
    final library = LibraryProvider(scanner, storage);
    await library.addImportedTrack(
      filePath: '/data/melo_imports/Same Title.m4a',
      title: 'Same Title',
      artist: 'Artist',
      durationMs: 120000,
    );

    scanner.tracks = [
      const Track(
        id: 10,
        title: 'Same Title',
        artist: 'Artist',
        album: 'Other Album',
        albumArt: null,
        uri: '/storage/emulated/0/Music/Voxa/Same Title.mp3',
        duration: Duration(milliseconds: 180000),
        filePath: '/storage/emulated/0/Music/Voxa/Same Title.mp3',
        fileSizeBytes: 5000,
      ),
    ];
    await library.refresh();

    expect(library.tracks, hasLength(2));
    expect(
      library.tracks.map((t) => t.duration.inMilliseconds),
      containsAll([120000, 180000]),
    );
  });

  test('does not hide user-added files under Music/Voxa', () async {
    final library = LibraryProvider(scanner, storage);
    await library.addImportedTrack(
      filePath: '/data/melo_imports/Other Song.m4a',
      title: 'Other Song',
      artist: 'Artist',
      durationMs: 100000,
    );

    scanner.tracks = [
      const Track(
        id: 11,
        title: 'User Added Song',
        artist: 'Some Artist',
        album: 'Some Album',
        albumArt: null,
        uri: '/storage/emulated/0/Music/Voxa/User Added Song.mp3',
        duration: Duration(milliseconds: 100000),
        filePath: '/storage/emulated/0/Music/Voxa/User Added Song.mp3',
        fileSizeBytes: 6000,
      ),
    ];
    await library.refresh();

    expect(library.tracks, hasLength(2));
    expect(library.tracks.any((t) => t.title == 'User Added Song'), isTrue);
    expect(library.tracks.any((t) => t.title == 'Other Song'), isTrue);
  });

  test(
    'persists imported identity fields and matches trackForLocation',
    () async {
      final library = LibraryProvider(scanner, storage);
      await library.addImportedTrack(
        filePath: '/storage/emulated/0/Music/Voxa/Persist [dQw4w9WgXcQ].m4a',
        title: 'Persist Song',
        artist: 'Singer',
        durationMs: 210000,
        mediaStoreUri: 'content://media/external/audio/media/99',
        videoId: 'dQw4w9WgXcQ',
        formatLabel: 'MP4 (1080p) • 1080p',
        fileSizeBytes: 25000000,
      );

      final persisted = storage.getImportedTracks().single;
      expect(persisted.title, 'Persist Song');
      expect(persisted.artist, 'Singer');
      expect(persisted.duration.inMilliseconds, 210000);
      expect(persisted.uri, 'content://media/external/audio/media/99');
      expect(
        persisted.mediaStoreUri,
        'content://media/external/audio/media/99',
      );
      expect(
        persisted.filePath,
        '/storage/emulated/0/Music/Voxa/Persist [dQw4w9WgXcQ].m4a',
      );
      expect(persisted.fileSizeBytes, 25000000);
      expect(persisted.videoId, 'dQw4w9WgXcQ');
      expect(persisted.formatLabel, 'MP4 (1080p) • 1080p');

      expect(
        library.trackForLocation('content://media/external/audio/media/99')?.id,
        persisted.id,
      );
      expect(
        library
            .trackForLocation(
              '/storage/emulated/0/Music/Voxa/Persist [dQw4w9WgXcQ].m4a',
            )
            ?.id,
        persisted.id,
      );
    },
  );
}

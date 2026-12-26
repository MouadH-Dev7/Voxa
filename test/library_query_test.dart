import 'package:flutter_test/flutter_test.dart';

import 'package:voxa/data/models/models.dart';
import 'package:voxa/features/library/utils/library_query.dart';

Track _track({
  required int id,
  String title = '',
  String artist = '',
  String album = '',
  String uri = '',
  String? filePath,
  String? folderPath,
  String? formatLabel,
  String? videoId,
  Duration duration = const Duration(minutes: 3),
  int? dateAdded,
}) => Track(
  id: id,
  title: title,
  artist: artist,
  album: album,
  albumArt: null,
  uri: uri,
  duration: duration,
  filePath: filePath,
  folderPath: folderPath,
  formatLabel: formatLabel,
  videoId: videoId,
  dateAdded: dateAdded,
);

void main() {
  group('normalizeSearchText', () {
    test('strips diacritics and folds Arabic letter variants', () {
      expect(normalizeSearchText('  أَحْمَد  عَلِيّ  '), 'احمد علي');
      expect(normalizeSearchText('مَدْرَسَةٌ'), 'مدرسه');
      expect(normalizeSearchText('إِسْلامٌ'), 'اسلام');
      expect(normalizeSearchText('مُوسِيقَى'), 'موسيقي');
      expect(normalizeSearchText('MP3  FILE'), 'mp3 file');
    });
  });

  group('trackFormatKey', () {
    test('prefers path and URI extensions then the format label', () {
      expect(
        trackFormatKey(
          _track(
            id: 1,
            filePath: '/storage/emulated/0/Music/Song.FLAC',
            uri: 'content://media/external/audio/media/1',
          ),
        ),
        'flac',
      );
      expect(
        trackFormatKey(
          _track(
            id: 2,
            uri: '/storage/emulated/0/Music/track.m4a?token=1#part',
          ),
        ),
        'm4a',
      );
      expect(
        trackFormatKey(
          _track(
            id: 3,
            uri: 'content://media/external/audio/media/42',
            formatLabel: 'MP3 (320 kbps)',
          ),
        ),
        'mp3',
      );
      expect(
        trackFormatKey(
          _track(
            id: 4,
            uri: 'content://media/external/audio/media/4',
            formatLabel: 'ملف صوتي',
          ),
        ),
        'other',
      );
    });
  });

  group('isImportedLibraryTrack', () {
    test('detects imported sources from album, format label or video id', () {
      expect(
        isImportedLibraryTrack(_track(id: 1, uri: 'content://media/1')),
        isFalse,
      );
      expect(
        isImportedLibraryTrack(_track(id: 1, album: 'مستوردات Voxa')),
        isTrue,
      );
      expect(isImportedLibraryTrack(_track(id: 1, formatLabel: 'M4A')), isTrue);
      expect(
        isImportedLibraryTrack(_track(id: 1, videoId: 'dQw4w9WgXcQ')),
        isTrue,
      );
      expect(
        isImportedLibraryTrack(_track(id: 1, formatLabel: '   ')),
        isFalse,
      );
    });
  });

  group('filterLibraryTracks', () {
    final arabic = _track(
      id: 1,
      title: 'أغنية الصباح',
      artist: 'فنان محلي',
      album: 'ألبوم عربي',
      uri: 'content://media/external/audio/media/1',
      filePath: '/storage/emulated/0/Music/عربي/صباح.flac',
      folderPath: '/storage/emulated/0/Music/عربي',
      duration: const Duration(seconds: 240),
      dateAdded: 300,
    );
    final rock = _track(
      id: 2,
      title: 'Morning Song',
      artist: 'Singer',
      album: 'Rock Album',
      uri: 'content://media/external/audio/media/2',
      filePath: '/storage/emulated/0/Music/Rock/morning.mp3',
      folderPath: '/storage/emulated/0/Music/Rock',
      duration: const Duration(seconds: 360),
      dateAdded: 100,
    );
    final imported = _track(
      id: 3,
      title: 'Imported Long',
      artist: 'Importer',
      album: 'مستوردات Voxa',
      uri: 'content://media/external/audio/media/3',
      filePath: '/data/melo_imports/long.m4a',
      folderPath: '/data/melo_imports',
      formatLabel: 'M4A (AAC)',
      videoId: 'vid12345',
      duration: const Duration(seconds: 1500),
      dateAdded: 200,
    );
    final opaque = _track(
      id: 4,
      title: 'Opaque Track',
      artist: 'Mystery',
      album: 'Unknown Album',
      uri: 'content://media/external/audio/media/4',
      duration: const Duration(seconds: 60),
      dateAdded: 50,
    );
    final all = [arabic, rock, imported, opaque];
    List<int> ids(List<Track> tracks) => tracks.map((t) => t.id).toList();

    test('search covers titles, metadata, folders, filenames and formats', () {
      expect(ids(filterLibraryTracks(all, query: 'اغنيه')), [1]);
      expect(ids(filterLibraryTracks(all, query: 'عربي')), [1]);
      expect(ids(filterLibraryTracks(all, query: 'music')), [1, 2]);
      expect(ids(filterLibraryTracks(all, query: 'rock')), [2]);
      expect(ids(filterLibraryTracks(all, query: 'صباح')), [1]);
      expect(ids(filterLibraryTracks(all, query: 'flac')), [1]);
      expect(ids(filterLibraryTracks(all, query: 'm4a')), [3]);
      expect(ids(filterLibraryTracks(all, query: 'morning rock')), [2]);
      expect(filterLibraryTracks(all, query: 'morning jazz'), isEmpty);
      expect(ids(filterLibraryTracks(all, query: '   ')), [1, 2, 3, 4]);
    });

    test('favorites, source, duration and format filters combine', () {
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(favoritesOnly: true),
            isFavorite: (id) => id == 1 || id == 4,
          ),
        ),
        [1, 4],
      );
      expect(
        filterLibraryTracks(
          all,
          filters: const LibraryFilters(favoritesOnly: true),
        ),
        isEmpty,
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(source: LibrarySourceFilter.imported),
          ),
        ),
        [3],
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(source: LibrarySourceFilter.device),
          ),
        ),
        [1, 2, 4],
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(
              duration: LibraryDurationFilter.short,
            ),
          ),
        ),
        [1, 4],
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(
              duration: LibraryDurationFilter.medium,
            ),
          ),
        ),
        [2],
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(duration: LibraryDurationFilter.long),
          ),
        ),
        [3],
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(format: 'flac'),
          ),
        ),
        [1],
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(format: 'mp3'),
          ),
        ),
        [2],
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(format: 'm4a'),
          ),
        ),
        [3],
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            filters: const LibraryFilters(format: 'other'),
          ),
        ),
        [4],
      );
      expect(
        ids(
          filterLibraryTracks(
            all,
            query: 'music',
            filters: const LibraryFilters(
              favoritesOnly: true,
              source: LibrarySourceFilter.device,
              duration: LibraryDurationFilter.short,
              format: 'flac',
            ),
            isFavorite: (id) => id == 1 || id == 2,
          ),
        ),
        [1],
      );
    });

    test('duration boundaries split short, medium and long', () {
      final boundary = [
        _track(id: 1, title: 'zero', duration: Duration.zero),
        _track(id: 2, title: 'short', duration: const Duration(seconds: 299)),
        _track(
          id: 3,
          title: 'medium from',
          duration: const Duration(seconds: 300),
        ),
        _track(
          id: 4,
          title: 'medium to',
          duration: const Duration(seconds: 1200),
        ),
        _track(id: 5, title: 'long', duration: const Duration(seconds: 1201)),
      ];
      expect(
        ids(
          filterLibraryTracks(
            boundary,
            filters: const LibraryFilters(
              duration: LibraryDurationFilter.short,
            ),
          ),
        ),
        [2],
      );
      expect(
        ids(
          filterLibraryTracks(
            boundary,
            filters: const LibraryFilters(
              duration: LibraryDurationFilter.medium,
            ),
          ),
        ),
        [3, 4],
      );
      expect(
        ids(
          filterLibraryTracks(
            boundary,
            filters: const LibraryFilters(duration: LibraryDurationFilter.long),
          ),
        ),
        [5],
      );
    });
  });

  group('sortLibraryTracks', () {
    final tracks = [
      _track(
        id: 1,
        title: 'Beta',
        artist: 'Zed',
        album: 'B',
        uri: 'content://media/external/audio/media/1',
        filePath: '/Music/Rock/b.mp3',
        folderPath: '/Music/Rock',
        duration: const Duration(seconds: 300),
        dateAdded: 100,
      ),
      _track(
        id: 2,
        title: 'Alpha',
        artist: 'Yan',
        album: 'C',
        uri: 'content://media/external/audio/media/2',
        filePath: '/Music/Jazz/a.flac',
        folderPath: '/Music/Jazz',
        duration: const Duration(seconds: 120),
        dateAdded: 300,
      ),
      _track(
        id: 3,
        title: 'أغنية',
        artist: 'أحمد',
        album: 'A',
        uri: 'content://media/external/audio/media/3',
        formatLabel: 'WAV',
        duration: const Duration(seconds: 500),
        dateAdded: 200,
      ),
    ];
    List<int> ids(List<Track> list) => list.map((t) => t.id).toList();

    test('sorts by dateAdded and direction', () {
      expect(
        ids(
          sortLibraryTracks(tracks, LibrarySortMode.newest, ascending: false),
        ),
        [2, 3, 1],
      );
      expect(
        ids(sortLibraryTracks(tracks, LibrarySortMode.newest, ascending: true)),
        [1, 3, 2],
      );
      expect(
        ids(sortLibraryTracks(tracks, LibrarySortMode.oldest, ascending: true)),
        [1, 3, 2],
      );
      expect(
        ids(
          sortLibraryTracks(tracks, LibrarySortMode.oldest, ascending: false),
        ),
        [2, 3, 1],
      );
    });

    test('sorts by normalized text fields', () {
      expect(ids(sortLibraryTracks(tracks, LibrarySortMode.name)), [2, 1, 3]);
      expect(
        ids(sortLibraryTracks(tracks, LibrarySortMode.name, ascending: false)),
        [3, 1, 2],
      );
      expect(ids(sortLibraryTracks(tracks, LibrarySortMode.artist)), [2, 1, 3]);
      expect(ids(sortLibraryTracks(tracks, LibrarySortMode.album)), [3, 1, 2]);
      expect(ids(sortLibraryTracks(tracks, LibrarySortMode.duration)), [
        2,
        1,
        3,
      ]);
      expect(
        ids(
          sortLibraryTracks(tracks, LibrarySortMode.duration, ascending: false),
        ),
        [3, 1, 2],
      );
    });

    test('sorts by folder and format with unknown values present', () {
      expect(ids(sortLibraryTracks(tracks, LibrarySortMode.folder)), [3, 2, 1]);
      expect(
        ids(
          sortLibraryTracks(tracks, LibrarySortMode.folder, ascending: false),
        ),
        [1, 2, 3],
      );
      expect(ids(sortLibraryTracks(tracks, LibrarySortMode.format)), [2, 1, 3]);
      expect(
        ids(
          sortLibraryTracks(tracks, LibrarySortMode.format, ascending: false),
        ),
        [3, 1, 2],
      );
    });

    test('does not mutate input and breaks ties by id', () {
      final original = List<Track>.of(tracks);
      sortLibraryTracks(tracks, LibrarySortMode.name, ascending: false);
      expect(tracks.map((t) => t.id), original.map((t) => t.id));

      final tied = [
        _track(id: 9, title: 'Same', dateAdded: 5),
        _track(id: 4, title: 'Same', dateAdded: 5),
        _track(id: 6, title: 'Same', dateAdded: 5),
      ];
      expect(
        ids(sortLibraryTracks(tied, LibrarySortMode.newest, ascending: false)),
        [4, 6, 9],
      );
    });
  });
}

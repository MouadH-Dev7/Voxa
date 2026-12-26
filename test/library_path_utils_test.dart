import 'package:flutter_test/flutter_test.dart';

import 'package:voxa/core/services/library_path_utils.dart';
import 'package:voxa/data/models/models.dart';

Track _track({
  int id = 1,
  String uri = 'content://media/external/audio/media/1',
  String? mediaStoreUri,
  String? filePath,
  String? folderPath,
}) => Track(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  album: 'Album',
  albumArt: null,
  uri: uri,
  duration: const Duration(minutes: 3),
  mediaStoreUri: mediaStoreUri,
  filePath: filePath,
  folderPath: folderPath,
);

void main() {
  group('normalizeMediaPath', () {
    test('normalizes plain filesystem paths', () {
      expect(
        normalizeMediaPath(r' /storage/emulated/0//Music\Rock\song.mp3 '),
        '/storage/emulated/0/Music/Rock/song.mp3',
      );
      expect(normalizeMediaPath('/storage/Music/'), '/storage/Music');
      expect(normalizeMediaPath('/'), '/');
      expect(normalizeMediaPath('  '), '');
      expect(normalizeMediaPath(null), '');
    });

    test('decodes file:// URIs including spaces', () {
      expect(
        normalizeMediaPath('file:///storage/emulated/0/Music/My%20Song.mp3'),
        '/storage/emulated/0/Music/My Song.mp3',
      );
      expect(
        normalizeMediaPath('file:///storage/emulated/0/Music/Rock/'),
        '/storage/emulated/0/Music/Rock',
      );
    });

    test('resolves primary SAF tree URIs to the shared storage path', () {
      expect(
        normalizeMediaPath(
          'content://com.android.externalstorage.documents/tree/primary%3AMusic',
        ),
        '/storage/emulated/0/Music',
      );
      expect(
        normalizeMediaPath(
          'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FRock',
        ),
        '/storage/emulated/0/Music/Rock',
      );
    });

    test('prefers the document id when a document lives under a tree', () {
      expect(
        normalizeMediaPath(
          'content://com.android.externalstorage.documents/tree/primary%3AMusic'
          '/document/primary%3AMusic%2FRock%2Fsong.mp3',
        ),
        '/storage/emulated/0/Music/Rock/song.mp3',
      );
    });

    test('resolves bare document, raw: and external volume ids', () {
      expect(
        normalizeMediaPath(
          'content://com.android.externalstorage.documents/document/primary%3AMusic%2Fa.flac',
        ),
        '/storage/emulated/0/Music/a.flac',
      );
      expect(
        normalizeMediaPath(
          'content://com.android.providers.downloads.documents/document/raw%3A%2Fstorage%2Femulated%2F0%2FMusic%2Fb.mp3',
        ),
        '/storage/emulated/0/Music/b.mp3',
      );
      expect(
        normalizeMediaPath(
          'content://com.android.externalstorage.documents/tree/1A2B-3C4D%3AMusic%2FRock',
        ),
        '/storage/1A2B-3C4D/Music/Rock',
      );
      expect(
        normalizeMediaPath(
          'content://com.android.externalstorage.documents/document/1A2B-3C4D%3AMusic%2Fsong.mp3',
        ),
        '/storage/1A2B-3C4D/Music/song.mp3',
      );
    });

    test('returns empty for opaque or unsupported URIs', () {
      expect(normalizeMediaPath('content://media/external/audio/media/42'), '');
      expect(normalizeMediaPath('content://com.example/audio/42'), '');
      expect(normalizeMediaPath('https://example.com/song.mp3'), '');
    });
  });

  group('folder helpers', () {
    test('folderPathFromLocation extracts the containing folder', () {
      expect(
        folderPathFromLocation('/storage/emulated/0/Music/Rock/song.mp3'),
        '/storage/emulated/0/Music/Rock',
      );
      expect(folderPathFromLocation('/song.mp3'), '/');
      expect(folderPathFromLocation('song.mp3'), isNull);
      expect(folderPathFromLocation(''), isNull);
      expect(
        folderPathFromLocation('content://media/external/audio/media/7'),
        isNull,
      );
      expect(
        folderPathFromLocation(
          'content://com.android.externalstorage.documents/tree/primary%3AMusic',
        ),
        '/storage/emulated/0',
      );
    });

    test(
      'realFolderPathForTrack prefers explicit folder then path then URI',
      () {
        expect(
          realFolderPathForTrack(
            _track(
              folderPath: r'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FRock',
              filePath: '/storage/emulated/0/Music/Other/song.mp3',
            ),
          ),
          '/storage/emulated/0/Music/Rock',
        );
        expect(
          realFolderPathForTrack(
            _track(filePath: '/storage/emulated/0/Music/Rock/song.mp3'),
          ),
          '/storage/emulated/0/Music/Rock',
        );
        expect(
          realFolderPathForTrack(
            _track(
              uri: 'file:///storage/emulated/0/Music/Jazz/song.mp3',
              mediaStoreUri: 'content://media/external/audio/media/2',
            ),
          ),
          '/storage/emulated/0/Music/Jazz',
        );
        expect(
          realFolderPathForTrack(
            _track(
              mediaStoreUri: 'content://com.android.externalstorage.documents/document/primary%3AMusic%2FBlues%2Fsong.mp3',
            ),
          ),
          '/storage/emulated/0/Music/Blues',
        );
        expect(realFolderPathForTrack(_track()), isNull);
        expect(
          realFolderPathForTrack(_track(folderPath: 'content://media/item/9')),
          isNull,
        );
      },
    );

    test('folderNameFromPath returns the last normalized segment', () {
      expect(folderNameFromPath('/storage/emulated/0/Music/Rock/'), 'Rock');
      expect(folderNameFromPath(r'/storage/emulated/0/Music\Jazz'), 'Jazz');
      expect(folderNameFromPath('/'), '/');
      expect(folderNameFromPath('Music'), 'Music');
      expect(folderNameFromPath(''), '');
    });

    test('isPathInsideFolder matches the folder and descendants only', () {
      const music = '/storage/emulated/0/Music';
      expect(isPathInsideFolder(music, music), isTrue);
      expect(isPathInsideFolder('$music/Rock/song.mp3', music), isTrue);
      expect(
        isPathInsideFolder('/storage/emulated/0/Music2/song.mp3', music),
        isFalse,
      );
      expect(isPathInsideFolder('/storage/emulated/0', music), isFalse);
      expect(
        isPathInsideFolder('/storage/emulated/0/Downloads/a.mp3', music),
        isFalse,
      );
      expect(isPathInsideFolder('', music), isFalse);
      expect(isPathInsideFolder(music, ''), isFalse);
      expect(
        isPathInsideFolder(
          '/storage/emulated/0/Music/a.mp3',
          'file:///storage/emulated/0/Music',
        ),
        isTrue,
      );
      expect(
        isPathInsideFolder(
          '/storage/emulated/0/Music/Rock/a.mp3',
          'content://com.android.externalstorage.documents/tree/primary%3AMusic',
        ),
        isTrue,
      );
      expect(
        isPathInsideFolder('/storage/emulated/0/Music/a.mp3', '/'),
        isTrue,
      );
    });
  });

  test('Track persists folderPath through toMap/fromMap', () {
    final original = _track(
      id: 33,
      filePath: '/storage/emulated/0/Music/Rock/song.mp3',
      folderPath: '/storage/emulated/0/Music/Rock',
    );
    final restored = Track.fromMap(original.toMap());
    expect(restored.folderPath, '/storage/emulated/0/Music/Rock');
    expect(restored.filePath, '/storage/emulated/0/Music/Rock/song.mp3');
    expect(restored.toMap()['folderPath'], '/storage/emulated/0/Music/Rock');
  });
}

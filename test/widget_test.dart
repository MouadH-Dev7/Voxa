import 'package:flutter_test/flutter_test.dart';
import 'package:voxa/data/models/models.dart';

void main() {
  test('Track map round trip', () {
    const t = Track(
      id: 1,
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      albumArt: null,
      uri: 'content://audio/1',
      duration: Duration(seconds: 120),
      genre: 'Pop',
      dateAdded: 1000,
    );
    final m = t.toMap();
    final t2 = Track.fromMap(m);
    expect(t2.id, 1);
    expect(t2.title, 'Song');
    expect(t2.duration.inSeconds, 120);
    expect(t2.mediaType, TrackMediaType.audio);
  });

  test('older imported-track maps default media type to audio', () {
    final track = Track.fromMap({
      'id': 9,
      'title': 'Old',
      'artist': '',
      'album': '',
      'uri': 'file:///old.m4a',
      'durationMs': 0,
    });
    expect(track.mediaType, TrackMediaType.audio);
  });

  test('video imported-track map preserves video media type', () {
    const track = Track(
      id: 10,
      title: 'Video',
      artist: '',
      album: '',
      albumArt: null,
      uri: 'content://video/10',
      duration: Duration.zero,
      mediaType: TrackMediaType.video,
    );
    expect(Track.fromMap(track.toMap()).mediaType, TrackMediaType.video);
  });

  test('Playlist map round trip', () {
    final p = Playlist(
      id: 'p1',
      name: 'My List',
      trackIds: [1, 2, 3],
      createdAt: 10,
    );
    final p2 = Playlist.fromMap(p.toMap());
    expect(p2.name, 'My List');
    expect(p2.trackIds, [1, 2, 3]);
  });

  test('Search filter logic', () {
    const tracks = [
      Track(
        id: 1,
        title: 'Hello',
        artist: 'Adele',
        album: '25',
        albumArt: null,
        uri: 'u1',
        duration: Duration.zero,
      ),
      Track(
        id: 2,
        title: 'سلام',
        artist: 'فنان',
        album: 'ألبوم',
        albumArt: null,
        uri: 'u2',
        duration: Duration.zero,
      ),
    ];
    final q = 'ade';
    final result = tracks
        .where(
          (t) =>
              t.title.toLowerCase().contains(q) ||
              t.artist.toLowerCase().contains(q) ||
              t.album.toLowerCase().contains(q),
        )
        .toList();
    expect(result.length, 1);
    expect(result.first.id, 1);
  });
}

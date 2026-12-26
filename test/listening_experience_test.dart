import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voxa/core/services/audio_handler.dart';
import 'package:voxa/core/services/bookmark_store.dart';
import 'package:voxa/core/services/playback_focus_service.dart';
import 'package:voxa/core/services/playback_speed_store.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/providers/player_provider.dart';

Track _track(int id, {String title = 'Track', Duration? duration}) => Track(
  id: id,
  title: title,
  artist: 'Artist',
  album: 'Album',
  albumArt: null,
  uri: 'file:///music/$id.mp3',
  duration: duration ?? const Duration(seconds: 100),
);

class _FakeAudio implements AudioPlayer {
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _playerState = StreamController<PlayerState>.broadcast();
  final _index = StreamController<int?>.broadcast();
  final _loop = StreamController<LoopMode>.broadcast();
  final _shuffle = StreamController<bool>.broadcast();

  bool _playing = false;
  Duration currentPosition = Duration.zero;
  @override
  int? currentIndex;
  double currentSpeed = 1.0;
  double currentVolume = 1.0;
  final List<double> volumes = [];

  @override
  Stream<Duration> get positionStream => _position.stream;
  @override
  Stream<Duration?> get durationStream => _duration.stream;
  @override
  Stream<PlayerState> get playerStateStream => _playerState.stream;
  @override
  Stream<int?> get currentIndexStream => _index.stream;
  @override
  Stream<LoopMode> get loopModeStream => _loop.stream;
  @override
  Stream<bool> get shuffleModeEnabledStream => _shuffle.stream;

  @override
  bool get playing => _playing;
  @override
  Duration get position => currentPosition;
  @override
  double get speed => currentSpeed;
  @override
  double get volume => currentVolume;

  @override
  Future<void> setSpeed(double value) async {
    currentSpeed = value;
  }

  @override
  Future<void> setVolume(double value) async {
    currentVolume = value;
    volumes.add(value);
  }

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {}

  @override
  Future<void> shuffle() async {}

  @override
  Future<void> setLoopMode(LoopMode mode) async {}

  void emitPosition(Duration value) {
    currentPosition = value;
    _position.add(value);
  }

  void emitPlaying(bool value) {
    _playing = value;
    _playerState.add(PlayerState(value, ProcessingState.ready));
  }

  void emitTrackIndex(int? index) {
    currentIndex = index;
    _index.add(index);
  }

  Future<void> close() async {
    await _position.close();
    await _duration.close();
    await _playerState.close();
    await _index.close();
    await _loop.close();
    await _shuffle.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHandler implements VoxaAudioHandler {
  @override
  final _FakeAudio player = _FakeAudio();
  final _currentTrackController = StreamController<Track?>.broadcast();
  List<Track> _tracks = [];
  Track? _current;

  int pauseCount = 0;
  int playCount = 0;
  final List<Duration> seeks = [];

  @override
  void Function(Track track, Duration position)? onSavePosition;

  @override
  Track? get currentTrack => _current;

  @override
  List<Track> get tracks => List.unmodifiable(_tracks);

  @override
  Stream<Track?> get currentTrackStream => _currentTrackController.stream;

  @override
  Stream<Object> get errorStream => const Stream<Object>.empty();

  void emitTrack(Track? track) {
    _current = track;
    if (track != null) {
      final index = _tracks.indexWhere((t) => t.id == track.id);
      player.emitTrackIndex(index < 0 ? 0 : index);
    }
    _currentTrackController.add(track);
  }

  @override
  Future<void> setQueueAndPlay(
    List<Track> tracks, {
    int startIndex = 0,
    Duration initialPosition = Duration.zero,
  }) async {
    _tracks = List.of(tracks);
    final index = tracks.isEmpty ? 0 : startIndex.clamp(0, tracks.length - 1);
    _current = tracks.isEmpty ? null : tracks[index];
    player.currentIndex = index;
    player.emitTrackIndex(index);
    player.currentPosition = initialPosition;
    player.emitPlaying(true);
    _currentTrackController.add(_current);
  }

  @override
  Future<void> pause() async {
    pauseCount++;
    player.emitPlaying(false);
  }

  @override
  Future<void> play() async {
    playCount++;
    player.emitPlaying(true);
  }

  @override
  Future<void> seek(Duration position, {int? index}) async {
    seeks.add(position);
    player.emitPosition(position);
  }

  @override
  Future<void> stop() async {
    player.emitPlaying(false);
    _current = null;
    _currentTrackController.add(null);
  }

  Future<void> close() async {
    await _currentTrackController.close();
    await player.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFocus implements PlaybackFocusService {
  void Function()? onBecomingNoisy;
  void Function(PlaybackInterruption event)? onInterruption;
  bool bound = false;
  bool disposed = false;

  @override
  Future<void> bind({
    required void Function() onBecomingNoisy,
    required void Function(PlaybackInterruption event) onInterruption,
  }) async {
    this.onBecomingNoisy = onBecomingNoisy;
    this.onInterruption = onInterruption;
    bound = true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<({PlayerProvider player, _FakeHandler handler, _FakeFocus focus})>
_createPlayer(Map<String, Object> prefs, {List<Track>? tracks}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final storage = StorageService();
  await storage.init();
  final handler = _FakeHandler();
  final focus = _FakeFocus();
  final player = PlayerProvider(handler, storage, focusService: focus);
  await _settle();
  if (tracks != null) {
    await player.playTrack(tracks.first, contextList: tracks);
    await _settle();
  }
  return (player: player, handler: handler, focus: focus);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('playback speed is clamped, applied and persisted', () async {
    final first = await _createPlayer({}, tracks: [_track(1)]);
    addTearDown(() async {
      first.player.dispose();
      await first.handler.close();
    });

    await first.player.setSpeed(3.0);
    expect(first.player.speed, PlayerProvider.maxSpeed);
    expect(first.handler.player.speed, PlayerProvider.maxSpeed);

    await first.player.setSpeed(0.1);
    expect(first.player.speed, PlayerProvider.minSpeed);
    expect(first.handler.player.speed, PlayerProvider.minSpeed);

    await first.player.setSpeed(1.25);
    expect(first.player.speed, 1.25);
    expect(first.handler.player.speed, 1.25);
    expect(formatPlaybackSpeed(1.25), '1.25x');
    expect(formatPlaybackSpeed(1.0), '1x');

    await _settle();
    expect(await PlaybackSpeedStore.load(), 1.25);
  });

  test('saved playback speed is restored on startup', () async {
    final restored = await _createPlayer(
      {'audio_playback_speed_v1': 1.5},
      tracks: [_track(1)],
    );
    addTearDown(() async {
      restored.player.dispose();
      await restored.handler.close();
    });

    expect(restored.player.speed, 1.5);
    expect(restored.handler.player.speed, 1.5);
  });

  test(
    'A-B repeat loops, validates points and clears on track change',
    () async {
      final first = _track(1);
      final second = _track(2);
      final created = await _createPlayer({}, tracks: [first, second]);
      final player = created.player;
      final handler = created.handler;
      addTearDown(() async {
        player.dispose();
        await handler.close();
      });

      handler.player.emitPosition(const Duration(seconds: 10));
      await _settle();
      expect(player.setAbStart(), isTrue);
      expect(player.setAbEnd(), isFalse);
      expect(player.abRepeatActive, isFalse);

      handler.player.emitPosition(const Duration(seconds: 20));
      await _settle();
      expect(player.setAbEnd(), isTrue);
      expect(player.abRepeatActive, isTrue);
      expect(player.abStart, const Duration(seconds: 10));
      expect(player.abEnd, const Duration(seconds: 20));

      handler.player.emitPosition(const Duration(milliseconds: 25000));
      await _settle();
      expect(handler.seeks, contains(const Duration(seconds: 10)));
      expect(player.position, const Duration(seconds: 10));

      player.clearAbRepeat();
      expect(player.abRepeatActive, isFalse);

      handler.player.emitPosition(const Duration(seconds: 10));
      await _settle();
      player.setAbStart();
      handler.player.emitPosition(const Duration(seconds: 20));
      await _settle();
      expect(player.setAbEnd(), isTrue);

      await player.playTrack(second, contextList: [first, second]);
      await _settle();
      expect(player.abRepeatActive, isFalse);
      expect(player.abStart, isNull);
      expect(player.abEnd, isNull);
    },
  );

  test('bookmarks are added, deduplicated, removed and persisted', () async {
    final track = _track(1);
    final created = await _createPlayer({}, tracks: [track]);
    final player = created.player;
    final handler = created.handler;
    addTearDown(() async {
      player.dispose();
      await handler.close();
    });

    handler.player.emitPosition(const Duration(seconds: 42));
    await _settle();
    expect(await player.addBookmark(), isTrue);
    expect(player.bookmarks, [const Duration(seconds: 42)]);
    expect(await player.addBookmark(), isFalse);

    handler.player.emitPosition(const Duration(seconds: 5));
    await _settle();
    expect(await player.addBookmark(), isTrue);
    expect(player.bookmarks, [
      const Duration(seconds: 5),
      const Duration(seconds: 42),
    ]);

    await player.jumpToBookmark(const Duration(seconds: 5));
    expect(handler.seeks.last, const Duration(seconds: 5));

    await player.removeBookmark(const Duration(seconds: 42));
    expect(player.bookmarks, [const Duration(seconds: 5)]);
    await _settle();

    final stored = await BookmarkStore.load(track.uri);
    expect(stored.any((d) => d.inSeconds == 5), isTrue);
  });

  test('notification ducking lowers and restores playback volume', () async {
    final created = await _createPlayer({}, tracks: [_track(1)]);
    final player = created.player;
    final handler = created.handler;
    final focus = created.focus;
    addTearDown(() async {
      player.dispose();
      await handler.close();
    });

    expect(focus.bound, isTrue);
    focus.onInterruption!(
      const PlaybackInterruption(true, PlaybackInterruptionKind.duck),
    );
    await _settle();
    expect(handler.player.volume, lessThan(1.0));
    expect(handler.player.volume, greaterThan(0.0));

    focus.onInterruption!(
      const PlaybackInterruption(false, PlaybackInterruptionKind.duck),
    );
    await _settle();
    expect(handler.player.volume, 1.0);
  });

  test('pause interruptions pause and resume; becoming noisy pauses', () async {
    final created = await _createPlayer({}, tracks: [_track(1)]);
    final player = created.player;
    final handler = created.handler;
    final focus = created.focus;
    addTearDown(() async {
      player.dispose();
      await handler.close();
    });

    expect(player.playing, isTrue);
    focus.onInterruption!(
      const PlaybackInterruption(true, PlaybackInterruptionKind.pause),
    );
    await _settle();
    expect(handler.pauseCount, greaterThanOrEqualTo(1));
    expect(player.playing, isFalse);

    focus.onInterruption!(
      const PlaybackInterruption(false, PlaybackInterruptionKind.pause),
    );
    await _settle();
    expect(handler.playCount, greaterThanOrEqualTo(1));
    expect(player.playing, isTrue);

    final pausesBefore = handler.pauseCount;
    focus.onBecomingNoisy!();
    await _settle();
    expect(handler.pauseCount, greaterThan(pausesBefore));
    expect(player.playing, isFalse);
  });
}

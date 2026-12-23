import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:voxa/features/video/models/video_item.dart';
import 'package:voxa/features/video/models/video_playback_state.dart';
import 'package:voxa/features/video/providers/video_player_provider.dart';
import 'package:voxa/features/video/screens/native_video_player_screen.dart';
import 'package:voxa/features/video/services/video_audio_coordinator.dart';
import 'package:voxa/features/video/services/video_engine.dart';
import 'package:voxa/features/video/services/video_source_resolver.dart';
import 'package:voxa/features/video/utils/video_player_navigation.dart';

class _FakeEngine implements VideoEngine {
  final StreamController<VideoEngineSnapshot> _controller =
      StreamController<VideoEngineSnapshot>.broadcast(sync: true);
  final List<String> calls = [];
  VideoEngineSnapshot _snapshot = const VideoEngineSnapshot();
  String? openedUri;
  Duration? lastSeek;
  double? lastRate;
  bool failOpen = false;
  bool disposed = false;
  Duration contentDuration = const Duration(seconds: 60);

  @override
  Stream<VideoEngineSnapshot> get snapshots => _controller.stream;

  @override
  VideoEngineSnapshot get snapshot => _snapshot;

  @override
  Object? get videoController => null;

  void emit({
    bool? ready,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    bool? playing,
    bool? buffering,
    bool? completed,
    String? error,
  }) {
    _snapshot = _snapshot.copyWith(
      ready: ready,
      position: position,
      duration: duration,
      buffered: buffered,
      playing: playing,
      buffering: buffering,
      completed: completed,
      error: error,
    );
    if (!_controller.isClosed) _controller.add(_snapshot);
  }

  @override
  Future<void> open(String uri, {Duration start = Duration.zero}) async {
    calls.add('open');
    openedUri = uri;
    if (failOpen) throw Exception('cannot open');
    emit(
      ready: true,
      position: start,
      duration: contentDuration,
      playing: true,
    );
  }

  @override
  Future<void> play() async {
    calls.add('play');
    emit(playing: true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    emit(playing: false);
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek');
    lastSeek = position;
    emit(position: position);
  }

  @override
  Future<void> setRate(double rate) async {
    calls.add('rate');
    lastRate = rate;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    disposed = true;
    await _controller.close();
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('setVolume:$volume');
  }

  @override
  Future<void> selectAudioTrack(String id) async {
    calls.add('selectAudio:$id');
  }

  @override
  Future<void> selectSubtitleTrack(String id) async {
    calls.add('selectSubtitle:$id');
  }

  @override
  Future<String> addExternalSubtitle(String text, {String? title}) async =>
      'ext1';
}

class _FakeAudio implements VideoAudioCoordinator {
  bool playing;
  bool refusePause;
  int pauses = 0;

  _FakeAudio({this.playing = false, this.refusePause = false});

  @override
  bool get isMusicPlaying => playing;

  @override
  Future<void> pauseMusic() async {
    pauses++;
    if (!refusePause) playing = false;
  }

  @override
  int get pauseCallCount => pauses;
}

VideoItem _video() => const VideoItem(
  id: 'v1',
  uri: 'content://media/external/video/media/12',
  title: 'فيلم تجريبي',
  displayName: 'movie.mp4',
  durationMs: 60000,
  width: 1920,
  height: 1080,
);

void main() {
  group('VideoSourceResolver', () {
    test('keeps the MediaStore content URI unchanged', () {
      final video = _video();
      final resolved = const VideoSourceResolver().resolve(video);
      expect(resolved.uri, video.uri);
      expect(resolved.usedContentUri, isTrue);
    });

    test('falls back to path only when uri is empty', () {
      const item = VideoItem(id: 'p', uri: '', path: '/storage/movie.mp4');
      final resolved = const VideoSourceResolver().resolve(item);
      expect(resolved.uri, '/storage/movie.mp4');
      expect(resolved.usedContentUri, isFalse);
    });

    test('throws when both uri and path are missing', () {
      const item = VideoItem(id: 'x', uri: '');
      expect(
        () => const VideoSourceResolver().resolve(item),
        throwsA(isA<VideoSourceResolutionException>()),
      );
    });
  });

  group('VideoPlayerProvider', () {
    test(
      'pauses music before opening and uses the exact content URI',
      () async {
        final engine = _FakeEngine();
        final audio = _FakeAudio(playing: true);
        final provider = VideoPlayerProvider(
          engineFactory: () => engine,
          audio: audio,
        );

        await provider.open(_video());

        expect(audio.pauseCallCount, 1);
        expect(audio.isMusicPlaying, isFalse);
        expect(engine.openedUri, _video().uri);
        expect(provider.state.status, VideoPlayerStatus.playing);
        expect(provider.state.duration, const Duration(seconds: 60));
        expect(provider.state.hasVideo, isTrue);
        provider.dispose();
      },
    );

    test('aborts before opening when music cannot be paused', () async {
      final engine = _FakeEngine();
      final audio = _FakeAudio(playing: true, refusePause: true);
      final provider = VideoPlayerProvider(
        engineFactory: () => engine,
        audio: audio,
      );

      await provider.open(_video());

      expect(provider.state.status, VideoPlayerStatus.error);
      expect(provider.state.failure?.userMessage, contains('الموسيقى'));
      expect(engine.calls, isEmpty);
      provider.dispose();
    });

    test(
      'engine open failure keeps music paused and reports an error',
      () async {
        final engine = _FakeEngine()..failOpen = true;
        final audio = _FakeAudio(playing: true);
        final provider = VideoPlayerProvider(
          engineFactory: () => engine,
          audio: audio,
        );

        await provider.open(_video());

        expect(provider.state.status, VideoPlayerStatus.error);
        expect(provider.state.failure?.userMessage, 'تعذر فتح الفيديو.');
        expect(audio.isMusicPlaying, isFalse);
        expect(engine.disposed, isTrue);
        provider.dispose();
      },
    );

    test('seek, ±10 seconds and play/pause are bounded by duration', () async {
      final engine = _FakeEngine();
      final provider = VideoPlayerProvider(engineFactory: () => engine);
      await provider.open(_video());

      await provider.pause();
      expect(engine.calls, contains('pause'));
      expect(provider.state.status, VideoPlayerStatus.paused);

      await provider.skipForward10();
      expect(engine.lastSeek, const Duration(seconds: 10));

      engine.emit(position: const Duration(seconds: 58));
      await provider.skipForward10();
      expect(engine.lastSeek, const Duration(seconds: 60));

      await provider.skipBack10();
      expect(engine.lastSeek, const Duration(seconds: 50));

      await provider.play();
      expect(engine.calls, contains('play'));
      provider.dispose();
    });

    test('speed, fit mode and fullscreen cycle through their values', () async {
      final engine = _FakeEngine();
      final provider = VideoPlayerProvider(engineFactory: () => engine);
      await provider.open(_video());

      expect(provider.state.speed, 1.0);
      await provider.cycleSpeed();
      expect(provider.state.speed, 1.25);
      expect(engine.lastRate, 1.25);

      expect(provider.state.fitMode, VideoFitMode.contain);
      provider.cycleFitMode();
      expect(provider.state.fitMode, VideoFitMode.cover);

      expect(provider.state.isFullscreen, isTrue);
      provider.toggleFullscreen();
      expect(provider.state.isFullscreen, isFalse);
      provider.setFullscreen(true);
      expect(provider.state.isFullscreen, isTrue);
      expect(provider.state.isOrientationLocked, isFalse);
      provider.toggleOrientationLock();
      expect(provider.state.isOrientationLocked, isTrue);
      provider.setOrientationLocked(false);
      expect(provider.state.isOrientationLocked, isFalse);
      provider.dispose();
    });

    test('engine error maps to a user-facing failure', () async {
      final engine = _FakeEngine();
      final provider = VideoPlayerProvider(engineFactory: () => engine);
      await provider.open(_video());

      engine.emit(error: 'Permission denied');
      await Future<void>.delayed(Duration.zero);

      expect(provider.state.status, VideoPlayerStatus.error);
      expect(
        provider.state.failure?.userMessage,
        'لا يوجد إذن لقراءة هذا الفيديو.',
      );
      provider.dispose();
    });

    test('buffering and completion are reflected in the status', () async {
      final engine = _FakeEngine();
      final provider = VideoPlayerProvider(engineFactory: () => engine);
      await provider.open(_video());

      engine.emit(buffering: true);
      expect(provider.state.status, VideoPlayerStatus.buffering);

      engine.emit(buffering: false, playing: false, completed: true);
      expect(provider.state.status, VideoPlayerStatus.completed);
      expect(provider.state.isCompleted, isTrue);
      provider.dispose();
    });

    test('close stops and disposes video but leaves music paused', () async {
      final engine = _FakeEngine();
      final audio = _FakeAudio(playing: true);
      final provider = VideoPlayerProvider(
        engineFactory: () => engine,
        audio: audio,
      );
      await provider.open(_video());

      await provider.close();

      expect(engine.calls, contains('stop'));
      expect(engine.calls, contains('dispose'));
      expect(provider.state.status, VideoPlayerStatus.idle);
      expect(provider.state.hasVideo, isFalse);
      expect(audio.isMusicPlaying, isFalse);
      expect(audio.pauseCallCount, 1);
      provider.dispose();
    });
  });

  group('openVideoPlayer', () {
    testWidgets('opens the Voxa player instead of an external app', (
      tester,
    ) async {
      final engine = _FakeEngine();
      final provider = VideoPlayerProvider(
        engineFactory: () => engine,
        audio: _FakeAudio(),
      );
      var externalCalls = 0;
      const channel = MethodChannel('com.example.melo/video_library');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            externalCalls++;
            return true;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<VideoPlayerProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => openVideoPlayer(
                  context,
                  const VideoItem(
                    id: 'v2',
                    uri: 'content://media/external/video/media/13',
                    title: 'Voxa download',
                    relativePath: 'Movies/Voxa/movie.mp4',
                  ),
                ),
                child: const Text('فتح'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('فتح'));
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(find.byType(NativeVideoPlayerScreen), findsOneWidget);
      expect(externalCalls, 0);
    });
  });
}

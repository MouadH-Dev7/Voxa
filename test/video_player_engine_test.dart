import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// Transitive dependency of video_player; imported only to fake the platform.
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'package:voxa/features/video/services/video_player_engine.dart';

/// Minimal in-memory [VideoPlayerPlatform] used to drive
/// [VideoPlayerEngineImpl] without a device.
class _FakeVideoPlayerPlatform extends VideoPlayerPlatform {
  int _nextId = 1;
  final List<DataSource> created = [];
  final List<String> calls = [];
  final Map<int, StreamController<VideoEvent>> _events = {};
  Object? createError;
  bool audioTrackSupport = false;
  bool autoInitialize = true;
  Duration initDuration = const Duration(minutes: 2);
  Size initSize = const Size(1920, 1080);

  StreamController<VideoEvent> eventsFor(int playerId) => _events[playerId]!;

  void emit(int playerId, VideoEvent event) {
    final controller = _events[playerId];
    if (controller != null && !controller.isClosed) controller.add(event);
  }

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final error = createError;
    if (error != null) throw error;
    created.add(options.dataSource);
    final id = _nextId++;
    _events[id] = StreamController<VideoEvent>.broadcast();
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final controller = _events[playerId]!;
    if (autoInitialize) {
      scheduleMicrotask(() {
        if (!controller.isClosed) {
          controller.add(
            VideoEvent(
              eventType: VideoEventType.initialized,
              duration: initDuration,
              size: initSize,
            ),
          );
        }
      });
    }
    return controller.stream;
  }

  @override
  Future<void> dispose(int playerId) async {
    calls.add('dispose:$playerId');
    final controller = _events.remove(playerId);
    await controller?.close();
  }

  @override
  Future<void> play(int playerId) async => calls.add('play:$playerId');

  @override
  Future<void> pause(int playerId) async => calls.add('pause:$playerId');

  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      calls.add('looping:$looping');

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add('volume:$volume');

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      calls.add('speed:$speed');

  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      calls.add('seek:${position.inMilliseconds}');

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Widget buildView(int playerId) => const SizedBox.shrink();

  @override
  bool isAudioTrackSupportAvailable() => audioTrackSupport;

  @override
  Future<List<VideoAudioTrack>> getAudioTracks(int playerId) async => const [];

  @override
  Future<void> selectAudioTrack(int playerId, String trackId) async {
    calls.add('selectAudio:$trackId');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late VideoPlayerPlatform previousPlatform;
  late _FakeVideoPlayerPlatform platform;

  setUp(() {
    previousPlatform = VideoPlayerPlatform.instance;
    platform = _FakeVideoPlayerPlatform();
    VideoPlayerPlatform.instance = platform;
  });

  tearDown(() {
    VideoPlayerPlatform.instance = previousPlatform;
  });

  test(
    'initialize opens content:// URIs as contentUri and seeks to start',
    () async {
      final engine = VideoPlayerEngineImpl();
      await engine.initialize(
        'content://media/external/video/media/42',
        start: const Duration(seconds: 30),
      );

      final source = platform.created.single;
      expect(source.sourceType, DataSourceType.contentUri);
      expect(source.uri, 'content://media/external/video/media/42');
      expect(engine.isInitialized, isTrue);
      expect(engine.duration, const Duration(minutes: 2));
      expect(engine.videoSize, const Size(1920, 1080));
      expect(engine.error, isNull);
      expect(engine.position, const Duration(seconds: 30));
      expect(platform.calls, contains('seek:30000'));

      engine.dispose();
      await pumpEventQueue();
    },
  );

  test(
    'initialize opens plain paths as file sources without seeking',
    () async {
      final engine = VideoPlayerEngineImpl();
      await engine.initialize('/storage/emulated/0/Movies/clip.mp4');

      final source = platform.created.single;
      expect(source.sourceType, DataSourceType.file);
      expect(source.uri, endsWith('/storage/emulated/0/Movies/clip.mp4'));
      expect(platform.calls.where((c) => c.startsWith('seek:')), isEmpty);
      expect(engine.isInitialized, isTrue);

      engine.dispose();
      await pumpEventQueue();
    },
  );

  test(
    'forwards play, pause, speed, volume, looping, seek, and buffering',
    () async {
      final engine = VideoPlayerEngineImpl();
      var notifications = 0;
      engine.addListener(() => notifications++);
      await engine.initialize('content://media/external/video/media/1');
      final playerId = 1;

      await engine.play();
      expect(engine.isPlaying, isTrue);
      expect(platform.calls, contains('play:$playerId'));

      // video_player only applies the speed while playing.
      await engine.setSpeed(1.5);
      expect(platform.calls, contains('speed:1.5'));

      await engine.pause();
      expect(engine.isPlaying, isFalse);
      expect(platform.calls, contains('pause:$playerId'));

      await engine.setVolume(2.0);
      expect(platform.calls, contains('volume:1.0'));
      await engine.setVolume(-1.0);
      expect(platform.calls, contains('volume:0.0'));

      await engine.setLooping(true);
      expect(platform.calls, contains('looping:true'));

      await engine.seekTo(const Duration(seconds: 10));
      expect(engine.position, const Duration(seconds: 10));
      await engine.seekTo(const Duration(seconds: -5));
      expect(engine.position, Duration.zero);
      expect(platform.calls, contains('seek:0'));
      await engine.seekTo(const Duration(minutes: 10));
      expect(engine.position, const Duration(minutes: 2));
      expect(platform.calls, contains('seek:120000'));

      platform.emit(
        playerId,
        VideoEvent(eventType: VideoEventType.bufferingStart),
      );
      await pumpEventQueue();
      expect(engine.isBuffering, isTrue);

      platform.emit(
        playerId,
        VideoEvent(eventType: VideoEventType.bufferingEnd),
      );
      await pumpEventQueue();
      expect(engine.isBuffering, isFalse);

      platform.emit(
        playerId,
        VideoEvent(
          eventType: VideoEventType.bufferingUpdate,
          buffered: [
            DurationRange(Duration.zero, Duration(seconds: 45)),
            DurationRange(Duration(seconds: 50), Duration(seconds: 90)),
          ],
        ),
      );
      await pumpEventQueue();
      expect(engine.bufferedEnds, const [
        Duration(seconds: 45),
        Duration(seconds: 90),
      ]);

      platform.emit(playerId, VideoEvent(eventType: VideoEventType.completed));
      await pumpEventQueue();
      expect(engine.isCompleted, isTrue);
      expect(notifications, greaterThan(0));

      engine.dispose();
      await pumpEventQueue();
    },
  );

  test(
    'propagates initialization errors and clears them on re-initialize',
    () async {
      platform.createError = PlatformException(
        code: 'init',
        message: 'decoder unavailable',
      );
      final engine = VideoPlayerEngineImpl();
      await engine.initialize('content://media/external/video/media/1');

      expect(engine.error, isNotNull);
      expect(engine.error, contains('decoder unavailable'));
      expect(engine.isInitialized, isFalse);
      expect(engine.videoSize, Size.zero);
      expect(engine.isPlaying, isFalse);

      platform.createError = null;
      await engine.initialize('content://media/external/video/media/2');
      expect(engine.error, isNull);
      expect(engine.isInitialized, isTrue);
      expect(
        platform.created.single.uri,
        'content://media/external/video/media/2',
      );

      engine.dispose();
      await pumpEventQueue();
    },
  );

  test(
    'audio track support and selection are forwarded to the controller',
    () async {
      platform.audioTrackSupport = true;
      final engine = VideoPlayerEngineImpl();
      await engine.initialize('content://media/external/video/media/3');

      expect(engine.supportsAudioTracks, isTrue);
      // Known limitation: the engine currently exposes no track list even when
      // the platform reports support; pinning that so it changes deliberately.
      expect(engine.audioTracks, isEmpty);

      await engine.selectAudioTrack('track-1');
      expect(platform.calls, contains('selectAudio:track-1'));

      engine.dispose();
      await pumpEventQueue();
      expect(engine.supportsAudioTracks, isFalse);
    },
  );

  test('dispose is idempotent and leaves the engine inert', () async {
    final engine = VideoPlayerEngineImpl();
    await engine.initialize('content://media/external/video/media/4');
    final playerId = 1;

    engine.dispose();
    engine.dispose();
    await pumpEventQueue();

    expect(platform.calls.where((c) => c == 'dispose:$playerId').length, 1);
    expect(engine.isInitialized, isFalse);
    expect(engine.isPlaying, isFalse);
    expect(engine.isBuffering, isFalse);
    expect(engine.isCompleted, isFalse);
    expect(engine.position, Duration.zero);
    expect(engine.duration, Duration.zero);
    expect(engine.bufferedEnds, isEmpty);
    expect(engine.videoSize, Size.zero);
    expect(engine.error, isNull);

    // Calls after disposal are harmless no-ops.
    await engine.play();
    await engine.pause();
    await engine.seekTo(const Duration(seconds: 5));
    await engine.setSpeed(2.0);
    await engine.setVolume(0.5);
    await engine.setLooping(true);
    await engine.initialize('content://media/external/video/media/9');
    expect(platform.created, hasLength(1));
  });
}

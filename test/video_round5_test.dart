import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:voxa/features/video/models/video_item.dart';
import 'package:voxa/features/video/models/video_playback_state.dart';
import 'package:voxa/features/video/models/video_player_settings.dart';
import 'package:voxa/features/video/providers/video_player_provider.dart';
import 'package:voxa/features/video/services/video_engine.dart';
import 'package:voxa/features/video/services/video_gesture_controller.dart';
import 'package:voxa/features/video/services/video_subtitle_service.dart';

void main() {
  group('Round 5 settings and speeds', () {
    test('speed list contains the required values', () {
      expect(videoPlaybackSpeeds, [
        0.25,
        0.5,
        0.75,
        1.0,
        1.25,
        1.5,
        1.75,
        2.0,
        2.5,
        3.0,
      ]);
    });

    test(
      'VideoPlayerSettings.fromMap snaps unknown speeds and keeps fit mode',
      () {
        final settings = VideoPlayerSettings.fromMap(<String, dynamic>{
          'speed': 1.3,
          'fitMode': 'cover',
        });
        expect(settings.speed, 1.25);
        expect(settings.fitMode, VideoFitMode.cover);
      },
    );

    test('VideoPlayerSettings.fromMap falls back on corrupted values', () {
      final settings = VideoPlayerSettings.fromMap(<String, dynamic>{
        'speed': 'not-a-number',
        'fitMode': 'unknown',
        'gestureSensitivity': null,
      });
      expect(settings.speed, 1.0);
      expect(settings.fitMode, VideoFitMode.contain);
      expect(settings.gestureSensitivity, 1.0);
    });
  });

  group('VideoGestureController', () {
    test('vertical drag on the left edge resolves to brightness', () {
      final controller = VideoGestureController();
      controller.start(const Offset(100, 100), const Size(400, 400));
      final update = controller.move(const Offset(120, 160));
      expect(controller.axis, VideoGestureAxis.vertical);
      expect(update?.type, VideoGestureType.brightness);
    });

    test('vertical drag on the right edge resolves to volume', () {
      final controller = VideoGestureController();
      controller.start(const Offset(300, 100), const Size(400, 400));
      final update = controller.move(const Offset(320, 160));
      expect(controller.axis, VideoGestureAxis.vertical);
      expect(update?.type, VideoGestureType.volume);
    });

    test('horizontal drag resolves to seek', () {
      final controller = VideoGestureController();
      controller.start(const Offset(100, 100), const Size(400, 400));
      final update = controller.move(const Offset(200, 110));
      expect(controller.axis, VideoGestureAxis.horizontal);
      expect(update?.type, VideoGestureType.seek);
    });

    test('diagonal movement locks to the dominant axis', () {
      final controller = VideoGestureController();
      controller.start(const Offset(100, 100), const Size(400, 400));
      controller.move(const Offset(130, 140));
      expect(controller.axis, VideoGestureAxis.vertical);
    });
  });

  group('VideoPlayerProvider Round 5 controls', () {
    test('setSpeed, volume, brightness, audio and subtitle selection reach the engine', () async {
      final engine = _RecordingEngine();
      final provider = VideoPlayerProvider(engineFactory: () => engine);
      await provider.open(_video());

      await provider.setSpeed(1.5);
      expect(provider.state.speed, 1.5);
      expect(engine.calls, contains('setRate:1.5'));

      await provider.setVolume(42);
      expect(provider.state.volume, 42);
      expect(engine.calls, contains('setVolume:42.0'));

      provider.adjustBrightness(-0.2);
      expect(provider.state.brightness, 0.8);

      await provider.selectAudioTrack('track1');
      expect(provider.state.selectedAudioTrackId, 'track1');
      expect(engine.calls, contains('selectAudio:track1'));

      await provider.selectSubtitleTrack('ext1');
      expect(provider.state.selectedSubtitleTrackId, 'ext1');
      expect(engine.calls, contains('selectSubtitle:ext1'));
    });
  });

  group('External subtitle decoding', () {
    test('decodes SRT content', () async {
      final service = VideoSubtitleService(picker: _NoopPicker());
      final doc = await service.decode(
        PickedSubtitleFile(
          name: 'a.srt',
          bytes: utf8.encode('1\n00:00:00,000 --> 00:00:01,000\nHello\n'),
        ),
      );
      expect(doc.text, contains('Hello'));
    });

    test('rejects unsupported subtitle extensions', () async {
      final service = VideoSubtitleService(picker: _NoopPicker());
      expect(
        () => service.decode(
          PickedSubtitleFile(name: 'a.txt', bytes: utf8.encode('x')),
        ),
        throwsA(isA<VideoSubtitleException>()),
      );
    });
  });
}

class _NoopPicker implements ExternalSubtitlePicker {
  @override
  Future<PickedSubtitleFile?> pick() async => null;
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

class _RecordingEngine implements VideoEngine {
  final List<String> calls = [];
  VideoEngineSnapshot _snapshot = const VideoEngineSnapshot();
  final StreamController<VideoEngineSnapshot> _controller =
      StreamController<VideoEngineSnapshot>.broadcast(sync: true);

  @override
  Stream<VideoEngineSnapshot> get snapshots => _controller.stream;

  @override
  VideoEngineSnapshot get snapshot => _snapshot;

  @override
  Object? get videoController => null;

  @override
  Future<void> open(String uri, {Duration start = Duration.zero}) async {
    _snapshot = _snapshot.copyWith(
      ready: true,
      duration: const Duration(seconds: 60),
      playing: true,
    );
    _controller.add(_snapshot);
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setRate(double rate) async {
    calls.add('setRate:$rate');
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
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

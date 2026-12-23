import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/features/video/models/video_item.dart';
import 'package:voxa/features/video/providers/video_player_provider.dart';
import 'package:voxa/features/video/screens/native_video_player_screen.dart';
import 'package:voxa/features/video/services/video_controls_bridge.dart';
import 'package:voxa/features/video/services/video_gesture_math.dart';
import 'package:voxa/features/video/services/video_player_engine.dart';
import 'package:voxa/features/video/services/video_player_preferences.dart';

class _FakeEngine extends VideoPlayerEngine {
  bool _initialized = false;
  bool _playing = false;
  bool _buffering = false;
  bool _completed = false;
  Duration _position = Duration.zero;
  final Duration _duration = const Duration(minutes: 10);
  final List<String> calls = [];
  Duration? lastSeek;
  double? lastSpeed;

  @override
  Future<void> initialize(String uri, {Duration start = Duration.zero}) async {
    _initialized = true;
    _position = start;
    calls.add('initialize');
    notifyListeners();
  }

  @override
  Future<void> play() async {
    _playing = true;
    calls.add('play');
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    calls.add('pause');
    notifyListeners();
  }

  @override
  Future<void> seekTo(Duration position) async {
    lastSeek = position;
    _position = position;
    calls.add('seek');
    notifyListeners();
  }

  @override
  Future<void> setSpeed(double speed) async => lastSpeed = speed;

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setLooping(bool looping) async {}

  @override
  Widget buildVideo() => const ColoredBox(color: Colors.black);

  @override
  bool get isInitialized => _initialized;

  @override
  bool get isPlaying => _playing;

  @override
  bool get isBuffering => _buffering;

  @override
  bool get isCompleted => _completed;

  @override
  Duration get position => _position;

  @override
  Duration get duration => _duration;

  @override
  List<Duration> get bufferedEnds => const [];

  @override
  String? get error => null;

  @override
  Size get videoSize => const Size(1920, 1080);
}

class _FakeControls implements VideoControls {
  final List<String> calls = [];
  double brightness = 0.5;
  double volume = 0.5;
  final StreamController<double> _volumeController =
      StreamController<double>.broadcast();

  @override
  Future<double> getBrightness() async => brightness;

  @override
  Future<void> setBrightness(double value) async {
    brightness = value;
    calls.add('setBrightness:${value.toStringAsFixed(2)}');
  }

  @override
  Future<void> resetBrightness() async {
    calls.add('resetBrightness');
  }

  @override
  Future<double> getVolume() async => volume;

  @override
  Future<void> setVolume(double value) async {
    volume = value;
    calls.add('setVolume:${value.toStringAsFixed(2)}');
  }

  @override
  Stream<double> get volumeChanges => _volumeController.stream;

  @override
  Future<void> setKeepScreenOn(bool enabled) async {
    calls.add('setKeepScreenOn:$enabled');
  }

  @override
  Future<void> setImmersive(bool enabled) async {
    calls.add('setImmersive:$enabled');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('gesture math', () {
    test('seek span scales with duration and is bounded', () {
      expect(seekSpan(const Duration(seconds: 30)), const Duration(minutes: 1));
      expect(
        seekSpan(const Duration(minutes: 10)),
        const Duration(seconds: 150),
      );
      expect(seekSpan(const Duration(hours: 1)), const Duration(minutes: 10));
    });

    test('horizontal drag maps to a clamped seek target', () {
      const duration = Duration(minutes: 10);
      final half = seekTarget(
        base: const Duration(minutes: 1),
        dx: 200,
        width: 400,
        duration: duration,
      );
      expect(half, const Duration(minutes: 2, seconds: 15));
      expect(
        seekTarget(
          base: Duration.zero,
          dx: -400,
          width: 400,
          duration: duration,
        ),
        Duration.zero,
      );
      expect(
        seekTarget(
          base: const Duration(minutes: 9),
          dx: 400,
          width: 400,
          duration: duration,
        ),
        duration,
      );
    });

    test('vertical drag changes the level and clamps to 0..1', () {
      expect(
        levelFromDrag(startLevel: 0.5, dy: -100, height: 800),
        closeTo(0.625, 1e-9),
      );
      expect(levelFromDrag(startLevel: 0.5, dy: -2000, height: 800), 1.0);
      expect(levelFromDrag(startLevel: 0.5, dy: 2000, height: 800), 0.0);
      expect(
        levelFromDrag(
          startLevel: 0.5,
          dy: -100,
          height: 800,
          sensitivity: GestureConstants.sensitivityHigh,
        ),
        closeTo(0.7, 1e-9),
      );
    });

    test('side selection follows physical left/right, not RTL', () {
      expect(sideForX(10, 400, swapped: false), GestureSide.brightness);
      expect(sideForX(390, 400, swapped: false), GestureSide.volume);
      expect(sideForX(10, 400, swapped: true), GestureSide.volume);
      expect(sideForX(390, 400, swapped: true), GestureSide.brightness);
    });

    test('dead zones cover system gesture edges, bottom and notch', () {
      const size = Size(400, 800);
      expect(inDeadZone(const Offset(5, 400), size), isTrue);
      expect(inDeadZone(const Offset(395, 400), size), isTrue);
      expect(inDeadZone(const Offset(200, 790), size), isTrue);
      expect(inDeadZone(const Offset(200, 5), size), isTrue);
      expect(inDeadZone(const Offset(200, 400), size), isFalse);
      expect(
        inDeadZone(const Offset(200, 780), size, immersive: false),
        isTrue,
      );
    });

    test('drag classification uses slop and dominant axis', () {
      expect(classifyDrag(const Offset(5, 5), pointerCount: 1), DragMode.none);
      expect(classifyDrag(const Offset(30, 5), pointerCount: 1), DragMode.seek);
      expect(
        classifyDrag(const Offset(5, 30), pointerCount: 1),
        DragMode.vertical,
      );
      expect(
        classifyDrag(const Offset(30, 5), pointerCount: 2),
        DragMode.pinch,
      );
    });

    test('double tap zones and accumulation', () {
      expect(doubleTapZone(10, 300), DoubleTapZone.left);
      expect(doubleTapZone(150, 300), DoubleTapZone.center);
      expect(doubleTapZone(290, 300), DoubleTapZone.right);
      expect(doubleTapDirection(DoubleTapZone.left), -1);
      expect(doubleTapDirection(DoubleTapZone.right), 1);
      expect(doubleTapDirection(DoubleTapZone.center), 0);

      expect(
        applyDoubleTapSeek(
          current: const Duration(seconds: 100),
          accumulated: const Duration(seconds: 20),
          duration: const Duration(minutes: 50),
          enabled: true,
        ),
        const Duration(seconds: 120),
      );
      expect(
        applyDoubleTapSeek(
          current: const Duration(seconds: 10),
          accumulated: const Duration(seconds: -20),
          duration: const Duration(minutes: 50),
          enabled: true,
        ),
        Duration.zero,
      );
      expect(
        applyDoubleTapSeek(
          current: const Duration(seconds: 10),
          accumulated: const Duration(seconds: 20),
          duration: const Duration(minutes: 50),
          enabled: false,
        ),
        const Duration(seconds: 10),
      );
    });

    test('neighbor, sleep timer and time formatting', () {
      expect(neighborIndex(0, 3, -1), isNull);
      expect(neighborIndex(1, 3, 1), 2);
      expect(neighborIndex(2, 3, 1), isNull);
      final now = DateTime(2026, 1, 1, 12);
      expect(sleepTimerExpired(null, now), isFalse);
      expect(
        sleepTimerExpired(now.add(const Duration(minutes: 1)), now),
        isFalse,
      );
      expect(
        sleepTimerExpired(now.subtract(const Duration(minutes: 1)), now),
        isTrue,
      );
      expect(formatVideoTime(const Duration(seconds: 83)), '01:23');
      expect(
        formatVideoTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(formatDelta(const Duration(seconds: -83)), '-01:23');
      expect(formatDelta(const Duration(seconds: 23)), '+00:23');
    });
  });

  group('preferences and resume store', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('preferences round trip and reset', () async {
      final defaults = await VideoPlayerPreferences.load();
      expect(defaults.seekStepSeconds, 10);
      expect(defaults.swapSides, isFalse);

      final changed = defaults.copyWith(
        swapSides: true,
        seekStepSeconds: 30,
        sensitivity: 'high',
        rememberPosition: false,
      );
      await changed.save();

      final loaded = await VideoPlayerPreferences.load();
      expect(loaded.swapSides, isTrue);
      expect(loaded.seekStep, const Duration(seconds: 30));
      expect(loaded.sensitivity, 'high');
      expect(loaded.rememberPosition, isFalse);

      await loaded.reset();
      final reset = await VideoPlayerPreferences.load();
      expect(reset.swapSides, isFalse);
      expect(reset.seekStepSeconds, 10);
    });

    test('resume positions are keyed stably per URI', () async {
      const uri = 'content://media/external/video/media/42';
      expect(VideoResumeStore.keyFor(uri), VideoResumeStore.keyFor(uri));
      expect(
        VideoResumeStore.keyFor(uri),
        isNot(VideoResumeStore.keyFor('$uri-other')),
      );
      expect(await VideoResumeStore.load(uri), isNull);
      await VideoResumeStore.save(uri, const Duration(minutes: 3));
      expect(await VideoResumeStore.load(uri), const Duration(minutes: 3));
      await VideoResumeStore.clear(uri);
      expect(await VideoResumeStore.load(uri), isNull);
    });
  });

  group('NativeVideoPlayerScreen', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<(_FakeEngine, _FakeControls)> pumpPlayer(WidgetTester tester) async {
      final engine = _FakeEngine();
      final controls = _FakeControls();
      await tester.pumpWidget(
        ChangeNotifierProvider<VideoPlayerProvider>(
          create: (_) => VideoPlayerProvider(
            engineFactory: () => throw UnimplementedError(),
          ),
          child: MaterialApp(
            home: NativeVideoPlayerScreen(
              video: const VideoItem(
                id: 'v1',
                uri: 'content://media/external/video/media/1',
                title: 'اختبار المشغل',
                durationMs: 600000,
              ),
              engineFactory: () => engine,
              controls: controls,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return (engine, controls);
    }

    Future<void> closePlayer(WidgetTester tester) async {
      // Let the double-tap recognizer's short countdown timer expire first.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    }

    testWidgets('opens the engine and shows controls, tap toggles them', (
      tester,
    ) async {
      final (engine, controls) = await pumpPlayer(tester);
      expect(engine.calls, contains('initialize'));
      expect(engine.calls, contains('play'));
      expect(controls.calls, contains('setImmersive:true'));
      expect(find.text('اختبار المشغل'), findsOneWidget);

      await tester.tapAt(
        tester.getCenter(find.byType(NativeVideoPlayerScreen)) +
            const Offset(0, 100),
      );
      // Single tap waits for the double-tap window.
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('اختبار المشغل'), findsNothing);
      await closePlayer(tester);
    });

    testWidgets('lock hides controls and long press unlocks', (tester) async {
      await pumpPlayer(tester);
      await tester.tap(find.byTooltip('قفل الشاشة'));
      await tester.pump();
      expect(find.text('مقفل • انقر مطولاً للفتح'), findsOneWidget);

      await tester.longPress(find.text('مقفل • انقر مطولاً للفتح'));
      await tester.pump();
      expect(find.text('مقفل • انقر مطولاً للفتح'), findsNothing);
      await closePlayer(tester);
    });

    testWidgets('horizontal drag seeks on release', (tester) async {
      final (engine, _) = await pumpPlayer(tester);
      await tester.dragFrom(const Offset(100, 380), const Offset(160, 0));
      await tester.pump();
      expect(engine.lastSeek, isNotNull);
      expect(engine.lastSeek! > Duration.zero, isTrue);
      await closePlayer(tester);
    });

    testWidgets('tapping the seek bar seeks directly to that position', (
      tester,
    ) async {
      final (engine, _) = await pumpPlayer(tester);
      final bar = find.byKey(const Key('video_seek_bar'));
      expect(bar, findsOneWidget);
      final rect = tester.getRect(bar);
      await tester.tapAt(Offset(rect.left + rect.width * 0.75, rect.center.dy));
      await tester.pump(const Duration(milliseconds: 50));
      expect(engine.lastSeek, isNotNull);
      expect(engine.lastSeek!.inSeconds, closeTo(450, 10));
      await closePlayer(tester);
    });

    testWidgets('dragging the seek bar seeks live before finger release', (
      tester,
    ) async {
      final (engine, _) = await pumpPlayer(tester);
      final bar = find.byKey(const Key('video_seek_bar'));
      final rect = tester.getRect(bar);
      final gesture = await tester.startGesture(
        Offset(rect.left + rect.width * 0.25, rect.center.dy),
      );
      await gesture.moveBy(Offset(rect.width * 0.5, 0));
      await tester.pump(const Duration(milliseconds: 50));
      expect(engine.lastSeek, isNotNull);
      expect(engine.lastSeek!.inSeconds, greaterThan(300));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 50));
      await closePlayer(tester);
    });

    testWidgets('buffering during a seek does not show the spinner', (
      tester,
    ) async {
      final (engine, _) = await pumpPlayer(tester);
      final bar = find.byKey(const Key('video_seek_bar'));
      final rect = tester.getRect(bar);
      final gesture = await tester.startGesture(
        Offset(rect.left + rect.width * 0.25, rect.center.dy),
      );
      await gesture.moveBy(Offset(rect.width * 0.5, 0));
      await tester.pump(const Duration(milliseconds: 20));

      // ExoPlayer reports buffering while seeking; the player must jump
      // directly instead of showing the loading spinner.
      engine._buffering = true;
      engine.notifyListeners();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);

      engine._buffering = false;
      engine.notifyListeners();
      await tester.pump();
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 50));

      // A genuine stall after the seek still shows the spinner.
      engine._buffering = true;
      engine.notifyListeners();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      engine._buffering = false;
      engine.notifyListeners();
      await tester.pump();
      await closePlayer(tester);
    });

    testWidgets('vertical drag on the left changes brightness', (tester) async {
      final (_, controls) = await pumpPlayer(tester);
      await tester.dragFrom(const Offset(60, 400), const Offset(0, -200));
      await tester.pump();
      expect(
        controls.calls.any((call) => call.startsWith('setBrightness')),
        isTrue,
      );
      expect(
        controls.calls.any((call) => call.startsWith('setVolume')),
        isFalse,
      );
      await closePlayer(tester);
    });

    testWidgets('dispose restores brightness, screen-on and system bars', (
      tester,
    ) async {
      final (_, controls) = await pumpPlayer(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(controls.calls, contains('resetBrightness'));
      expect(controls.calls, contains('setKeepScreenOn:false'));
      expect(controls.calls, contains('setImmersive:false'));
    });

    testWidgets('completed playback shows the ended overlay', (tester) async {
      final (engine, _) = await pumpPlayer(tester);
      engine._completed = true;
      engine.notifyListeners();
      await tester.pump();
      expect(find.text('انتهى الفيديو'), findsOneWidget);
      expect(find.text('إعادة التشغيل'), findsOneWidget);
      await closePlayer(tester);
    });
  });
}

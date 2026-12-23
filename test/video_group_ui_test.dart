import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/features/video/models/video_item.dart';
import 'package:voxa/features/video/providers/video_library_provider.dart';
import 'package:voxa/features/video/providers/video_organization_provider.dart';
import 'package:voxa/features/video/screens/native_video_player_screen.dart';
import 'package:voxa/features/video/screens/video_group_screen.dart';
import 'package:voxa/features/video/screens/video_library_screen.dart';
import 'package:voxa/features/video/services/video_controls_bridge.dart';
import 'package:voxa/features/video/services/video_delete_service.dart';
import 'package:voxa/features/video/services/video_library_service.dart';
import 'package:voxa/features/video/services/video_organization_service.dart';
import 'package:voxa/features/video/services/video_player_engine.dart';
import 'package:voxa/features/video/services/video_player_preferences.dart';
import 'package:voxa/features/video/services/video_thumbnail_service.dart';

class _FakeVideoSource implements VideoLibrarySource {
  List<VideoItem> videos;
  _FakeVideoSource(this.videos);

  @override
  Future<VideoPermissionState> ensurePermission() async =>
      VideoPermissionState.granted;

  @override
  Future<List<VideoItem>> queryVideos() async => videos;

  @override
  Future<bool> openSettings() async => true;
}

class _FakeDeleteService implements VideoDeleteService {
  final List<List<String>> calls = [];
  VideoDeleteOutcome nextOutcome = const VideoDeleteOutcome(
    status: VideoDeleteStatus.deleted,
  );

  @override
  Future<VideoDeleteOutcome> deleteVideos(List<String> contentUris) async {
    calls.add(List.of(contentUris));
    return VideoDeleteOutcome(
      status: nextOutcome.status,
      deleted: contentUris.length,
      failed: 0,
      path: 'request',
    );
  }
}

class _FakePlayerEngine extends VideoPlayerEngine {
  bool _initialized = false;
  bool _playing = false;
  bool _completed = false;
  String? lastUri;
  Duration? lastStart;
  final List<String> initializedUris = [];

  void completeVideo() {
    _completed = true;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> initialize(String uri, {Duration start = Duration.zero}) async {
    lastUri = uri;
    lastStart = start;
    initializedUris.add(uri);
    _initialized = true;
    _completed = false;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> seekTo(Duration position) async {}

  @override
  Future<void> setSpeed(double speed) async {}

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
  bool get isBuffering => false;

  @override
  bool get isCompleted => _completed;

  @override
  Duration get position => Duration.zero;

  @override
  Duration get duration => const Duration(minutes: 10);

  @override
  List<Duration> get bufferedEnds => const [];

  @override
  String? get error => null;

  @override
  Size get videoSize => const Size(1280, 720);
}

class _FakeControls implements VideoControls {
  final _ctrl = StreamController<double>.broadcast();

  @override
  Future<double> getBrightness() async => 0.5;

  @override
  Future<void> setBrightness(double value) async {}

  @override
  Future<void> resetBrightness() async {}

  @override
  Future<double> getVolume() async => 0.5;

  @override
  Future<void> setVolume(double value) async {}

  @override
  Stream<double> get volumeChanges => _ctrl.stream;

  @override
  Future<void> setKeepScreenOn(bool enabled) async {}

  @override
  Future<void> setImmersive(bool enabled) async {}
}

VideoItem _video(
  String id,
  String title, {
  String? fileName,
  int sizeBytes = 5 * 1024 * 1024,
  int durationMs = 600000,
  int dateAdded = 100,
  int? width = 1280,
  int? height = 720,
}) {
  return VideoItem(
    id: id,
    uri: 'content://media/external/video/media/$id',
    title: title,
    displayName: fileName ?? '$title.mp4',
    fileName: fileName ?? '$title.mp4',
    sizeBytes: sizeBytes,
    durationMs: durationMs,
    dateAdded: dateAdded,
    width: width,
    height: height,
  );
}

Future<
  ({
    StorageService storage,
    VideoLibraryProvider library,
    VideoOrganizationProvider org,
    _FakeVideoSource source,
    _FakeDeleteService deleter,
  })
>
_setup(
  List<VideoItem> videos, {
  Map<String, Object> initialPrefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  final storage = StorageService();
  await storage.init();
  final source = _FakeVideoSource(videos);
  final library = VideoLibraryProvider(
    storage,
    source,
    VideoThumbnailService(loader: (_, _) async => null),
  );
  final org = VideoOrganizationProvider(
    storage,
    runner: (items, overrides) async =>
        const VideoOrganizationService().organize(items, overrides),
  );
  final deleter = _FakeDeleteService();
  return (
    storage: storage,
    library: library,
    org: org,
    source: source,
    deleter: deleter,
  );
}

Widget _wrapLibrary(
  VideoLibraryProvider library,
  VideoOrganizationProvider org,
  VideoDeleteService deleter,
) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<VideoLibraryProvider>.value(value: library),
      ChangeNotifierProvider<VideoOrganizationProvider>.value(value: org),
    ],
    child: MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: VideoLibraryScreen(deleteService: deleter)),
      ),
    ),
  );
}

void main() {
  testWidgets('group cards render counts, progress, and open sorted episodes', (
    tester,
  ) async {
    final videos = [
      _video('e3', 'Breaking Bad S01E03', dateAdded: 30),
      _video('e1', 'Breaking Bad S01E01', dateAdded: 10),
      _video('e2', 'Breaking Bad S01E02', dateAdded: 20),
      _video('solo', 'Random Clip', dateAdded: 40),
    ];
    final setup = await _setup(videos);
    await setup.org.markWatched(videos[1].uri); // e1 watched

    await tester.pumpWidget(
      _wrapLibrary(setup.library, setup.org, setup.deleter),
    );
    await tester.pumpAndSettle();

    expect(find.text('المجموعات'), findsOneWidget);
    expect(find.text('Breaking Bad'), findsOneWidget);
    expect(find.textContaining('3 حلقات • موسم واحد'), findsOneWidget);
    expect(find.text('شاهدت 1 من 3'), findsOneWidget);
    expect(find.text('غير مصنّفة'), findsOneWidget);
    expect(find.text('Random Clip'), findsOneWidget);

    await tester.tap(find.text('Breaking Bad'));
    await tester.pumpAndSettle();

    expect(find.byType(VideoGroupScreen), findsOneWidget);
    expect(find.text('متابعة المشاهدة'), findsOneWidget);
    expect(find.text('الموسم 1 (3)'), findsOneWidget);

    // Episodes appear in order: الحلقة 1, الحلقة 2, الحلقة 3.
    final ep1 = tester.getTopLeft(find.text('الحلقة 1')).dy;
    final ep2 = tester.getTopLeft(find.text('الحلقة 2')).dy;
    final ep3 = tester.getTopLeft(find.text('الحلقة 3')).dy;
    expect(ep1 < ep2 && ep2 < ep3, isTrue);

    setup.library.dispose();
    setup.org.dispose();
  });

  testWidgets('auto-group toggle OFF shows flat list and persists', (
    tester,
  ) async {
    final videos = [
      _video('e1', 'Breaking Bad S01E01'),
      _video('e2', 'Breaking Bad S01E02'),
    ];
    final setup = await _setup(videos);

    await tester.pumpWidget(
      _wrapLibrary(setup.library, setup.org, setup.deleter),
    );
    await tester.pumpAndSettle();

    expect(find.text('المجموعات'), findsOneWidget);
    await tester.tap(find.text('تجميع تلقائي'));
    await tester.pumpAndSettle();

    expect(setup.storage.getVideoAutoGroupEnabled(), isFalse);
    expect(find.text('المجموعات'), findsNothing);
    expect(find.text('Breaking Bad S01E01'), findsOneWidget);
    expect(find.text('Breaking Bad S01E02'), findsOneWidget);

    setup.library.dispose();
    setup.org.dispose();
  });

  testWidgets('search matches Arabic spelling variants and Arabic digits', (
    tester,
  ) async {
    final videos = [
      _video('a1', 'الإمبراطورية الحلقة ١'),
      _video('a2', 'الإمبراطورية الحلقة ٢'),
      _video('other', 'طبخ سريع في البيت'),
    ];
    final setup = await _setup(videos);

    await tester.pumpWidget(
      _wrapLibrary(setup.library, setup.org, setup.deleter),
    );
    await tester.pumpAndSettle();

    // Normalized search without hamza or taa marbuta finds the Arabic group.
    await tester.enterText(find.byType(TextField), 'الامبراطوريه');
    await tester.pumpAndSettle();
    expect(find.text('الإمبراطورية'), findsOneWidget);
    expect(find.text('طبخ سريع في البيت'), findsNothing);

    // Clear and search with ASCII digit for episode 2.
    await tester.enterText(find.byType(TextField), 'الحلقه 2');
    await tester.pumpAndSettle();
    expect(find.text('الإمبراطورية'), findsOneWidget);

    setup.library.dispose();
    setup.org.dispose();
  });

  testWidgets(
    'delete group confirmation shows count/size and calls bulk delete ONCE',
    (tester) async {
      final videos = [
        _video('e1', 'Dark S01E01', sizeBytes: 10 * 1024 * 1024),
        _video('e2', 'Dark S01E02', sizeBytes: 20 * 1024 * 1024),
      ];
      final setup = await _setup(videos);

      await tester.pumpWidget(
        _wrapLibrary(setup.library, setup.org, setup.deleter),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('خيارات المجموعة'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف المجموعة'));
      await tester.pumpAndSettle();

      expect(find.text('حذف المجموعة نهائيًا؟'), findsOneWidget);
      expect(find.textContaining('عدد الفيديوهات: 2'), findsOneWidget);
      expect(find.textContaining('الحجم الإجمالي: 30.0 م.ب'), findsOneWidget);

      setup.source.videos = [];
      await tester.tap(find.text('حذف الكل'));
      await tester.pumpAndSettle();

      expect(setup.deleter.calls, hasLength(1));
      expect(setup.deleter.calls.single.toSet(), {
        videos[0].uri,
        videos[1].uri,
      });

      setup.library.dispose();
      setup.org.dispose();
    },
  );

  test('overrides (rename, move, remove) persist across restarts', () async {
    final videos = [
      _video('1', 'Show A S01E01'),
      _video('2', 'Show A S01E02'),
      _video('3', 'Standalone'),
    ];
    final setup = await _setup(videos);
    await setup.org.syncVideos(videos);
    await setup.org.renameGroup('group:show a', 'عرض مميز');
    await setup.org.moveVideoToGroup('3', 'Show A');
    await setup.org.removeVideoFromGroup('2');
    await setup.org.recomputeNow(videos);

    final g = setup.org.groupingResult.groups.single;
    expect(g.displayName, 'عرض مميز');
    expect(g.orderedVideos.map((v) => v.id).toSet(), {'1', '3'});
    expect(setup.org.groupingResult.ungrouped.map((v) => v.id), ['2']);

    // Recreate provider from same storage to verify persistence.
    final restored = VideoOrganizationProvider(
      setup.storage,
      runner: (items, overrides) async =>
          const VideoOrganizationService().organize(items, overrides),
    );
    await restored.recomputeNow(videos);
    expect(restored.groupingResult.groups.single.displayName, 'عرض مميز');
    expect(restored.groupingResult.ungrouped.map((v) => v.id), ['2']);

    setup.library.dispose();
    setup.org.dispose();
    restored.dispose();
  });

  testWidgets(
    'player shows prev/next controls and auto-play countdown on completion',
    (tester) async {
      final playlist = [
        _video('ep1', 'Show S01E01'),
        _video('ep2', 'Show S01E02'),
      ];
      SharedPreferences.setMockInitialValues({
        VideoPlayerPreferences.autoPlayNextKey: true,
      });
      final storage = StorageService();
      await storage.init();
      final org = VideoOrganizationProvider(storage);
      final engines = <_FakePlayerEngine>[];

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<VideoOrganizationProvider>.value(value: org),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: NativeVideoPlayerScreen(
                video: playlist[0],
                playlist: playlist,
                initialIndex: 0,
                engineFactory: () {
                  final e = _FakePlayerEngine();
                  engines.add(e);
                  return e;
                },
                controls: _FakeControls(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byTooltip('الحلقة السابقة'), findsOneWidget);
      expect(find.byTooltip('الحلقة التالية'), findsOneWidget);

      // Complete ep1 -> countdown card appears and episode is marked watched.
      engines.first.completeVideo();
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('الحلقة التالية خلال'), findsOneWidget);
      expect(find.text('إلغاء'), findsOneWidget);
      expect(org.watchedUris, contains(playlist[0].uri));

      // Tap "تشغيل الآن" switches immediately to ep2.
      await tester.tap(find.text('تشغيل الآن'));
      await tester.pump();
      await tester.pump();
      expect(engines.last.lastUri, playlist[1].uri);

      org.dispose();
    },
  );
}

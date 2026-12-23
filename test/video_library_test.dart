import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/features/video/models/video_classification.dart';
import 'package:voxa/features/video/models/video_item.dart';
import 'package:voxa/features/video/providers/video_library_provider.dart';
import 'package:voxa/features/video/providers/video_organization_provider.dart';
import 'package:voxa/features/video/screens/video_library_screen.dart';
import 'package:voxa/features/video/services/video_library_service.dart';
import 'package:voxa/features/video/services/video_organization_service.dart';
import 'package:voxa/features/video/services/video_thumbnail_service.dart';
import 'package:voxa/features/video/utils/video_sorting.dart';

class _FakeVideoSource implements VideoLibrarySource {
  VideoPermissionState permission = VideoPermissionState.granted;
  List<VideoItem> videos = const [];
  Object? error;
  int queries = 0;
  bool settingsOpened = false;

  @override
  Future<VideoPermissionState> ensurePermission() async => permission;

  @override
  Future<List<VideoItem>> queryVideos() async {
    queries++;
    final failure = error;
    if (failure != null) throw failure;
    return videos;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened = true;
    return true;
  }
}

VideoItem _video(
  String id, {
  String? title,
  String? fileName,
  String? folder,
  int? durationMs,
  int? sizeBytes,
  int? width,
  int? height,
  int? dateAdded,
  String? relativePath,
}) {
  return VideoItem(
    id: id,
    uri: id,
    displayName: fileName ?? 'video_$id.mp4',
    title: title ?? 'فيديو $id',
    fileName: fileName ?? 'video_$id.mp4',
    folderName: folder,
    relativePath: relativePath,
    durationMs: durationMs,
    sizeBytes: sizeBytes,
    width: width,
    height: height,
    dateAdded: dateAdded,
    dateModified: dateAdded,
  );
}

Future<
  ({
    VideoLibraryProvider provider,
    _FakeVideoSource source,
    StorageService storage,
    VideoOrganizationProvider organization,
  })
>
_setup({
  List<VideoItem> videos = const [],
  VideoPermissionState permission = VideoPermissionState.granted,
}) async {
  SharedPreferences.setMockInitialValues({});
  final storage = StorageService();
  await storage.init();
  final source = _FakeVideoSource()
    ..videos = videos
    ..permission = permission;
  final provider = VideoLibraryProvider(
    storage,
    source,
    VideoThumbnailService(loader: (_, _) async => null),
  );
  addTearDown(provider.dispose);
  final organization = VideoOrganizationProvider(
    storage,
    runner: (videos, overrides) async =>
        const VideoOrganizationService().organize(videos, overrides),
  );
  addTearDown(organization.dispose);
  return (
    provider: provider,
    source: source,
    storage: storage,
    organization: organization,
  );
}

Future<void> _pumpSetup(
  WidgetTester tester,
  ({
    VideoLibraryProvider provider,
    _FakeVideoSource source,
    StorageService storage,
    VideoOrganizationProvider organization,
  })
  setup, {
  Size? size,
  double textScale = 1.0,
  ThemeData? theme,
}) {
  return _pumpScreen(
    tester,
    setup.provider,
    setup.organization,
    size: size,
    textScale: textScale,
    theme: theme,
  );
}

Future<void> _pumpScreen(
  WidgetTester tester,
  VideoLibraryProvider provider,
  VideoOrganizationProvider organization, {
  Size? size,
  double textScale = 1.0,
  ThemeData? theme,
}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<VideoLibraryProvider>.value(value: provider),
        ChangeNotifierProvider<VideoOrganizationProvider>.value(
          value: organization,
        ),
      ],
      child: MaterialApp(
        theme: theme,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: VideoLibraryScreen(key: ObjectKey(provider))),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('VideoItem model', () {
    test('round-trips all fields', () {
      const item = VideoItem(
        id: 'content://video/1',
        uri: 'content://video/1',
        displayName: 'movie.mp4',
        title: 'فيلم',
        fileName: 'movie.mp4',
        path: '/storage/movie.mp4',
        relativePath: 'Movies/',
        mimeType: 'video/mp4',
        durationMs: 120000,
        sizeBytes: 4096,
        width: 1920,
        height: 1080,
        dateAdded: 100,
        dateModified: 200,
        dateTaken: 150,
        folderName: 'Movies',
        isFavorite: true,
        lastPlayedAt: 300,
        playbackPositionMs: 5000,
      );
      final restored = VideoItem.fromMap(item.toMap());
      expect(restored.id, item.id);
      expect(restored.durationMs, 120000);
      expect(restored.width, 1920);
      expect(restored.folderName, 'Movies');
      expect(restored.isFavorite, isTrue);
      expect(restored.playbackPositionMs, 5000);
    });

    test('missing optional fields become safe defaults', () {
      final item = VideoItem.fromMap({'id': 'v1', 'uri': 'content://v1'});
      expect(item.durationMs, isNull);
      expect(item.width, isNull);
      expect(item.folderName, isNull);
      expect(item.isFavorite, isFalse);
      expect(item.effectiveTitle, 'فيديو');
    });

    test('invalid metadata is discarded instead of trusted', () {
      final item = VideoItem.fromMap({
        'id': 'v1',
        'uri': 'content://v1',
        'durationMs': -5,
        'sizeBytes': 'not-a-number',
        'width': 0,
        'height': -1,
        'dateAdded': 0,
      });
      expect(item.durationMs, isNull);
      expect(item.sizeBytes, isNull);
      expect(item.width, isNull);
      expect(item.height, isNull);
      expect(item.dateAdded, isNull);
    });

    test('equality is based on stable media identity', () {
      final a = _video('id1', dateAdded: 10);
      final b = _video('id1', dateAdded: 10);
      final c = _video('id2', dateAdded: 10);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);
      expect(a.withFavorite(true) == a, isFalse);
    });
  });

  group('Video sorting and formatting', () {
    test('formats durations safely', () {
      expect(formatVideoDuration(null), '--:--');
      expect(formatVideoDuration(65000), '01:05');
      expect(formatVideoDuration(3723000), '1:02:03');
    });

    test('formats sizes safely', () {
      expect(formatVideoSize(null), '');
      expect(formatVideoSize(512), '512 بايت');
      expect(formatVideoSize(2048), '2.0 ك.ب');
      expect(formatVideoSize(5 * 1024 * 1024), '5.0 م.ب');
    });

    test('sorts with null values last and stable tie-breakers', () {
      final items = [
        _video('a', title: 'Beta', durationMs: 10),
        _video('b', title: 'Alpha', durationMs: null),
        _video('c', title: 'Alpha', durationMs: 30),
      ];
      final byName = sortVideos(items, VideoSortMode.nameAsc);
      expect(byName.map((v) => v.id), ['b', 'c', 'a']);
      final byDuration = sortVideos(items, VideoSortMode.durationDesc);
      expect(byDuration.map((v) => v.id), ['c', 'a', 'b']);
    });
  });

  group('VideoLibraryProvider', () {
    test('loads, deduplicates, and overlays favorites', () async {
      final setup = await _setup(
        videos: [
          _video('id1', title: 'Alpha', dateAdded: 20),
          _video('id1', title: 'Alpha duplicate', dateAdded: 20),
          _video('id2', title: 'Beta', dateAdded: 10),
        ],
      );
      await setup.storage.setVideoFavoriteIds({'id2'});
      final provider = VideoLibraryProvider(
        setup.storage,
        setup.source,
        VideoThumbnailService(loader: (_, _) async => null),
      );
      addTearDown(provider.dispose);

      await provider.load();

      expect(provider.status, VideoLibraryStatus.ready);
      expect(provider.totalCount, 2);
      expect(provider.videos.map((v) => v.id), ['id1', 'id2']);
      expect(provider.videos.last.isFavorite, isTrue);
    });

    test('empty library is a ready state', () async {
      final setup = await _setup();
      await setup.provider.load();
      expect(setup.provider.status, VideoLibraryStatus.ready);
      expect(setup.provider.totalCount, 0);
    });

    test('permission denial does not query MediaStore', () async {
      final setup = await _setup(permission: VideoPermissionState.denied);
      await setup.provider.load();
      expect(setup.provider.status, VideoLibraryStatus.permissionDenied);
      expect(setup.source.queries, 0);
    });

    test('permanent denial is surfaced separately', () async {
      final setup = await _setup(
        permission: VideoPermissionState.permanentlyDenied,
      );
      await setup.provider.load();
      expect(
        setup.provider.status,
        VideoLibraryStatus.permissionPermanentlyDenied,
      );
    });

    test('service failure becomes a retryable error state', () async {
      final setup = await _setup();
      setup.source.error = const VideoLibraryException('فشل الاختبار');
      await setup.provider.load();
      expect(setup.provider.status, VideoLibraryStatus.error);
      expect(setup.provider.errorMessage, 'فشل الاختبار');
    });

    test('refresh re-queries the library', () async {
      final setup = await _setup(videos: [_video('id1')]);
      await setup.provider.load();
      expect(setup.source.queries, 1);
      await setup.provider.refresh();
      expect(setup.source.queries, 2);
    });

    test('search matches title, filename, and folder', () async {
      final setup = await _setup(
        videos: [
          _video('id1', title: 'رحلة', fileName: 'trip.mp4', folder: 'Camera'),
          _video(
            'id2',
            title: 'حفلة',
            fileName: 'party.mp4',
            folder: 'WhatsApp',
          ),
        ],
      );
      await setup.provider.load();

      setup.provider.setQuery('رحلة');
      expect(setup.provider.videos.single.id, 'id1');
      setup.provider.setQuery('party');
      expect(setup.provider.videos.single.id, 'id2');
      setup.provider.setQuery('whatsapp');
      expect(setup.provider.videos.single.id, 'id2');
      setup.provider.setQuery('');
      expect(setup.provider.videos, hasLength(2));
    });

    test('sort and view preferences persist', () async {
      final setup = await _setup(videos: [_video('id1')]);
      await setup.provider.load();

      setup.provider.setSortMode(VideoSortMode.durationDesc);
      setup.provider.setViewMode(VideoViewMode.list);
      await Future<void>.delayed(Duration.zero);

      expect(setup.storage.getVideoSortMode(), 'duration');
      expect(setup.storage.getVideoViewMode(), 'list');
    });

    test('favorites persist and stale ids are pruned', () async {
      final setup = await _setup(videos: [_video('id1')]);
      await setup.storage.setVideoFavoriteIds({'id1', 'stale'});
      final provider = VideoLibraryProvider(
        setup.storage,
        setup.source,
        VideoThumbnailService(loader: (_, _) async => null),
      );
      addTearDown(provider.dispose);

      await provider.load();
      expect(setup.storage.getVideoFavoriteIds(), {'id1'});

      await provider.toggleFavorite(provider.videos.single);
      expect(setup.storage.getVideoFavoriteIds(), isEmpty);
    });
  });

  group('Video Library UI', () {
    testWidgets('empty state explains and offers a scan action', (
      tester,
    ) async {
      final setup = await _setup();
      await _pumpSetup(tester, setup);

      expect(find.text('لا توجد فيديوهات بعد'), findsOneWidget);
      expect(
        find.textContaining('ستظهر هنا الفيديوهات الموجودة على جهازك'),
        findsOneWidget,
      );
      expect(find.text('فحص الفيديوهات'), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byType(VideoLibraryScreen))),
        TextDirection.rtl,
      );
    });

    testWidgets('permission state offers access and settings actions', (
      tester,
    ) async {
      final denied = await _setup(permission: VideoPermissionState.denied);
      await _pumpSetup(tester, denied);
      expect(find.text('يلزم الوصول إلى الفيديوهات'), findsOneWidget);
      expect(find.text('السماح بالوصول'), findsOneWidget);

      final permanent = await _setup(
        permission: VideoPermissionState.permanentlyDenied,
      );
      await _pumpSetup(tester, permanent);
      expect(find.text('فتح الإعدادات'), findsOneWidget);
      await tester.tap(find.text('فتح الإعدادات'));
      await tester.pump();
      expect(permanent.source.settingsOpened, isTrue);
    });

    testWidgets('grid shows metadata and toggles favorites', (tester) async {
      final setup = await _setup(
        videos: [
          _video(
            'id1',
            title: 'فيديو طويل',
            durationMs: 125000,
            sizeBytes: 2 * 1024 * 1024,
            width: 1920,
            height: 1080,
          ),
        ],
      );
      await _pumpSetup(tester, setup);

      expect(find.text('فيديو طويل'), findsOneWidget);
      expect(find.text('02:05'), findsOneWidget);
      // Resolution sits over the thumbnail, not under the title.
      expect(find.text('1080p'), findsOneWidget);

      await tester.tap(find.byTooltip('خيارات الفيديو'));
      await tester.pumpAndSettle();
      expect(find.text('تفاصيل الفيديو'), findsOneWidget);
      expect(find.text('إضافة إلى المفضلة'), findsOneWidget);

      await tester.tap(find.text('إضافة إلى المفضلة'));
      await tester.pumpAndSettle();
      expect(setup.storage.getVideoFavoriteIds(), {'id1'});

      await tester.tap(find.byTooltip('خيارات الفيديو'));
      await tester.pumpAndSettle();
      expect(find.text('إزالة من المفضلة'), findsOneWidget);
    });

    testWidgets('details menu opens a sheet with real metadata', (
      tester,
    ) async {
      final setup = await _setup(
        videos: [
          _video(
            'id1',
            title: 'فيلم الاختبار',
            fileName: 'movie.mp4',
            folder: 'Movies',
            durationMs: 125000,
            sizeBytes: 2 * 1024 * 1024,
            width: 1920,
            height: 1080,
            dateAdded: 1700000000,
          ),
        ],
      );
      await _pumpSetup(tester, setup);

      await tester.tap(find.byTooltip('خيارات الفيديو'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تفاصيل الفيديو'));
      await tester.pumpAndSettle();

      expect(find.text('movie.mp4'), findsOneWidget);
      expect(find.text('Movies'), findsOneWidget);
      expect(find.text('1920x1080'), findsOneWidget);
      expect(find.text('2.0 م.ب'), findsOneWidget);
      expect(find.textContaining('2023/'), findsOneWidget);
    });

    testWidgets('list mode renders rows and search empty state', (
      tester,
    ) async {
      final setup = await _setup(
        videos: [
          _video('id1', title: 'Alpha'),
          _video('id2', title: 'Beta'),
        ],
      );
      await _pumpSetup(tester, setup);

      await tester.tap(find.byTooltip('عرض قائمة'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.view_list_rounded), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'لا يوجد');
      await tester.pumpAndSettle();
      expect(find.text('لا توجد نتائج مطابقة للبحث.'), findsOneWidget);
    });

    testWidgets('grid tolerates a large system font scale', (tester) async {
      final setup = await _setup(
        videos: [
          _video(
            'id1',
            title: 'عنوان فيديو طويل جدًا لاختبار التكبير',
            durationMs: 125000,
            sizeBytes: 2 * 1024 * 1024,
            width: 1920,
            height: 1080,
          ),
        ],
      );
      await _pumpSetup(
        tester,
        setup,
        size: const Size(360, 640),
        textScale: 1.6,
      );
      expect(tester.takeException(), isNull);
    });

    // Round 19 intentionally replaced the classification section tabs
    // ("الأفلام (n)" / "المسلسلات (n)" / "غير مصنف (n)") with the unified
    // grouped library ("المجموعات" + "غير مصنّفة") and a contextual search
    // field. This keeps the original intent: real counts are shown and the
    // library can be filtered across series and unclassified videos.
    testWidgets(
      'grouped view shows real counts and filters series and unclassified',
      (tester) async {
        final setup = await _setup(
          videos: [
            _video(
              's1',
              title: 'Breaking Bad S01E01',
              fileName: 'Breaking.Bad.S01E01.mkv',
              width: 1920,
              height: 1080,
              dateAdded: 10,
            ),
            _video(
              's2',
              title: 'Breaking Bad S02E01',
              fileName: 'Breaking.Bad.S02E01.mkv',
              width: 1280,
              height: 720,
              dateAdded: 9,
            ),
            _video(
              'm1',
              title: 'Inception',
              fileName: 'Inception.2010.mp4',
              folder: 'Movies',
              relativePath: 'Movies/',
              dateAdded: 8,
            ),
            _video(
              'u1',
              title: 'Clip',
              fileName: 'clip.mp4',
              folder: 'Camera',
              relativePath: 'DCIM/Camera/',
              dateAdded: 7,
            ),
          ],
        );
        await _pumpSetup(tester, setup, size: const Size(800, 1200));

        // The header shows the real total count of all four videos.
        expect(
          find.text('مكتبتك المرئية في مكان واحد • 4 فيديو'),
          findsOneWidget,
        );
        // The series is grouped; the remaining videos are listed as ungrouped.
        expect(find.text('المجموعات'), findsOneWidget);
        expect(find.text('Breaking Bad'), findsOneWidget);
        expect(find.text('غير مصنّفة'), findsOneWidget);
        expect(find.text('Inception'), findsOneWidget);
        expect(find.text('Clip'), findsOneWidget);

        // Contextual search filters series and ungrouped videos alike.
        // Partial terms keep the typed query distinct from the item titles.
        await tester.enterText(find.byType(TextField), 'Incep');
        await tester.pumpAndSettle();
        expect(find.text('Inception'), findsOneWidget);
        expect(find.text('Breaking Bad'), findsNothing);
        expect(find.text('Clip'), findsNothing);

        await tester.enterText(find.byType(TextField), 'Breaking');
        await tester.pumpAndSettle();
        expect(find.text('Breaking Bad'), findsOneWidget);
        expect(find.text('Inception'), findsNothing);

        await tester.enterText(find.byType(TextField), 'Cli');
        await tester.pumpAndSettle();
        expect(find.text('Clip'), findsOneWidget);
        expect(find.text('Breaking Bad'), findsNothing);
      },
    );

    // Round 19's group detail screen (VideoGroupScreen) shows every season as
    // a collapsible section instead of the old sections tabs + VideoSeriesScreen.
    // Explicit titles are required because the grouping engine prefers a
    // non-generic title over the file name.
    testWidgets('series detail switches seasons and collapses them', (
      tester,
    ) async {
      final setup = await _setup(
        videos: [
          _video(
            's1',
            title: 'Breaking Bad S01E01',
            fileName: 'Breaking.Bad.S01E01.mkv',
            width: 1920,
            height: 1080,
            dateAdded: 10,
          ),
          _video(
            's2',
            title: 'Breaking Bad S02E01',
            fileName: 'Breaking.Bad.S02E01.mkv',
            width: 1280,
            height: 720,
            dateAdded: 9,
          ),
        ],
      );
      await _pumpSetup(tester, setup, size: const Size(800, 1400));

      expect(find.text('المجموعات'), findsOneWidget);
      await tester.tap(find.text('Breaking Bad'));
      await tester.pumpAndSettle();

      // Group header counts: 2 episodes across 2 seasons.
      expect(find.textContaining('2 حلقات • 2 مواسم'), findsOneWidget);
      // Both seasons are listed with their own episode counts.
      expect(find.text('الموسم 1 (1)'), findsOneWidget);
      expect(find.text('الموسم 2 (1)'), findsOneWidget);
      expect(find.textContaining('1920x1080'), findsOneWidget);
      expect(find.textContaining('1280x720'), findsOneWidget);

      // Collapsing season 1 hides its episode while season 2 stays visible.
      await tester.tap(find.text('الموسم 1 (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1920x1080'), findsNothing);
      expect(find.textContaining('1280x720'), findsOneWidget);

      // Expanding it again brings the 1080p episode back.
      await tester.tap(find.text('الموسم 1 (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1920x1080'), findsOneWidget);
    });

    // Round 19's grouped library shows raw video items, so the classification
    // override is verified through the provider, persisted storage, and the
    // editor's own fields instead of the removed "الأفلام (n)" section tab.
    testWidgets('manual editor classifies as movie and resets to automatic', (
      tester,
    ) async {
      final setup = await _setup(
        videos: [_video('u1', title: 'Clip', fileName: 'clip.mp4')],
      );
      await _pumpSetup(tester, setup);

      await tester.tap(find.byTooltip('خيارات الفيديو'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تنظيم الفيديو'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('فيلم'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('video-editor-title')),
        'فيلمي الجديد',
      );
      await tester.enterText(
        find.byKey(const Key('video-editor-year')),
        '2020',
      );
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      // The manual movie classification is applied and persisted.
      final saved = setup.organization.overrideFor('u1');
      expect(saved, isNotNull);
      expect(saved!.type, VideoClassificationType.movie);
      expect(saved.title, 'فيلمي الجديد');
      expect(saved.releaseYear, 2020);
      expect(
        setup.organization.result.classificationFor('u1')?.type,
        VideoClassificationType.movie,
      );
      expect(
        setup.storage.getVideoOrganizationJson(),
        contains('فيلمي الجديد'),
      );

      // Re-opening the editor restores the saved manual values.
      await tester.tap(find.byTooltip('خيارات الفيديو'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تنظيم الفيديو'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('video-editor-title')))
            .controller!
            .text,
        'فيلمي الجديد',
      );
      expect(find.text('إعادة تعيين'), findsOneWidget);

      // Reset clears the override and returns to automatic classification.
      await tester.tap(find.text('إعادة تعيين'));
      await tester.pumpAndSettle();

      expect(setup.organization.overrideFor('u1'), isNull);
      expect(
        setup.storage.getVideoOrganizationJson(),
        isNot(contains('فيلمي الجديد')),
      );
      final automatic = setup.organization.result.classificationFor('u1');
      expect(automatic, isNotNull);
      expect(automatic!.type, VideoClassificationType.unclassified);
      expect(automatic.source, VideoClassificationSource.automatic);

      // The editor no longer offers a reset once the override is gone.
      await tester.tap(find.byTooltip('خيارات الفيديو'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تنظيم الفيديو'));
      await tester.pumpAndSettle();
      expect(find.text('إعادة تعيين'), findsNothing);
    });

    // Round 19's unified library has no empty "الأفلام"/"المسلسلات" tabs; the
    // equivalent intent is kept by checking each explicit empty state:
    // an empty library, a library with no groups, and an empty search result.
    testWidgets('empty library, group list, and search results are explicit', (
      tester,
    ) async {
      final empty = await _setup(videos: []);
      await _pumpSetup(tester, empty);
      expect(find.text('لا توجد فيديوهات بعد'), findsOneWidget);
      expect(find.text('فحص الفيديوهات'), findsOneWidget);

      final single = await _setup(
        videos: [_video('u1', title: 'Clip', fileName: 'clip.mp4')],
      );
      await _pumpSetup(tester, single);
      expect(find.text('المجموعات'), findsNothing);
      expect(find.text('Clip'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'لا يوجد');
      await tester.pumpAndSettle();
      expect(find.text('لا توجد نتائج مطابقة للبحث.'), findsOneWidget);
    });

    testWidgets('dark theme renders the library consistently', (tester) async {
      final setup = await _setup(videos: [_video('u1')]);
      await _pumpSetup(tester, setup, theme: ThemeData.dark());
      expect(tester.takeException(), isNull);
      expect(find.text('الفيديو'), findsOneWidget);
    });

    testWidgets('small screens render without overflow', (tester) async {
      final setup = await _setup(
        videos: [
          for (var i = 0; i < 6; i++)
            _video('id$i', title: 'عنوان طويل جدًا للفيديو $i', dateAdded: i),
        ],
      );
      await _pumpSetup(tester, setup, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      expect(find.text('الفيديو'), findsOneWidget);
    });
  });
}

import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/app/app.dart';
import 'package:voxa/core/services/music_scanner_service.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/features/library/screens/duplicate_tracks_screen.dart';
import 'package:voxa/features/library/screens/folder_management_screen.dart';
import 'package:voxa/features/library/screens/library_screen.dart';
import 'package:voxa/providers/library_provider.dart';
import 'package:voxa/providers/player_provider.dart';
import 'package:voxa/providers/playlists_provider.dart';
import 'package:voxa/providers/settings_provider.dart';

class _FakeScanner extends MusicScannerService {
  List<Track> tracks = [];
  int scans = 0;

  @override
  Future<PermissionState> ensurePermission() async => PermissionState.granted;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<List<Track>> scan() async {
    scans++;
    return List<Track>.of(tracks);
  }
}

class _FakePlayer extends ChangeNotifier implements PlayerProvider {
  @override
  final StorageService storage;
  _FakePlayer(this.storage);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Harness {
  final StorageService storage;
  final _FakeScanner scanner;
  final LibraryProvider library;
  final PlaylistsProvider playlists;
  final SettingsProvider settings;
  final _FakePlayer player;

  _Harness({
    required this.storage,
    required this.scanner,
    required this.library,
    required this.playlists,
    required this.settings,
    required this.player,
  });
}

Track _track({
  required int id,
  required String title,
  String artist = 'Artist',
  String album = 'Album',
  String? uri,
  String? filePath,
  String? folderPath,
  String? formatLabel,
  Duration duration = const Duration(minutes: 4),
  int? fileSizeBytes,
  int? dateAdded,
}) => Track(
  id: id,
  title: title,
  artist: artist,
  album: album,
  albumArt: null,
  uri: uri ?? 'content://media/external/audio/media/$id',
  mediaStoreUri: uri ?? 'content://media/external/audio/media/$id',
  filePath: filePath,
  folderPath: folderPath,
  formatLabel: formatLabel,
  duration: duration,
  fileSizeBytes: fileSizeBytes,
  dateAdded: dateAdded,
);

Track _pathTrack({
  required int id,
  required String title,
  required String folder,
  String? fileName,
  String extension = 'mp3',
  Duration duration = const Duration(minutes: 4),
  int? fileSizeBytes,
  int? dateAdded,
}) => _track(
  id: id,
  title: title,
  folderPath: folder,
  filePath: '$folder/${fileName ?? 'track$id.$extension'}',
  duration: duration,
  fileSizeBytes: fileSizeBytes,
  dateAdded: dateAdded,
);

Future<_Harness> _harness({
  required List<Track> tracks,
  Future<String?> Function()? picker,
}) async {
  SharedPreferences.setMockInitialValues({});
  final storage = StorageService();
  await storage.init();
  final scanner = _FakeScanner()..tracks = tracks;
  final library = LibraryProvider(scanner, storage, pickDirectory: picker);
  await library.refresh();
  final playlists = PlaylistsProvider(storage)..load();
  final settings = SettingsProvider(storage)..load();
  final player = _FakePlayer(storage);
  return _Harness(
    storage: storage,
    scanner: scanner,
    library: library,
    playlists: playlists,
    settings: settings,
    player: player,
  );
}

Future<void> _pump(
  WidgetTester tester,
  _Harness h,
  Widget home, {
  ui.Size? size,
}) async {
  addTearDown(h.library.dispose);
  addTearDown(h.playlists.dispose);
  addTearDown(h.settings.dispose);
  addTearDown(h.player.dispose);
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>.value(value: h.settings),
        ChangeNotifierProvider<LibraryProvider>.value(value: h.library),
        ChangeNotifierProvider<PlaylistsProvider>.value(value: h.playlists),
        ChangeNotifierProvider<PlayerProvider>.value(value: h.player),
      ],
      child: VoxaApp(home: home is LibraryScreen ? Scaffold(body: home) : home),
    ),
  );
  await tester.pumpAndSettle();
}

double _trackY(WidgetTester tester, int id) =>
    tester.getTopLeft(find.byKey(ValueKey('track-$id'))).dy;

void main() {
  testWidgets('library search, sort, filters and folder actions', (
    tester,
  ) async {
    final tracks = [
      _pathTrack(
        id: 1,
        title: 'أغنية الصباح',
        folder: '/storage/emulated/0/Music/Rock',
        fileName: 'sunrise.flac',
        extension: 'flac',
        duration: const Duration(minutes: 4),
        dateAdded: 100,
      ),
      _pathTrack(
        id: 2,
        title: 'Beta',
        folder: '/storage/emulated/0/Music/Jazz',
        fileName: 'beta.mp3',
        duration: const Duration(minutes: 6),
        dateAdded: 300,
      ),
      _pathTrack(
        id: 3,
        title: 'Alpha',
        folder: '/data/melo_imports',
        fileName: 'alpha.m4a',
        extension: 'm4a',
        duration: const Duration(minutes: 25),
        dateAdded: 200,
      ),
      _track(
        id: 4,
        title: 'Opaque',
        duration: const Duration(minutes: 2),
        dateAdded: 50,
      ),
    ];
    final h = await _harness(tracks: tracks);
    await h.playlists.toggleFavorite(1);
    await _pump(
      tester,
      h,
      const LibraryScreen(),
      size: const ui.Size(900, 1800),
    );

    // Newest first by default, then alphabetical and reversed.
    expect(_trackY(tester, 2), lessThan(_trackY(tester, 3)));
    expect(_trackY(tester, 3), lessThan(_trackY(tester, 1)));
    expect(_trackY(tester, 1), lessThan(_trackY(tester, 4)));

    await tester.tap(find.byTooltip('ترتيب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الاسم'));
    await tester.pumpAndSettle();
    expect(_trackY(tester, 3), lessThan(_trackY(tester, 2)));
    expect(_trackY(tester, 2), lessThan(_trackY(tester, 4)));
    expect(_trackY(tester, 4), lessThan(_trackY(tester, 1)));

    await tester.tap(find.byTooltip('ترتيب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عكس الاتجاه'));
    await tester.pumpAndSettle();
    expect(_trackY(tester, 1), lessThan(_trackY(tester, 4)));
    expect(_trackY(tester, 4), lessThan(_trackY(tester, 2)));
    expect(_trackY(tester, 2), lessThan(_trackY(tester, 3)));

    // Arabic-normalized search and empty state reset.
    final search = find.byType(TextField);
    await tester.enterText(search, 'اغنيه');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('track-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('track-2')), findsNothing);

    await tester.tap(find.byTooltip('مسح البحث'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('track-2')), findsOneWidget);

    await tester.enterText(search, 'zzzz-no-match');
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نتائج مطابقة للبحث.'), findsOneWidget);
    expect(find.byKey(const ValueKey('track-1')), findsNothing);
    await tester.tap(find.text('إعادة تعيين'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('track-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('track-4')), findsOneWidget);

    // Favorites filter from the sheet.
    await tester.tap(find.text('تصفية'));
    await tester.pumpAndSettle();
    expect(find.text('تصفية المكتبة'), findsOneWidget);
    await tester.tap(find.text('المفضلة فقط'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تطبيق الفلاتر'));
    await tester.pumpAndSettle();
    expect(find.text('تصفية (1)'), findsOneWidget);
    expect(find.byKey(const ValueKey('track-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('track-2')), findsNothing);

    await tester.tap(find.text('إعادة تعيين'));
    await tester.pumpAndSettle();
    expect(find.text('تصفية'), findsOneWidget);
    expect(find.byKey(const ValueKey('track-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('track-4')), findsOneWidget);

    // Folders tab groups by real folder paths, never album names.
    await tester.tap(find.text('المجلدات'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('folder-/storage/emulated/0/Music/Rock')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('folder-/storage/emulated/0/Music/Jazz')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('folder-/data/melo_imports')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('folder-__unknown__')), findsOneWidget);
    expect(find.text('مجلد غير معروف'), findsOneWidget);
    expect(find.text('Album'), findsNothing);

    // Excluding a folder hides its tracks and can be undone from the snackbar.
    final rockFolder = find.byKey(
      const ValueKey('folder-/storage/emulated/0/Music/Rock'),
    );
    await tester.tap(
      find.descendant(
        of: rockFolder,
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('استبعاد من الفحص'));
    await tester.pumpAndSettle();
    expect(h.library.excludedFolders, {'/storage/emulated/0/Music/Rock'});
    expect(rockFolder, findsNothing);
    expect(find.text('تم استبعاد المجلد من المكتبة.'), findsOneWidget);
    await tester.tap(find.text('تراجع'));
    await tester.pumpAndSettle();
    expect(h.library.excludedFolders, isEmpty);
    expect(rockFolder, findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    // Restricting the scan to one folder keeps only that folder's tracks.
    final jazzFolder = find.byKey(
      const ValueKey('folder-/storage/emulated/0/Music/Jazz'),
    );
    await tester.tap(
      find.descendant(
        of: jazzFolder,
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('قصر الفحص على هذا المجلد'));
    await tester.pumpAndSettle();
    expect(h.library.includedFolders, {'/storage/emulated/0/Music/Jazz'});
    expect(jazzFolder, findsOneWidget);
    expect(rockFolder, findsNothing);
    expect(find.byKey(const ValueKey('folder-__unknown__')), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('library header opens folder management and duplicates', (
    tester,
  ) async {
    final h = await _harness(
      tracks: [
        _pathTrack(
          id: 1,
          title: 'Song',
          folder: '/storage/emulated/0/Music/Rock',
        ),
      ],
    );
    await _pump(
      tester,
      h,
      const LibraryScreen(),
      size: const ui.Size(900, 1800),
    );

    await tester.tap(find.byTooltip('إدارة مجلدات الفحص'));
    await tester.pumpAndSettle();
    expect(find.byType(FolderManagementScreen), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('الملفات المكررة'));
    await tester.pumpAndSettle();
    expect(find.byType(DuplicateTracksScreen), findsOneWidget);
  });

  testWidgets('folder management adds and removes picked rules', (
    tester,
  ) async {
    String? nextPick;
    final folderA = '/storage/emulated/0/Music/A';
    final folderB = '/storage/emulated/0/Music/B';
    final folderC = '/storage/emulated/0/Music/C';
    final h = await _harness(
      tracks: [
        _pathTrack(id: 1, title: 'A Song', folder: folderA),
        _pathTrack(id: 2, title: 'B Song', folder: folderB),
        _pathTrack(id: 3, title: 'C Song', folder: folderC),
      ],
      picker: () async => nextPick,
    );
    await _pump(
      tester,
      h,
      const FolderManagementScreen(),
      size: const ui.Size(800, 1400),
    );

    expect(find.text('إدارة مجلدات الفحص'), findsOneWidget);
    expect(
      find.text('لم يتم تحديد مجلدات؛ يتم فحص جميع المجلدات.'),
      findsOneWidget,
    );
    expect(find.text('لا توجد مجلدات مستبعدة.'), findsOneWidget);

    nextPick = 'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FA';
    await tester.tap(find.text('إضافة مجلد للفحص'));
    await tester.pumpAndSettle();
    expect(h.library.includedFolders, {folderA});
    expect(h.library.tracks.map((t) => t.id), [1]);
    expect(find.byKey(ValueKey('rule-folder-0-$folderA')), findsOneWidget);
    expect(find.text(folderA), findsOneWidget);
    expect(find.text('تم تحديث قواعد المجلدات.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('إزالة المجلد'));
    await tester.pumpAndSettle();
    expect(h.library.includedFolders, isEmpty);
    expect(h.library.tracks.map((t) => t.id), [1, 2, 3]);
    expect(
      find.text('لم يتم تحديد مجلدات؛ يتم فحص جميع المجلدات.'),
      findsOneWidget,
    );

    nextPick = 'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FB';
    await tester.tap(find.text('إضافة مجلد للاستبعاد'));
    await tester.pumpAndSettle();
    expect(h.library.excludedFolders, {folderB});
    expect(h.library.tracks.map((t) => t.id), [1, 3]);
    expect(find.byKey(ValueKey('rule-folder-0-$folderB')), findsOneWidget);
    expect(find.text(folderB), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('إزالة المجلد'));
    await tester.pumpAndSettle();
    expect(h.library.excludedFolders, isEmpty);
    expect(h.library.tracks.map((t) => t.id), [1, 2, 3]);
    expect(find.text('لا توجد مجلدات مستبعدة.'), findsOneWidget);

    nextPick = null;
    await tester.tap(find.text('إضافة مجلد للفحص'));
    await tester.pumpAndSettle();
    expect(h.library.includedFolders, isEmpty);
  });

  testWidgets(
    'duplicate screen merges the selected keeper and transfers data',
    (tester) async {
      final tracks = [
        _pathTrack(
          id: 1,
          title: 'Duplicate Song',
          folder: '/storage/emulated/0/Music/One',
          fileName: 'Duplicate Song.mp3',
          fileSizeBytes: 2048,
        ),
        _pathTrack(
          id: 2,
          title: 'Duplicate Song',
          folder: '/storage/emulated/0/Music/Two',
          fileName: 'Duplicate Song.mp3',
          fileSizeBytes: 2048,
        ),
        _pathTrack(
          id: 3,
          title: 'Unique Song',
          folder: '/storage/emulated/0/Music/Three',
          fileSizeBytes: 4096,
        ),
      ];
      final h = await _harness(tracks: tracks);
      final playlist = await h.playlists.create('Keep List');
      await h.playlists.addTrack(playlist.id, 1);
      await h.playlists.addTrack(playlist.id, 3);
      await h.playlists.toggleFavorite(1);
      await _pump(
        tester,
        h,
        const DuplicateTracksScreen(),
        size: const ui.Size(800, 1400),
      );

      expect(find.text('الملفات المكررة'), findsOneWidget);
      expect(
        find.text('تم العثور على 1 مجموعة من الملفات المكررة'),
        findsOneWidget,
      );
      expect(find.text('نسخ متعددة (2)'), findsOneWidget);
      expect(find.byKey(const ValueKey('duplicate-track-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('duplicate-track-2')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('duplicate-track-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('دمج المكرر'));
      await tester.pumpAndSettle();

      expect(h.library.tracks.map((t) => t.id), [2, 3]);
      expect(h.playlists.favorites, {2});
      expect(h.playlists.playlists.single.trackIds, [2, 3]);
      expect(find.text('لا توجد ملفات مكررة'), findsOneWidget);
      expect(find.text('تم دمج الملفات المكررة.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('duplicate screen merge all transfers every removed track', (
    tester,
  ) async {
    final tracks = [
      _pathTrack(
        id: 1,
        title: 'Alpha',
        folder: '/storage/emulated/0/Music/A1',
        fileSizeBytes: 1000,
        duration: const Duration(seconds: 100),
      ),
      _pathTrack(
        id: 2,
        title: 'Alpha',
        folder: '/storage/emulated/0/Music/A2',
        fileSizeBytes: 1000,
        duration: const Duration(seconds: 100),
      ),
      _pathTrack(
        id: 3,
        title: 'Beta',
        folder: '/storage/emulated/0/Music/B1',
        fileSizeBytes: 2000,
        duration: const Duration(seconds: 200),
      ),
      _pathTrack(
        id: 4,
        title: 'Beta',
        folder: '/storage/emulated/0/Music/B2',
        fileSizeBytes: 2000,
        duration: const Duration(seconds: 200),
      ),
      _pathTrack(
        id: 5,
        title: 'Gamma',
        folder: '/storage/emulated/0/Music/C',
        fileSizeBytes: 3000,
        duration: const Duration(seconds: 300),
      ),
    ];
    final h = await _harness(tracks: tracks);
    final playlist = await h.playlists.create('Keep List');
    await h.playlists.addTrack(playlist.id, 2);
    await h.playlists.addTrack(playlist.id, 4);
    await h.playlists.toggleFavorite(2);
    await h.playlists.toggleFavorite(4);
    await _pump(
      tester,
      h,
      const DuplicateTracksScreen(),
      size: const ui.Size(800, 1500),
    );

    expect(
      find.text('تم العثور على 2 مجموعة من الملفات المكررة'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('دمج الكل'));
    await tester.pumpAndSettle();

    expect(h.library.tracks.map((t) => t.id), [1, 3, 5]);
    expect(h.playlists.favorites, {1, 3});
    expect(h.playlists.playlists.single.trackIds, [1, 3]);
    expect(find.text('لا توجد ملفات مكررة'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('duplicate screen renders the empty state', (tester) async {
    final h = await _harness(
      tracks: [
        _pathTrack(
          id: 1,
          title: 'Only Song',
          folder: '/storage/emulated/0/Music/Only',
        ),
      ],
    );
    await _pump(
      tester,
      h,
      const DuplicateTracksScreen(),
      size: const ui.Size(800, 1000),
    );
    expect(find.text('لا توجد ملفات مكررة'), findsOneWidget);
    expect(
      find.text('لم يتم العثور على ملفات صوتية مكررة في المكتبة.'),
      findsOneWidget,
    );
    expect(find.byTooltip('دمج الكل'), findsNothing);
  });

  testWidgets('folder management renders in English and French', (
    tester,
  ) async {
    for (final lang in const ['en', 'fr']) {
      final h = await _harness(
        tracks: [
          _pathTrack(
            id: 1,
            title: 'Song',
            folder: '/storage/emulated/0/Music/Rock',
          ),
        ],
      );
      await h.settings.setLanguage(lang);
      await _pump(
        tester,
        h,
        const FolderManagementScreen(),
        size: const ui.Size(800, 1200),
      );
      if (lang == 'en') {
        expect(find.text('Manage scanned folders'), findsOneWidget);
        expect(find.text('Add folder to scan'), findsOneWidget);
        expect(find.text('Included folders'), findsOneWidget);
      } else {
        expect(find.text('Gérer les dossiers analysés'), findsOneWidget);
        expect(find.text('Ajouter un dossier à analyser'), findsOneWidget);
        expect(find.text('Dossiers inclus'), findsOneWidget);
      }
    }
  });
}

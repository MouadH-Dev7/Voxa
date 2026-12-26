import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/app/app.dart';
import 'package:voxa/app/theme/app_colors.dart';
import 'package:voxa/core/services/music_scanner_service.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/core/widgets/track_artwork.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/features/home/screens/home_shell.dart';
import 'package:voxa/features/settings/screens/settings_screen.dart';
import 'package:voxa/providers/library_provider.dart';
import 'package:voxa/providers/settings_provider.dart';

void main() {
  testWidgets('ListTile inside a Material card renders and taps cleanly', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    onTap: () => tapped = true,
                    leading: const Icon(Icons.drag_handle),
                    title: const Text('أغنية تجريبية'),
                    subtitle: const Text('فنان تجريبي'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The nearest Material is the card itself, so ink is painted on the
    // visible surface and ListTile does not report a hidden-ink assertion.
    expect(
      find.ancestor(
        of: find.byType(ListTile),
        matching: find.byWidgetPredicate(
          (w) => w is Material && w.color == AppColors.surfaceContainer,
        ),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings screen renders all sections without exceptions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    await storage.init();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => SettingsProvider(storage)..load(),
          ),
          ChangeNotifierProvider(
            create: (_) => LibraryProvider(MusicScannerService(), storage),
          ),
        ],
        child: const VoxaApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('الإعدادات'), findsOneWidget);
    // The audio playback settings section was removed from Settings; the
    // sleep timer stays reachable from Now Playing.
    expect(find.text('تشغيل الصوت'), findsNothing);
    expect(find.text('معدل الصوت (Equalizer)'), findsNothing);
    expect(find.textContaining('Equalizer'), findsNothing);
    expect(find.text('مؤقت النوم'), findsNothing);
    expect(
      Directionality.of(tester.element(find.byType(SettingsScreen))),
      TextDirection.rtl,
    );

    final scrollable = find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.byType(Scrollable),
    );

    // The list is lazily built; scroll down to the theme card.
    await tester.scrollUntilVisible(
      find.text('داكن'),
      200,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();

    // Theme chip is interactive (InkWell on a Material surface).
    await tester.tap(find.text('داكن'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Continue to the lower "general" section.
    await tester.scrollUntilVisible(
      find.text('اللغة'),
      200,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('اللغة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TrackArtwork falls back to placeholder when artwork is absent', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TrackArtwork(
            id: 424242,
            placeholder: Icon(Icons.music_note, key: Key('placeholder')),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // No platform channel exists in widget tests; the widget must swallow the
    // failure and keep the placeholder instead of throwing.
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('placeholder')), findsOneWidget);
  });

  testWidgets(
    'recently played album card grows with text scale (no bottom overflow)',
    (tester) async {
      const track = Track(
        id: 8801,
        title: 'عنوان أغنية طويل جداً',
        artist: 'اسم الفنان',
        album: 'ألبوم',
        albumArt: null,
        uri: 'content://audio/8801',
        duration: Duration(minutes: 3),
        genre: null,
        dateAdded: 0,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
            child: Scaffold(
              body: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RecentAlbumCard(track: track, onTap: () {}),
                    const SizedBox(width: 12),
                    RecentAlbumCard(track: track, onTap: () {}),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      final size = tester.getSize(find.byType(RecentAlbumCard).first);
      expect(size.width, 140);
      expect(size.height, greaterThan(190));
    },
  );

  testWidgets(
    'loaded artwork is bounded to its box (no mini-player overflow)',
    (tester) async {
      const channel = MethodChannel('com.lucasjosino.on_audio_query');
      late Uint8List png;
      await tester.runAsync(() async {
        // A 300x300 image, like the artwork returned by on_audio_query. Without
        // an explicit size it would render at 300px wide and overflow the row.
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 300, 300),
          Paint()..color = const Color(0xFF1DB954),
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(300, 300);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        png = data!.buffer.asUint8List();
      });

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'queryArtwork') return png;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 336,
                  child: Row(
                    children: [
                      const TrackArtwork(
                        id: 7001,
                        width: 48,
                        height: 48,
                        placeholder: SizedBox(width: 48, height: 48),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(child: Text('عنوان طويل جداً')),
                      IconButton(
                        onPressed: () {},
                        icon: const Icon(Icons.play_arrow_rounded),
                      ),
                      IconButton(
                        onPressed: () {},
                        icon: const Icon(Icons.skip_next_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsOneWidget);
      expect(tester.getSize(find.byType(Image)), const Size(48, 48));
    },
  );
}

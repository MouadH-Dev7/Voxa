import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/core/widgets/artwork_hero.dart';
import 'package:voxa/core/widgets/play_pause_icon.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/features/player/screens/now_playing_screen.dart';
import 'package:voxa/providers/player_provider.dart';
import 'package:voxa/providers/playlists_provider.dart';

class _FakePlayer extends ChangeNotifier implements PlayerProvider {
  @override
  final StorageService storage;

  _FakePlayer(this.storage);

  @override
  Track? current;

  @override
  List<Track> queue = [];

  @override
  Duration position = Duration.zero;

  @override
  Duration duration = Duration.zero;

  @override
  bool playing = false;

  @override
  bool shuffle = false;

  @override
  LoopMode loopMode = LoopMode.off;

  @override
  Duration? sleepRemaining;

  @override
  bool sleepAtEndOfTrack = false;

  @override
  bool sleepFadeOut = true;

  @override
  double speed = 1.0;

  @override
  Duration? abStart;

  @override
  Duration? abEnd;

  @override
  bool get abRepeatActive => abStart != null && abEnd != null;

  @override
  List<Duration> bookmarks = const [];

  @override
  Future<void> setSpeed(double value) async {
    speed = value;
  }

  @override
  Future<void> togglePlay() async {
    playing = !playing;
    notifyListeners();
  }

  @override
  Future<void> next() async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> seek(Duration d) async {}

  @override
  Future<void> toggleShuffle() async {}

  @override
  Future<void> cycleLoop() async {}

  @override
  void setSleepTimer(Duration d) {
    sleepRemaining = d;
    sleepAtEndOfTrack = false;
  }

  @override
  void setSleepAtEndOfTrack() {
    sleepRemaining = null;
    sleepAtEndOfTrack = true;
  }

  @override
  void setSleepFadeOut(bool enabled) => sleepFadeOut = enabled;

  @override
  void cancelSleepTimer() {
    sleepRemaining = null;
    sleepAtEndOfTrack = false;
  }

  @override
  String formatDuration(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Track _track(int id, {String? title, String? artist}) {
  return Track(
    id: id,
    title: title ?? 'Track $id',
    artist: artist ?? 'Artist $id',
    album: 'Album',
    albumArt: null,
    uri: 'content://audio/$id',
    duration: const Duration(minutes: 3),
  );
}

Future<
  ({StorageService storage, _FakePlayer player, PlaylistsProvider playlists})
>
_deps() async {
  SharedPreferences.setMockInitialValues({});
  final storage = StorageService();
  await storage.init();
  final playlists = PlaylistsProvider(storage)..load();
  return (storage: storage, player: _FakePlayer(storage), playlists: playlists);
}

Widget _host({
  required PlayerProvider player,
  required PlaylistsProvider playlists,
  required Widget home,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<PlayerProvider>.value(value: player),
      ChangeNotifierProvider<PlaylistsProvider>.value(value: playlists),
    ],
    child: MaterialApp(home: home),
  );
}

Finder _heroByTag(String tag) {
  return find.byWidgetPredicate(
    (widget) => widget is Hero && widget.tag == tag,
    description: 'Hero(tag: $tag)',
  );
}

/// Minimal mini-player surface that mirrors the real mini artwork hero.
class _MiniSurface extends StatelessWidget {
  const _MiniSurface();

  @override
  Widget build(BuildContext context) {
    final info = context.select<PlayerProvider, ({int? id, String title})>((
      player,
    ) {
      final t = player.current;
      return (id: t?.id, title: t?.title ?? '');
    });
    final id = info.id;
    if (id == null) return const SizedBox.shrink();
    return Scaffold(
      body: Center(
        child: GestureDetector(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const NowPlayingScreen()),
            );
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ArtworkHero(
                trackId: id,
                width: 48,
                height: 48,
                borderRadius: 8,
                placeholderColor: const Color(0xFF1E1B18),
              ),
              const SizedBox(width: 8),
              Text(info.title),
            ],
          ),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('play/pause icon reflects actual playing state', (tester) async {
    var playing = false;
    late void Function(void Function()) setState;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, innerSetState) {
            setState = innerSetState;
            return Scaffold(body: PlayPauseIcon(isPlaying: playing, size: 34));
          },
        ),
      ),
    );

    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);

    setState(() => playing = true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));

    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);

    // Simulate external pause (e.g. notification) by changing source state.
    setState(() => playing = false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));

    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
  });

  testWidgets(
    'rapid track changes during mini->now-playing transition keep one hero tag',
    (tester) async {
      final deps = await _deps();
      final a = _track(1, title: 'Track A', artist: 'Artist A');
      final b = _track(2, title: 'Track B', artist: 'Artist B');
      deps.player.current = a;
      deps.player.queue = [a, b];

      await tester.pumpWidget(
        _host(
          player: deps.player,
          playlists: deps.playlists,
          home: const _MiniSurface(),
        ),
      );
      await tester.pump();

      expect(_heroByTag(artworkHeroTag(1)), findsOneWidget);

      await tester.tap(find.text('Track A'));
      await tester.pump(); // start push
      await tester.pump(const Duration(milliseconds: 40));

      // A -> B -> A while route transition is in flight.
      deps.player.current = b;
      deps.player.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));

      deps.player.current = a;
      deps.player.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));

      // During a Hero flight, source and destination routes may each hold one
      // Hero for the same tag (2 total). What must never happen is a duplicate
      // tag within the same route/subtree (Flutter throws) or an exception.
      final heroes = tester
          .widgetList<Hero>(_heroByTag(artworkHeroTag(1)))
          .toList();
      expect(heroes.length, lessThanOrEqualTo(2));
      expect(tester.takeException(), isNull);

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      expect(_heroByTag(artworkHeroTag(1)), findsOneWidget);
      expect(find.text('Track A'), findsWidgets);
    },
  );

  testWidgets('missing artwork uses placeholder without hero flash or errors', (
    tester,
  ) async {
    final deps = await _deps();
    final a = _track(10, title: 'No Art', artist: 'Artist');
    deps.player.current = a;
    deps.player.queue = [a];

    await tester.pumpWidget(
      _host(
        player: deps.player,
        playlists: deps.playlists,
        home: const _MiniSurface(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(tester.takeException(), isNull);
    expect(_heroByTag(artworkHeroTag(10)), findsOneWidget);
    // Placeholder icon is rendered (artwork cannot resolve in widget tests).
    expect(find.byIcon(Icons.music_note), findsWidgets);

    await tester.tap(find.text('No Art'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(tester.takeException(), isNull);
    // During push transition there can be one hero per route (max 2 total).
    expect(
      tester.widgetList<Hero>(_heroByTag(artworkHeroTag(10))).length,
      lessThanOrEqualTo(2),
    );

    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(_heroByTag(artworkHeroTag(10)), findsOneWidget);
  });
}

import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';
import 'package:just_audio/just_audio.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/theme/tokens.dart' hide AppColors;
import '../../../core/widgets/artwork_hero.dart';
import '../../../core/widgets/play_pause_icon.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/playlists_provider.dart';
import '../../queue/screens/queue_screen.dart';
import '../../sleep_timer/screens/sleep_timer_screen.dart';
import 'listening_tools_screen.dart';

/// The shell of the Now Playing screen only builds constant chrome. Every
/// piece that depends on playback state lives in its own small widget that
/// selects just the fields it shows, so a position tick does not rebuild the
/// artwork, track header, or transport controls.
class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.surface,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          children: [
            Row(
              children: [
                IconButton(
                  icon: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: context.colors.onSurface,
                    size: 30,
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        'يعمل الآن من المكتبة',
                        style: TextStyle(
                          color: context.colors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Voxa',
                        style: TextStyle(
                          color: context.colors.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr(context, 'إلغاء التشغيل'),
                  icon: Icon(
                    Icons.close_rounded,
                    color: context.colors.onSurface,
                  ),
                  onPressed: () {
                    context.read<PlayerProvider>().stopAndClear();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            const _NowPlayingArtwork(),
            const SizedBox(height: 24),
            const _NowPlayingTrackHeader(),
            const SizedBox(height: 8),
            const _NowPlayingProgress(),
            const SizedBox(height: 8),
            const _NowPlayingControls(),
            const SizedBox(height: 12),
            const _NowPlayingSleepRow(),
            const SizedBox(height: 8),
            const _NowPlayingToolsRow(),
          ],
        ),
      ),
    );
  }
}

class _NowPlayingArtwork extends StatelessWidget {
  const _NowPlayingArtwork();

  @override
  Widget build(BuildContext context) {
    final trackId = context.select<PlayerProvider, int?>(
      (player) => player.current?.id,
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 420),
        child: AspectRatio(
          aspectRatio: 1,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: context.colors.surfaceContainer,
            ),
            clipBehavior: Clip.antiAlias,
            child: trackId == null
                ? Icon(
                    Icons.music_note,
                    color: context.colors.primary,
                    size: 96,
                  )
                : ArtworkHero(
                    trackId: trackId,
                    width: double.infinity,
                    height: double.infinity,
                    borderRadius: 20,
                    placeholderColor: context.colors.surfaceContainerHigh,
                  ),
          ),
        ),
      ),
    );
  }
}

class _NowPlayingTrackHeader extends StatelessWidget {
  const _NowPlayingTrackHeader();

  @override
  Widget build(BuildContext context) {
    final info = context
        .select<PlayerProvider, ({int? id, String title, String artist})>((
          player,
        ) {
          final t = player.current;
          return (
            id: t?.id,
            title: t?.titleOrUnknown ?? 'لا شيء يعمل الآن',
            artist: t?.artistOrUnknown ?? 'اختر صوت من مكتبتك',
          );
        });
    final reduce = AppMotion.of(context).reduce;
    final duration = reduce ? Duration.zero : AppDurations.medium;
    return Row(
      children: [
        Expanded(
          child: AnimatedSwitcher(
            duration: duration,
            reverseDuration: duration,
            switchInCurve: AppCurves.standard,
            switchOutCurve: AppCurves.exit,
            layoutBuilder: _trackHeaderLayout,
            child: Column(
              key: ValueKey<String>('now-playing-meta-${info.id ?? 'none'}'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  info.title,
                  autoDirection: true,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colors.onSurface,
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  info.artist,
                  autoDirection: true,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
        _FavoriteButton(trackId: info.id),
      ],
    );
  }
}

Widget _trackHeaderLayout(Widget? currentChild, List<Widget> previousChildren) {
  return Stack(
    alignment: AlignmentDirectional.topStart,
    children: [...previousChildren, ?currentChild],
  );
}

class _FavoriteButton extends StatelessWidget {
  final int? trackId;

  const _FavoriteButton({required this.trackId});

  @override
  Widget build(BuildContext context) {
    final id = trackId;
    if (id == null) {
      return IconButton(
        onPressed: null,
        icon: Icon(
          Icons.favorite_border,
          color: context.colors.onSurfaceVariant,
          size: 28,
        ),
      );
    }
    final isFavorite = context.select<PlaylistsProvider, bool>(
      (playlists) => playlists.isFavorite(id),
    );
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return IconButton(
      tooltip: isFavorite
          ? tr(context, 'إزالة من المفضلة')
          : tr(context, 'إضافة إلى المفضلة'),
      onPressed: () => context.read<PlaylistsProvider>().toggleFavorite(id),
      icon: AnimatedSwitcher(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 150),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => ScaleTransition(
          scale: Tween<double>(begin: 0.85, end: 1.0).animate(anim),
          child: FadeTransition(opacity: anim, child: child),
        ),
        child: Icon(
          isFavorite ? Icons.favorite : Icons.favorite_border,
          key: ValueKey<bool>(isFavorite),
          color: isFavorite
              ? context.colors.primary
              : context.colors.onSurfaceVariant,
          size: 24,
        ),
      ),
    );
  }
}

class _NowPlayingProgress extends StatelessWidget {
  const _NowPlayingProgress();

  @override
  Widget build(BuildContext context) {
    final data = context
        .select<
          PlayerProvider,
          ({int positionMs, int durationMs, bool hasTrack})
        >((player) {
          return (
            positionMs: player.position.inMilliseconds,
            durationMs: player.duration.inMilliseconds,
            hasTrack: player.current != null,
          );
        });
    final maxMs = data.durationMs <= 0 ? 1 : data.durationMs;
    final value = data.positionMs.toDouble().clamp(0, maxMs).toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Slider(
          value: value,
          max: maxMs.toDouble(),
          onChanged: data.hasTrack
              ? (v) => context.read<PlayerProvider>().seek(
                  Duration(milliseconds: v.toInt()),
                )
              : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Text(
                _fmt(Duration(milliseconds: data.positionMs)),
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 13,
                  fontFamily: 'IBMPlexMono',
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              Text(
                _fmt(Duration(milliseconds: data.durationMs)),
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 13,
                  fontFamily: 'IBMPlexMono',
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NowPlayingControls extends StatelessWidget {
  const _NowPlayingControls();

  @override
  Widget build(BuildContext context) {
    final state = context
        .select<
          PlayerProvider,
          ({bool playing, bool shuffle, bool hasTrack, LoopMode loopMode})
        >((player) {
          return (
            playing: player.playing,
            shuffle: player.shuffle,
            hasTrack: player.current != null,
            loopMode: player.loopMode,
          );
        });
    final player = context.read<PlayerProvider>();
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          onPressed: player.toggleShuffle,
          icon: Icon(
            Icons.shuffle,
            color: state.shuffle
                ? context.colors.primary
                : context.colors.onSurfaceVariant,
          ),
        ),
        IconButton(
          onPressed: state.hasTrack ? player.previous : null,
          icon: Icon(
            Icons.skip_previous_rounded,
            color: context.colors.onSurface,
            size: 32,
          ),
        ),
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: context.colors.primary,
            shape: BoxShape.circle,
          ),
          child: IconButton(
            onPressed: state.hasTrack ? player.togglePlay : null,
            icon: PlayPauseIcon(
              isPlaying: state.playing,
              color: context.colors.onPrimary,
              size: 34,
            ),
          ),
        ),
        IconButton(
          onPressed: state.hasTrack ? player.next : null,
          icon: Icon(
            Icons.skip_next_rounded,
            color: context.colors.onSurface,
            size: 32,
          ),
        ),
        IconButton(
          onPressed: player.cycleLoop,
          icon: Icon(
            state.loopMode == LoopMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            color: state.loopMode == LoopMode.off
                ? context.colors.onSurfaceVariant
                : context.colors.primary,
          ),
        ),
      ],
    );
  }
}

class _NowPlayingSleepRow extends StatelessWidget {
  const _NowPlayingSleepRow();

  @override
  Widget build(BuildContext context) {
    final sleep = context
        .select<PlayerProvider, ({Duration? remaining, bool atEnd})>(
          (player) => (
            remaining: player.sleepRemaining,
            atEnd: player.sleepAtEndOfTrack,
          ),
        );
    final sleepRemaining = sleep.remaining;
    final sleepActive = sleepRemaining != null || sleep.atEnd;
    return Row(
      children: [
        Icon(
          Icons.headphones,
          color: context.colors.onSurfaceVariant,
          size: 20,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            sleepRemaining != null
                ? 'مؤقت النوم: ${_fmt(sleepRemaining)}'
                : sleep.atEnd
                ? 'مؤقت النوم: نهاية المقطع'
                : 'مشغل محلي • Voxa',
            style: TextStyle(
              color: context.colors.onSurfaceVariant,
              fontSize: 13,
            ),
          ),
        ),
        IconButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SleepTimerScreen()),
          ),
          icon: Icon(
            Icons.bedtime_outlined,
            color: sleepActive
                ? context.colors.primary
                : context.colors.onSurfaceVariant,
          ),
        ),
        IconButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const QueueScreen()),
          ),
          icon: Icon(
            Icons.queue_music_rounded,
            color: context.colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _NowPlayingToolsRow extends StatelessWidget {
  const _NowPlayingToolsRow();

  @override
  Widget build(BuildContext context) {
    final speed = context.select<PlayerProvider, double>((p) => p.speed);
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const ListeningToolsScreen()),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: context.colors.onSurface,
          side: BorderSide(color: context.colors.outlineVariant),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Icon(Icons.tune_rounded, size: 18, color: context.colors.primary),
            const Text('أدوات الاستماع'),
            Text(
              formatPlaybackSpeed(speed),
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: context.colors.onSurfaceVariant,
                fontFamily: 'IBMPlexMono',
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _fmt(Duration d) {
  final total = d.inSeconds;
  final m = (total ~/ 60).toString().padLeft(2, '0');
  final s = (total % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

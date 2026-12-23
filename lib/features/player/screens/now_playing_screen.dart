import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';
import 'package:just_audio/just_audio.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/widgets/track_artwork.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/playlists_provider.dart';
import '../../queue/screens/queue_screen.dart';
import '../../equalizer/screens/equalizer_screen.dart';
import '../../sleep_timer/screens/sleep_timer_screen.dart';

/// The shell of the Now Playing screen only builds constant chrome. Every
/// piece that depends on playback state lives in its own small widget that
/// selects just the fields it shows, so a position tick does not rebuild the
/// artwork, track header, or transport controls.
class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: AppColors.onSurface,
                    size: 30,
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
                const Expanded(
                  child: Column(
                    children: [
                      Text(
                        'يعمل الآن من المكتبة',
                        style: TextStyle(
                          color: AppColors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Voxa',
                        style: TextStyle(
                          color: AppColors.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.graphic_eq,
                    color: AppColors.onSurface,
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const EqualizerScreen()),
                  ),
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
              color: AppColors.surfaceContainer,
            ),
            clipBehavior: Clip.antiAlias,
            child: trackId == null
                ? const Icon(
                    Icons.music_note,
                    color: AppColors.primary,
                    size: 96,
                  )
                : TrackArtwork(
                    id: trackId,
                    width: double.infinity,
                    height: double.infinity,
                    placeholder: Container(
                      color: AppColors.surfaceContainerHigh,
                      child: const Icon(
                        Icons.music_note,
                        color: AppColors.primary,
                        size: 96,
                      ),
                    ),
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
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                info.title,
                autoDirection: true,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.onSurface,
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
                style: const TextStyle(
                  color: AppColors.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
        _FavoriteButton(trackId: info.id),
      ],
    );
  }
}

class _FavoriteButton extends StatelessWidget {
  final int? trackId;

  const _FavoriteButton({required this.trackId});

  @override
  Widget build(BuildContext context) {
    final id = trackId;
    if (id == null) {
      return const IconButton(
        onPressed: null,
        icon: Icon(
          Icons.favorite_border,
          color: AppColors.onSurfaceVariant,
          size: 28,
        ),
      );
    }
    final isFavorite = context.select<PlaylistsProvider, bool>(
      (playlists) => playlists.isFavorite(id),
    );
    return IconButton(
      tooltip: isFavorite
          ? tr(context, 'إزالة من المفضلة')
          : tr(context, 'إضافة إلى المفضلة'),
      onPressed: () => context.read<PlaylistsProvider>().toggleFavorite(id),
      icon: Icon(
        isFavorite ? Icons.favorite : Icons.favorite_border,
        color: isFavorite ? AppColors.primary : AppColors.onSurfaceVariant,
        size: 24,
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
                style: const TextStyle(
                  color: AppColors.onSurfaceVariant,
                  fontSize: 13,
                  fontFamily: 'IBMPlexMono',
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              Text(
                _fmt(Duration(milliseconds: data.durationMs)),
                style: const TextStyle(
                  color: AppColors.onSurfaceVariant,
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
                ? AppColors.primary
                : AppColors.onSurfaceVariant,
          ),
        ),
        IconButton(
          onPressed: state.hasTrack ? player.previous : null,
          icon: const Icon(
            Icons.skip_previous_rounded,
            color: AppColors.onSurface,
            size: 32,
          ),
        ),
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(
            color: AppColors.primary,
            shape: BoxShape.circle,
          ),
          child: IconButton(
            onPressed: state.hasTrack ? player.togglePlay : null,
            icon: Icon(
              state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: AppColors.onPrimary,
              size: 34,
            ),
          ),
        ),
        IconButton(
          onPressed: state.hasTrack ? player.next : null,
          icon: const Icon(
            Icons.skip_next_rounded,
            color: AppColors.onSurface,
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
                ? AppColors.onSurfaceVariant
                : AppColors.primary,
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
    final sleepRemaining = context.select<PlayerProvider, Duration?>(
      (player) => player.sleepRemaining,
    );
    return Row(
      children: [
        const Icon(
          Icons.headphones,
          color: AppColors.onSurfaceVariant,
          size: 20,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            sleepRemaining != null
                ? 'مؤقت النوم: ${_fmt(sleepRemaining)}'
                : 'مشغل محلي • Voxa',
            style: const TextStyle(
              color: AppColors.onSurfaceVariant,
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
            color: sleepRemaining != null
                ? AppColors.primary
                : AppColors.onSurfaceVariant,
          ),
        ),
        IconButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const QueueScreen()),
          ),
          icon: const Icon(
            Icons.queue_music_rounded,
            color: AppColors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

String _fmt(Duration d) {
  final total = d.inSeconds;
  final m = (total ~/ 60).toString().padLeft(2, '0');
  final s = (total % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

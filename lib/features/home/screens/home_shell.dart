import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/theme/tokens.dart' hide AppColors;
import '../../../core/widgets/artwork_hero.dart';
import '../../../core/widgets/play_pause_icon.dart';
import '../../../core/widgets/track_artwork.dart';
import '../../../providers/import_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/playlists_provider.dart';
import '../../../data/models/models.dart';
import '../../import/screens/import_center_screen.dart';
import '../../library/screens/library_screen.dart';
import '../../settings/screens/settings_screen.dart';
import '../../player/screens/now_playing_screen.dart';
import '../../playlists/screens/playlists_screen.dart';
import '../../video/screens/video_library_screen.dart';

/// Primary destinations of the app shell, in order.
///
/// Search is not a destination: the Library and Video screens keep their
/// contextual filter fields.
const List<({IconData icon, String label})> meloNavDestinations = [
  (icon: Icons.library_music_rounded, label: 'المكتبة'),
  (icon: Icons.video_library_rounded, label: 'الفيديو'),
  (icon: Icons.download_rounded, label: 'الاستيراد'),
  (icon: Icons.settings_rounded, label: 'الإعدادات'),
];

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  Timer? _libraryTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startLibraryTimer();
  }

  void _startLibraryTimer() {
    _libraryTimer?.cancel();
    _libraryTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!mounted) return;
      context.read<LibraryProvider>().refreshAutomatically();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      context.read<LibraryProvider>().refreshAutomatically();
      _startLibraryTimer();
    } else {
      _libraryTimer?.cancel();
    }
  }

  @override
  void dispose() {
    _libraryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onNavChanged(int i) {
    if (i == _index) return;
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final surfaceColor = context.colors.surface;
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    final pages = [
      const LibraryScreen(),
      VideoLibraryScreen(active: _index == 1),
      ImportCenterScreen(active: _index == 2),
      const SettingsScreen(),
    ];
    return Scaffold(
      backgroundColor: surfaceColor,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  for (var i = 0; i < pages.length; i++)
                    Offstage(
                      offstage: _index != i,
                      child: TickerMode(
                        enabled: _index == i,
                        child: _TabFadeThrough(
                          active: _index == i,
                          reduceMotion: reduce,
                          child: pages[i],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const _MiniPlayerBar(),
            _BottomNav(
              key: const ValueKey('bottom_nav'),
              index: _index,
              onChanged: _onNavChanged,
            ),
          ],
        ),
      ),
    );
  }
}

/// Mini player shell: only rebuilds when a track becomes active or clears.
/// The track row and progress bar select their own fields so position ticks
/// (~4-10/s) do not rebuild the artwork/text/buttons.
class _MiniPlayerBar extends StatelessWidget {
  const _MiniPlayerBar();

  @override
  Widget build(BuildContext context) {
    final hasTrack = context.select<PlayerProvider, bool>(
      (player) => player.current != null,
    );
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return ClipRect(
      child: AnimatedSlide(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        offset: hasTrack ? Offset.zero : const Offset(0, 0.25),
        child: AnimatedOpacity(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
          curve: hasTrack ? Curves.easeOutCubic : Curves.easeInCubic,
          opacity: hasTrack ? 1 : 0,
          child: IgnorePointer(
            ignoring: !hasTrack,
            child: hasTrack
                ? GestureDetector(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const NowPlayingScreen(),
                        ),
                      );
                    },
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: context.colors.outlineVariant,
                        ),
                      ),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _MiniPlayerTrackRow(),
                          SizedBox(height: 6),
                          _MiniPlayerProgressBar(),
                        ],
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

class _TabFadeThrough extends StatelessWidget {
  final bool active;
  final bool reduceMotion;
  final Widget child;
  const _TabFadeThrough({
    required this.active,
    required this.reduceMotion,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 300);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: active ? 1 : 0),
      duration: duration,
      curve: active ? Curves.easeOutCubic : Curves.easeInCubic,
      builder: (context, value, child) {
        final visible = active || value > 0.01;
        if (!visible) return const SizedBox.shrink();
        final scale = 0.98 + (0.02 * value);
        return Opacity(
          opacity: value,
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.topCenter,
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

class _MiniPlayerTrackRow extends StatelessWidget {
  const _MiniPlayerTrackRow();

  @override
  Widget build(BuildContext context) {
    final info = context
        .select<
          PlayerProvider,
          ({int? id, String title, String artist, bool playing})
        >((player) {
          final t = player.current;
          return (
            id: t?.id,
            title: t?.titleOrUnknown ?? '',
            artist: t?.artistOrUnknown ?? '',
            playing: player.playing,
          );
        });
    final id = info.id;
    if (id == null) return const SizedBox.shrink();
    final reduce = AppMotion.of(context).reduce;
    final duration = reduce ? Duration.zero : AppDurations.medium;
    return Row(
      children: [
        ArtworkHero(
          trackId: id,
          width: 48,
          height: 48,
          borderRadius: 8,
          placeholderColor: context.colors.surfaceContainer,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: AnimatedSwitcher(
            duration: duration,
            reverseDuration: duration,
            switchInCurve: AppCurves.standard,
            switchOutCurve: AppCurves.exit,
            layoutBuilder: _miniTrackTextLayout,
            child: Column(
              key: ValueKey<int>(id),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  info.title,
                  autoDirection: true,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colors.onSurface,
                    fontWeight: FontWeight.w500,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  info.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: info.playing
              ? tr(context, 'إيقاف مؤقت')
              : tr(context, 'تشغيل'),
          icon: PlayPauseIcon(
            isPlaying: info.playing,
            color: context.colors.onSurface,
          ),
          onPressed: context.read<PlayerProvider>().togglePlay,
        ),
        IconButton(
          tooltip: tr(context, 'التالي في القائمة'),
          icon: Icon(Icons.skip_next_rounded, color: context.colors.onSurface),
          onPressed: context.read<PlayerProvider>().next,
        ),
        IconButton(
          tooltip: tr(context, 'إلغاء التشغيل'),
          icon: Icon(Icons.close_rounded, color: context.colors.onSurface),
          onPressed: context.read<PlayerProvider>().stopAndClear,
        ),
      ],
    );
  }
}

Widget _miniTrackTextLayout(
  Widget? currentChild,
  List<Widget> previousChildren,
) {
  return Stack(
    alignment: AlignmentDirectional.topStart,
    children: [...previousChildren, ?currentChild],
  );
}

class _MiniPlayerProgressBar extends StatelessWidget {
  const _MiniPlayerProgressBar();

  @override
  Widget build(BuildContext context) {
    final data = context
        .select<PlayerProvider, ({int positionMs, int durationMs})>((player) {
          return (
            positionMs: player.position.inMilliseconds,
            durationMs: player.duration.inMilliseconds,
          );
        });
    final progress = data.durationMs <= 0
        ? 0.0
        : (data.positionMs / data.durationMs).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: progress.isNaN ? 0 : progress,
        minHeight: 3,
        backgroundColor: context.colors.surfaceContainerHighest,
        valueColor: AlwaysStoppedAnimation(context.colors.primary),
      ),
    );
  }
}

/// Quick-access sections that used to live on the old Home tab: recently
/// played tracks, playlists management, and favorites. Embedded at the top of
/// the Library songs tab now that Home is gone.
class HomeSections extends StatelessWidget {
  const HomeSections({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context
        .select<
          LibraryProvider,
          ({List<Track> tracks, bool denied, bool permanentlyDenied})
        >((library) {
          return (
            tracks: library.tracks,
            denied: library.permissionDenied,
            permanentlyDenied: library.permissionPermanentlyDenied,
          );
        });
    final player = context.read<PlayerProvider>();
    final tracksById = <int, Track>{for (final t in state.tracks) t.id: t};
    final recentPlayed = player.storage
        .getRecentIds()
        .map((id) => tracksById[id])
        .whereType<Track>()
        .take(10)
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.denied || state.permanentlyDenied) ...[
          _PermissionCard(permanentlyDenied: state.permanentlyDenied),
          const SizedBox(height: 20),
        ],
        _SectionHeader(
          title: 'شُغّلت مؤخراً',
          action: 'عرض الكل',
          onAction: () {
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const _RecentScreen()));
          },
        ),
        const SizedBox(height: 12),
        if (recentPlayed.isEmpty)
          _EmptyInline(message: 'لم تشغّل أي صوت بعد. ابدأ من المكتبة.')
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int i = 0; i < recentPlayed.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  RecentAlbumCard(
                    key: ValueKey('recent-album-${recentPlayed[i].id}'),
                    track: recentPlayed[i],
                    onTap: () => player.playTrack(
                      recentPlayed[i],
                      contextList: recentPlayed,
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 28),
        _HomePlaylistsSection(),
        const _HomeFavoritesSection(),
      ],
    );
  }
}

/// Playlists grid on Home: rebuilds only when playlists change, not on every
/// library or playback notification.
class _HomePlaylistsSection extends StatelessWidget {
  const _HomePlaylistsSection();

  @override
  build(BuildContext context) {
    final playlists = context.select<PlaylistsProvider, List<Playlist>>(
      (provider) => List<Playlist>.of(provider.playlists),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          title: 'قوائم التشغيل الخاصة بك',
          action: 'إدارة القوائم',
          onAction: () {
            Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const PlaylistsScreen()));
          },
        ),
        const SizedBox(height: 12),
        if (playlists.isEmpty)
          _EmptyInline(
            message: 'لا توجد قوائم تشغيل بعد.',
            action: 'إنشاء قائمة',
            onPressed: () => _showCreatePlaylist(context),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 480 ? 3 : 2;
              const spacing = 12.0;
              final itemWidth =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final p in playlists.take(6))
                    SizedBox(
                      width: itemWidth,
                      child: Material(
                        color: context.colors.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  PlaylistDetailScreen(playlistId: p.id),
                            ),
                          ),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: context.colors.secondaryContainer,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.queue_music_rounded,
                                    color: context.colors.onSecondaryContainer,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.name,
                                        autoDirection: true,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: context.colors.onSurface,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 15,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        tr(context, '${p.trackIds.length} صوت'),
                                        style: TextStyle(
                                          color:
                                              context.colors.onSurfaceVariant,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

/// Favorites shortlist on Home: rebuilds only when the track list or the set
/// of favorite ids changes.
class _HomeFavoritesSection extends StatelessWidget {
  const _HomeFavoritesSection();

  @override
  Widget build(BuildContext context) {
    final tracks = context.select<LibraryProvider, List<Track>>(
      (library) => library.tracks,
    );
    final favoriteIds = context.select<PlaylistsProvider, List<int>>(
      (playlists) => playlists.favorites.toList(growable: false),
    );
    if (favoriteIds.isEmpty) return const SizedBox.shrink();
    final byId = <int, Track>{for (final t in tracks) t.id: t};
    final favTracks = favoriteIds
        .map((id) => byId[id])
        .whereType<Track>()
        .take(10)
        .toList(growable: false);
    if (favTracks.isEmpty) return const SizedBox.shrink();
    final player = context.read<PlayerProvider>();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 28),
        _SectionHeader(
          title: 'المفضلة',
          action: 'تشغيل',
          onAction: () => player.playAll(favTracks),
        ),
        const SizedBox(height: 12),
        ...favTracks
            .take(5)
            .map(
              (t) => _TrackTile(
                key: ValueKey('home-favorite-${t.id}'),
                track: t,
                onTap: () => player.playTrack(t, contextList: favTracks),
              ),
            ),
      ],
    );
  }
}

void _showCreatePlaylist(BuildContext context) {
  final controller = TextEditingController();
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: context.colors.surfaceContainerHigh,
      title: Text(
        'قائمة تشغيل جديدة',
        style: TextStyle(color: context.colors.onSurface),
      ),
      content: TextField(
        controller: controller,
        autofocus: true,
        style: TextStyle(color: context.colors.onSurface),
        decoration: InputDecoration(
          hintText: tr(context, 'اسم القائمة'),
          hintStyle: TextStyle(color: context.colors.outline),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: context.colors.outlineVariant),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: context.colors.primary),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () async {
            await context.read<PlaylistsProvider>().create(controller.text);
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text('إنشاء'),
        ),
      ],
    ),
  );
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const _SectionHeader({required this.title, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.colors.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (action != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                action!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.colors.primary, fontSize: 12),
              ),
            ),
          ),
      ],
    );
  }
}

class RecentAlbumCard extends StatelessWidget {
  final Track track;
  final VoidCallback onTap;
  const RecentAlbumCard({super.key, required this.track, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 140,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: TrackArtwork(
                    id: track.id,
                    width: 124,
                    height: 124,
                    placeholder: Container(
                      width: 124,
                      height: 124,
                      decoration: BoxDecoration(
                        color: context.colors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        Icons.music_note,
                        color: context.colors.primary,
                        size: 36,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  track.titleOrUnknown,
                  autoDirection: true,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colors.onSurface,
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                  ),
                ),
                Text(
                  track.artistOrUnknown,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
  final Track track;
  final VoidCallback onTap;
  const _TrackTile({super.key, required this.track, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      onTap: onTap,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: TrackArtwork(
          id: track.id,
          width: 48,
          height: 48,
          placeholder: Container(
            width: 48,
            height: 48,
            color: context.colors.surfaceContainerHigh,
            child: Icon(Icons.music_note, color: context.colors.primary),
          ),
        ),
      ),
      title: Text(
        track.titleOrUnknown,
        autoDirection: true,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.colors.onSurface,
          fontWeight: FontWeight.w500,
          fontSize: 15,
        ),
      ),
      subtitle: Text(
        '${track.artistOrUnknown} • ${_fmt(track.duration)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13),
      ),
      trailing: IconButton(
        icon: Icon(Icons.more_vert, color: context.colors.onSurfaceVariant),
        onPressed: () => showTrackOptions(context, track),
      ),
    );
  }
}

String _fmt(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

class _EmptyInline extends StatelessWidget {
  final String message;
  final String? action;
  final VoidCallback? onPressed;
  const _EmptyInline({required this.message, this.action, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.outlineVariant),
      ),
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colors.onSurfaceVariant),
          ),
          if (action != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onPressed, child: Text(action!)),
          ],
        ],
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  final bool permanentlyDenied;
  const _PermissionCard({required this.permanentlyDenied});

  @override
  Widget build(BuildContext context) {
    final lib = context.read<LibraryProvider>();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(Icons.folder_open, color: context.colors.primary, size: 40),
          const SizedBox(height: 12),
          Text(
            'إذن الوصول إلى الملفات الصوتية مطلوب',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.colors.onSurface,
              fontWeight: FontWeight.w500,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            permanentlyDenied
                ? 'تم رفض الإذن بشكل دائم. افتح إعدادات النظام وامنح Voxa صلاحية الوصول إلى الموسيقى والصوت.'
                : 'يحتاج Voxa إلى إذن لقراءة ملفات الموسيقى المخزنة على جهازك.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.colors.onSurfaceVariant,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: lib.refresh,
            child: const Text('منح الإذن / إعادة المحاولة'),
          ),
        ],
      ),
    );
  }
}

class _RecentScreen extends StatelessWidget {
  const _RecentScreen();
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final player = context.read<PlayerProvider>();
    final ids = player.storage.getRecentIds();
    final tracks = lib.byIds(ids);
    return Scaffold(
      appBar: AppBar(title: const Text('شُغّلت مؤخراً')),
      body: tracks.isEmpty
          ? Center(
              child: Text(
                'لا يوجد سجل تشغيل بعد',
                style: TextStyle(color: context.colors.onSurfaceVariant),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: tracks.length,
              itemBuilder: (c, i) => _TrackTile(
                key: ValueKey('recent-track-${tracks[i].id}'),
                track: tracks[i],
                onTap: () => player.playTrack(tracks[i], contextList: tracks),
              ),
            ),
    );
  }
}

void showTrackOptions(BuildContext context, Track track) {
  final player = context.read<PlayerProvider>();
  final playlists = context.read<PlaylistsProvider>();
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.colors.surfaceContainerLow,
    isScrollControlled: true,
    builder: (ctx) {
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  Icons.play_arrow_rounded,
                  color: context.colors.primary,
                ),
                title: Text(
                  'تشغيل',
                  style: TextStyle(color: context.colors.onSurface),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  player.playTrack(track);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.playlist_play_rounded,
                  color: context.colors.onSurface,
                ),
                title: Text(
                  'تشغيل التالي',
                  style: TextStyle(color: context.colors.onSurface),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  player.playNext(track);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      duration: Duration(seconds: 2),
                      persist: false,
                      content: Text('ستُشغّل بعد المقطع الصوتي الحالي'),
                    ),
                  );
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.queue_music_rounded,
                  color: context.colors.onSurface,
                ),
                title: Text(
                  'إضافة إلى قائمة الانتظار',
                  style: TextStyle(color: context.colors.onSurface),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  player.addToQueue(track);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      duration: Duration(seconds: 2),
                      persist: false,
                      content: Text('أُضيفت إلى قائمة الانتظار'),
                    ),
                  );
                },
              ),
              ListTile(
                leading: Icon(
                  playlists.isFavorite(track.id)
                      ? Icons.favorite
                      : Icons.favorite_border,
                  color: context.colors.primary,
                ),
                title: Text(
                  playlists.isFavorite(track.id)
                      ? 'إزالة من المفضلة'
                      : 'إضافة إلى المفضلة',
                  style: TextStyle(color: context.colors.onSurface),
                ),
                onTap: () {
                  playlists.toggleFavorite(track.id);
                  Navigator.pop(ctx);
                },
              ),
              const Divider(height: 8),
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: context.colors.error,
                ),
                title: Text(
                  'حذف الملف من الجهاز',
                  style: TextStyle(color: context.colors.error),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmAndDeleteTrack(context, track);
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

void _confirmAndDeleteTrack(BuildContext context, Track track) async {
  final library = context.read<LibraryProvider>();
  final player = context.read<PlayerProvider>();
  final playlists = context.read<PlaylistsProvider>();
  final imports = context.read<ImportProvider?>();
  final messenger = ScaffoldMessenger.maybeOf(context);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: context.colors.surfaceContainerHigh,
      title: Text(
        'حذف الملف الصوتي؟',
        style: TextStyle(color: context.colors.onSurface),
      ),
      content: Text(
        'سيتم حذف "${track.titleOrUnknown}" نهائيًا من الجهاز وإزالة من مكتبة Voxa وقوائم التشغيل.',
        style: TextStyle(color: context.colors.onSurfaceVariant),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, false),
          child: const Text('إلغاء'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, true),
          style: TextButton.styleFrom(foregroundColor: context.colors.error),
          child: const Text('حذف'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;

  final deleted = await library.deleteTrack(track);
  if (deleted) {
    await player.removeTrackFromQueue(track);
    await playlists.purgeTrack(track.id);
    imports?.markLocationDeleted(track.uri);
    final mediaUri = track.mediaStoreUri;
    if (mediaUri != null && mediaUri.isNotEmpty && mediaUri != track.uri) {
      imports?.markLocationDeleted(mediaUri);
    }
    messenger?.showSnackBar(
      SnackBar(
        duration: Duration(seconds: 2),
        persist: false,
        content: Text('تم حذف "${track.titleOrUnknown}"'),
      ),
    );
  } else {
    messenger?.showSnackBar(
      const SnackBar(
        duration: Duration(seconds: 2),
        persist: false,
        content: Text('تعذّر حذف الملف أو تم إلغاء العملية'),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChanged;
  const _BottomNav({required this.index, required this.onChanged, super.key});

  @override
  Widget build(BuildContext context) {
    // A fixed-height row gives all four destinations the exact same width and
    // keeps a single-line label with the icon on a shared baseline. Labels are
    // scaled down instead of wrapping, so long translations never push the icon
    // out of line or clip against the screen edge.
    return Material(
      color: context.colors.surface,
      child: Container(
        height: 64,
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: context.colors.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
        ),
        child: Row(
          children: [
            for (var i = 0; i < meloNavDestinations.length; i++)
              Expanded(
                child: _NavDestinationButton(
                  icon: meloNavDestinations[i].icon,
                  label: tr(context, meloNavDestinations[i].label),
                  selected: i == index,
                  onTap: () => onChanged(i),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavDestinationButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavDestinationButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    final color = selected ? primary : context.colors.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  width: 46,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? primary.withValues(alpha: 0.14)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Icon(icon, size: 22, color: color),
                ),
                const SizedBox(height: 3),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: SizedBox(
                    height: 16,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.center,
                      child: ExcludeSemantics(
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.2,
                            fontWeight: FontWeight.w500,
                            color: color,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PlaylistDetailScreen extends StatefulWidget {
  final String playlistId;
  const PlaylistDetailScreen({required this.playlistId, super.key});

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  late final PlaylistsProvider _playlists;

  @override
  void initState() {
    _playlists = context.read<PlaylistsProvider>();
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final playlist = _playlists.playlists
        .where((p) => p.id == widget.playlistId)
        .firstOrNull;
    if (playlist == null) {
      return const Scaffold(body: Center(child: Text('القائمة غير موجودة')));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          playlist.name,
          autoDirection: true,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 18, height: 1.15),
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: playlist.trackIds.length,
        itemBuilder: (context, i) => _TrackTile(
          key: ValueKey('playlist-track-${playlist.trackIds[i]}'),
          track: context.read<LibraryProvider>().byId(playlist.trackIds[i])!,
          onTap: () => context.read<PlayerProvider>().playTrack(
            context.read<LibraryProvider>().byId(playlist.trackIds[i])!,
          ),
        ),
      ),
    );
  }
}

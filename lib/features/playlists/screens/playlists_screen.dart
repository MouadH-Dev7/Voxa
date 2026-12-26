import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/playlists_provider.dart';
import '../../../data/models/models.dart';
import '../../home/screens/home_shell.dart';

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final playlists = context.watch<PlaylistsProvider>();
    final lib = context.watch<LibraryProvider>();
    final favTracks = lib.byIds(playlists.favorites.toList());
    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(
        title: const Text('قوائم التشغيل'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => _create(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _PlaylistCard(
            title: 'المفضلة',
            subtitle: '${favTracks.length} صوت',
            icon: Icons.favorite,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const _FavoritesScreen()),
            ),
          ),
          const SizedBox(height: 10),
          ...playlists.playlists.map(
            (p) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PlaylistCard(
                title: p.name,
                subtitle: '${p.trackIds.length} صوت',
                icon: Icons.queue_music_rounded,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlaylistDetailScreen(playlistId: p.id),
                  ),
                ),
                onLongPress: () => _playlistMenu(context, p),
              ),
            ),
          ),
          if (playlists.playlists.isEmpty)
            Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(
                child: Text(
                  'لا توجد قوائم تشغيل. اضغط + لإنشاء واحدة.',
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _create(context),
        child: const Icon(Icons.add),
      ),
    );
  }

  void _create(BuildContext context) {
    final c = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.surfaceContainerHigh,
        title: Text(
          'قائمة تشغيل جديدة',
          style: TextStyle(color: context.colors.onSurface),
        ),
        content: TextField(
          controller: c,
          autofocus: true,
          style: TextStyle(color: context.colors.onSurface),
          decoration: InputDecoration(hintText: tr(context, 'اسم القائمة')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              await context.read<PlaylistsProvider>().create(c.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('إنشاء'),
          ),
        ],
      ),
    );
  }

  void _playlistMenu(BuildContext context, Playlist p) {
    final playlists = context.read<PlaylistsProvider>();
    showModalBottomSheet(
      context: context,
      backgroundColor: context.colors.surfaceContainerLow,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.edit, color: context.colors.onSurface),
              title: Text(
                'إعادة تسمية',
                style: TextStyle(color: context.colors.onSurface),
              ),
              onTap: () async {
                Navigator.pop(ctx);
                final c = TextEditingController(text: p.name);
                final name = await showDialog<String>(
                  context: context,
                  builder: (d) => AlertDialog(
                    backgroundColor: context.colors.surfaceContainerHigh,
                    title: const Text('إعادة تسمية'),
                    content: TextField(controller: c, autofocus: true),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('إلغاء'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(d, c.text),
                        child: const Text('حفظ'),
                      ),
                    ],
                  ),
                );
                if (name != null) playlists.rename(p.id, name);
              },
            ),
            ListTile(
              leading: Icon(Icons.delete, color: context.colors.error),
              title: Text('حذف', style: TextStyle(color: context.colors.error)),
              onTap: () async {
                Navigator.pop(ctx);
                await playlists.delete(p.id);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _PlaylistCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.onLongPress,
  });
  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: context.colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: context.colors.onSecondaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      autoDirection: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontWeight: FontWeight.w500,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              if (onLongPress != null)
                IconButton(
                  tooltip: tr(context, 'إدارة القوائم'),
                  onPressed: onLongPress,
                  icon: Icon(
                    Icons.more_vert,
                    color: context.colors.onSurfaceVariant,
                  ),
                )
              else
                Icon(
                  Directionality.of(context) == TextDirection.rtl
                      ? Icons.chevron_left
                      : Icons.chevron_right,
                  color: context.colors.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FavoritesScreen extends StatelessWidget {
  const _FavoritesScreen();
  @override
  Widget build(BuildContext context) {
    final playlists = context.watch<PlaylistsProvider>();
    final lib = context.watch<LibraryProvider>();
    final player = context.read<PlayerProvider>();
    final tracks = lib.byIds(playlists.favorites.toList());
    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(title: const Text('المفضلة')),
      body: tracks.isEmpty
          ? Center(
              child: Text(
                'لا توجد أصوات مفضلة بعد',
                style: TextStyle(color: context.colors.onSurfaceVariant),
              ),
            )
          : ListView.builder(
              itemCount: tracks.length,
              itemBuilder: (c, i) {
                final t = tracks[i];
                return ListTile(
                  onTap: () => player.playTrack(t, contextList: tracks),
                  leading: Icon(Icons.favorite, color: context.colors.primary),
                  title: Text(
                    t.titleOrUnknown,
                    autoDirection: true,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.colors.onSurface),
                  ),
                  subtitle: Text(
                    t.artistOrUnknown,
                    autoDirection: true,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.colors.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  trailing: IconButton(
                    icon: Icon(
                      Icons.more_vert,
                      color: context.colors.onSurfaceVariant,
                    ),
                    onPressed: () => showTrackOptions(context, t),
                  ),
                );
              },
            ),
      floatingActionButton: tracks.isEmpty
          ? null
          : FloatingActionButton(
              onPressed: () => player.playAll(tracks),
              child: const Icon(Icons.play_arrow),
            ),
    );
  }
}

class PlaylistDetailScreen extends StatelessWidget {
  final String playlistId;
  const PlaylistDetailScreen({super.key, required this.playlistId});
  @override
  Widget build(BuildContext context) {
    final playlists = context.watch<PlaylistsProvider>();
    final lib = context.watch<LibraryProvider>();
    final player = context.read<PlayerProvider>();
    final p = playlists.byId(playlistId);
    if (p == null) {
      return Scaffold(
        backgroundColor: context.colors.surface,
        appBar: AppBar(),
        body: const Center(child: Text('القائمة غير موجودة')),
      );
    }
    final tracks = lib.byIds(p.trackIds);
    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(
        title: Text(
          p.name,
          autoDirection: true,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.playlist_add),
            onPressed: () => _addSongs(context, p),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 380;
                final canPlay = tracks.isNotEmpty;
                return Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${tracks.length} صوت',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (compact) ...[
                      IconButton.filledTonal(
                        onPressed: canPlay
                            ? () => player.playAll(tracks)
                            : null,
                        tooltip: tr(context, 'تشغيل'),
                        icon: const Icon(Icons.play_arrow, size: 20),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filledTonal(
                        onPressed: canPlay
                            ? () => player.playAll(tracks, shuffleFirst: true)
                            : null,
                        tooltip: tr(context, 'عشوائي'),
                        icon: const Icon(Icons.shuffle, size: 18),
                      ),
                    ] else ...[
                      TextButton.icon(
                        onPressed: canPlay
                            ? () => player.playAll(tracks)
                            : null,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('تشغيل'),
                      ),
                      TextButton.icon(
                        onPressed: canPlay
                            ? () => player.playAll(tracks, shuffleFirst: true)
                            : null,
                        icon: const Icon(Icons.shuffle),
                        label: const Text('عشوائي'),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          Expanded(
            child: tracks.isEmpty
                ? Center(
                    child: Text(
                      'القائمة فارغة. أضف بعض الأصوات.',
                      style: TextStyle(color: context.colors.onSurfaceVariant),
                    ),
                  )
                : ReorderableListView.builder(
                    itemCount: tracks.length,
                    buildDefaultDragHandles: false,
                    onReorderItem: (oldIndex, newIndex) =>
                        playlists.reorder(p.id, oldIndex, newIndex),
                    itemBuilder: (c, i) {
                      final t = tracks[i];
                      return ListTile(
                        key: ValueKey('${p.id}-${t.id}-$i'),
                        onTap: () => player.playTrack(t, contextList: tracks),
                        leading: ReorderableDragStartListener(
                          index: i,
                          child: Icon(
                            Icons.drag_handle,
                            color: context.colors.outline,
                          ),
                        ),
                        title: Text(
                          t.titleOrUnknown,
                          autoDirection: true,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: context.colors.onSurface),
                        ),
                        subtitle: Text(
                          t.artistOrUnknown,
                          autoDirection: true,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.colors.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                        trailing: IconButton(
                          icon: Icon(
                            Icons.remove_circle_outline,
                            color: context.colors.error,
                          ),
                          onPressed: () => playlists.removeTrack(p.id, t.id),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _addSongs(BuildContext context, Playlist p) {
    final lib = context.read<LibraryProvider>();
    final playlists = context.read<PlaylistsProvider>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surfaceContainerLow,
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          builder: (ctx, scroll) {
            return Column(
              children: [
                const SizedBox(height: 12),
                Text(
                  'إضافة أصوات',
                  style: TextStyle(
                    color: context.colors.onSurface,
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    itemCount: lib.tracks.length,
                    itemBuilder: (c, i) {
                      final t = lib.tracks[i];
                      final added = p.trackIds.contains(t.id);
                      return ListTile(
                        title: Text(
                          t.titleOrUnknown,
                          autoDirection: true,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: context.colors.onSurface),
                        ),
                        subtitle: Text(
                          t.artistOrUnknown,
                          autoDirection: true,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.colors.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                        trailing: Icon(
                          added ? Icons.check_circle : Icons.add_circle_outline,
                          color: added
                              ? context.colors.success
                              : context.colors.primary,
                        ),
                        onTap: added
                            ? null
                            : () => playlists.addTrack(p.id, t.id),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

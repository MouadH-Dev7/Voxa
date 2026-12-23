import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/widgets/selection_app_bar.dart';
import '../../../core/widgets/track_artwork.dart';
import '../../../providers/import_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/playlists_provider.dart';
import '../../../data/models/models.dart';
import '../../home/screens/home_shell.dart';
import '../../import/screens/import_center_screen.dart';

enum _SortMode {
  newest('الأحدث إضافة'),
  name('الاسم'),
  artist('الفنان');

  final String label;
  const _SortMode(this.label);
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  String _query = '';
  _SortMode _sort = _SortMode.newest;
  final Set<int> _selectedTrackIds = <int>{};

  void _startTrackSelection(Track track) {
    if (_selectedTrackIds.contains(track.id)) return;
    setState(() => _selectedTrackIds.add(track.id));
  }

  void _toggleTrackSelection(Track track) {
    setState(() {
      if (!_selectedTrackIds.remove(track.id)) {
        _selectedTrackIds.add(track.id);
      }
    });
  }

  void _clearTrackSelection() {
    if (_selectedTrackIds.isEmpty) return;
    setState(_selectedTrackIds.clear);
  }

  Future<void> _deleteSelectedTracks(
    BuildContext context,
    List<Track> selectedTracks,
  ) async {
    if (selectedTracks.isEmpty) return;
    final confirmed = await _confirmAndDeleteTracks(context, selectedTracks);
    if (!confirmed || !mounted) return;
    _clearTrackSelection();
  }

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Select only the fields this screen renders: other LibraryProvider
    // notifications (e.g. error/permission flags) no longer rebuild the tabs.
    final lib = context.read<LibraryProvider>();
    final tracks = context.select<LibraryProvider, List<Track>>(
      (provider) => provider.tracks,
    );
    final loading = context.select<LibraryProvider, bool>(
      (provider) => provider.loading,
    );
    final player = context.read<PlayerProvider>();
    final visibleTracks = _sorted(_filtered(tracks));
    final selectedTracks = tracks
        .where((t) => _selectedTrackIds.contains(t.id))
        .toList(growable: false);
    final selectionMode = selectedTracks.isNotEmpty;
    final songsTab = _SongsTab(
      tracks: visibleTracks,
      onRefresh: lib.refresh,
      loading: loading,
      selectionMode: selectionMode,
      selectedIds: _selectedTrackIds,
      onStartSelection: _startTrackSelection,
      onToggleSelection: _toggleTrackSelection,
    );
    // Use Material (not Container) as the painted surface so the ListTiles in
    // the tabs draw their ink on this surface instead of behind it.
    return Material(
      color: AppColors.surface,
      child: Column(
        children: [
          if (selectionMode)
            SizedBox(
              height: kToolbarHeight,
              child: SelectionAppBar(
                count: selectedTracks.length,
                onClose: _clearTrackSelection,
                onSelectAll: visibleTracks.isEmpty
                    ? null
                    : () => setState(() {
                        _selectedTrackIds
                          ..clear()
                          ..addAll(visibleTracks.map((t) => t.id));
                      }),
                actions: [
                  IconButton(
                    tooltip: tr(context, 'حذف المحدد'),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppColors.error,
                    ),
                    onPressed: () =>
                        _deleteSelectedTracks(context, selectedTracks),
                  ),
                ],
              ),
            )
          else
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr(context, 'مكتبة الأصوات'),
                                style: const TextStyle(
                                  color: AppColors.onSurface,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                tr(context, '${tracks.length} صوت محلي'),
                                style: const TextStyle(
                                  color: AppColors.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (loading)
                          const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: TextField(
                      onChanged: (v) => setState(() => _query = v),
                      style: const TextStyle(color: AppColors.onSurface),
                      decoration: InputDecoration(
                        hintText: tr(context, 'ابحث داخل المكتبة...'),
                        prefixIcon: const Icon(
                          Icons.search,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  TabBar(
                    controller: _tab,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    labelStyle: const TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                    ),
                    tabs: [
                      Tab(child: Text(tr(context, 'الأصوات'))),
                      Tab(child: Text(tr(context, 'الألبومات'))),
                      Tab(child: Text(tr(context, 'الفنانون'))),
                      Tab(child: Text(tr(context, 'المجلدات'))),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final compact = constraints.maxWidth < 340;
                        final canShuffle = tracks.isNotEmpty;
                        final shuffle = canShuffle
                            ? () => player.playAll(
                                _filtered(tracks),
                                shuffleFirst: true,
                              )
                            : null;
                        final sortChip = PopupMenuButton<_SortMode>(
                          initialValue: _sort,
                          onSelected: (v) => setState(() => _sort = v),
                          color: AppColors.surfaceContainerHigh,
                          itemBuilder: (_) => [
                            for (final mode in _SortMode.values)
                              PopupMenuItem(
                                value: mode,
                                child: Text(tr(context, mode.label)),
                              ),
                          ],
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainer,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.outlineVariant,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.sort_rounded,
                                  size: 18,
                                  color: AppColors.onSurfaceVariant,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Text(
                                      '${tr(context, 'ترتيب')}: ${tr(context, _sort.label)}',
                                      maxLines: 1,
                                      softWrap: false,
                                      style: const TextStyle(
                                        color: AppColors.onSurfaceVariant,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                        // Let the sort chip keep its full label; the shuffle
                        // action wraps onto its own line when both do not fit.
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            sortChip,
                            if (compact)
                              IconButton(
                                onPressed: shuffle,
                                tooltip: tr(context, 'تشغيل عشوائي'),
                                style: IconButton.styleFrom(
                                  foregroundColor: AppColors.primary,
                                  backgroundColor: AppColors.surfaceContainer,
                                  side: const BorderSide(
                                    color: AppColors.outlineVariant,
                                  ),
                                  minimumSize: const Size(44, 40),
                                ),
                                icon: const Icon(
                                  Icons.shuffle_rounded,
                                  size: 18,
                                ),
                              )
                            else
                              TextButton.icon(
                                onPressed: shuffle,
                                icon: const Icon(
                                  Icons.shuffle_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  tr(context, 'تشغيل عشوائي'),
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.primary,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  minimumSize: const Size(0, 40),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: selectionMode
                ? songsTab
                : TabBarView(
                    controller: _tab,
                    children: [
                      songsTab,
                      _AlbumsTab(
                        tracks: _filtered(tracks),
                        onRefresh: lib.refresh,
                      ),
                      _ArtistsTab(
                        tracks: _filtered(tracks),
                        onRefresh: lib.refresh,
                      ),
                      _FoldersTab(
                        tracks: _filtered(tracks),
                        onRefresh: lib.refresh,
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  List<Track> _filtered(List<Track> tracks) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return tracks;
    return tracks
        .where(
          (t) =>
              t.title.toLowerCase().contains(q) ||
              t.artist.toLowerCase().contains(q) ||
              t.album.toLowerCase().contains(q),
        )
        .toList();
  }

  List<Track> _sorted(List<Track> tracks) {
    final list = List<Track>.from(tracks);
    switch (_sort) {
      case _SortMode.name:
        list.sort((a, b) => a.titleOrUnknown.compareTo(b.titleOrUnknown));
      case _SortMode.artist:
        list.sort((a, b) => a.artistOrUnknown.compareTo(b.artistOrUnknown));
      case _SortMode.newest:
        list.sort((a, b) => (b.dateAdded ?? 0).compareTo(a.dateAdded ?? 0));
    }
    return list;
  }
}

class _SongsTab extends StatelessWidget {
  final List<Track> tracks;
  final Future<void> Function() onRefresh;
  final bool loading;
  final bool selectionMode;
  final Set<int> selectedIds;
  final ValueChanged<Track> onStartSelection;
  final ValueChanged<Track> onToggleSelection;
  const _SongsTab({
    required this.tracks,
    required this.onRefresh,
    required this.loading,
    this.selectionMode = false,
    this.selectedIds = const <int>{},
    required this.onStartSelection,
    required this.onToggleSelection,
  });

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerProvider>();
    final showEmpty = tracks.isEmpty && !loading && !selectionMode;
    final headerCount = selectionMode ? 0 : 1;
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.primary,
      backgroundColor: AppColors.surfaceContainer,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        // Header (playlists, favorites, recently played) + songs or empty CTA.
        itemCount: headerCount + (showEmpty ? 1 : tracks.length),
        padding: const EdgeInsets.only(bottom: 96),
        itemBuilder: (context, i) {
          if (!selectionMode && i == 0) {
            return const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: HomeSections(),
            );
          }
          if (showEmpty) {
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(
                    Icons.library_music_outlined,
                    size: 56,
                    color: AppColors.outline,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'لا توجد أصوات لعرضها',
                    style: TextStyle(
                      color: AppColors.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'تأكد من منح الإذن أو أضف ملفات صوتية إلى جهازك.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ImportCenterScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(tr(context, 'استيراد وسائط')),
                  ),
                ],
              ),
            );
          }
          final t = tracks[selectionMode ? i : i - 1];
          final isSelected = selectionMode && selectedIds.contains(t.id);
          return ListTile(
            key: ValueKey('track-${t.id}'),
            onTap: selectionMode
                ? () => onToggleSelection(t)
                : () => player.playTrack(t, contextList: tracks),
            onLongPress: selectionMode
                ? () => onToggleSelection(t)
                : () => onStartSelection(t),
            selected: isSelected,
            selectedTileColor: AppColors.primaryContainer.withValues(
              alpha: 0.20,
            ),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: TrackArtwork(
                id: t.id,
                width: 48,
                height: 48,
                placeholder: Container(
                  width: 48,
                  height: 48,
                  color: AppColors.surfaceContainerHigh,
                  child: const Icon(Icons.music_note, color: AppColors.primary),
                ),
              ),
            ),
            title: Text(
              t.titleOrUnknown,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              '${t.artistOrUnknown} • ${_fmt(t.duration)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            trailing: selectionMode
                ? Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: isSelected
                        ? AppColors.primary
                        : AppColors.onSurfaceVariant,
                  )
                : IconButton(
                    icon: const Icon(
                      Icons.more_vert,
                      color: AppColors.onSurfaceVariant,
                    ),
                    onPressed: () => showTrackOptions(context, t),
                  ),
          );
        },
      ),
    );
  }
}

class _AlbumsTab extends StatelessWidget {
  final List<Track> tracks;
  final Future<void> Function() onRefresh;
  const _AlbumsTab({required this.tracks, required this.onRefresh});
  @override
  Widget build(BuildContext context) {
    final albums = <String, List<Track>>{};
    for (final t in tracks) {
      albums.putIfAbsent(t.albumOrUnknown, () => []).add(t);
    }
    final entries = albums.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    if (entries.isEmpty) {
      return const Center(
        child: Text(
          'لا توجد ألبومات',
          style: TextStyle(color: AppColors.onSurfaceVariant),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.primary,
      backgroundColor: AppColors.surfaceContainer,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final e = entries[i];
          final art = e.value.first;
          return ListTile(
            key: ValueKey('album-${e.key}'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => _TrackGroupScreen(
                  title: e.key,
                  subtitle: '${e.value.length} صوت',
                  tracks: e.value,
                ),
              ),
            ),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: TrackArtwork(
                id: art.id,
                width: 52,
                height: 52,
                placeholder: Container(
                  width: 52,
                  height: 52,
                  color: AppColors.surfaceContainerHigh,
                  child: const Icon(Icons.album, color: AppColors.primary),
                ),
              ),
            ),
            title: Text(
              e.key,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              tr(
                context,
                '${e.value.first.artistOrUnknown} • ${e.value.length} صوت',
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            trailing: Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
              color: AppColors.onSurfaceVariant,
            ),
          );
        },
      ),
    );
  }
}

class _ArtistsTab extends StatelessWidget {
  final List<Track> tracks;
  final Future<void> Function() onRefresh;
  const _ArtistsTab({required this.tracks, required this.onRefresh});
  @override
  Widget build(BuildContext context) {
    final map = <String, List<Track>>{};
    for (final t in tracks) {
      map.putIfAbsent(t.artistOrUnknown, () => []).add(t);
    }
    final entries = map.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    if (entries.isEmpty) {
      return const Center(
        child: Text(
          'لا يوجد فنانون',
          style: TextStyle(color: AppColors.onSurfaceVariant),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.primary,
      backgroundColor: AppColors.surfaceContainer,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final e = entries[i];
          final art = e.value.first;
          return ListTile(
            key: ValueKey('artist-${e.key}'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => _TrackGroupScreen(
                  title: e.key,
                  subtitle: '${e.value.length} صوت',
                  tracks: e.value,
                ),
              ),
            ),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: TrackArtwork(
                id: art.id,
                width: 52,
                height: 52,
                placeholder: Container(
                  width: 52,
                  height: 52,
                  color: AppColors.surfaceContainerHigh,
                  child: const Icon(Icons.person, color: AppColors.primary),
                ),
              ),
            ),
            title: Text(
              e.key,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              tr(context, '${e.value.length} صوت'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            trailing: Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
              color: AppColors.onSurfaceVariant,
            ),
          );
        },
      ),
    );
  }
}

class _FoldersTab extends StatelessWidget {
  final List<Track> tracks;
  final Future<void> Function() onRefresh;
  const _FoldersTab({required this.tracks, required this.onRefresh});
  @override
  Widget build(BuildContext context) {
    final map = <String, List<Track>>{};
    for (final t in tracks) {
      final key = t.albumOrUnknown; // simple grouping; real folder path not always available from content URI
      map.putIfAbsent(key, () => []).add(t);
    }
    final entries = map.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    if (entries.isEmpty) {
      return const Center(
        child: Text(
          'لا توجد مجلدات',
          style: TextStyle(color: AppColors.onSurfaceVariant),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.primary,
      backgroundColor: AppColors.surfaceContainer,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final e = entries[i];
          return ListTile(
            key: ValueKey('folder-${e.key}'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => _TrackGroupScreen(
                  title: e.key,
                  subtitle: 'مجلد • ${e.value.length} ملف',
                  tracks: e.value,
                ),
              ),
            ),
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.folder, color: AppColors.primary),
            ),
            title: Text(
              e.key,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              tr(context, '${e.value.length} ملف صوتي'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            trailing: Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
              color: AppColors.onSurfaceVariant,
            ),
          );
        },
      ),
    );
  }
}

class _TrackGroupScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  final List<Track> tracks;
  const _TrackGroupScreen({
    required this.title,
    required this.subtitle,
    required this.tracks,
  });
  @override
  State<_TrackGroupScreen> createState() => _TrackGroupScreenState();
}

class _TrackGroupScreenState extends State<_TrackGroupScreen> {
  final Set<int> _selectedIds = <int>{};

  void _start(int id) {
    if (_selectedIds.contains(id)) return;
    setState(() => _selectedIds.add(id));
  }

  void _toggle(int id) {
    setState(() {
      if (!_selectedIds.remove(id)) _selectedIds.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerProvider>();
    final libraryTracks = context.select<LibraryProvider, List<Track>>(
      (lib) => lib.tracks,
    );
    // Only show the tracks belonging to this album/artist/folder, and keep
    // them in sync when a file is deleted from the library.
    final currentIds = {for (final t in libraryTracks) t.id};
    final visibleTracks = widget.tracks
        .where((t) => currentIds.contains(t.id))
        .toList();
    final selectedTracks = visibleTracks
        .where((t) => _selectedIds.contains(t.id))
        .toList(growable: false);
    final selectionMode = selectedTracks.isNotEmpty;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: selectionMode
          ? SelectionAppBar(
              count: selectedTracks.length,
              onClose: () => setState(_selectedIds.clear),
              onSelectAll: visibleTracks.isEmpty
                  ? null
                  : () => setState(() {
                      _selectedIds
                        ..clear()
                        ..addAll(visibleTracks.map((t) => t.id));
                    }),
              actions: [
                IconButton(
                  tooltip: tr(context, 'حذف المحدد'),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.error,
                  ),
                  onPressed: () async {
                    final confirmed = await _confirmAndDeleteTracks(
                      context,
                      selectedTracks,
                    );
                    if (!confirmed || !mounted) return;
                    setState(_selectedIds.clear);
                  },
                ),
              ],
            )
          : AppBar(
              title: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Text(
                  widget.title,
                  autoDirection: true,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 18, height: 1.15),
                ),
              ),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr(
                      context,
                      visibleTracks.length == widget.tracks.length
                          ? widget.subtitle
                          : '${visibleTracks.length} صوت',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: visibleTracks.isEmpty
                      ? null
                      : () => player.playAll(visibleTracks),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('تشغيل'),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: visibleTracks.isEmpty
                      ? null
                      : () => player.playAll(visibleTracks, shuffleFirst: true),
                  icon: const Icon(Icons.shuffle),
                  label: const Text('عشوائي'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: visibleTracks.length,
              itemBuilder: (context, i) {
                final t = visibleTracks[i];
                final isSelected = selectionMode && _selectedIds.contains(t.id);
                return ListTile(
                  key: ValueKey('group-track-${t.id}'),
                  onTap: selectionMode
                      ? () => _toggle(t.id)
                      : () => player.playTrack(t, contextList: visibleTracks),
                  onLongPress: selectionMode
                      ? () => _toggle(t.id)
                      : () => _start(t.id),
                  selected: isSelected,
                  selectedTileColor: AppColors.primaryContainer.withValues(
                    alpha: 0.20,
                  ),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: TrackArtwork(
                      id: t.id,
                      width: 48,
                      height: 48,
                      placeholder: Container(
                        width: 48,
                        height: 48,
                        color: AppColors.surfaceContainerHigh,
                        child: const Icon(
                          Icons.music_note,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                  title: Text(
                    t.titleOrUnknown,
                    autoDirection: true,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.onSurface),
                  ),
                  subtitle: Text(
                    t.artistOrUnknown,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  trailing: selectionMode
                      ? Icon(
                          isSelected
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.onSurfaceVariant,
                        )
                      : IconButton(
                          icon: const Icon(
                            Icons.more_vert,
                            color: AppColors.onSurfaceVariant,
                          ),
                          onPressed: () => showTrackOptions(context, t),
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> _confirmAndDeleteTracks(
  BuildContext context,
  List<Track> selectedTracks,
) async {
  if (selectedTracks.isEmpty) return false;
  final library = context.read<LibraryProvider>();
  final player = context.read<PlayerProvider>();
  PlaylistsProvider? playlists;
  try {
    playlists = context.read<PlaylistsProvider>();
  } catch (_) {}
  ImportProvider? imports;
  try {
    imports = context.read<ImportProvider?>();
  } catch (_) {}
  final messenger = ScaffoldMessenger.maybeOf(context);

  final contentMessage = selectedTracks.length == 1
      ? 'سيتم حذف ملف صوتي واحد نهائيًا من الجهاز وإزالته من مكتبة Voxa وقوائم التشغيل. هل تريد المتابعة؟'
      : 'سيتم حذف ${selectedTracks.length} ملف صوتي نهائيًا من الجهاز وإزالتها من مكتبة Voxa وقوائم التشغيل. هل تريد المتابعة؟';

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: AppColors.surfaceContainerHigh,
      title: const Text(
        'حذف الأصوات المحددة؟',
        style: TextStyle(color: AppColors.onSurface),
      ),
      content: Text(
        tr(context, contentMessage),
        style: const TextStyle(color: AppColors.onSurfaceVariant),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, false),
          child: const Text('إلغاء'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, true),
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          child: const Text('حذف'),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;

  var deleted = 0;
  var failed = 0;
  Track? lastDeleted;
  for (final track in selectedTracks) {
    final ok = await library.deleteTrack(track);
    if (ok) {
      deleted++;
      lastDeleted = track;
      await player.removeTrackFromQueue(track);
      await playlists?.purgeTrack(track.id);
      imports?.markLocationDeleted(track.uri);
      final mediaUri = track.mediaStoreUri;
      if (mediaUri != null && mediaUri.isNotEmpty && mediaUri != track.uri) {
        imports?.markLocationDeleted(mediaUri);
      }
    } else {
      failed++;
    }
  }

  if (deleted == 1 && failed == 0) {
    messenger?.showSnackBar(
      SnackBar(content: Text('تم حذف "${lastDeleted?.titleOrUnknown ?? ''}"')),
    );
  } else if (deleted > 1 && failed == 0) {
    messenger?.showSnackBar(
      SnackBar(content: Text('تم حذف $deleted من الأصوات')),
    );
  } else if (deleted > 0 && failed > 0) {
    messenger?.showSnackBar(
      SnackBar(content: Text('تم حذف $deleted وفشل $failed')),
    );
  } else {
    messenger?.showSnackBar(
      const SnackBar(content: Text('تعذّر حذف الملف أو تم إلغاء العملية')),
    );
  }
  return true;
}

String _fmt(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

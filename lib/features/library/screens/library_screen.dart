import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/services/library_path_utils.dart';
import '../../../core/widgets/selection_app_bar.dart';
import '../../../core/widgets/track_artwork.dart';
import '../../../providers/import_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/playlists_provider.dart';
import '../../../data/models/models.dart';
import '../../home/screens/home_shell.dart';
import '../../import/screens/import_center_screen.dart';
import '../utils/library_query.dart';
import 'duplicate_tracks_screen.dart';
import 'folder_management_screen.dart';

class _SortMenuValue {
  final LibrarySortMode? mode;
  final bool toggleDirection;

  const _SortMenuValue.sort(LibrarySortMode this.mode)
    : toggleDirection = false;
  const _SortMenuValue.toggle() : mode = null, toggleDirection = true;
}

String librarySourceLabel(LibrarySourceFilter source) {
  switch (source) {
    case LibrarySourceFilter.all:
      return 'الكل';
    case LibrarySourceFilter.imported:
      return 'المستوردة';
    case LibrarySourceFilter.device:
      return 'ملفات الجهاز';
  }
}

String libraryDurationLabel(LibraryDurationFilter duration) {
  switch (duration) {
    case LibraryDurationFilter.any:
      return 'أي مدة';
    case LibraryDurationFilter.short:
      return 'قصيرة (أقل من 5 د)';
    case LibraryDurationFilter.medium:
      return 'متوسطة (5–20 د)';
    case LibraryDurationFilter.long:
      return 'طويلة (أكثر من 20 د)';
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  LibrarySortMode _sort = LibrarySortMode.newest;
  bool _ascending = false;
  LibraryFilters _filters = LibraryFilters.empty;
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
    _searchController.dispose();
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
    final favorites = _watchFavorites();
    final filteredTracks = filterLibraryTracks(
      tracks,
      query: _query,
      filters: _filters,
      isFavorite: (id) => favorites.contains(id),
    );
    final visibleTracks = sortLibraryTracks(
      filteredTracks,
      _sort,
      ascending: _ascending,
    );
    final noMatches = tracks.isNotEmpty && filteredTracks.isEmpty;
    final duplicateCount = lib.duplicateGroups.length;
    final selectedTracks = tracks
        .where((t) => _selectedTrackIds.contains(t.id))
        .toList(growable: false);
    final selectionMode = selectedTracks.isNotEmpty;
    final songsTab = _SongsTab(
      tracks: visibleTracks,
      onRefresh: lib.refresh,
      loading: loading,
      noMatches: noMatches,
      onReset: _resetFilters,
      selectionMode: selectionMode,
      selectedIds: _selectedTrackIds,
      onStartSelection: _startTrackSelection,
      onToggleSelection: _toggleTrackSelection,
    );
    // Use Material (not Container) as the painted surface so the ListTiles in
    // the tabs draw their ink on this surface instead of behind it.
    return Material(
      color: context.colors.surface,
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
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: context.colors.error,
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
                                style: TextStyle(
                                  color: context.colors.onSurface,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                tr(context, '${tracks.length} صوت محلي'),
                                style: TextStyle(
                                  color: context.colors.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: tr(context, 'إدارة مجلدات الفحص'),
                          visualDensity: VisualDensity.compact,
                          onPressed: _openFolderManagement,
                          icon: Icon(
                            Icons.folder_open_rounded,
                            color: context.colors.primary,
                          ),
                        ),
                        IconButton(
                          tooltip: tr(context, 'الملفات المكررة'),
                          visualDensity: VisualDensity.compact,
                          onPressed: _openDuplicates,
                          icon: Badge(
                            isLabelVisible: duplicateCount > 0,
                            label: Text('$duplicateCount'),
                            backgroundColor: context.colors.primary,
                            textColor: context.colors.onPrimary,
                            child: Icon(
                              Icons.copy_all_rounded,
                              color: context.colors.primary,
                            ),
                          ),
                        ),
                        if (loading)
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: context.colors.primary,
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
                      controller: _searchController,
                      onChanged: (v) => setState(() => _query = v),
                      textInputAction: TextInputAction.search,
                      style: TextStyle(color: context.colors.onSurface),
                      decoration: InputDecoration(
                        hintText: tr(context, 'ابحث داخل المكتبة...'),
                        prefixIcon: Icon(
                          Icons.search,
                          color: context.colors.onSurfaceVariant,
                        ),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: tr(context, 'مسح البحث'),
                                onPressed: _clearSearch,
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: context.colors.onSurfaceVariant,
                                ),
                              ),
                      ),
                    ),
                  ),
                  if (_filters.isActive) _activeFiltersRow(context),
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
                        final canShuffle = filteredTracks.isNotEmpty;
                        final shuffle = canShuffle
                            ? () => player.playAll(
                                filteredTracks,
                                shuffleFirst: true,
                              )
                            : null;
                        final sortChip = PopupMenuButton<_SortMenuValue>(
                          tooltip: tr(context, 'ترتيب'),
                          onSelected: (v) {
                            if (v.toggleDirection) {
                              setState(() => _ascending = !_ascending);
                            } else if (v.mode != null) {
                              _selectSort(v.mode!);
                            }
                          },
                          color: context.colors.surfaceContainerHigh,
                          itemBuilder: (menuContext) => [
                            for (final mode in LibrarySortMode.values)
                              PopupMenuItem(
                                value: _SortMenuValue.sort(mode),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 22,
                                      child: mode == _sort
                                          ? Icon(
                                              Icons.check_rounded,
                                              size: 18,
                                              color: context.colors.primary,
                                            )
                                          : null,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(tr(context, mode.label)),
                                    ),
                                  ],
                                ),
                              ),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              value: const _SortMenuValue.toggle(),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.swap_vert_rounded,
                                    size: 18,
                                    color: context.colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(tr(context, 'عكس الاتجاه')),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: context.colors.surfaceContainer,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: context.colors.outlineVariant,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.sort_rounded,
                                  size: 18,
                                  color: context.colors.onSurfaceVariant,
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
                                      style: TextStyle(
                                        color: context.colors.onSurfaceVariant,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  _ascending
                                      ? Icons.arrow_upward_rounded
                                      : Icons.arrow_downward_rounded,
                                  size: 16,
                                  color: context.colors.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        );
                        final filterButton = OutlinedButton.icon(
                          onPressed: () => _openFilterSheet(tracks),
                          icon: const Icon(Icons.tune_rounded, size: 18),
                          label: Text(
                            tr(
                              context,
                              _filters.activeCount > 0
                                  ? 'تصفية (${_filters.activeCount})'
                                  : 'تصفية',
                            ),
                            maxLines: 1,
                            softWrap: false,
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _filters.isActive
                                ? context.colors.primary
                                : context.colors.onSurfaceVariant,
                            backgroundColor: context.colors.surfaceContainer,
                            side: BorderSide(
                              color: _filters.isActive
                                  ? context.colors.primary
                                  : context.colors.outlineVariant,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            minimumSize: const Size(0, 40),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        );
                        // Let the sort chip keep its full label; the actions
                        // wrap onto their own line when both do not fit.
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            sortChip,
                            filterButton,
                            if (compact)
                              IconButton(
                                onPressed: shuffle,
                                tooltip: tr(context, 'تشغيل عشوائي'),
                                style: IconButton.styleFrom(
                                  foregroundColor: context.colors.primary,
                                  backgroundColor:
                                      context.colors.surfaceContainer,
                                  side: BorderSide(
                                    color: context.colors.outlineVariant,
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
                                  foregroundColor: context.colors.primary,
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
                        tracks: filteredTracks,
                        onRefresh: lib.refresh,
                        noMatches: noMatches,
                      ),
                      _ArtistsTab(
                        tracks: filteredTracks,
                        onRefresh: lib.refresh,
                        noMatches: noMatches,
                      ),
                      _FoldersTab(
                        tracks: filteredTracks,
                        onRefresh: lib.refresh,
                        noMatches: noMatches,
                        onExcludeFolder: _excludeFolder,
                        onRestrictFolder: _restrictFolder,
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Set<int> _watchFavorites() {
    try {
      return context.watch<PlaylistsProvider>().favorites;
    } catch (_) {
      return const <int>{};
    }
  }

  bool _defaultAscending(LibrarySortMode mode) {
    switch (mode) {
      case LibrarySortMode.newest:
      case LibrarySortMode.duration:
        return false;
      case LibrarySortMode.oldest:
      case LibrarySortMode.name:
      case LibrarySortMode.artist:
      case LibrarySortMode.album:
      case LibrarySortMode.folder:
      case LibrarySortMode.format:
        return true;
    }
  }

  void _selectSort(LibrarySortMode mode) {
    setState(() {
      _sort = mode;
      _ascending = _defaultAscending(mode);
    });
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _filters = LibraryFilters.empty;
    });
  }

  void _openFolderManagement() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const FolderManagementScreen()));
  }

  void _openDuplicates() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const DuplicateTracksScreen()));
  }

  Future<void> _openFilterSheet(List<Track> tracks) async {
    final formats = _availableFormats(tracks);
    final result = await showModalBottomSheet<LibraryFilters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.colors.surfaceContainer,
      builder: (_) => _LibraryFilterSheet(initial: _filters, formats: formats),
    );
    if (result != null && mounted) {
      setState(() => _filters = result);
    }
  }

  List<String> _availableFormats(List<Track> tracks) {
    final formats = <String>{};
    for (final track in tracks) {
      final format = trackFormatKey(track);
      if (format.isNotEmpty) formats.add(format);
    }
    final list = formats.toList()..sort();
    return list;
  }

  Future<void> _excludeFolder(String folder) async {
    final library = context.read<LibraryProvider>();
    await library.addExcludedFolder(folder);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        persist: false,
        content: Text(tr(context, 'تم استبعاد المجلد من المكتبة.')),
        action: SnackBarAction(
          label: tr(context, 'تراجع'),
          onPressed: () => library.removeExcludedFolder(folder),
        ),
      ),
    );
  }

  Future<void> _restrictFolder(String folder) async {
    final library = context.read<LibraryProvider>();
    await library.setIncludedFolderOnly(folder);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        persist: false,
        content: Text(tr(context, 'تم تحديث قواعد المجلدات.')),
      ),
    );
  }

  Widget _activeFiltersRow(BuildContext context) {
    final chips = <Widget>[];
    void addChip(String label, LibraryFilters next) {
      chips.add(
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: InputChip(
            label: Text(tr(context, label)),
            onDeleted: () => setState(() => _filters = next),
            deleteIcon: const Icon(Icons.close_rounded, size: 16),
            visualDensity: VisualDensity.compact,
          ),
        ),
      );
    }

    if (_filters.favoritesOnly) {
      addChip('المفضلة فقط', _filters.copyWith(favoritesOnly: false));
    }
    if (_filters.source != LibrarySourceFilter.all) {
      addChip(
        librarySourceLabel(_filters.source),
        _filters.copyWith(source: LibrarySourceFilter.all),
      );
    }
    if (_filters.duration != LibraryDurationFilter.any) {
      addChip(
        libraryDurationLabel(_filters.duration),
        _filters.copyWith(duration: LibraryDurationFilter.any),
      );
    }
    if (_filters.format.isNotEmpty) {
      addChip(
        _filters.format == 'other'
            ? tr(context, 'أخرى')
            : _filters.format.toUpperCase(),
        _filters.copyWith(format: ''),
      );
    }
    chips.add(
      ActionChip(
        onPressed: _resetFilters,
        avatar: const Icon(Icons.filter_alt_off_outlined, size: 16),
        label: Text(tr(context, 'إعادة تعيين')),
        visualDensity: VisualDensity.compact,
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
      child: Row(children: chips),
    );
  }
}

class _LibraryFilterSheet extends StatefulWidget {
  final LibraryFilters initial;
  final List<String> formats;

  const _LibraryFilterSheet({required this.initial, required this.formats});

  @override
  State<_LibraryFilterSheet> createState() => _LibraryFilterSheetState();
}

class _LibraryFilterSheetState extends State<_LibraryFilterSheet> {
  late LibraryFilters _draft;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
  }

  void _apply() => Navigator.pop(context, _draft);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final height = MediaQuery.sizeOf(context).height;
    Widget chip(String label, bool selected, VoidCallback onTap) {
      return ChoiceChip(
        label: Text(tr(context, label)),
        selected: selected,
        onSelected: (_) => onTap(),
      );
    }

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * 0.86),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'تصفية المكتبة',
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          setState(() => _draft = LibraryFilters.empty),
                      child: const Text('إعادة تعيين'),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          chip(
                            'المفضلة فقط',
                            _draft.favoritesOnly,
                            () => setState(
                              () => _draft = _draft.copyWith(
                                favoritesOnly: !_draft.favoritesOnly,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const _FilterSectionTitle('المصدر'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final source in LibrarySourceFilter.values)
                            chip(
                              librarySourceLabel(source),
                              _draft.source == source,
                              () => setState(
                                () => _draft = _draft.copyWith(source: source),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const _FilterSectionTitle('المدة'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final duration in LibraryDurationFilter.values)
                            chip(
                              libraryDurationLabel(duration),
                              _draft.duration == duration,
                              () => setState(
                                () => _draft = _draft.copyWith(
                                  duration: duration,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (widget.formats.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const _FilterSectionTitle('الصيغة'),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            chip(
                              'كل الصيغ',
                              _draft.format.isEmpty,
                              () => setState(
                                () => _draft = _draft.copyWith(format: ''),
                              ),
                            ),
                            for (final format in widget.formats)
                              chip(
                                format == 'other'
                                    ? tr(context, 'أخرى')
                                    : format.toUpperCase(),
                                _draft.format == format,
                                () => setState(
                                  () =>
                                      _draft = _draft.copyWith(format: format),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _apply,
                    child: const Text('تطبيق الفلاتر'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterSectionTitle extends StatelessWidget {
  final String label;
  const _FilterSectionTitle(this.label);

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        color: context.colors.onSurface,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _SongsTab extends StatelessWidget {
  final List<Track> tracks;
  final Future<void> Function() onRefresh;
  final bool loading;
  final bool noMatches;
  final VoidCallback? onReset;
  final bool selectionMode;
  final Set<int> selectedIds;
  final ValueChanged<Track> onStartSelection;
  final ValueChanged<Track> onToggleSelection;
  const _SongsTab({
    required this.tracks,
    required this.onRefresh,
    required this.loading,
    this.noMatches = false,
    this.onReset,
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
      color: context.colors.primary,
      backgroundColor: context.colors.surfaceContainer,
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
            if (noMatches) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      Icons.search_off_rounded,
                      size: 56,
                      color: context.colors.outline,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr(context, 'لا توجد نتائج مطابقة للبحث.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (onReset != null) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: onReset,
                        icon: const Icon(
                          Icons.filter_alt_off_outlined,
                          size: 18,
                        ),
                        label: Text(tr(context, 'إعادة تعيين')),
                      ),
                    ],
                  ],
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(
                    Icons.library_music_outlined,
                    size: 56,
                    color: context.colors.outline,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'لا توجد أصوات لعرضها',
                    style: TextStyle(
                      color: context.colors.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'تأكد من منح الإذن أو أضف ملفات صوتية إلى جهازك.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.colors.onSurfaceVariant),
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
            selectedTileColor: context.colors.primaryContainer.withValues(
              alpha: 0.20,
            ),
            minVerticalPadding: 4,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 2,
            ),
            visualDensity: const VisualDensity(vertical: -1),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: TrackArtwork(
                id: t.id,
                width: 56,
                height: 56,
                placeholder: Container(
                  width: 56,
                  height: 56,
                  color: context.colors.surfaceContainerHigh,
                  child: Icon(Icons.music_note, color: context.colors.primary),
                ),
              ),
            ),
            title: Text(
              t.titleOrUnknown,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              '${t.artistOrUnknown} • ${_fmt(t.duration)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            trailing: selectionMode
                ? Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: isSelected
                        ? context.colors.primary
                        : context.colors.onSurfaceVariant,
                  )
                : IconButton(
                    icon: Icon(
                      Icons.more_vert,
                      color: context.colors.onSurfaceVariant,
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
  final bool noMatches;
  const _AlbumsTab({
    required this.tracks,
    required this.onRefresh,
    this.noMatches = false,
  });
  @override
  Widget build(BuildContext context) {
    final albums = <String, List<Track>>{};
    for (final t in tracks) {
      albums.putIfAbsent(t.albumOrUnknown, () => []).add(t);
    }
    final entries = albums.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    if (entries.isEmpty) {
      return Center(
        child: Text(
          noMatches ? 'لا توجد نتائج مطابقة للبحث.' : 'لا توجد ألبومات',
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: context.colors.primary,
      backgroundColor: context.colors.surfaceContainer,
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
                  color: context.colors.surfaceContainerHigh,
                  child: Icon(Icons.album, color: context.colors.primary),
                ),
              ),
            ),
            title: Text(
              e.key,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.onSurface,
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
              style: TextStyle(
                color: context.colors.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            trailing: Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
              color: context.colors.onSurfaceVariant,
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
  final bool noMatches;
  const _ArtistsTab({
    required this.tracks,
    required this.onRefresh,
    this.noMatches = false,
  });
  @override
  Widget build(BuildContext context) {
    final map = <String, List<Track>>{};
    for (final t in tracks) {
      map.putIfAbsent(t.artistOrUnknown, () => []).add(t);
    }
    final entries = map.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    if (entries.isEmpty) {
      return Center(
        child: Text(
          noMatches ? 'لا توجد نتائج مطابقة للبحث.' : 'لا يوجد فنانون',
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: context.colors.primary,
      backgroundColor: context.colors.surfaceContainer,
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
                  color: context.colors.surfaceContainerHigh,
                  child: Icon(Icons.person, color: context.colors.primary),
                ),
              ),
            ),
            title: Text(
              e.key,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              tr(context, '${e.value.length} صوت'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            trailing: Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
              color: context.colors.onSurfaceVariant,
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
  final bool noMatches;
  final Future<void> Function(String folder) onExcludeFolder;
  final Future<void> Function(String folder) onRestrictFolder;
  const _FoldersTab({
    required this.tracks,
    required this.onRefresh,
    this.noMatches = false,
    required this.onExcludeFolder,
    required this.onRestrictFolder,
  });

  @override
  Widget build(BuildContext context) {
    final map = <String, List<Track>>{};
    for (final t in tracks) {
      // Group by the real filesystem folder when MediaStore/SAF exposed one.
      // Opaque content URIs without a path are grouped separately instead of
      // pretending the album name is a folder.
      final key = realFolderPathForTrack(t) ?? '';
      map.putIfAbsent(key, () => []).add(t);
    }
    final entries = map.entries.toList()
      ..sort((a, b) {
        if (a.key.isEmpty != b.key.isEmpty) return a.key.isEmpty ? 1 : -1;
        return normalizeSearchText(folderNameFromPath(a.key))
            .compareTo(normalizeSearchText(folderNameFromPath(b.key)));
      });
    if (entries.isEmpty) {
      return Center(
        child: Text(
          noMatches ? 'لا توجد نتائج مطابقة للبحث.' : 'لا توجد مجلدات',
          textAlign: TextAlign.center,
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: context.colors.primary,
      backgroundColor: context.colors.surfaceContainer,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final e = entries[i];
          final real = e.key;
          final name = real.isEmpty
              ? tr(context, 'مجلد غير معروف')
              : folderNameFromPath(real);
          return ListTile(
            key: ValueKey('folder-${real.isEmpty ? '__unknown__' : real}'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => _TrackGroupScreen(
                  title: name,
                  subtitle: '${e.value.length} ملف صوتي',
                  tracks: e.value,
                ),
              ),
            ),
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: context.colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                real.isEmpty ? Icons.folder_off_outlined : Icons.folder_rounded,
                color: context.colors.primary,
              ),
            ),
            title: Text(
              name,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, '${e.value.length} ملف صوتي'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
                if (real.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    real,
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.colors.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
            trailing: real.isEmpty
                ? Icon(
                    Directionality.of(context) == TextDirection.rtl
                        ? Icons.chevron_left
                        : Icons.chevron_right,
                    color: context.colors.onSurfaceVariant,
                  )
                : PopupMenuButton<String>(
                    tooltip: tr(context, 'خيارات المجلد'),
                    icon: Icon(
                      Icons.more_vert,
                      color: context.colors.onSurfaceVariant,
                    ),
                    onSelected: (value) {
                      if (value == 'exclude') {
                        onExcludeFolder(real);
                      } else if (value == 'only') {
                        onRestrictFolder(real);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'only',
                        child: Text(tr(context, 'قصر الفحص على هذا المجلد')),
                      ),
                      PopupMenuItem(
                        value: 'exclude',
                        child: Text(tr(context, 'استبعاد من الفحص')),
                      ),
                    ],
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
      backgroundColor: context.colors.surface,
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
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: context.colors.error,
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
                    style: TextStyle(color: context.colors.onSurfaceVariant),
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
                  selectedTileColor: context.colors.primaryContainer.withValues(
                    alpha: 0.20,
                  ),
                  minVerticalPadding: 4,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 2,
                  ),
                  visualDensity: const VisualDensity(vertical: -1),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: TrackArtwork(
                      id: t.id,
                      width: 56,
                      height: 56,
                      placeholder: Container(
                        width: 56,
                        height: 56,
                        color: context.colors.surfaceContainerHigh,
                        child: Icon(
                          Icons.music_note,
                          color: context.colors.primary,
                        ),
                      ),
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.colors.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  trailing: selectionMode
                      ? Icon(
                          isSelected
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: isSelected
                              ? context.colors.primary
                              : context.colors.onSurfaceVariant,
                        )
                      : IconButton(
                          icon: Icon(
                            Icons.more_vert,
                            color: context.colors.onSurfaceVariant,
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
      backgroundColor: context.colors.surfaceContainerHigh,
      title: Text(
        'حذف الأصوات المحددة؟',
        style: TextStyle(color: context.colors.onSurface),
      ),
      content: Text(
        tr(context, contentMessage),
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
      SnackBar(
        duration: Duration(seconds: 2),
        persist: false,
        content: Text('تم حذف "${lastDeleted?.titleOrUnknown ?? ''}"'),
      ),
    );
  } else if (deleted > 1 && failed == 0) {
    messenger?.showSnackBar(
      SnackBar(
        duration: Duration(seconds: 2),
        persist: false,
        content: Text('تم حذف $deleted من الأصوات'),
      ),
    );
  } else if (deleted > 0 && failed > 0) {
    messenger?.showSnackBar(
      SnackBar(
        duration: Duration(seconds: 2),
        persist: false,
        content: Text('تم حذف $deleted وفشل $failed'),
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
  return true;
}

String _fmt(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

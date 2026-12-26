import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/widgets/selection_app_bar.dart';
import '../../../providers/import_provider.dart';
import '../models/video_group.dart';
import '../models/video_item.dart';
import '../providers/video_library_provider.dart';
import '../providers/video_organization_provider.dart';
import '../services/video_delete_service.dart';
import '../services/video_group_playback.dart';
import '../services/video_grouping_engine.dart';
import '../services/video_player_preferences.dart';
import '../utils/video_sorting.dart';
import '../widgets/video_classification_editor.dart';
import '../widgets/video_empty_state.dart';
import '../widgets/video_grid_item.dart';
import '../widgets/video_group_card.dart';
import '../widgets/video_list_item.dart';
import '../widgets/video_permission_state.dart';
import 'video_group_screen.dart';

/// Unified, simple local video library: all videos in one place with
/// automatic smart grouping (toggleable ON/OFF), search, sort, and grid/list.
class VideoLibraryScreen extends StatefulWidget {
  /// The home shell keeps every tab alive in an IndexedStack, so permission is
  /// requested only when this tab actually becomes visible.
  final bool active;

  /// Injectable for widget tests; production uses the MethodChannel service.
  final VideoDeleteService? deleteService;

  const VideoLibraryScreen({super.key, this.active = true, this.deleteService});

  @override
  State<VideoLibraryScreen> createState() => _VideoLibraryScreenState();
}

class _VideoLibraryScreenState extends State<VideoLibraryScreen> {
  static const List<VideoSortMode> _sortOptions = [
    VideoSortMode.dateAddedDesc,
    VideoSortMode.dateModifiedDesc,
    VideoSortMode.nameAsc,
    VideoSortMode.durationDesc,
    VideoSortMode.sizeDesc,
  ];

  final TextEditingController _searchController = TextEditingController();

  VideoLibraryProvider? _library;
  VideoOrganizationProvider? _organization;
  bool _syncScheduled = false;
  final Set<String> _selectedVideoIds = <String>{};

  List<VideoItem> _resolveSelectedVideos(VideoLibraryProvider provider) {
    final byId = {for (final v in provider.allVideos) v.id: v};
    return _selectedVideoIds
        .map((id) => byId[id])
        .whereType<VideoItem>()
        .toList(growable: false);
  }

  void _startSelection(VideoItem video) {
    if (_selectedVideoIds.contains(video.id)) return;
    setState(() => _selectedVideoIds.add(video.id));
  }

  void _toggleSelection(VideoItem video) {
    setState(() {
      if (!_selectedVideoIds.remove(video.id)) {
        _selectedVideoIds.add(video.id);
      }
    });
  }

  void _clearSelection() {
    if (_selectedVideoIds.isEmpty) return;
    setState(_selectedVideoIds.clear);
  }

  void _startGroupSelection(List<VideoItem> videos) {
    if (videos.isEmpty) return;
    setState(() => _selectedVideoIds.addAll(videos.map((v) => v.id)));
  }

  void _toggleGroupSelection(List<VideoItem> videos) {
    if (videos.isEmpty) return;
    final ids = videos.map((v) => v.id).toList(growable: false);
    final allSelected = ids.every(_selectedVideoIds.contains);
    setState(() {
      if (allSelected) {
        _selectedVideoIds.removeAll(ids);
      } else {
        _selectedVideoIds.addAll(ids);
      }
    });
  }

  List<VideoItem> _selectableVideos(
    VideoLibraryProvider provider,
    VideoOrganizationProvider organization,
    VideoSortMode sortMode,
  ) {
    if (!organization.autoGroupEnabled) return provider.videos;
    final grouping = organization.groupingResult;
    if (grouping.byVideoId.isEmpty && provider.allVideos.isNotEmpty) {
      return provider.videos;
    }
    final q = VideoGroupingEngine.normalizeForSearch(provider.query);
    bool matchesVideo(VideoItem v) {
      if (q.isEmpty) return true;
      return VideoGroupingEngine.normalizeForSearch(v.effectiveTitle)
              .contains(q) ||
          VideoGroupingEngine.normalizeForSearch(v.fileName).contains(q) ||
          VideoGroupingEngine.normalizeForSearch(v.displayName).contains(q) ||
          VideoGroupingEngine.normalizeForSearch(v.folderName ?? '')
              .contains(q);
    }

    bool matchesGroup(VideoGroup g) {
      if (q.isEmpty) return true;
      if (VideoGroupingEngine.normalizeForSearch(g.displayName).contains(q)) {
        return true;
      }
      return g.orderedVideos.any(matchesVideo);
    }

    final grouped = grouping.groups
        .where(matchesGroup)
        .expand((g) => g.orderedVideos);
    final ungrouped = grouping.ungrouped.where(matchesVideo);
    final seen = <String>{};
    final result = <VideoItem>[];
    for (final video in [...grouped, ...ungrouped]) {
      if (!seen.add(video.id)) continue;
      result.add(video.withFavorite(provider.isFavorite(video.id)));
    }
    return sortVideos(result, sortMode);
  }

  Widget _buildListItem(
    BuildContext context,
    VideoLibraryProvider provider,
    VideoItem video,
    bool selectionMode,
  ) {
    return VideoListItem(
      key: ValueKey('vlist-${video.id}'),
      video: video,
      selectionMode: selectionMode,
      selected: _selectedVideoIds.contains(video.id),
      onToggleSelected: () => _toggleSelection(video),
      onLongPress: selectionMode
          ? () => _toggleSelection(video)
          : () => _startSelection(video),
      onToggleFavorite: () => provider.toggleFavorite(video),
      onOrganize: () => showVideoClassificationEditor(context, video),
      onDelete: () => _deleteVideo(context, provider, video),
    );
  }

  Widget _buildGridItem(
    BuildContext context,
    VideoLibraryProvider provider,
    VideoItem video,
    bool selectionMode,
  ) {
    return VideoGridItem(
      key: ValueKey('vgrid-${video.id}'),
      video: video,
      selectionMode: selectionMode,
      selected: _selectedVideoIds.contains(video.id),
      onToggleSelected: () => _toggleSelection(video),
      onLongPress: selectionMode
          ? () => _toggleSelection(video)
          : () => _startSelection(video),
      onToggleFavorite: () => provider.toggleFavorite(video),
      onOrganize: () => showVideoClassificationEditor(context, video),
      onDelete: () => _deleteVideo(context, provider, video),
    );
  }

  VideoDeleteService get _deleteService =>
      widget.deleteService ?? MethodChannelVideoDeleteService();

  @override
  void initState() {
    super.initState();
    _bindProviders();
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant VideoLibraryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _scheduleLoad();
      _scheduleOrganizationSync();
    }
  }

  void _bindProviders() {
    final library = context.read<VideoLibraryProvider>();
    final organization = context.read<VideoOrganizationProvider>();
    _library = library;
    _organization = organization;
    library.addListener(_onProvidersChanged);
    organization.addListener(_onProvidersChanged);
  }

  void _onProvidersChanged() {
    if (!mounted || !widget.active) return;
    _scheduleOrganizationSync();
  }

  void _scheduleLoad() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      context.read<VideoLibraryProvider>().ensureLoaded();
    });
  }

  /// Kept out of build(): driven by provider listeners so only actual library
  /// or organization changes schedule a sync. The provider itself skips the
  /// work when its signature is unchanged.
  void _scheduleOrganizationSync() {
    if (!widget.active || _syncScheduled) return;
    final library = _library;
    final organization = _organization;
    if (library == null || organization == null) return;
    if (library.status != VideoLibraryStatus.ready) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted || !widget.active) return;
      organization.syncVideos(
        library.allVideos,
        pruneStaleOverrides: !library.hasLimitedAccess,
      );
    });
  }

  @override
  void dispose() {
    _library?.removeListener(_onProvidersChanged);
    _organization?.removeListener(_onProvidersChanged);
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The header/search/controls only rebuild when one of the fields they
    // actually show changes; the (heavier) video body subscribes separately
    // via Consumer2 below.
    context.select<VideoLibraryProvider, Object>(
      (provider) => (
        provider.allVideos,
        provider.status,
        provider.totalCount,
        provider.isLoading,
        provider.query,
        provider.viewMode,
        provider.sortMode,
        provider.hasLimitedAccess,
      ),
    );
    context.select<VideoOrganizationProvider, Object>(
      (organization) =>
          (organization.autoGroupEnabled, organization.organizing),
    );
    final provider = context.read<VideoLibraryProvider>();
    final organization = context.read<VideoOrganizationProvider>();

    final showControls =
        provider.status == VideoLibraryStatus.ready && provider.totalCount > 0;
    final sortMode = _sortOptions.contains(provider.sortMode)
        ? provider.sortMode
        : _sortOptions.first;
    if (!_sortOptions.contains(provider.sortMode)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) provider.setSortMode(_sortOptions.first);
      });
    }

    final selectedVideos = _resolveSelectedVideos(provider);
    final selectionMode = selectedVideos.isNotEmpty;
    final selectableVideos = _selectableVideos(
      provider,
      organization,
      sortMode,
    );

    return Material(
      color: context.colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (selectionMode)
            SizedBox(
              height: kToolbarHeight,
              child: SelectionAppBar(
                count: selectedVideos.length,
                onClose: _clearSelection,
                onSelectAll: selectableVideos.isEmpty
                    ? null
                    : () => setState(() {
                        _selectedVideoIds
                          ..clear()
                          ..addAll(selectableVideos.map((v) => v.id));
                      }),
                actions: [
                  IconButton(
                    tooltip: tr(context, 'حذف المحدد'),
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: context.colors.error,
                    ),
                    onPressed: () => _deleteSelectedVideos(
                      context,
                      provider,
                      organization,
                      selectedVideos,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(context, 'الفيديو'),
                          style: TextStyle(
                            color: context.colors.onSurface,
                            fontSize: 26,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          provider.status == VideoLibraryStatus.ready
                              ? tr(
                                  context,
                                  'مكتبتك المرئية في مكان واحد • ${provider.totalCount} فيديو',
                                )
                              : tr(context, 'مكتبتك المرئية في مكان واحد'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.colors.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (showControls) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: TextField(
                  controller: _searchController,
                  onChanged: provider.setQuery,
                  style: TextStyle(color: context.colors.onSurface),
                  decoration: InputDecoration(
                    hintText: tr(context, 'ابحث في الفيديوهات...'),
                    hintStyle: TextStyle(
                      color: context.colors.outline,
                      fontSize: 13,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: context.colors.onSurfaceVariant,
                    ),
                    suffixIcon: provider.query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              provider.setQuery('');
                            },
                            icon: Icon(
                              Icons.close_rounded,
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                    filled: true,
                    fillColor: context.colors.surfaceContainerHigh,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: context.colors.outlineVariant,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: context.colors.outlineVariant,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: context.colors.primary),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ViewToggle(
                        mode: provider.viewMode,
                        onChanged: provider.setViewMode,
                      ),
                      const SizedBox(width: 4),
                      FilterChip(
                        selected: organization.autoGroupEnabled,
                        onSelected: (value) =>
                            organization.setAutoGroupEnabled(value),
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: EdgeInsets.zero,
                        avatar: Icon(
                          Icons.workspaces_rounded,
                          size: 14,
                          color: organization.autoGroupEnabled
                              ? context.colors.primary
                              : context.colors.onSurfaceVariant,
                        ),
                        label: const Text(
                          'تجميع تلقائي',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11),
                        ),
                        selectedColor: context.colors.primaryContainer
                            .withValues(alpha: 0.28),
                        backgroundColor: context.colors.surfaceContainer,
                        side: BorderSide(
                          color: organization.autoGroupEnabled
                              ? context.colors.primary
                              : context.colors.outlineVariant.withValues(
                                  alpha: 0.5,
                                ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      _SortMenu(
                        mode: sortMode,
                        options: _sortOptions,
                        onChanged: provider.setSortMode,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (provider.hasLimitedAccess &&
                provider.status == VideoLibraryStatus.ready)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: context.colors.tertiaryContainer.withValues(
                    alpha: 0.18,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: context.colors.tertiary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'الوصول محدود: تظهر الفيديوهات التي سمحت بها فقط.',
                        style: TextStyle(
                          color: context.colors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: provider.requestPermission,
                      child: const Text('إدارة'),
                    ),
                  ],
                ),
              ),
          ],
          if ((provider.isLoading && provider.totalCount > 0) ||
              organization.organizing)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: context.colors.surfaceContainerHigh,
                color: context.colors.primary,
              ),
            ),
          Expanded(
            child: Consumer2<VideoLibraryProvider, VideoOrganizationProvider>(
              builder: (context, library, org, _) => RefreshIndicator(
                onRefresh: library.refresh,
                color: context.colors.primary,
                backgroundColor: context.colors.surfaceContainer,
                child: _buildBody(context, library, org, sortMode),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    VideoLibraryProvider provider,
    VideoOrganizationProvider organization,
    VideoSortMode sortMode,
  ) {
    switch (provider.status) {
      case VideoLibraryStatus.idle:
      case VideoLibraryStatus.loading:
        if (provider.totalCount > 0) {
          return _buildContent(context, provider, organization, sortMode);
        }
        if (!widget.active) return const SizedBox.shrink();
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: context.colors.primary),
              SizedBox(height: 12),
              Text(
                'جارٍ فحص الفيديوهات...',
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        );
      case VideoLibraryStatus.permissionDenied:
        return VideoPermissionState(
          permanentlyDenied: false,
          onRequest: provider.requestPermission,
          onOpenSettings: provider.openSettings,
        );
      case VideoLibraryStatus.permissionPermanentlyDenied:
        return VideoPermissionState(
          permanentlyDenied: true,
          onRequest: provider.requestPermission,
          onOpenSettings: provider.openSettings,
        );
      case VideoLibraryStatus.error:
        return _ErrorState(
          message: provider.errorMessage ?? 'تعذر قراءة مكتبة الفيديو.',
          onRetry: provider.refresh,
        );
      case VideoLibraryStatus.ready:
        if (provider.totalCount == 0) {
          return VideoEmptyState(onScan: provider.refresh);
        }
        return _buildContent(context, provider, organization, sortMode);
    }
  }

  Widget _buildContent(
    BuildContext context,
    VideoLibraryProvider provider,
    VideoOrganizationProvider organization,
    VideoSortMode sortMode,
  ) {
    if (organization.autoGroupEnabled) {
      return _buildGroupedView(context, provider, organization, sortMode);
    }
    if (provider.videos.isEmpty) return _noResults();
    return _buildAllVideos(context, provider, provider.videos);
  }

  Widget _buildGroupedView(
    BuildContext context,
    VideoLibraryProvider provider,
    VideoOrganizationProvider organization,
    VideoSortMode sortMode,
  ) {
    final grouping = organization.groupingResult;
    final q = VideoGroupingEngine.normalizeForSearch(provider.query);

    bool matchesVideo(VideoItem v) {
      if (q.isEmpty) return true;
      return VideoGroupingEngine.normalizeForSearch(v.effectiveTitle)
              .contains(q) ||
          VideoGroupingEngine.normalizeForSearch(v.fileName).contains(q) ||
          VideoGroupingEngine.normalizeForSearch(v.displayName).contains(q) ||
          VideoGroupingEngine.normalizeForSearch(v.folderName ?? '')
              .contains(q);
    }

    bool matchesGroup(VideoGroup g) {
      if (q.isEmpty) return true;
      if (VideoGroupingEngine.normalizeForSearch(g.displayName).contains(q)) {
        return true;
      }
      return g.orderedVideos.any(matchesVideo);
    }

    // Before the first grouping pass completes, show the flat list right away.
    if (grouping.byVideoId.isEmpty && provider.allVideos.isNotEmpty) {
      if (provider.videos.isEmpty) return _noResults();
      return _buildAllVideos(context, provider, provider.videos);
    }

    final filteredGroups = grouping.groups.where(matchesGroup).toList();
    final filteredUngrouped = sortVideos(
      grouping.ungrouped
          .where(matchesVideo)
          .map((v) => v.withFavorite(provider.isFavorite(v.id)))
          .toList(growable: false),
      sortMode,
    );

    if (filteredGroups.isEmpty && filteredUngrouped.isEmpty) {
      return _noResults();
    }

    final watchedUris = organization.watchedUris;
    final resumePositions = organization.resumePositions;
    final selectionMode = _selectedVideoIds.isNotEmpty;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (filteredGroups.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Text(
                tr(context, 'المجموعات'),
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.separated(
              itemCount: filteredGroups.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final group = filteredGroups[index];
                final primary = group.orderedPrimaryEpisodes;
                final watched = VideoGroupPlayback.watchedCount(
                  primary,
                  watchedUris: watchedUris,
                  resumePositions: resumePositions,
                );
                final groupVideos = group.orderedVideos;
                final selectedInGroup = groupVideos
                    .where((v) => _selectedVideoIds.contains(v.id))
                    .length;
                return VideoGroupCard(
                  key: ValueKey('group-${group.id}'),
                  group: group,
                  watchedCount: watched,
                  totalEpisodes: primary.length,
                  selectionMode: selectionMode,
                  selectedCount: selectedInGroup,
                  onTap: selectionMode
                      ? () => _toggleGroupSelection(groupVideos)
                      : () => Navigator.of(context)
                            .push(
                              MaterialPageRoute<void>(
                                builder: (_) => VideoGroupScreen(
                                  groupId: group.id,
                                  deleteService: widget.deleteService,
                                ),
                              ),
                            )
                            .then((_) {
                              if (mounted) organization.refreshProgress();
                            }),
                  onLongPress: selectionMode
                      ? () => _toggleGroupSelection(groupVideos)
                      : () => _startGroupSelection(groupVideos),
                  onRename: () =>
                      _renameGroup(context, group, organization, provider),
                  onMerge: grouping.groups.length > 1
                      ? () =>
                            _mergeGroup(context, group, organization, provider)
                      : null,
                  onDelete: () =>
                      _deleteGroup(context, group, provider, organization),
                );
              },
            ),
          ),
        ],
        if (filteredUngrouped.isNotEmpty) ...[
          if (filteredGroups.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                child: Text(
                  tr(context, 'غير مصنّفة'),
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          if (provider.viewMode == VideoViewMode.list)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              sliver: SliverList.separated(
                itemCount: filteredUngrouped.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  return _buildListItem(
                    context,
                    provider,
                    filteredUngrouped[index],
                    selectionMode,
                  );
                },
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.crossAxisExtent;
                  final columns = (width / 220).floor().clamp(2, 4);
                  const spacing = 10.0;
                  final itemWidth =
                      (width - 32 - spacing * (columns - 1)) / columns;
                  final itemHeight = itemWidth * 9 / 16 + 74;
                  return SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: spacing,
                      mainAxisExtent: itemHeight,
                    ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      return _buildGridItem(
                        context,
                        provider,
                        filteredUngrouped[index],
                        selectionMode,
                      );
                    }, childCount: filteredUngrouped.length),
                  );
                },
              ),
            ),
        ] else
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
      ],
    );
  }

  Widget _buildAllVideos(
    BuildContext context,
    VideoLibraryProvider provider,
    List<VideoItem> videos,
  ) {
    if (provider.viewMode == VideoViewMode.list) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: videos.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          return _buildListItem(
            context,
            provider,
            videos[index],
            _selectedVideoIds.isNotEmpty,
          );
        },
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 220).floor().clamp(2, 4);
        const spacing = 10.0;
        final itemWidth =
            (constraints.maxWidth - 32 - spacing * (columns - 1)) / columns;
        final itemHeight = itemWidth * 9 / 16 + 74;
        return GridView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            mainAxisExtent: itemHeight,
          ),
          itemCount: videos.length,
          itemBuilder: (context, index) {
            return _buildGridItem(
              context,
              provider,
              videos[index],
              _selectedVideoIds.isNotEmpty,
            );
          },
        );
      },
    );
  }

  Future<void> _deleteVideo(
    BuildContext context,
    VideoLibraryProvider provider,
    VideoItem video,
  ) async {
    final confirmed = await showDeleteVideoDialog(context, video);
    if (confirmed != true || !context.mounted) return;
    ImportProvider? imports;
    try {
      imports = context.read<ImportProvider>();
    } catch (_) {}
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await _deleteService.deleteVideos([video.uri]);
    if (!context.mounted) return;
    if (outcome.isDeleted) {
      await VideoResumeStore.clear(video.uri);
      try {
        imports?.markLocationDeleted(video.uri);
      } catch (_) {}
      await provider.invalidateDeletedVideo(video.id);
      messenger.showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          content: Text('تم حذف الفيديو'),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          content: Text(outcome.userMessage),
        ),
      );
    }
  }

  Future<void> _deleteSelectedVideos(
    BuildContext context,
    VideoLibraryProvider provider,
    VideoOrganizationProvider organization,
    List<VideoItem> videos,
  ) async {
    if (videos.isEmpty) return;
    final totalBytes = videos.fold<int>(
      0,
      (sum, video) => sum + (video.sizeBytes ?? 0),
    );
    final confirmed = await showDeleteSelectedVideosDialog(
      context,
      count: videos.length,
      totalSizeText: tr(context, formatVideoSize(totalBytes)),
    );
    if (confirmed != true || !context.mounted) return;
    ImportProvider? imports;
    try {
      imports = context.read<ImportProvider>();
    } catch (_) {}
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await _deleteService.deleteVideos(
      videos.map((v) => v.uri).toList(growable: false),
    );
    if (!mounted) return;
    if (!outcome.isDeleted) {
      messenger.showSnackBar(
        SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          content: Text(outcome.userMessage),
        ),
      );
      return;
    }
    for (final video in videos) {
      await VideoResumeStore.clear(video.uri);
      try {
        imports?.markLocationDeleted(video.uri);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(_selectedVideoIds.clear);
    await provider.load();
    await organization.recomputeNow(provider.allVideos);
    messenger.showSnackBar(
      SnackBar(
        duration: Duration(seconds: 2),
        persist: false,
        content: Text(
          outcome.failed > 0
              ? outcome.userMessage
              : 'تم حذف ${videos.length} فيديوهات',
        ),
      ),
    );
  }

  Future<void> _renameGroup(
    BuildContext context,
    VideoGroup group,
    VideoOrganizationProvider organization,
    VideoLibraryProvider provider,
  ) async {
    final controller = TextEditingController(text: group.displayName);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: context.colors.surfaceContainerHigh,
        title: const Text('إعادة تسمية المجموعة'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: tr(context, 'اسم المجموعة')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    await organization.renameGroup(group.id, name);
    await organization.recomputeNow(provider.allVideos);
  }

  Future<void> _mergeGroup(
    BuildContext context,
    VideoGroup group,
    VideoOrganizationProvider organization,
    VideoLibraryProvider provider,
  ) async {
    final candidates = organization.groupingResult.groups
        .where((g) => g.id != group.id)
        .toList(growable: false);
    if (candidates.isEmpty) return;
    final targetId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        backgroundColor: context.colors.surfaceContainerHigh,
        title: const Text('اختر المجموعة الهدف'),
        children: [
          for (final target in candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, target.id),
              child: Text('${target.displayName} (${target.videoCount})'),
            ),
        ],
      ),
    );
    if (targetId == null || !mounted) return;
    await organization.mergeGroups(group.id, targetId);
    await organization.recomputeNow(provider.allVideos);
  }

  Future<void> _deleteGroup(
    BuildContext context,
    VideoGroup group,
    VideoLibraryProvider provider,
    VideoOrganizationProvider organization,
  ) async {
    final videos = group.orderedVideos;
    final confirmed = await showDeleteGroupDialog(
      context,
      groupName: group.displayName,
      videoCount: videos.length,
      totalSizeText: tr(context, formatVideoSize(group.totalSizeBytes)),
    );
    if (confirmed != true || !context.mounted) return;
    ImportProvider? imports;
    try {
      imports = context.read<ImportProvider>();
    } catch (_) {}
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await _deleteService.deleteVideos(
      videos.map((v) => v.uri).toList(growable: false),
    );
    if (!context.mounted) return;
    if (outcome.isDeleted) {
      for (final v in videos) {
        await VideoResumeStore.clear(v.uri);
        try {
          imports?.markLocationDeleted(v.uri);
        } catch (_) {}
      }
      await provider.load();
      await organization.recomputeNow(provider.allVideos);
      messenger.showSnackBar(
        SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          content: Text('تم حذف ${videos.length} فيديوهات'),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          content: Text(outcome.userMessage),
        ),
      );
    }
  }

  Widget _noResults() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'لا توجد نتائج مطابقة للبحث.',
          textAlign: TextAlign.center,
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _ViewToggle extends StatelessWidget {
  final VideoViewMode mode;
  final ValueChanged<VideoViewMode> onChanged;

  const _ViewToggle({required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget button(VideoViewMode value, IconData icon, String tooltip) {
      final selected = mode == value;
      return IconButton(
        onPressed: () => onChanged(value),
        tooltip: tr(context, tooltip),
        style: IconButton.styleFrom(
          backgroundColor: selected
              ? context.colors.primaryContainer.withValues(alpha: 0.35)
              : Colors.transparent,
          foregroundColor: selected
              ? context.colors.primary
              : context.colors.onSurfaceVariant,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        icon: Icon(icon, size: 20),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: context.colors.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(VideoViewMode.grid, Icons.grid_view_rounded, 'عرض شبكي'),
          button(VideoViewMode.list, Icons.view_list_rounded, 'عرض قائمة'),
        ],
      ),
    );
  }
}

class _SortMenu extends StatelessWidget {
  final VideoSortMode mode;
  final List<VideoSortMode> options;
  final ValueChanged<VideoSortMode> onChanged;

  const _SortMenu({
    required this.mode,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<VideoSortMode>(
      onSelected: onChanged,
      color: context.colors.surfaceContainerHigh,
      itemBuilder: (context) => [
        for (final value in options)
          PopupMenuItem(
            value: value,
            child: Row(
              children: [
                Icon(
                  value == mode
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 18,
                  color: value == mode
                      ? context.colors.primary
                      : context.colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Text(
                  tr(context, value.label),
                  style: TextStyle(color: context.colors.onSurface),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: context.colors.surfaceContainer,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: context.colors.outlineVariant.withValues(alpha: 0.5),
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
                  tr(context, mode.label),
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: context.colors.error,
              size: 40,
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.colors.onSurface,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}

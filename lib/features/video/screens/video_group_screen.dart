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
import '../services/video_share_service.dart';
import '../utils/video_player_navigation.dart';
import '../utils/video_sorting.dart';
import '../widgets/video_badges.dart';
import '../widgets/video_thumbnail.dart';

enum _GroupSortMode {
  episodeOrder('ترتيب الحلقات'),
  dateAdded('تاريخ الإضافة'),
  name('الاسم');

  final String label;
  const _GroupSortMode(this.label);
}

/// Detail screen for one smart video group (series / collection).
///
/// Features header counts & size, "متابعة المشاهدة", collapsible seasons,
/// in-group search, sorting, duplicate copy markers, group actions
/// (rename / merge / bulk delete), and per-episode actions (open / share /
/// delete / move / remove from group).
class VideoGroupScreen extends StatefulWidget {
  final String groupId;
  final VideoDeleteService? deleteService;

  const VideoGroupScreen({
    super.key,
    required this.groupId,
    this.deleteService,
  });

  @override
  State<VideoGroupScreen> createState() => _VideoGroupScreenState();
}

class _VideoGroupScreenState extends State<VideoGroupScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  _GroupSortMode _sortMode = _GroupSortMode.episodeOrder;
  final Set<String> _collapsedSeasons = {};
  final Set<String> _selectedVideoIds = <String>{};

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

  VideoDeleteService get _deleteService =>
      widget.deleteService ?? MethodChannelVideoDeleteService();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Select only what this screen renders: the group itself and the progress
    // revision. Reading the library/provider instances avoids rebuilding the
    // episode list on unrelated organization or library notifications.
    final organization = context.read<VideoOrganizationProvider>();
    final library = context.read<VideoLibraryProvider>();
    final view = context
        .select<
          VideoOrganizationProvider,
          ({VideoGroup? group, int progressRevision})
        >((org) {
          return (
            group: org.groupingResult.groupById(widget.groupId),
            progressRevision: org.progressRevision,
          );
        });
    final group = view.group;

    if (group == null) {
      return Scaffold(
        backgroundColor: context.colors.surface,
        appBar: AppBar(
          backgroundColor: context.colors.surface,
          title: const Text('المجموعة'),
        ),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'لم تعد هذه المجموعة موجودة بعد التحديث.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.onSurfaceVariant),
            ),
          ),
        ),
      );
    }

    final watchedUris = organization.watchedUris;
    final resumePositions = organization.resumePositions;
    final primaryPlaylist = group.orderedPrimaryEpisodes;
    final watchedCount = VideoGroupPlayback.watchedCount(
      primaryPlaylist,
      watchedUris: watchedUris,
      resumePositions: resumePositions,
    );
    final sizeText = tr(context, formatVideoSize(group.totalSizeBytes));
    final selectedVideos = group.orderedVideos
        .where((v) => _selectedVideoIds.contains(v.id))
        .toList(growable: false);
    final selectionMode = selectedVideos.isNotEmpty;
    final normalizedQuery = VideoGroupingEngine.normalizeForSearch(_query);

    final continuePick = VideoGroupPlayback.pickContinueWatching(
      primaryPlaylist,
      watchedUris: watchedUris,
      resumePositions: resumePositions,
    );

    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: selectionMode
          ? SelectionAppBar(
              count: selectedVideos.length,
              onClose: _clearSelection,
              onSelectAll: primaryPlaylist.isEmpty
                  ? null
                  : () => setState(() {
                      _selectedVideoIds
                        ..clear()
                        ..addAll(primaryPlaylist.map((v) => v.id));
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
                    selectedVideos,
                    library,
                    organization,
                  ),
                ),
              ],
            )
          : AppBar(
              backgroundColor: context.colors.surface,
              surfaceTintColor: Colors.transparent,
              title: Text(
                group.displayName,
                autoDirection: true,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                PopupMenuButton<_GroupSortMode>(
                  tooltip: tr(context, 'ترتيب الحلقات'),
                  color: context.colors.surfaceContainerHigh,
                  onSelected: (mode) => setState(() => _sortMode = mode),
                  itemBuilder: (_) => [
                    for (final mode in _GroupSortMode.values)
                      PopupMenuItem(
                        value: mode,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              mode == _sortMode
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 18,
                              color: mode == _sortMode
                                  ? context.colors.primary
                                  : context.colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Flexible(child: Text(mode.label)),
                          ],
                        ),
                      ),
                  ],
                  icon: Icon(
                    Icons.sort_rounded,
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: tr(context, 'خيارات المجموعة'),
                  color: context.colors.surfaceContainerHigh,
                  onSelected: (value) {
                    if (value == 'rename') _renameGroup(context, group);
                    if (value == 'merge') _mergeGroup(context, group);
                    if (value == 'delete') {
                      _deleteGroup(context, group, library);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'rename',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit_outlined, size: 18),
                          SizedBox(width: 8),
                          Flexible(child: Text('إعادة تسمية المجموعة')),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'merge',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.merge_rounded, size: 18),
                          SizedBox(width: 8),
                          Flexible(child: Text('دمج في مجموعة أخرى')),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.delete_forever_rounded,
                            size: 18,
                            color: context.colors.error,
                          ),
                          SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'حذف المجموعة نهائيًا',
                              style: TextStyle(color: context.colors.error),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      if (group.coverVideo != null)
                        VideoThumbnail(
                          video: group.coverVideo!,
                          width: 96,
                          height: 58,
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              [
                                tr(context, group.countsLabel),
                                if (sizeText.isNotEmpty) sizeText,
                              ].join(' • '),
                              style: TextStyle(
                                color: context.colors.onSurfaceVariant,
                                fontSize: 12.5,
                              ),
                            ),
                            if (primaryPlaylist.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                'شاهدت $watchedCount من ${primaryPlaylist.length}',
                                style: TextStyle(
                                  color: context.colors.primary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 4),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: LinearProgressIndicator(
                                  value: primaryPlaylist.isEmpty
                                      ? 0
                                      : (watchedCount / primaryPlaylist.length)
                                            .clamp(0.0, 1.0),
                                  minHeight: 5,
                                  backgroundColor:
                                      context.colors.surfaceContainerHighest,
                                  color: context.colors.primary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (continuePick != null) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      button: true,
                      label: tr(context, 'متابعة المشاهدة'),
                      child: FilledButton.icon(
                        onPressed: () => openVideoPlayer(
                          context,
                          continuePick.video,
                          start: continuePick.start,
                          playlist: primaryPlaylist,
                          initialIndex: continuePick.index,
                        ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('متابعة المشاهدة'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(color: context.colors.onSurface),
                    decoration: InputDecoration(
                      hintText: tr(context, 'ابحث داخل المجموعة...'),
                      hintStyle: TextStyle(
                        color: context.colors.outline,
                        fontSize: 13,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: context.colors.onSurfaceVariant,
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tr(context, 'مسح البحث'),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              icon: Icon(
                                Icons.close_rounded,
                                color: context.colors.onSurfaceVariant,
                              ),
                            ),
                      filled: true,
                      fillColor: context.colors.surfaceContainerHigh,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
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
                    ),
                  ),
                ],
              ),
            ),
          ),
          for (final season in group.seasons)
            ..._buildSeasonSlivers(
              context: context,
              group: group,
              season: season,
              normalizedQuery: normalizedQuery,
              primaryPlaylist: primaryPlaylist,
              watchedUris: watchedUris,
              resumePositions: resumePositions,
              organization: organization,
              library: library,
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  List<Widget> _buildSeasonSlivers({
    required BuildContext context,
    required VideoGroup group,
    required VideoGroupSeason season,
    required String normalizedQuery,
    required List<VideoItem> primaryPlaylist,
    required Set<String> watchedUris,
    required Map<String, Duration> resumePositions,
    required VideoOrganizationProvider organization,
    required VideoLibraryProvider library,
  }) {
    final selectionMode = _selectedVideoIds.isNotEmpty;
    final filtered = season.entries
        .where((entry) => _entryMatches(entry, normalizedQuery))
        .toList(growable: false);
    if (filtered.isEmpty) return const [];

    final sorted = _sortEntries(filtered, _sortMode);
    final seasonKey = season.isExtras
        ? 'extras'
        : 's:${season.seasonNumber ?? 'none'}';
    final isCollapsed = _collapsedSeasons.contains(seasonKey);

    return [
      SliverToBoxAdapter(
        child: InkWell(
          onTap: () => setState(() {
            if (!isCollapsed) {
              _collapsedSeasons.add(seasonKey);
            } else {
              _collapsedSeasons.remove(seasonKey);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              children: [
                Icon(
                  season.isExtras
                      ? Icons.movie_filter_outlined
                      : Icons.layers_outlined,
                  size: 18,
                  color: context.colors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${tr(context, season.displayTitle)} (${sorted.length})',
                    style: TextStyle(
                      color: context.colors.onSurface,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Icon(
                  isCollapsed
                      ? Icons.expand_more_rounded
                      : Icons.expand_less_rounded,
                  color: context.colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
      if (!isCollapsed)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.separated(
            itemCount: sorted.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final entry = sorted[index];
              final video = entry.primaryVideo;
              final watched = VideoGroupPlayback.isWatched(
                video,
                watchedUris: watchedUris,
                resumePositions: resumePositions,
              );
              final progress = VideoGroupPlayback.progressFor(
                video,
                watchedUris: watchedUris,
                resumePositions: resumePositions,
              );
              final playlistIndex = primaryPlaylist.indexWhere(
                (v) => v.id == video.id,
              );
              final sizeText = tr(
                context,
                formatVideoSize(entry.totalSizeBytes),
              );
              final resolution = formatVideoResolution(
                video.width,
                video.height,
              );
              final isSelected =
                  selectionMode && _selectedVideoIds.contains(video.id);

              return Semantics(
                key: ValueKey('episode-$seasonKey-${entry.primaryVideo.id}'),
                button: true,
                label:
                    '${tr(context, entry.displayLabel)}${watched ? '، ${tr(context, 'تمت مشاهدته')}' : ''}',
                child: Material(
                  color: isSelected
                      ? context.colors.primaryContainer.withValues(alpha: 0.20)
                      : context.colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: selectionMode
                        ? () => _toggleSelection(video)
                        : () => openVideoPlayer(
                            context,
                            video,
                            start: watched
                                ? Duration.zero
                                : (resumePositions[video.uri] ?? Duration.zero),
                            playlist: primaryPlaylist,
                            initialIndex: playlistIndex >= 0
                                ? playlistIndex
                                : 0,
                          ),
                    onLongPress: selectionMode
                        ? () => _toggleSelection(video)
                        : () => _startSelection(video),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected
                              ? context.colors.primary
                              : context.colors.outlineVariant.withValues(
                                  alpha: 0.4,
                                ),
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Stack(
                            children: [
                              VideoThumbnail(
                                video: video,
                                width: 108,
                                height: 61,
                              ),
                              PositionedDirectional(
                                start: 4,
                                bottom: 4,
                                child: VideoDurationChip(
                                  label: formatVideoDuration(video.durationMs),
                                ),
                              ),
                              if (watched)
                                PositionedDirectional(
                                  end: 4,
                                  top: 4,
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      color: context.colors.primary,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.check_rounded,
                                      size: 12,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.displayLabel,
                                  autoDirection: true,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: context.colors.onSurface,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                if (entry.subtitle.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    entry.subtitle,
                                    autoDirection: true,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: context.colors.onSurfaceVariant,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 3),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 2,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      [
                                        if (resolution.isNotEmpty) resolution,
                                        if (sizeText.isNotEmpty) sizeText,
                                      ].join(' • '),
                                      style: TextStyle(
                                        color: context.colors.outline,
                                        fontSize: 12,
                                      ),
                                    ),
                                    if (entry.hasMultipleCopies)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: context
                                              .colors
                                              .tertiaryContainer
                                              .withValues(alpha: 0.25),
                                          borderRadius: BorderRadius.circular(
                                            99,
                                          ),
                                        ),
                                        child: Text(
                                          'نسخ متعددة (${entry.variants.length})',
                                          style: TextStyle(
                                            color: context.colors.tertiary,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                if (progress > 0 && !watched) ...[
                                  const SizedBox(height: 4),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: progress,
                                      minHeight: 3,
                                      backgroundColor: context
                                          .colors
                                          .surfaceContainerHighest,
                                      color: context.colors.primary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (selectionMode)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Icon(
                                isSelected
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                color: isSelected
                                    ? context.colors.primary
                                    : context.colors.onSurfaceVariant,
                              ),
                            )
                          else
                            PopupMenuButton<String>(
                              tooltip: tr(context, 'خيارات الحلقة'),
                              color: context.colors.surfaceContainerHigh,
                              onSelected: (action) => _handleEpisodeAction(
                                context,
                                action: action,
                                video: video,
                                primaryPlaylist: primaryPlaylist,
                                playlistIndex: playlistIndex,
                                organization: organization,
                                library: library,
                              ),
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'open',
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.play_arrow_rounded, size: 18),
                                      SizedBox(width: 8),
                                      Text('تشغيل'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'share',
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.share_outlined, size: 18),
                                      SizedBox(width: 8),
                                      Text('مشاركة'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'move',
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.drive_file_move_outlined,
                                        size: 18,
                                      ),
                                      SizedBox(width: 8),
                                      Text('نقل إلى مجموعة أخرى'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'remove',
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.link_off_rounded, size: 18),
                                      SizedBox(width: 8),
                                      Text('إزالة من المجموعة'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.delete_forever_rounded,
                                        size: 18,
                                        color: context.colors.error,
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        'حذف نهائيًا',
                                        style: TextStyle(
                                          color: context.colors.error,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
    ];
  }

  static bool _entryMatches(VideoGroupEntry entry, String normalizedQuery) {
    if (normalizedQuery.isEmpty) return true;
    final labelNorm = VideoGroupingEngine.normalizeForSearch(
      entry.displayLabel,
    );
    if (labelNorm.contains(normalizedQuery)) return true;
    for (final v in entry.variants) {
      if (VideoGroupingEngine.normalizeForSearch(v.effectiveTitle)
          .contains(normalizedQuery)) {
        return true;
      }
      if (VideoGroupingEngine.normalizeForSearch(v.fileName)
          .contains(normalizedQuery)) {
        return true;
      }
    }
    return false;
  }

  static List<VideoGroupEntry> _sortEntries(
    List<VideoGroupEntry> entries,
    _GroupSortMode mode,
  ) {
    final sorted = [...entries];
    switch (mode) {
      case _GroupSortMode.episodeOrder:
        return sorted;
      case _GroupSortMode.dateAdded:
        sorted.sort(
          (a, b) => (b.primaryVideo.dateAdded ?? 0).compareTo(
            a.primaryVideo.dateAdded ?? 0,
          ),
        );
        return sorted;
      case _GroupSortMode.name:
        sorted.sort(
          (a, b) => a.primaryVideo.effectiveTitle.toLowerCase().compareTo(
            b.primaryVideo.effectiveTitle.toLowerCase(),
          ),
        );
        return sorted;
    }
  }

  Future<void> _handleEpisodeAction(
    BuildContext context, {
    required String action,
    required VideoItem video,
    required List<VideoItem> primaryPlaylist,
    required int playlistIndex,
    required VideoOrganizationProvider organization,
    required VideoLibraryProvider library,
  }) async {
    switch (action) {
      case 'open':
        openVideoPlayer(
          context,
          video,
          playlist: primaryPlaylist,
          initialIndex: playlistIndex >= 0 ? playlistIndex : 0,
        );
      case 'share':
        final ok = await shareVideo(video);
        if (!ok && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              duration: Duration(seconds: 2),
              persist: false,
              content: Text('تعذر فتح قائمة المشاركة'),
            ),
          );
        }
      case 'move':
        await _moveVideoDialog(context, video, organization, library);
      case 'remove':
        await organization.removeVideoFromGroup(video.id);
        await organization.recomputeNow(library.allVideos);
      case 'delete':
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
          await library.invalidateDeletedVideo(video.id);
          await organization.recomputeNow(library.allVideos);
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
  }

  Future<void> _deleteSelectedVideos(
    BuildContext context,
    List<VideoItem> videos,
    VideoLibraryProvider library,
    VideoOrganizationProvider organization,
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
    await library.invalidateDeletedVideos(videos.map((v) => v.id));
    await organization.recomputeNow(library.allVideos);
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

  Future<void> _renameGroup(BuildContext context, VideoGroup group) async {
    final organization = context.read<VideoOrganizationProvider>();
    final library = context.read<VideoLibraryProvider>();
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
    await organization.recomputeNow(library.allVideos);
  }

  Future<void> _mergeGroup(BuildContext context, VideoGroup group) async {
    final organization = context.read<VideoOrganizationProvider>();
    final library = context.read<VideoLibraryProvider>();
    final candidates = organization.groupingResult.groups
        .where((g) => g.id != group.id)
        .toList(growable: false);
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          content: Text('لا توجد مجموعة أخرى للدمج معها'),
        ),
      );
      return;
    }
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
    await organization.recomputeNow(library.allVideos);
    if (context.mounted) Navigator.of(context).maybePop();
  }

  Future<void> _moveVideoDialog(
    BuildContext context,
    VideoItem video,
    VideoOrganizationProvider organization,
    VideoLibraryProvider library,
  ) async {
    final controller = TextEditingController();
    final existing = organization.groupingResult.groups;
    final target = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: context.colors.surfaceContainerHigh,
        title: const Text('نقل إلى مجموعة'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  hintText: tr(context, 'اسم مجموعة جديدة'),
                ),
              ),
              if (existing.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final g in existing)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(g.displayName),
                    onTap: () => Navigator.pop(dialogContext, g.displayName),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('نقل'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (target == null || target.isEmpty || !mounted) return;
    await organization.moveVideoToGroup(video.id, target);
    await organization.recomputeNow(library.allVideos);
  }

  Future<void> _deleteGroup(
    BuildContext context,
    VideoGroup group,
    VideoLibraryProvider library,
  ) async {
    final videos = group.orderedVideos;
    final sizeText = tr(context, formatVideoSize(group.totalSizeBytes));
    final confirmed = await showDeleteGroupDialog(
      context,
      groupName: group.displayName,
      videoCount: videos.length,
      totalSizeText: sizeText,
    );
    if (confirmed != true || !context.mounted) return;

    final organization = context.read<VideoOrganizationProvider>();
    ImportProvider? imports;
    try {
      imports = context.read<ImportProvider>();
    } catch (_) {}
    final messenger = ScaffoldMessenger.of(context);
    final uris = videos.map((v) => v.uri).toList(growable: false);
    final outcome = await _deleteService.deleteVideos(uris);
    if (!context.mounted) return;

    if (outcome.isDeleted) {
      for (final v in videos) {
        await VideoResumeStore.clear(v.uri);
        try {
          imports?.markLocationDeleted(v.uri);
        } catch (_) {}
      }
      await library.load();
      await organization.recomputeNow(library.allVideos);
      messenger.showSnackBar(
        SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          content: Text('تم حذف ${videos.length} فيديوهات'),
        ),
      );
      if (context.mounted) Navigator.of(context).maybePop();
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
}

/// Shared confirmation dialog for permanent bulk deletion of a group.
Future<bool?> showDeleteGroupDialog(
  BuildContext context, {
  required String groupName,
  required int videoCount,
  required String totalSizeText,
}) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('حذف المجموعة نهائيًا؟'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              groupName,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 6),
            Text(tr(dialogContext, 'عدد الفيديوهات: $videoCount')),
            if (totalSizeText.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(tr(dialogContext, 'الحجم الإجمالي: $totalSizeText')),
            ],
            const SizedBox(height: 8),
            Text(
              tr(
                dialogContext,
                'سيُحذف جميع فيديوهات هذه المجموعة من هاتفك ولا يمكن التراجع.',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: context.colors.error),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('حذف الكل'),
        ),
      ],
    ),
  );
}

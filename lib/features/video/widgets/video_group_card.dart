import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_group.dart';
import '../utils/video_sorting.dart';
import 'video_thumbnail.dart';

/// Card representing an automatic (or manual) video group in the library.
///
/// Shows either a 2x2 thumbnail collage (when >= 4 videos exist) or the first
/// episode's thumbnail, group title, counts, total size, watched progress, and
/// a menu for rename/merge/delete.
class VideoGroupCard extends StatelessWidget {
  final VideoGroup group;
  final int watchedCount;
  final int totalEpisodes;
  final VoidCallback onTap;
  final VoidCallback? onRename;
  final VoidCallback? onMerge;
  final VoidCallback? onDelete;
  final VoidCallback? onLongPress;
  final bool selectionMode;
  final int selectedCount;

  const VideoGroupCard({
    super.key,
    required this.group,
    required this.watchedCount,
    required this.totalEpisodes,
    required this.onTap,
    this.onRename,
    this.onMerge,
    this.onDelete,
    this.onLongPress,
    this.selectionMode = false,
    this.selectedCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final totalInGroup = group.orderedVideos.length;
    final allSelected = totalInGroup > 0 && selectedCount >= totalInGroup;
    final hasSelected = selectedCount > 0;
    final sizeText = tr(context, formatVideoSize(group.totalSizeBytes));
    final counts = tr(context, group.countsLabel);
    final meta = [counts, if (sizeText.isNotEmpty) sizeText].join(' • ');
    final progress = totalEpisodes > 0
        ? (watchedCount / totalEpisodes).clamp(0.0, 1.0)
        : 0.0;
    final hasProgress = watchedCount > 0 && totalEpisodes > 0;
    final semanticLabel =
        '${group.displayName} • $meta'
        '${hasProgress ? ' • ${tr(context, 'شاهدت $watchedCount من $totalEpisodes')}' : ''}';

    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: hasSelected
            ? context.colors.primaryContainer.withValues(alpha: 0.20)
            : context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: hasSelected
                    ? context.colors.primary
                    : context.colors.outlineVariant.withValues(alpha: 0.45),
                width: hasSelected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                _GroupCover(group: group),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.folder_copy_rounded,
                            size: 14,
                            color: context.colors.primary,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              group.displayName,
                              autoDirection: true,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.colors.onSurface,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                height: 1.25,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.colors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                      if (hasProgress) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 4,
                                  backgroundColor:
                                      context.colors.surfaceContainerHighest,
                                  color: context.colors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'شاهدت $watchedCount من $totalEpisodes',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.colors.onSurface,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (selectionMode)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      allSelected
                          ? Icons.check_circle_rounded
                          : hasSelected
                          ? Icons.indeterminate_check_box_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: hasSelected
                          ? context.colors.primary
                          : context.colors.onSurfaceVariant,
                    ),
                  )
                else if (onRename != null ||
                    onMerge != null ||
                    onDelete != null)
                  PopupMenuButton<String>(
                    tooltip: tr(context, 'خيارات المجموعة'),
                    color: context.colors.surfaceContainerHigh,
                    onSelected: (value) {
                      if (value == 'rename') onRename?.call();
                      if (value == 'merge') onMerge?.call();
                      if (value == 'delete') onDelete?.call();
                    },
                    itemBuilder: (_) => [
                      if (onRename != null)
                        const PopupMenuItem(
                          value: 'rename',
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.edit_outlined, size: 18),
                              SizedBox(width: 8),
                              Flexible(child: Text('إعادة تسمية')),
                            ],
                          ),
                        ),
                      if (onMerge != null)
                        const PopupMenuItem(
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
                      if (onDelete != null)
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
                                  'حذف المجموعة',
                                  style: TextStyle(color: context.colors.error),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    child: Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(
                        Icons.more_vert_rounded,
                        size: 20,
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  Icon(
                    Directionality.of(context) == TextDirection.rtl
                        ? Icons.chevron_left_rounded
                        : Icons.chevron_right_rounded,
                    color: context.colors.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupCover extends StatelessWidget {
  final VideoGroup group;

  const _GroupCover({required this.group});

  @override
  Widget build(BuildContext context) {
    const double width = 104;
    const double height = 64;
    final collage = group.collageVideos;

    if (collage.length >= 4) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: width,
          height: height,
          child: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: VideoThumbnail(
                        video: collage[0],
                        width: width / 2,
                        height: height / 2,
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                    const SizedBox(width: 1),
                    Expanded(
                      child: VideoThumbnail(
                        video: collage[1],
                        width: width / 2,
                        height: height / 2,
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 1),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: VideoThumbnail(
                        video: collage[2],
                        width: width / 2,
                        height: height / 2,
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                    const SizedBox(width: 1),
                    Expanded(
                      child: VideoThumbnail(
                        video: collage[3],
                        width: width / 2,
                        height: height / 2,
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final cover = group.coverVideo;
    if (cover != null) {
      return Stack(
        children: [
          VideoThumbnail(video: cover, width: width, height: height),
          PositionedDirectional(
            end: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${group.videoCount}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(Icons.video_library_rounded, color: context.colors.outline),
    );
  }
}

import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../models/video_item.dart';
import '../utils/video_player_navigation.dart';
import '../utils/video_sorting.dart';
import 'video_badges.dart';
import 'video_card_menu.dart';
import 'video_thumbnail.dart';

class VideoListItem extends StatelessWidget {
  final VideoItem video;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onOrganize;
  final VoidCallback? onDelete;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onToggleSelected;
  final VoidCallback? onLongPress;

  const VideoListItem({
    super.key,
    required this.video,
    required this.onToggleFavorite,
    this.onOrganize,
    this.onDelete,
    this.selectionMode = false,
    this.selected = false,
    this.onToggleSelected,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final resolution = formatVideoResolution(video.width, video.height);
    final size = tr(context, formatVideoSize(video.sizeBytes));
    final meta = [
      formatVideoDuration(video.durationMs),
      if (resolution.isNotEmpty) resolution,
      if (size.isNotEmpty) size,
    ].join(' â€¢ ');
    final radius = BorderRadius.circular(12);

    void handleTap() {
      if (selectionMode && onToggleSelected != null) {
        onToggleSelected!();
      } else {
        openVideoPlayer(context, video);
      }
    }

    return Material(
      color: selected
          ? Theme.of(context).colorScheme.primaryContainer
                .withValues(alpha: 0.20)
          : Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: handleTap,
        onLongPress: onLongPress ?? onToggleSelected,
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.outlineVariant
                        .withValues(alpha: 0.4),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Stack(
                children: [
                  InkWell(
                    onTap: handleTap,
                    onLongPress: onLongPress ?? onToggleSelected,
                    child: VideoThumbnail(video: video, width: 112, height: 63),
                  ),
                  PositionedDirectional(
                    start: 4,
                    bottom: 4,
                    child: VideoDurationChip(
                      label: formatVideoDuration(video.durationMs),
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
                      video.effectiveTitle,
                      autoDirection: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                    if ((video.folderName ?? '').isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        video.folderName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.outline,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (selectionMode)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                )
              else
                VideoCardMenu(
                  video: video,
                  onToggleFavorite: onToggleFavorite,
                  onOrganize: onOrganize,
                  onDelete: onDelete,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../models/video_item.dart';
import '../utils/video_player_navigation.dart';
import '../utils/video_sorting.dart';
import 'video_badges.dart';
import 'video_card_menu.dart';
import 'video_thumbnail.dart';

class VideoGridItem extends StatelessWidget {
  final VideoItem video;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onOrganize;
  final VoidCallback? onDelete;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onToggleSelected;
  final VoidCallback? onLongPress;

  const VideoGridItem({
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
    final resolution = formatVideoResolutionShort(video.width, video.height);
    final radius = BorderRadius.circular(14);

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
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.outlineVariant
                        .withValues(alpha: 0.45),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    InkWell(
                      onTap: handleTap,
                      onLongPress: onLongPress ?? onToggleSelected,
                      child: VideoThumbnail(
                        video: video,
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                    if (resolution.isNotEmpty)
                      PositionedDirectional(
                        start: 6,
                        top: 6,
                        child: VideoResolutionChip(label: resolution),
                      ),
                    PositionedDirectional(
                      start: 6,
                      bottom: 6,
                      child: VideoDurationChip(
                        label: formatVideoDuration(video.durationMs),
                      ),
                    ),
                    if (selectionMode)
                      PositionedDirectional(
                        end: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 20,
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : Colors.white,
                          ),
                        ),
                      )
                    else
                      PositionedDirectional(
                        end: 2,
                        top: 2,
                        child: VideoCardMenu(
                          video: video,
                          onToggleFavorite: onToggleFavorite,
                          onOrganize: onOrganize,
                          onDelete: onDelete,
                          overlay: true,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: Text(
                      video.effectiveTitle,
                      autoDirection: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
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

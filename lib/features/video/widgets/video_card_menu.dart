import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_item.dart';
import '../utils/video_player_navigation.dart';
import 'video_details_sheet.dart';

/// Overflow menu shared by video cards and rows.
///
/// Only actions with a real implementation are listed: details and the
/// persisted favorite toggle.
class VideoCardMenu extends StatelessWidget {
  final VideoItem video;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onOrganize;
  final VoidCallback? onDelete;
  final bool overlay;

  const VideoCardMenu({
    super.key,
    required this.video,
    required this.onToggleFavorite,
    this.onOrganize,
    this.onDelete,
    this.overlay = false,
  });

  @override
  Widget build(BuildContext context) {
    final favorite = video.isFavorite;
    return PopupMenuButton<String>(
      tooltip: tr(context, 'خيارات الفيديو'),
      padding: EdgeInsets.zero,
      color: context.colors.surfaceContainerHigh,
      onSelected: (value) {
        if (value == 'play') {
          openVideoPlayer(context, video);
        } else if (value == 'details') {
          showVideoDetailsSheet(context, video);
        } else if (value == 'favorite') {
          onToggleFavorite();
        } else if (value == 'organize') {
          onOrganize?.call();
        } else if (value == 'delete') {
          onDelete?.call();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'play',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.play_circle_outline_rounded,
                size: 18,
                color: context.colors.primary,
              ),
              SizedBox(width: 8),
              Flexible(child: Text('تشغيل الفيديو')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'details',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: context.colors.onSurfaceVariant,
              ),
              SizedBox(width: 8),
              Flexible(child: Text('تفاصيل الفيديو')),
            ],
          ),
        ),
        if (onOrganize != null)
          PopupMenuItem(
            value: 'organize',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.category_outlined,
                  size: 18,
                  color: context.colors.onSurfaceVariant,
                ),
                SizedBox(width: 8),
                Flexible(child: Text('تنظيم الفيديو')),
              ],
            ),
          ),
        PopupMenuItem(
          value: 'favorite',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                favorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 18,
                color: favorite
                    ? context.colors.tertiary
                    : context.colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  favorite ? 'إزالة من المفضلة' : 'إضافة إلى المفضلة',
                ),
              ),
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
                Flexible(child: Text('حذف نهائيًا')),
              ],
            ),
          ),
      ],
      child: Container(
        margin: overlay ? const EdgeInsets.all(4) : EdgeInsets.zero,
        padding: const EdgeInsets.all(6),
        decoration: overlay
            ? BoxDecoration(
                color: Colors.black.withValues(alpha: 0.42),
                shape: BoxShape.circle,
              )
            : null,
        child: Icon(
          Icons.more_vert_rounded,
          size: overlay ? 18 : 22,
          color: overlay ? Colors.white : context.colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

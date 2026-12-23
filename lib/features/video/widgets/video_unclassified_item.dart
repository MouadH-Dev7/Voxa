import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_organization.dart';
import '../utils/video_player_navigation.dart';
import '../utils/video_sorting.dart';
import 'video_badges.dart';
import 'video_card_menu.dart';
import 'video_classification_badge.dart';
import 'video_thumbnail.dart';

class VideoUnclassifiedCard extends StatelessWidget {
  final VideoUnclassifiedItem item;
  final VoidCallback onToggleFavorite;
  final VoidCallback onOrganize;

  const VideoUnclassifiedCard({
    super.key,
    required this.item,
    required this.onToggleFavorite,
    required this.onOrganize,
  });

  @override
  Widget build(BuildContext context) {
    final video = item.video;
    final classification = item.classification;
    final explanation = classification.evidence.isEmpty
        ? 'لم توجد أدلة كافية لتحديد نوع الفيديو.'
        : classification.evidence.join(' ');

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  InkWell(
                    onTap: () => openVideoPlayer(context, video),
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
                      style: const TextStyle(
                        color: AppColors.onSurface,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        video.fileName,
                        if ((video.folderName ?? '').isNotEmpty)
                          video.folderName!,
                      ].join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.outline,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 5),
                    VideoClassificationBadge(
                      classification: classification,
                      compact: true,
                    ),
                  ],
                ),
              ),
              VideoCardMenu(
                video: video,
                onToggleFavorite: onToggleFavorite,
                onOrganize: onOrganize,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            explanation,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.onSurfaceVariant,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton.icon(
              onPressed: onOrganize,
              icon: const Icon(Icons.category_outlined, size: 16),
              label: const Text('تنظيم الفيديو'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.outlineVariant),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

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

class VideoMovieCard extends StatelessWidget {
  final VideoMovie movie;
  final VoidCallback onToggleFavorite;
  final VoidCallback onOrganize;

  const VideoMovieCard({
    super.key,
    required this.movie,
    required this.onToggleFavorite,
    required this.onOrganize,
  });

  @override
  Widget build(BuildContext context) {
    final video = movie.video;
    final classification = movie.classification;
    final resolution = formatVideoResolution(video.width, video.height);
    final meta = [
      if (classification.releaseYear != null) '${classification.releaseYear}',
      formatVideoDuration(video.durationMs),
      if (resolution.isNotEmpty) resolution,
    ].join(' • ');

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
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
                  classification.displayTitle,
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
                const SizedBox(height: 4),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.onSurfaceVariant,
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
    );
  }
}

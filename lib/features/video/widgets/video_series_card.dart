import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_organization.dart';
import '../utils/video_sorting.dart';
import 'video_thumbnail.dart';

class VideoSeriesCard extends StatelessWidget {
  final VideoSeries series;
  final VoidCallback onTap;

  const VideoSeriesCard({super.key, required this.series, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cover = series.coverVideo;
    final duration = series.totalDuration;
    final meta = [
      tr(context, '${series.seasonCount} مواسم'),
      tr(context, '${series.episodeCount} حلقة'),
      if (duration != null) formatVideoDuration(duration.inMilliseconds),
    ].join(' • ');

    return Material(
      color: AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            children: [
              if (cover != null)
                VideoThumbnail(video: cover, width: 112, height: 63)
              else
                Container(
                  width: 112,
                  height: 63,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.tv_rounded, color: AppColors.outline),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      series.title,
                      autoDirection: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.onSurface,
                        fontSize: 14,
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
                  ],
                ),
              ),
              Icon(
                Directionality.of(context) == TextDirection.rtl
                    ? Icons.chevron_left_rounded
                    : Icons.chevron_right_rounded,
                color: AppColors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

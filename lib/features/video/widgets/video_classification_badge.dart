import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_classification.dart';

class VideoClassificationBadge extends StatelessWidget {
  final VideoClassification classification;
  final bool compact;

  const VideoClassificationBadge({
    super.key,
    required this.classification,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = switch (classification.type) {
      VideoClassificationType.movie => (
        'فيلم',
        AppColors.tertiary,
        Icons.movie_rounded,
      ),
      VideoClassificationType.seriesEpisode => (
        'حلقة',
        AppColors.primary,
        Icons.tv_rounded,
      ),
      VideoClassificationType.unclassified => (
        'غير مصنف',
        AppColors.onSurfaceVariant,
        Icons.help_outline_rounded,
      ),
    };
    final confidence = classification.source == VideoClassificationSource.manual
        ? 'يدوي'
        : '${(classification.confidence * 100).round()}%';

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 11 : 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              '$label • $confidence',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.onSurfaceVariant,
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

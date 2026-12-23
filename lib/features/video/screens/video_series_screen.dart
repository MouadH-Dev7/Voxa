import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_classification.dart';
import '../models/video_organization.dart';
import '../models/video_organization_override.dart';
import '../providers/video_library_provider.dart';
import '../providers/video_organization_provider.dart';
import '../utils/video_player_navigation.dart';
import '../utils/video_sorting.dart';
import '../widgets/video_badges.dart';
import '../widgets/video_card_menu.dart';
import '../widgets/video_classification_badge.dart';
import '../widgets/video_classification_editor.dart';
import '../widgets/video_thumbnail.dart';

class VideoSeriesScreen extends StatefulWidget {
  final String seriesId;

  const VideoSeriesScreen({super.key, required this.seriesId});

  @override
  State<VideoSeriesScreen> createState() => _VideoSeriesScreenState();
}

class _VideoSeriesScreenState extends State<VideoSeriesScreen> {
  int? _selectedSeason;
  bool _seasonInitialized = false;

  @override
  Widget build(BuildContext context) {
    final organization = context.watch<VideoOrganizationProvider>();
    final library = context.watch<VideoLibraryProvider>();
    final series = organization.result.seriesById(widget.seriesId);

    if (series == null) {
      return Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          title: const Text('المسلسل'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'لم يعد هذا المسلسل موجودًا بعد إعادة التنظيم.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.onSurfaceVariant),
            ),
          ),
        ),
      );
    }

    final seasons = series.seasons;
    if (!_seasonInitialized && seasons.isNotEmpty) {
      _selectedSeason = seasons.first.seasonNumber;
      _seasonInitialized = true;
    }
    final season = series.season(_selectedSeason) ?? seasons.first;
    final duplicates = season.duplicateEpisodeNumbers;

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(
          series.title,
          autoDirection: true,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            onPressed: () => _renameSeries(context, series),
            tooltip: tr(context, 'إعادة تسمية المسلسل'),
            icon: const Icon(
              Icons.edit_outlined,
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              '${tr(context, '${series.seasonCount} مواسم')} • '
              '${tr(context, '${series.episodeCount} حلقة')}',
              style: const TextStyle(
                color: AppColors.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              itemCount: seasons.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final item = seasons[index];
                final selected = item.seasonNumber == season.seasonNumber;
                return ChoiceChip(
                  selected: selected,
                  onSelected: (_) =>
                      setState(() => _selectedSeason = item.seasonNumber),
                  label: Text(item.displayTitle),
                  labelStyle: TextStyle(
                    color: selected ? AppColors.primary : AppColors.onSurface,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                  selectedColor: AppColors.primaryContainer.withValues(
                    alpha: 0.25,
                  ),
                  backgroundColor: AppColors.surfaceContainer,
                  side: BorderSide(
                    color: selected
                        ? AppColors.primary
                        : AppColors.outlineVariant,
                  ),
                  showCheckmark: false,
                );
              },
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: season.episodes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final episode = season.episodes[index];
                final video = episode.video.withFavorite(
                  library.isFavorite(episode.video.id),
                );
                final number = episode.episodeNumber;
                final isDuplicate =
                    number != null && duplicates.contains(number);
                final title = episode.classification.episodeTitle;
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
                            child: VideoThumbnail(
                              video: video,
                              width: 112,
                              height: 63,
                            ),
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
                              number == null
                                  ? 'حلقة غير مرقمة'
                                  : 'الحلقة $number',
                              autoDirection: true,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.onSurface,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if ((title ?? '').trim().isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                title!.trim(),
                                autoDirection: true,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.onSurfaceVariant,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                            const SizedBox(height: 3),
                            Text(
                              [
                                formatVideoResolution(
                                  video.width,
                                  video.height,
                                ),
                                if (isDuplicate) tr(context, 'نسخة إضافية'),
                              ].where((e) => e.isNotEmpty).join(' • '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.outline,
                                fontSize: 10.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            VideoClassificationBadge(
                              classification: episode.classification,
                              compact: true,
                            ),
                          ],
                        ),
                      ),
                      VideoCardMenu(
                        video: video,
                        onToggleFavorite: () => library.toggleFavorite(video),
                        onOrganize: () =>
                            showVideoClassificationEditor(context, video),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _renameSeries(BuildContext context, VideoSeries series) async {
    final organization = context.read<VideoOrganizationProvider>();
    final controller = TextEditingController(text: series.title);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerHigh,
        title: const Text('إعادة تسمية المسلسل'),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: AppColors.onSurface),
          decoration: InputDecoration(hintText: tr(context, 'اسم المسلسل')),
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

    final now = DateTime.now().millisecondsSinceEpoch;
    for (final season in series.seasons) {
      for (final episode in season.episodes) {
        await organization.setOverride(
          VideoOrganizationOverride(
            videoId: episode.video.id,
            type: VideoClassificationType.seriesEpisode,
            seriesTitle: name,
            seasonNumber: episode.classification.seasonNumber,
            episodeNumber: episode.classification.episodeNumber,
            episodeTitle: episode.classification.episodeTitle,
            updatedAt: now,
          ),
        );
      }
    }
  }
}

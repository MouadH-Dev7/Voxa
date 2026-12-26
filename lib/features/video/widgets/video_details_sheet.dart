import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_item.dart';
import '../utils/video_sorting.dart';
import 'video_thumbnail.dart';

Future<void> showVideoDetailsSheet(BuildContext context, VideoItem video) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.surfaceContainerHigh,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => _VideoDetailsSheet(video: video),
  );
}

class _VideoDetailsSheet extends StatelessWidget {
  final VideoItem video;

  const _VideoDetailsSheet({required this.video});

  @override
  Widget build(BuildContext context) {
    final resolution = formatVideoResolution(video.width, video.height);
    final rows = <({String label, String value})>[
      if (video.fileName.isNotEmpty)
        (label: 'اسم الملف', value: video.fileName),
      if ((video.folderName ?? '').isNotEmpty)
        (label: 'المجلد', value: video.folderName!),
      (label: 'المدة', value: formatVideoDuration(video.durationMs)),
      if (resolution.isNotEmpty) (label: 'الدقة', value: resolution),
      if (formatVideoSize(video.sizeBytes).isNotEmpty)
        (label: 'الحجم', value: tr(context, formatVideoSize(video.sizeBytes))),
      if ((video.mimeType ?? '').isNotEmpty)
        (label: 'نوع الملف', value: video.mimeType!),
      if (video.dateAdded != null)
        (label: 'أُضيف في', value: formatVideoDate(video.dateAdded)),
      if ((video.path ?? '').isNotEmpty) (label: 'المسار', value: video.path!),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.colors.outlineVariant,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                VideoThumbnail(video: video, width: 96, height: 58),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تفاصيل الفيديو',
                        style: TextStyle(
                          color: context.colors.onSurface,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        video.effectiveTitle,
                        autoDirection: true,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.colors.onSurface,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final row in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 76,
                              child: Text(
                                row.label,
                                style: TextStyle(
                                  color: context.colors.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                row.value,
                                autoDirection: row.label == 'المسار'
                                    ? false
                                    : true,
                                textDirection: row.label == 'المسار'
                                    ? TextDirection.ltr
                                    : null,
                                style: TextStyle(
                                  color: context.colors.onSurface,
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

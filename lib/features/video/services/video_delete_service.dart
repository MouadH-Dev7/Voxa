import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_item.dart';
import '../utils/video_sorting.dart';

/// Outcome of a permanent video deletion.
enum VideoDeleteStatus { deleted, cancelled, failed }

class VideoDeleteOutcome {
  final VideoDeleteStatus status;
  final int deleted;
  final int failed;
  final String? reason;

  /// `direct` (no dialog), `request` (system confirmation) or `unknown`.
  final String path;

  const VideoDeleteOutcome({
    required this.status,
    this.deleted = 0,
    this.failed = 0,
    this.reason,
    this.path = 'unknown',
  });

  bool get isDeleted => status == VideoDeleteStatus.deleted;

  String get userMessage => switch (status) {
    VideoDeleteStatus.deleted =>
      failed > 0 ? 'تم حذف $deleted وفشل $failed' : 'تم حذف الفيديو',
    VideoDeleteStatus.cancelled => 'تم إلغاء الحذف',
    VideoDeleteStatus.failed =>
      'تعذر حذف الفيديو${(reason ?? '').isEmpty ? '' : ' (${reason!})'}',
  };
}

/// Deletes videos by MediaStore content URI. Implemented natively; the fake in
/// tests records calls without touching the device.
abstract class VideoDeleteService {
  Future<VideoDeleteOutcome> deleteVideos(List<String> contentUris);
}

class MethodChannelVideoDeleteService implements VideoDeleteService {
  static const MethodChannel _channel = MethodChannel(
    'com.example.melo/video_library',
  );

  @override
  Future<VideoDeleteOutcome> deleteVideos(List<String> contentUris) async {
    if (contentUris.isEmpty) {
      return const VideoDeleteOutcome(
        status: VideoDeleteStatus.failed,
        reason: 'empty',
      );
    }
    try {
      final raw = await _channel.invokeMethod<Map>('deleteVideos', {
        'uris': contentUris,
      });
      if (raw == null) {
        return const VideoDeleteOutcome(
          status: VideoDeleteStatus.failed,
          reason: 'null_response',
        );
      }
      final status = switch (raw['status']?.toString()) {
        'deleted' => VideoDeleteStatus.deleted,
        'cancelled' => VideoDeleteStatus.cancelled,
        _ => VideoDeleteStatus.failed,
      };
      return VideoDeleteOutcome(
        status: status,
        deleted: (raw['deleted'] as num?)?.toInt() ?? 0,
        failed: (raw['failed'] as num?)?.toInt() ?? 0,
        reason: raw['reason']?.toString(),
        path: raw['path']?.toString() ?? 'unknown',
      );
    } on PlatformException catch (error) {
      return VideoDeleteOutcome(
        status: VideoDeleteStatus.failed,
        reason: error.code,
      );
    } catch (_) {
      return const VideoDeleteOutcome(
        status: VideoDeleteStatus.failed,
        reason: 'channel_error',
      );
    }
  }
}

/// Shared confirmation dialog for permanent deletion of multiple selected
/// videos.
Future<bool?> showDeleteSelectedVideosDialog(
  BuildContext context, {
  required int count,
  required String totalSizeText,
}) {
  final localizedSize = tr(context, totalSizeText);
  final sizeLine = totalSizeText.trim().isEmpty
      ? ''
      : '\n${tr(context, 'الحجم الإجمالي: $localizedSize')}';
  final title = count == 1 ? 'حذف الفيديو نهائيًا؟' : 'حذف الفيديوهات المحددة؟';
  final message = count == 1
      ? 'سيتم حذف الفيديو نهائيًا من الجهاز ولا يمكن التراجع عن هذا الإجراء.'
      : 'سيتم حذف $count فيديو نهائيًا من الجهاز ولا يمكن التراجع عن هذا الإجراء.';
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text('${tr(context, message)}$sizeLine'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: context.colors.error),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('حذف'),
        ),
      ],
    ),
  );
}

/// Shared confirmation dialog for permanent deletion.
Future<bool?> showDeleteVideoDialog(BuildContext context, VideoItem video) {
  final size = video.sizeBytes;
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('حذف الفيديو نهائيًا؟'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              video.effectiveTitle,
              autoDirection: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                context,
                'سيُحذف الفيديو من هاتفك ولا يمكن التراجع عن هذا الإجراء.',
              ),
            ),
            if (size != null && size > 0) ...[
              const SizedBox(height: 4),
              Text(
                tr(
                  context,
                  'سيتم تحرير ${tr(context, formatVideoSize(size))}.',
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: context.colors.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('حذف'),
        ),
      ],
    ),
  );
}

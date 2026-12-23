import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_item.dart';
import '../providers/video_library_provider.dart';

/// Lazy, cached thumbnail for one video card.
class VideoThumbnail extends StatelessWidget {
  final VideoItem video;
  final double? width;
  final double? height;
  final BorderRadius borderRadius;

  const VideoThumbnail({
    super.key,
    required this.video,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.read<VideoLibraryProvider>();
    final targetSize = width == null
        ? 320
        : (width! * 2).round().clamp(160, 640);
    final placeholder = _Placeholder(width: width, height: height);

    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: width,
        height: height,
        child: FutureBuilder<String?>(
          future: provider.thumbnailFor(video, size: targetSize),
          builder: (context, snapshot) {
            final path = snapshot.data;
            if (path == null || path.isEmpty) return placeholder;
            return Image.file(
              File(path),
              fit: BoxFit.cover,
              cacheWidth: targetSize,
              errorBuilder: (_, _, _) => placeholder,
            );
          },
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  final double? width;
  final double? height;

  const _Placeholder({this.width, this.height});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      color: AppColors.surfaceContainerHighest,
      alignment: Alignment.center,
      child: const Icon(
        Icons.video_file_outlined,
        color: AppColors.outline,
        size: 28,
      ),
    );
  }
}

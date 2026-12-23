import 'package:flutter/services.dart';

import '../models/video_item.dart';

/// Shares a local video content URI via Android's native share sheet.
Future<bool> shareVideo(VideoItem video) async {
  try {
    final shared = await const MethodChannel('com.example.melo/video_library')
        .invokeMethod<bool>('shareVideo', {
          'uri': video.uri,
          'mimeType': video.mimeType ?? 'video/*',
          'title': video.effectiveTitle,
        });
    return shared == true;
  } catch (_) {
    return false;
  }
}

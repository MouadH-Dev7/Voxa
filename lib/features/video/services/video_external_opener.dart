import 'package:flutter/services.dart';

import '../models/video_item.dart';

/// Opens [video] in another installed app (VLC, gallery, ...).
///
/// Voxa always plays videos in its own player first; this is only offered as a
/// manual escape hatch from the player's error screen when in-app playback of
/// the file fails.
Future<bool> openVideoExternally(VideoItem video) async {
  try {
    final opened = await const MethodChannel('com.example.melo/video_library')
        .invokeMethod<bool>('openExternalVideo', {
          'uri': video.uri,
          'mimeType': video.mimeType ?? 'video/*',
        });
    return opened == true;
  } catch (_) {
    return false;
  }
}

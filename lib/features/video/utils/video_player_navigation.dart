import 'package:flutter/material.dart';

import '../models/video_item.dart';
import '../screens/native_video_player_screen.dart';

/// Opens Voxa's in-app video player for [video].
///
/// When opened from a group screen, pass [playlist] and [initialIndex] so the
/// player offers previous/next episode buttons and optional auto-play.
void openVideoPlayer(
  BuildContext context,
  VideoItem video, {
  Duration start = Duration.zero,
  List<VideoItem>? playlist,
  int initialIndex = 0,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => NativeVideoPlayerScreen(
        video: video,
        start: start,
        playlist: playlist,
        initialIndex: initialIndex,
      ),
    ),
  );
}

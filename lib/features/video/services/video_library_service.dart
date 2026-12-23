import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/video_item.dart';

enum VideoPermissionState {
  granted,

  /// Android 14+ partial access: only user-selected videos are visible.
  limited,
  denied,
  permanentlyDenied,
}

class VideoLibraryException implements Exception {
  final String message;
  final String? debugMessage;

  const VideoLibraryException(this.message, {this.debugMessage});

  @override
  String toString() => debugMessage ?? message;
}

/// Testable boundary around Android MediaStore video discovery.
abstract class VideoLibrarySource {
  Future<VideoPermissionState> ensurePermission();
  Future<List<VideoItem>> queryVideos();
  Future<bool> openSettings();
}

/// Queries videos through a dedicated MethodChannel implemented in
/// `MainActivity.kt` (`MediaStore.Video.Media`).
///
/// This intentionally does not touch the existing audio library or its
/// `on_audio_query` integration.
class VideoLibraryService implements VideoLibrarySource {
  static const MethodChannel channel = MethodChannel(
    'com.example.melo/video_library',
  );

  @override
  Future<VideoPermissionState> ensurePermission() async {
    if (!Platform.isAndroid) return VideoPermissionState.granted;

    final current = await Permission.videos.status;
    if (current.isGranted) return VideoPermissionState.granted;
    if (current == PermissionStatus.limited) {
      return VideoPermissionState.limited;
    }

    final requested = await Permission.videos.request();
    if (requested.isGranted) return VideoPermissionState.granted;
    if (requested == PermissionStatus.limited) {
      return VideoPermissionState.limited;
    }
    if (requested.isPermanentlyDenied) {
      return VideoPermissionState.permanentlyDenied;
    }

    // Android 12 and below expose media through the legacy storage grant.
    final storageStatus = await Permission.storage.status;
    if (storageStatus.isGranted) return VideoPermissionState.granted;
    final storageRequested = await Permission.storage.request();
    if (storageRequested.isGranted) return VideoPermissionState.granted;
    if (storageRequested.isPermanentlyDenied) {
      return VideoPermissionState.permanentlyDenied;
    }
    return VideoPermissionState.denied;
  }

  @override
  Future<List<VideoItem>> queryVideos() async {
    try {
      final raw = await channel.invokeMethod<List<dynamic>>('queryVideos');
      if (raw == null) return const [];
      final seen = <String>{};
      final videos = <VideoItem>[];
      for (final entry in raw) {
        if (entry is! Map) continue;
        final item = VideoItem.fromMap(entry.cast<String, dynamic>());
        if (item.id.isEmpty || item.uri.isEmpty) continue;
        if (!seen.add(item.id)) continue;
        videos.add(item);
      }
      return videos;
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        throw const VideoLibraryException(
          'لا يمكن قراءة الفيديوهات بدون إذن الوصول إلى مكتبة الوسائط.',
          debugMessage: 'MediaStore permission denied',
        );
      }
      throw VideoLibraryException(
        'تعذر قراءة مكتبة الفيديو من الجهاز.',
        debugMessage: '${e.code}: ${e.message}',
      );
    } on MissingPluginException catch (e) {
      throw VideoLibraryException(
        'استعلام الفيديو غير متاح على هذه المنصة.',
        debugMessage: e.toString(),
      );
    }
  }

  @override
  Future<bool> openSettings() => openAppSettings();
}

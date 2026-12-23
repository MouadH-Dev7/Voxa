import '../models/video_item.dart';

/// Resolves a [VideoItem] to a media-kit playable source.
class VideoSourceResolver {
  const VideoSourceResolver();

  /// Returns the best playable source for [item].
  ///
  /// Voxa's Android scanner stores the MediaStore content URI as [VideoItem.uri]
  /// and uses it as the stable identity. We prefer that URI because it respects
  /// scoped storage / partial media access. The legacy filesystem [path] is
  /// used only as a fallback when it is present and readable.
  ResolvedVideoSource resolve(VideoItem item) {
    final uri = item.uri.trim();
    if (uri.isNotEmpty) {
      return ResolvedVideoSource(
        uri: uri,
        usedContentUri: uri.startsWith('content://'),
      );
    }
    final path = item.path?.trim();
    if (path != null && path.isNotEmpty) {
      return ResolvedVideoSource(uri: path, usedContentUri: false);
    }
    throw const VideoSourceResolutionException(
      'لا يمكن فتح هذا الفيديو لأن مصدره غير معروف.',
      debugMessage: 'VideoItem has neither uri nor path',
    );
  }
}

class ResolvedVideoSource {
  final String uri;
  final bool usedContentUri;

  const ResolvedVideoSource({required this.uri, required this.usedContentUri});
}

class VideoSourceResolutionException implements Exception {
  final String userMessage;
  final String? debugMessage;

  const VideoSourceResolutionException(this.userMessage, {this.debugMessage});

  @override
  String toString() => debugMessage ?? userMessage;
}

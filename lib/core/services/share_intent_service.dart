import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import 'import_logger.dart';
import 'youtube_url_utils.dart';

/// Normalized representation of an item received from the Android Share sheet.
class SharedMediaInput {
  final String value;
  final SharedMediaType type;
  final String? mimeType;

  const SharedMediaInput({
    required this.value,
    required this.type,
    this.mimeType,
  });
}

/// Thin wrapper around the Android share-sheet plugin.
///
/// Supports cold-start and warm-start intents, plain-text URLs, local audio or
/// video files, and multi-item shares (`ACTION_SEND_MULTIPLE`).
class ShareIntentService {
  /// Items shared while the app was not running (cold start).
  Future<List<SharedMediaInput>> initialSharedItems() async {
    try {
      final media = await ReceiveSharingIntent.instance.getInitialMedia();
      final items = _toInputs(media);
      if (media.isNotEmpty) {
        try {
          await ReceiveSharingIntent.instance.reset();
        } catch (e, st) {
          ImportLogger.logError(
            stage: 'received',
            operation: 'share_intent_reset',
            error: e,
            stackTrace: st,
          );
        }
      }
      return items;
    } catch (e, st) {
      ImportLogger.logError(
        stage: 'received',
        operation: 'share_intent_initial',
        error: e,
        stackTrace: st,
      );
      return const [];
    }
  }

  /// Items shared while the app is already running (warm share).
  Stream<List<SharedMediaInput>> sharedItemsStream() {
    return ReceiveSharingIntent.instance
        .getMediaStream()
        .map(_toInputs)
        .where((items) => items.isNotEmpty);
  }

  /// Legacy single-text helper kept for compatibility.
  Future<String?> initialSharedText() async {
    final items = await initialSharedItems();
    return items.isEmpty ? null : items.first.value;
  }

  /// Legacy single-text stream helper kept for compatibility.
  Stream<String> sharedTextStream() {
    return sharedItemsStream().map((items) => items.first.value);
  }

  /// Returns the normalized watch URL of the first YouTube video in [text],
  /// or `null` when the shared text is not a supported YouTube link.
  static String? extractYouTubeUrl(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    return YouTubeUrlUtils.extractUrl(text);
  }

  static List<SharedMediaInput> _toInputs(List<SharedMediaFile> media) {
    final out = <SharedMediaInput>[];
    for (final file in media) {
      final value = file.path.trim();
      if (value.isEmpty) continue;
      out.add(
        SharedMediaInput(
          value: value,
          type: file.type,
          mimeType: file.mimeType,
        ),
      );
    }
    return out;
  }
}

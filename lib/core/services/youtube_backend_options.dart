import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Debug-only selection of the YouTube resolve backend and yt-dlp client.
///
/// Values are read from [SharedPreferences] only in debug builds; release
/// builds always use [auto]. This exists so the two engines can be compared on
/// a device from the import diagnostics screen.
class YouTubeBackendOptions {
  static const String backendKey = 'debug_youtube_backend';
  static const String clientKey = 'debug_ytdlp_client';

  static const String auto = 'auto';
  static const String newPipe = 'newpipe';
  static const String ytDlp = 'ytdlp';

  static const List<String> backends = [auto, newPipe, ytDlp];

  /// Verified against the bundled yt-dlp source where possible; empty means
  /// yt-dlp's own default client order.
  static const List<String> ytDlpClients = [
    '',
    'android_vr',
    'android_sdkless',
    'ios',
    'tv',
    'web_safari',
  ];

  final String backend;
  final String ytDlpClient;

  const YouTubeBackendOptions({this.backend = auto, this.ytDlpClient = ''});

  static Future<YouTubeBackendOptions> load() async {
    if (!kDebugMode) return const YouTubeBackendOptions();
    try {
      final prefs = await SharedPreferences.getInstance();
      final backend = prefs.getString(backendKey) ?? auto;
      final client = prefs.getString(clientKey) ?? '';
      return YouTubeBackendOptions(
        backend: backends.contains(backend) ? backend : auto,
        ytDlpClient: ytDlpClients.contains(client) ? client : '',
      );
    } catch (_) {
      return const YouTubeBackendOptions();
    }
  }

  static Future<void> save({
    required String backend,
    required String ytDlpClient,
  }) async {
    if (!kDebugMode) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(backendKey, backend);
    await prefs.setString(clientKey, ytDlpClient);
  }
}

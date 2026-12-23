import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Debug-only startup smoke check for the bundled FFmpegKit native libraries.
///
/// Run Phase 2 gate: confirms `FFmpegKit.execute("-version")` returns a
/// version string without missing-library or loading errors before the muxing
/// pipeline depends on FFmpeg. Log lines use the `MeloFFmpegSmoke` tag; find
/// them with `flutter run` console output or:
///   adb logcat | grep MeloFFmpegSmoke
Future<bool> runFFmpegSmokeTestIfDebug() async {
  if (!kDebugMode || !Platform.isAndroid) return false;
  try {
    final session = await FFmpegKit.execute('-version');
    final returnCode = await session.getReturnCode();
    final output = (await session.getOutput() ?? '').trim();
    final versionLine = output
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .firstWhere(
          (line) => line.toLowerCase().contains('ffmpeg version'),
          orElse: () => '',
        );
    final kitVersion = await FFmpegKitConfig.getVersion();
    final ffmpegVersion = await FFmpegKitConfig.getFFmpegVersion();
    final success = ReturnCode.isSuccess(returnCode) && versionLine.isNotEmpty;
    if (success) {
      debugPrint(
        'MeloFFmpegSmoke: SUCCESS kit=$kitVersion ffmpeg=$ffmpegVersion '
        'returnCode=${returnCode?.getValue()} versionLine=$versionLine',
      );
    } else {
      final stack = await session.getFailStackTrace();
      final snippet = output.length > 800 ? output.substring(0, 800) : output;
      debugPrint(
        'MeloFFmpegSmoke: FAILED returnCode=${returnCode?.getValue()} '
        'kit=$kitVersion ffmpeg=$ffmpegVersion stack=$stack output=$snippet',
      );
    }
    return success;
  } on MissingPluginException catch (e) {
    debugPrint('MeloFFmpegSmoke: FAILED plugin unavailable: $e');
    return false;
  } catch (e) {
    debugPrint('MeloFFmpegSmoke: FAILED exception=$e');
    return false;
  }
}

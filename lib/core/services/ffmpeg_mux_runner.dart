import 'dart:async';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_session.dart';

/// Handle around an in-flight FFmpeg execution that can request cancellation.
abstract class FFmpegExecution {
  Future<void> cancel();
}

/// Thin abstraction around FFmpegKit so DASH muxing can be unit-tested with a
/// fake executor instead of running real FFmpeg.
abstract class FFmpegExecutor {
  /// Starts an FFmpeg session with [arguments] and completes with its return
  /// code (`0` means success).
  ///
  /// [onProgress] receives the media time position reported by FFmpeg in
  /// milliseconds.
  /// [onStarted] receives a cancellable handle once the session exists. It may
  /// fire after the session has already completed on very fast failures.
  Future<int> execute(
    List<String> arguments, {
    required void Function(int timeMs) onProgress,
    required void Function(FFmpegExecution execution) onStarted,
  });
}

/// Real [FFmpegExecutor] backed by `ffmpeg_kit_flutter_new`.
class FFmpegKitExecutor implements FFmpegExecutor {
  bool _statisticsEnabled = false;

  /// Redacted tail of the most recent FFmpeg session output, kept for
  /// diagnostics when a mux exits with a non-zero return code.
  String? lastOutputTail;

  @override
  Future<int> execute(
    List<String> arguments, {
    required void Function(int timeMs) onProgress,
    required void Function(FFmpegExecution execution) onStarted,
  }) async {
    if (!_statisticsEnabled) {
      try {
        await FFmpegKitConfig.enableStatistics();
      } catch (_) {
        // Redirection is already enabled by the plugin initializer; ignore.
      }
      _statisticsEnabled = true;
    }

    final completer = Completer<int>();
    var completed = false;

    void finish(int code) {
      if (completed) return;
      completed = true;
      if (!completer.isCompleted) completer.complete(code);
    }

    final session = await FFmpegKit.executeWithArgumentsAsync(
      arguments,
      (completedSession) {
        unawaited(_finishWithReturnCode(completedSession, finish));
      },
      null,
      (statistics) => onProgress(statistics.getTime()),
    );

    onStarted(_FFmpegKitExecution(session));
    return completer.future;
  }

  Future<void> _finishWithReturnCode(
    FFmpegSession session,
    void Function(int code) finish,
  ) async {
    try {
      final output = await session.getOutput();
      if (output != null && output.trim().isNotEmpty) {
        lastOutputTail = redactFfmpegOutput(output);
      }
    } catch (_) {
      // Output capture is best-effort diagnostics only.
    }
    try {
      final returnCode = await session.getReturnCode();
      finish(returnCode?.getValue() ?? -1);
    } catch (_) {
      finish(-1);
    }
  }

  /// Keeps only the last few meaningful FFmpeg lines with URLs, credentials
  /// and absolute device paths removed so diagnostics stay redacted.
  static String redactFfmpegOutput(String raw) {
    final lines = raw
        .split(RegExp(r'[\r\n]+'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    final tail = lines.length <= 4 ? lines : lines.sublist(lines.length - 4);
    return tail.map(_redactLine).join(' | ');
  }

  static String _redactLine(String line) {
    final redacted = line
        .replaceAll(RegExp(r'https?://\S+'), '<url>')
        .replaceAll(
          RegExp(
            r'(?:token|access_token|refresh_token|authorization|signature|sig|key)\s*[:=]\s*[^\s&,;]+',
            caseSensitive: false,
          ),
          '<secret>',
        )
        .replaceAll(RegExp(r"(?:/[^\s:']+)+"), '<path>')
        .replaceAll(RegExp(r"[A-Za-z]:\\[^\s']+"), '<path>');
    return redacted.length <= 220 ? redacted : redacted.substring(0, 220);
  }
}

class _FFmpegKitExecution implements FFmpegExecution {
  final FFmpegSession _session;

  _FFmpegKitExecution(this._session);

  @override
  Future<void> cancel() async {
    try {
      await _session.cancel();
    } catch (_) {
      // Session may already be finished; cancellation is best-effort.
    }
  }
}

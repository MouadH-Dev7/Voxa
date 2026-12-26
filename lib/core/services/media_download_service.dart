import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';

import 'ffmpeg_mux_runner.dart';
import 'import_failure.dart';
import 'import_logger.dart';
import 'media_source.dart';
import 'media_storage_service.dart';
import 'source_resolver.dart';
import 'youtube_stream_resolver.dart';
import 'youtube_url_utils.dart';

/// Raised when an active import/download is cancelled by the user.
class DownloadCancelledException implements Exception {
  const DownloadCancelledException();
}

/// Live transfer progress emitted during an active download.
class DownloadProgress {
  final int bytesReceived;
  final int? totalBytes;
  final double? progressFraction;
  final double? bytesPerSecond;
  final Duration? estimatedRemaining;

  const DownloadProgress({
    required this.bytesReceived,
    this.totalBytes,
    this.progressFraction,
    this.bytesPerSecond,
    this.estimatedRemaining,
  });
}

/// Represents one `[start, endExclusive)` slice of a parallel Range download.
class ByteChunkRange {
  final int index;
  final int start;
  final int endExclusive;

  const ByteChunkRange({
    required this.index,
    required this.start,
    required this.endExclusive,
  });

  int get length => endExclusive - start;

  String get httpRangeHeader => 'bytes=$start-${endExclusive - 1}';

  @override
  bool operator ==(Object other) =>
      other is ByteChunkRange &&
      other.index == index &&
      other.start == start &&
      other.endExclusive == endExclusive;

  @override
  int get hashCode => Object.hash(index, start, endExclusive);
}

/// Stage updates emitted by [MediaImporter] while executing a job.
enum ImporterStage { downloading, muxing, converting, saving }

/// Verified output produced by [MediaImporter].
class ImportedMediaResult {
  final String filePath;
  final String title;
  final String artist;
  final int? durationMs;
  final String extension;
  final ImportStorageLocation storageLocation;
  final String? mediaStoreUri;
  final int fileSizeBytes;

  const ImportedMediaResult({
    required this.filePath,
    required this.title,
    required this.artist,
    this.durationMs,
    required this.extension,
    this.storageLocation = ImportStorageLocation.private,
    this.mediaStoreUri,
    this.fileSizeBytes = 0,
  });
}

/// Abstraction for converting a downloaded/local container into another
/// supported audio format (e.g. lossless AAC demux from MP4 to M4A).
abstract class AudioFormatConverter {
  Future<String> extractM4aFromVideo({
    required String inputPath,
    required String outputPath,
  });
}

/// Abstraction for muxing a DASH video-only stream with an AAC audio stream
/// into a single playable MP4.
///
/// The primary implementation is [FFmpegDashMuxer] (FFmpegKit stream copy);
/// [AndroidDashMuxer] (MediaExtractor + MediaMuxer) remains the fallback.
abstract class DashMuxer {
  Future<void> muxToMp4({
    required String videoPath,
    required String audioPath,
    required String outputPath,
    String? jobId,
    Duration? expectedDuration,
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  });

  /// Requests cancellation of the in-flight mux for [jobId], if any.
  Future<void> cancelMux(String jobId);
}

/// Downloads and merges a YouTube DASH selection through yt-dlp as a recovery
/// path when a device cannot open the individually downloaded MP4 fragments.
abstract class MergedYouTubeVideoDownloader {
  Future<String> downloadMerged({
    required String url,
    required int maxHeight,
    required String outputBasePath,
    required String processId,
    void Function(double percent, Duration? eta)? onProgress,
  });

  Future<void> cancel(String processId);
}

/// Builds yt-dlp's video selector chain without depending on device state.
///
/// The first selector prefers AVC1 + AAC MP4; the chain ends in the generic
/// `bv*+ba/b` fallback so a device is never stuck on one format filter.
class YouTubeVideoFormatSelector {
  static const String finalFallbackSelector = 'bv*+ba/b';
  static const String primaryBranch = 'avc1_m4a_preferred';
  static const String mp4Branch = 'mp4_aac_fallback';
  static const String finalBranch = 'merge_best_fallback';

  static String build(int height) {
    final boundedHeight = height.clamp(144, 4320);
    return 'bv*[height<=$boundedHeight][vcodec^=avc1]+'
        'ba[acodec^=mp4a]/'
        'b[ext=mp4][height<=$boundedHeight][acodec^=mp4a]';
  }

  /// Second branch: any MP4 video + AAC audio up to [height].
  static String mp4Fallback(int height) {
    final boundedHeight = height.clamp(144, 4320);
    return 'bv*[height<=$boundedHeight][ext=mp4]+ba[acodec^=mp4a]/'
        'b[height<=$boundedHeight][ext=mp4]';
  }

  /// Ordered selectors tried until one produces an output file.
  static List<String> candidates(int height) => [
    build(height),
    mp4Fallback(height),
    finalFallbackSelector,
  ];

  /// Human-readable branch identity matching [candidates] by index.
  static List<String> get branchNames => const [
    primaryBranch,
    mp4Branch,
    finalBranch,
  ];

  static String branchNameAt(int index) =>
      index >= 0 && index < branchNames.length
      ? branchNames[index]
      : 'fallback_$index';
}

class YtDlpVideoTrackReport {
  final bool hasVideo;
  final bool hasAacAudio;

  const YtDlpVideoTrackReport({
    required this.hasVideo,
    required this.hasAacAudio,
  });

  factory YtDlpVideoTrackReport.fromNative(Map<Object?, Object?> response) =>
      YtDlpVideoTrackReport(
        hasVideo: response['hasVideoTrack'] == true,
        hasAacAudio: response['hasAacAudioTrack'] == true,
      );

  bool get isComplete => hasVideo && hasAacAudio;
}

class YtDlpVideoFailureMessage {
  static String forStage(String stage) => switch (stage) {
    'extract' => 'فشل استخراج الفيديو',
    'format_selection' => 'تعذر اختيار جودة الفيديو',
    'url_guard' => 'رابط الفيديو غير صالح لمحرك التنزيل',
    'download' => 'فشل تنزيل الفيديو',
    'merge' => 'فشل دمج الفيديو',
    _ => 'فشل تنزيل الفيديو أو دمجه',
  };
}

class AndroidMergedYouTubeVideoDownloader
    implements MergedYouTubeVideoDownloader {
  static const MethodChannel _channel = MethodChannel(
    'com.example.melo/youtube_resolver',
  );
  static final Map<String, void Function(double, Duration?)> _progressHandlers =
      {};
  static bool _handlerInstalled = false;

  static void _installProgressHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'downloadProgress' || call.arguments is! Map) return;
      final data = Map<String, dynamic>.from(call.arguments as Map);
      final id = data['processId']?.toString();
      final callback = id == null ? null : _progressHandlers[id];
      if (callback != null) {
        callback(
          (data['percent'] as num?)?.toDouble() ?? 0,
          Duration(seconds: (data['etaSeconds'] as num?)?.toInt() ?? 0),
        );
      }
    });
  }

  @override
  Future<String> downloadMerged({
    required String url,
    required int maxHeight,
    required String outputBasePath,
    required String processId,
    void Function(double percent, Duration? eta)? onProgress,
  }) async {
    _installProgressHandler();
    if (onProgress != null) _progressHandlers[processId] = onProgress;
    late final Map<String, dynamic>? response;
    try {
      response = await _channel.invokeMapMethod<String, dynamic>(
        'downloadMergedVideo',
        {
          'url': url,
          'height': maxHeight,
          'formatSelector': YouTubeVideoFormatSelector.build(maxHeight),
          'formatCandidates': YouTubeVideoFormatSelector.candidates(maxHeight),
          'formatBranches': YouTubeVideoFormatSelector.branchNames,
          'outputBasePath': outputBasePath,
          'processId': processId,
        },
      );
    } finally {
      _progressHandlers.remove(processId);
    }
    if (response?['success'] == true) {
      ImportLogger.logInfo(
        stage: 'downloading',
        operation: 'youtube_ytdlp_selector_branch_used',
        message:
            'branch=${response?['selectorBranch'] ?? 'unknown'} '
            'attempts=${response?['selectorAttempts'] ?? 1} '
            'usedInfoJson=${response?['usedInfoJson'] ?? false} '
            'url=${YouTubeVideoPageUrl.describe(url)}',
      );
    }
    if (response?['success'] != true) {
      final stageLabel = (response?['stageLabel'] ?? '').toString().trim();
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.conversionFailed,
          stage: 'converting',
          userMessage: stageLabel.isEmpty
              ? YtDlpVideoFailureMessage.forStage(
                  (response?['errorStage'] ?? 'unknown').toString(),
                )
              : stageLabel,
          debugMessage:
              'yt-dlp video execute failed stage=${response?['errorStage'] ?? 'unknown'} '
              'code=${response?['errorCode'] ?? 'empty_response'} '
              'exception=${response?['exceptionType'] ?? 'none'} '
              'branch=${response?['selectorBranch'] ?? 'unknown'} '
              'attempts=${response?['selectorAttempts'] ?? 1} '
              'usedInfoJson=${response?['usedInfoJson'] ?? false} '
              'url=${YouTubeVideoPageUrl.describe(url)} '
              'detail=${response?['detail'] ?? 'none'}',
          originalExceptionType:
              (response?['exceptionType'] ?? 'YtDlpDownloadException')
                  .toString(),
          isRetryable: true,
        ),
      );
    }
    final trackReport = YtDlpVideoTrackReport.fromNative(response ?? const {});
    if (!trackReport.isComplete) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.conversionFailed,
          stage: 'converting',
          userMessage: trackReport.hasVideo
              ? 'فشل دمج الصوت مع الفيديو'
              : 'ملف الفيديو الناتج غير صالح',
          debugMessage:
              'yt-dlp output track verification failed: video=${trackReport.hasVideo} aac=${trackReport.hasAacAudio}',
          originalExceptionType: 'YtDlpTrackValidationException',
          isRetryable: true,
        ),
      );
    }
    final outputPath = (response?['outputPath'] ?? '').toString();
    if (outputPath.isEmpty) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.corruptedMedia,
          stage: 'converting',
          userMessage: 'لم يُنشئ محرك YouTube ملف فيديو صالحًا.',
          debugMessage: 'yt-dlp returned an empty outputPath',
          originalExceptionType: 'FormatException',
          isRetryable: true,
        ),
      );
    }
    return outputPath;
  }

  @override
  Future<void> cancel(String processId) async {
    try {
      await _channel.invokeMethod<bool>('cancelMergedVideo', {
        'processId': processId,
      });
    } catch (_) {
      // The yt-dlp process may already have completed.
    }
  }
}

/// Android native `MediaExtractor` + `MediaMuxer` DASH muxer.
class AndroidDashMuxer implements DashMuxer {
  static const MethodChannel defaultChannel = MethodChannel(
    'com.example.melo/media_tools',
  );
  final MethodChannel _channel;
  final bool Function() _isAndroid;

  AndroidDashMuxer({MethodChannel? channel, bool Function()? isAndroid})
    : _channel = channel ?? defaultChannel,
      _isAndroid = isAndroid ?? (() => Platform.isAndroid);

  @override
  Future<void> muxToMp4({
    required String videoPath,
    required String audioPath,
    required String outputPath,
    String? jobId,
    Duration? expectedDuration,
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (!_isAndroid()) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unsupportedFormat,
          stage: 'converting',
          userMessage: 'دمج الصوت والفيديو متاح على Android فقط.',
          debugMessage: 'AndroidDashMuxer called on non-Android',
          originalExceptionType: 'UnsupportedError',
          isRetryable: false,
        ),
      );
    }
    try {
      final raw = await _channel.invokeMethod<dynamic>('muxDashMp4', {
        'videoPath': videoPath,
        'audioPath': audioPath,
        'outputPath': outputPath,
      });
      if (raw is! Map) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.conversionFailed,
            stage: 'converting',
            userMessage: 'تعذر دمج الصوت والفيديو على هذا الجهاز.',
            debugMessage: 'Native muxDashMp4 returned a non-map response',
            originalExceptionType: 'FormatException',
            isRetryable: false,
          ),
        );
      }
      final map = raw.cast<Object?, Object?>();
      if (map['success'] != true) {
        final code = (map['errorCode'] ?? 'mux_failed').toString();
        final message = (map['errorMessage'] ?? '').toString().trim();
        final stage = (map['errorStage'] ?? 'unknown').toString();
        final detail = (map['detail'] ?? 'none').toString();
        final debugMessage =
            'Native muxDashMp4 failed: $code stage=$stage detail=$detail';
        ImportLogger.logInfo(
          stage: 'converting',
          operation: 'diagnostic_native_mux_failed',
          message: debugMessage,
        );
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.conversionFailed,
            stage: 'converting',
            userMessage: message.isNotEmpty
                ? message
                : 'تعذر دمج الصوت والفيديو على هذا الجهاز.',
            debugMessage: debugMessage,
            originalExceptionType: 'PlatformException',
            isRetryable: false,
          ),
        );
      }
    } on ImportException {
      rethrow;
    } on MissingPluginException catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unsupportedFormat,
          stage: 'converting',
          userMessage: 'دمج الصوت والفيديو غير متاح على هذه المنصة.',
          debugMessage: e.toString(),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: false,
          stackTrace: st.toString(),
        ),
      );
    } on PlatformException catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.conversionFailed,
          stage: 'converting',
          userMessage: 'تعذر دمج الصوت والفيديو على هذا الجهاز.',
          debugMessage: '${e.code}: ${e.message}',
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: false,
          stackTrace: st.toString(),
        ),
      );
    }
  }

  @override
  Future<void> cancelMux(String jobId) async {
    // Native MediaMuxer runs synchronously in a single method-channel call and
    // cannot be interrupted; cancellation is honoured by the caller right after
    // muxToMp4 returns.
  }
}

/// Primary DASH muxer: runs FFmpeg stream-copy (`-c copy`) through FFmpegKit,
/// reports progress from FFmpeg statistics vs. the resolver's expected
/// duration, and tracks each job's session so it can be cancelled.
///
/// Falls back to [fallback] (native MediaMuxer) only when FFmpeg exits with a
/// non-zero return code. Cancellation never falls back.
class FFmpegDashMuxer implements DashMuxer {
  static const int cancelReturnCode = 255;

  final FFmpegExecutor _executor;
  final DashMuxer? fallback;
  final Map<String, _ActiveMux> _active = {};

  FFmpegDashMuxer({FFmpegExecutor? executor, this.fallback})
    : _executor = executor ?? FFmpegKitExecutor();

  /// Exact FFmpeg arguments for stream-copy DASH muxing.
  static List<String> buildArguments({
    required String videoPath,
    required String audioPath,
    required String outputPath,
  }) => [
    '-y',
    '-i',
    videoPath,
    '-i',
    audioPath,
    '-c',
    'copy',
    '-map',
    '0:v:0',
    '-map',
    '1:a:0',
    '-shortest',
    // Puts the moov atom first so the saved MP4 starts and seeks faster.
    '-movflags',
    '+faststart',
    outputPath,
  ];

  @override
  Future<void> muxToMp4({
    required String videoPath,
    required String audioPath,
    required String outputPath,
    String? jobId,
    Duration? expectedDuration,
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final arguments = buildArguments(
      videoPath: videoPath,
      audioPath: audioPath,
      outputPath: outputPath,
    );
    final expectedMs = expectedDuration?.inMilliseconds ?? 0;
    final active = jobId == null ? null : _ActiveMux();
    if (jobId != null) _active[jobId] = active!;

    bool cancelRequested() =>
        active?.cancelRequested == true || (isCancelled?.call() ?? false);

    try {
      if (cancelRequested()) throw const DownloadCancelledException();
      var lastProgress = 0.0;
      onProgress?.call(0.0);
      final videoInput = File(videoPath);
      final audioInput = File(audioPath);
      final videoBytes = await videoInput.exists()
          ? await videoInput.length()
          : -1;
      final audioBytes = await audioInput.exists()
          ? await audioInput.length()
          : -1;
      ImportLogger.logInfo(
        stage: 'converting',
        operation: 'diagnostic_ffmpeg_mux_start',
        message:
            'videoBytes=$videoBytes audioBytes=$audioBytes '
            'outputParentWritable=true',
      );

      var returnCode = -1;
      var executorErrorName = 'none';
      try {
        returnCode = await _executor.execute(
          arguments,
          onProgress: (timeMs) {
            if (onProgress == null || expectedMs <= 0) return;
            if (cancelRequested()) return;
            final value = (timeMs / expectedMs).clamp(0.0, 1.0).toDouble();
            if (value <= lastProgress) return;
            lastProgress = value;
            onProgress(value);
          },
          onStarted: (execution) {
            active?.execution = execution;
            if (cancelRequested()) {
              active?.cancelRequested = true;
              unawaited(execution.cancel());
            }
          },
        );
      } catch (error) {
        if (cancelRequested()) throw const DownloadCancelledException();
        executorErrorName = error.runtimeType.toString();
        ImportLogger.logInfo(
          stage: 'converting',
          operation: 'diagnostic_ffmpeg_mux_exception',
          message: 'type=$executorErrorName',
        );
        returnCode = -1;
      }

      if (cancelRequested()) throw const DownloadCancelledException();
      if (returnCode == 0) {
        if (onProgress != null && lastProgress < 1.0) {
          onProgress(1.0);
        }
        return;
      }
      if (returnCode == cancelReturnCode) {
        throw const DownloadCancelledException();
      }

      final executor = _executor;
      final ffmpegTail = executor is FFmpegKitExecutor
          ? FFmpegKitExecutor.redactFfmpegOutput(executor.lastOutputTail ?? '')
          : '';
      ImportLogger.logInfo(
        stage: 'converting',
        operation: 'diagnostic_ffmpeg_mux_failed',
        message:
            'returnCode=$returnCode executorException=$executorErrorName '
            'outputTail=${ffmpegTail.isEmpty ? 'none' : ffmpegTail}',
      );

      final fallbackMuxer = fallback;
      if (fallbackMuxer == null) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.conversionFailed,
            stage: 'converting',
            userMessage: 'تعذر دمج الصوت والفيديو على هذا الجهاز.',
            debugMessage: 'FFmpeg mux failed with returnCode=$returnCode',
            originalExceptionType: 'FFmpegException',
            isRetryable: false,
          ),
        );
      }

      // FFmpeg failed: remove any partial MP4, then try native MediaMuxer.
      final partial = File(outputPath);
      try {
        if (await partial.exists()) await partial.delete();
      } catch (_) {
        // Best-effort cleanup; the fallback opens the path for writing.
      }
      await fallbackMuxer.muxToMp4(
        videoPath: videoPath,
        audioPath: audioPath,
        outputPath: outputPath,
        jobId: jobId,
        expectedDuration: expectedDuration,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      if (cancelRequested()) throw const DownloadCancelledException();
    } finally {
      if (jobId != null) _active.remove(jobId);
    }
  }

  @override
  Future<void> cancelMux(String jobId) async {
    final active = _active[jobId];
    if (active == null) return;
    active.cancelRequested = true;
    final execution = active.execution;
    if (execution != null) {
      try {
        await execution.cancel();
      } catch (_) {
        // Session may already be finished; cancellation is best-effort.
      }
    }
  }
}

class _ActiveMux {
  FFmpegExecution? execution;
  bool cancelRequested = false;
}

/// Android native `MediaExtractor` + `MediaMuxer` implementation for extracting
/// AAC audio from MP4 containers without bundling FFmpeg.
class AndroidAudioFormatConverter implements AudioFormatConverter {
  static const MethodChannel _channel = MethodChannel(
    'com.example.melo/media_tools',
  );

  @override
  Future<String> extractM4aFromVideo({
    required String inputPath,
    required String outputPath,
  }) async {
    if (!Platform.isAndroid) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unsupportedFormat,
          stage: 'converting',
          userMessage: 'استخراج M4A من الفيديو متاح على Android فقط.',
          debugMessage: 'AndroidAudioFormatConverter called on non-Android',
          originalExceptionType: 'UnsupportedError',
          isRetryable: false,
        ),
      );
    }
    try {
      final result = await _channel.invokeMethod<String>('extractAudioToM4a', {
        'inputPath': inputPath,
        'outputPath': outputPath,
      });
      if (result == null || result.isEmpty) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.conversionFailed,
            stage: 'converting',
            userMessage: 'تعذر استخراج الصوت M4A من ملف الفيديو.',
            debugMessage: 'Native extractAudioToM4a returned null/empty',
            originalExceptionType: 'PlatformException',
            isRetryable: false,
          ),
        );
      }
      final outFile = File(result);
      if (!await outFile.exists() || await outFile.length() <= 0) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.conversionFailed,
            stage: 'converting',
            userMessage: 'ملف الصوت المستخرج فارغ أو غير صالح.',
            debugMessage: 'Extracted file missing or 0 bytes at $result',
            originalExceptionType: 'FileSystemException',
            isRetryable: false,
          ),
        );
      }
      return result;
    } on ImportException {
      rethrow;
    } on PlatformException catch (e, st) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.conversionFailed,
          stage: 'converting',
          userMessage: 'تعذر استخراج مسار الصوت AAC من الفيديو. يمكنك تنزيل الصيغة الأصلية بدلاً من ذلك.',
          debugMessage: '${e.code}: ${e.message} (${e.details})',
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: false,
          stackTrace: st.toString(),
        ),
      );
    }
  }
}

/// Persistent, user-facing message when a video stream keeps answering 403
/// after the single permitted refresh attempt.
const String videoSourceForbiddenMessage =
    'تعذر تنزيل الفيديو من هذا المصدر. يمكنك اختيار تنزيل الصوت فقط إذا كان متاحًا.';

/// Telemetry-only detector for a sharp, sustained throughput collapse.
///
/// A drop is reported at most once when the transfer previously sustained at
/// least [fastThresholdBytesPerSecond] within the prior [fastLookback], and
/// then stayed below [slowThresholdBytesPerSecond] for at least [slowSustain].
/// It only signals telemetry; callers must never rotate stream URLs because of
/// a speed drop.
class DownloadSpeedDropDetector {
  static const int fastThresholdBytesPerSecond = 300 * 1024;
  static const int slowThresholdBytesPerSecond = 100 * 1024;
  static const Duration fastLookback = Duration(seconds: 15);
  static const Duration slowSustain = Duration(seconds: 2);

  bool _hasSample = false;
  bool _emitted = false;
  Duration _lastElapsed = Duration.zero;
  int _lastBytes = 0;
  Duration? _lastFastAt;
  Duration? _slowSince;
  int _lastFastBps = 0;
  int _lastSlowBps = 0;
  Duration _slowDuration = Duration.zero;

  int get lastFastBps => _lastFastBps;
  int get lastSlowBps => _lastSlowBps;
  Duration get slowDuration => _slowDuration;
  bool get emitted => _emitted;

  /// Discards rate history before a 403 refresh retry so bytes from the old
  /// URL are never compared against bytes from the new one. The at-most-once
  /// emission guard is intentionally preserved for the whole stream.
  void resetForRetry() {
    _hasSample = false;
    _lastElapsed = Duration.zero;
    _lastBytes = 0;
    _lastFastAt = null;
    _slowSince = null;
    _lastFastBps = 0;
    _lastSlowBps = 0;
    _slowDuration = Duration.zero;
  }

  /// Adds a cumulative-bytes sample at [elapsed] and returns `true` only on the
  /// single sample that completes a qualifying drop.
  bool addSample({required Duration elapsed, required int bytesReceived}) {
    if (_emitted) return false;
    if (!_hasSample) {
      _hasSample = true;
      _lastElapsed = elapsed;
      _lastBytes = bytesReceived;
      return false;
    }
    final dtUs = (elapsed - _lastElapsed).inMicroseconds;
    final delta = bytesReceived - _lastBytes;
    if (delta < 0) {
      // A retry restarted the stream from zero: discard stale rate history.
      _lastElapsed = elapsed;
      _lastBytes = bytesReceived;
      _lastFastAt = null;
      _slowSince = null;
      _slowDuration = Duration.zero;
      return false;
    }
    if (dtUs <= 0) return false;

    final bps = delta * 1000000.0 / dtUs;
    final previousElapsed = _lastElapsed;
    _lastElapsed = elapsed;
    _lastBytes = bytesReceived;

    if (bps >= fastThresholdBytesPerSecond) {
      _lastFastAt = elapsed;
      _lastFastBps = bps.round();
      _slowSince = null;
      _slowDuration = Duration.zero;
      return false;
    }
    if (bps < slowThresholdBytesPerSecond) {
      _slowSince ??= previousElapsed;
      _lastSlowBps = bps.round();
      _slowDuration = elapsed - _slowSince!;
      final fastAt = _lastFastAt;
      final fastIsRecent = fastAt != null && elapsed - fastAt <= fastLookback;
      if (fastIsRecent && _slowDuration >= slowSustain) {
        _emitted = true;
        return true;
      }
      return false;
    }
    _slowSince = null;
    _slowDuration = Duration.zero;
    return false;
  }
}

/// Filename helpers shared across downloader, storage, and tests.
class MediaFileNameUtils {
  MediaFileNameUtils._();

  static const String _fallbackName = 'melo_audio';

  /// Maximum title length in Unicode code points (excluding extension and the
  /// appended `[videoId]` suffix).
  static const int maxTitleCodePoints = 80;

  static final RegExp _unsafeChars = RegExp(
    r'[<>:"/\\|?*%#&!\x00-\x1F\x7F-\x9F]',
  );
  static final RegExp _reservedWindowsNames = RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$',
    caseSensitive: false,
  );

  /// Sanitizes [input] for use as a file name while keeping Arabic and other
  /// Unicode letters intact.
  ///
  /// Unsafe characters (`< > : " / \ | ? * % # & !` and control characters)
  /// become spaces and are collapsed. Leading/trailing whitespace and dots are
  /// trimmed. The title is capped at [maxTitleCodePoints] Unicode code points
  /// (never splitting a surrogate pair). Reserved Windows device names get a
  /// trailing underscore. Empty results use [fallback].
  static String sanitizeFileName(
    String input, {
    String fallback = _fallbackName,
  }) {
    var name = input.replaceAll(_unsafeChars, ' ');
    name = name.replaceAll(RegExp(r'\s+'), ' ');
    name = name.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');

    final runes = name.runes.toList(growable: false);
    if (runes.length > maxTitleCodePoints) {
      name = String.fromCharCodes(runes.take(maxTitleCodePoints));
    }
    name = name.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    if (name.isEmpty) return fallback;

    final dot = name.indexOf('.');
    final stem = dot < 0 ? name : name.substring(0, dot);
    final trimmedStem = stem.trim();
    if (_reservedWindowsNames.hasMatch(trimmedStem)) {
      // Windows reserves the device name before the first dot, so rename the
      // stem itself rather than appending "_" after the extension.
      name = dot < 0
          ? '${trimmedStem}_'
          : '${trimmedStem}_${name.substring(dot)}';
    }
    return name;
  }

  /// Builds a unique `<title> [<id>].<extension>` or `<title>.<extension>` name.
  static String buildFileName({
    required String title,
    String? sourceId,
    required String extension,
    Set<String> existing = const {},
  }) {
    // The title portion is sanitized (and capped at 80 code points) BEFORE
    // the `[videoId]` suffix and extension are appended, so the ID suffix is
    // never truncated or altered.
    final base = sanitizeFileName(title);
    final ext = sanitizeFileName(extension, fallback: 'm4a').toLowerCase();
    final safeId = (sourceId == null || sourceId.trim().isEmpty)
        ? null
        : sanitizeFileName(sourceId, fallback: 'media');
    var candidate = safeId == null ? '$base.$ext' : '$base [$safeId].$ext';
    var counter = 2;
    while (existing.contains(candidate)) {
      candidate = safeId == null
          ? '$base ($counter).$ext'
          : '$base [$safeId] ($counter).$ext';
      counter++;
    }
    return candidate;
  }
}

/// Abstraction so ImportProvider can be tested cleanly without network/disk IO.
abstract class MediaImporter {
  Future<ImportedMediaResult> importMedia({
    required ResolvedMediaSource source,
    required MediaFormatOption format,
    required String jobId,
    required void Function(DownloadProgress progress) onProgress,
    required void Function(ImporterStage stage) onStageChanged,
    required bool Function() isCancelled,
    required bool saveToShared,
    Future<MediaFormatOption?> Function(MediaFormatOption current)?
    refreshFormat,
    void Function(double progress)? onMuxProgress,
    void Function(double progress)? onSaveProgress,
  });

  Future<void> cancelMux(String jobId);

  Future<void> deleteFile(String location);

  Future<bool> fileExists(String location);

  Future<bool> verifyReadable(String location);
}

/// Real HTTP + Local File importer supporting:
/// - Stream-specific User-Agent & Referer headers (preventing YouTube throttling)
/// - Parallel HTTP Range chunking (4-8 connections, up to 10 MB/chunk)
/// - 128 KB buffered single-stream fallback with 1 MB flush intervals
/// - Per-chunk retries with exponential backoff and Range resume
/// - Native M4A extraction from MP4, MediaStore publishing, and verification
class RealMediaImporter implements MediaImporter {
  static const int parallelMinBytes = 256 * 1024; // 256 KB
  static const int maxChunkBytes = 10 * 1024 * 1024; // 10 MB
  static const int parallelLargeFileThresholdBytes = 4 * 1024 * 1024; // 4 MB
  static const int parallelHugeFileThresholdBytes = 32 * 1024 * 1024; // 32 MB
  static const int parallelTargetChunkBytes = 2 * 1024 * 1024; // 2 MB
  static const int parallelMaxChunks = 512;
  static const int maxConcurrentParallelWorkers = 16;
  static const int maxGlobalParallelConnections = 16;
  static const int parallelFlushBufferBytes = 512 * 1024; // 512 KB
  static const Duration parallelChunkIdleTimeout = Duration(seconds: 25);
  static const int singleStreamBufferBytes = 128 * 1024; // 128 KB

  /// Shared across all concurrent downloads so multiple simultaneous videos
  /// smoothly share connections instead of exceeding host limits, starving
  /// timeouts, or triggering CDN rate limits.
  final _AsyncPermitPool _parallelPermits = _AsyncPermitPool(
    maxGlobalParallelConnections,
  );
  static const int singleStreamFlushIntervalBytes = 1024 * 1024; // 1 MB
  static const int singleStreamRangeChunkBytes = 1024 * 1024; // 1 MB

  final http.Client _http;
  final MediaStorage _storage;
  final AudioFormatConverter _converter;
  final DashMuxer _muxer;
  final MergedYouTubeVideoDownloader? _mergedYouTubeDownloader;
  final Duration connectTimeout;
  final Duration readTimeout;
  final int maxTransientRetries;
  final Duration retryBaseDelay;
  final List<Duration> chunkRetryDelays;
  final int defaultParallelChunks;
  final Future<Directory> Function() _temporaryDirectoryProvider;

  /// Grace period after googlevideo URLs are issued: requesting them
  /// immediately returns HTTP 403.
  final Duration postIssuanceDelay;

  /// Wait before re-resolving and retrying a stream that answered HTTP 403.
  final Duration forbiddenRetryDelay;

  /// When true, YouTube videos try the fast direct HTTP/DASH pipeline first
  /// (with `mn=` mirror failover and dynamic work-stealing) and only fall back
  /// to `yt-dlp` if the direct pipeline fails.
  final bool preferDirectHttpForYouTube;

  RealMediaImporter({
    http.Client? httpClient,
    MediaStorage? storage,
    AudioFormatConverter? converter,
    DashMuxer? muxer,
    MergedYouTubeVideoDownloader? mergedYouTubeDownloader,
    this.connectTimeout = const Duration(seconds: 20),
    this.readTimeout = const Duration(seconds: 45),
    this.maxTransientRetries = 4,
    this.retryBaseDelay = const Duration(milliseconds: 600),
    this.chunkRetryDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 3),
      Duration(seconds: 6),
      Duration(seconds: 10),
    ],
    this.defaultParallelChunks = 6,
    Future<Directory> Function()? temporaryDirectoryProvider,
    this.postIssuanceDelay = const Duration(seconds: 4),
    this.forbiddenRetryDelay = const Duration(seconds: 5),
    this.preferDirectHttpForYouTube = false,
  }) : _http =
           httpClient ??
           IOClient(
             HttpClient()
               ..maxConnectionsPerHost = 32
               ..autoUncompress = false
               ..connectionTimeout = connectTimeout
               ..idleTimeout = const Duration(seconds: 30),
           ),
       _storage = storage ?? AndroidMediaStorage(),
       _converter = converter ?? AndroidAudioFormatConverter(),
       _muxer = muxer ?? FFmpegDashMuxer(fallback: AndroidDashMuxer()),
       _temporaryDirectoryProvider =
           temporaryDirectoryProvider ?? getTemporaryDirectory,
       _mergedYouTubeDownloader =
           mergedYouTubeDownloader ??
           (Platform.isAndroid ? AndroidMergedYouTubeVideoDownloader() : null);

  /// Computes contiguous byte ranges `[start, endExclusive)` for [totalBytes].
  ///
  /// - Files `< 256 KB` stay a single chunk.
  /// - Files `256 KB .. 4 MB` use 4 chunks (e.g. `2.4 MB -> 4 x 600 KB`).
  /// - Larger files use [targetChunks] (clamped 4..8, capped at 10 MB/chunk).
  static List<ByteChunkRange> computeByteChunks(
    int totalBytes, {
    int targetChunks = 6,
  }) {
    if (totalBytes <= 0) return const [];
    if (totalBytes < parallelMinBytes) {
      return [ByteChunkRange(index: 0, start: 0, endExclusive: totalBytes)];
    }

    var count = totalBytes <= 4 * 1024 * 1024
        ? math.min(4, targetChunks.clamp(1, 8))
        : targetChunks.clamp(4, 8);

    final minCountForCap = (totalBytes / maxChunkBytes).ceil();
    if (minCountForCap > count) {
      count = minCountForCap;
    }
    count = math.min(count, totalBytes);

    final baseSize = totalBytes ~/ count;
    final remainder = totalBytes % count;
    final ranges = <ByteChunkRange>[];
    var offset = 0;
    for (var i = 0; i < count; i++) {
      final len = baseSize + (i < remainder ? 1 : 0);
      ranges.add(
        ByteChunkRange(index: i, start: offset, endExclusive: offset + len),
      );
      offset += len;
    }
    return ranges;
  }

  /// Normalizes stream headers and guarantees the headers googlevideo CDN
  /// expects, while never dropping a caller-provided value.
  static Map<String, String> buildEffectiveHeaders(
    Map<String, String> rawHeaders, {
    bool youtube = false,
  }) {
    final headers = <String, String>{};
    var hasUa = false;
    rawHeaders.forEach((key, value) {
      final k = key.trim();
      final v = value.trim();
      if (k.isEmpty || v.isEmpty) return;
      if (k.toLowerCase() == 'user-agent') hasUa = true;
      headers[k] = v;
    });
    if (!hasUa) {
      headers['User-Agent'] = defaultStreamUserAgent;
    }
    // NewPipe-legacy sends these on media requests; some CDN edges reject
    // requests that omit them.
    headers.putIfAbsent('Accept', () => '*/*');
    headers.putIfAbsent('Accept-Encoding', () => '*');
    if (youtube) {
      headers.putIfAbsent('Referer', () => 'https://www.youtube.com/');
    }
    return headers;
  }

  @override
  Future<ImportedMediaResult> importMedia({
    required ResolvedMediaSource source,
    required MediaFormatOption format,
    required String jobId,
    required void Function(DownloadProgress progress) onProgress,
    required void Function(ImporterStage stage) onStageChanged,
    required bool Function() isCancelled,
    required bool saveToShared,
    Future<MediaFormatOption?> Function(MediaFormatOption current)?
    refreshFormat,
    void Function(double progress)? onMuxProgress,
    void Function(double progress)? onSaveProgress,
  }) async {
    if (!source.isDownloadable) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unsupportedSource,
          stage: 'validating',
          userMessage:
              source.availabilityReason ??
              SourceResolver.youtubeUnavailableMessage,
          debugMessage:
              'Blocked download attempt for non-downloadable source (${source.type.wireName})',
          originalExceptionType: 'UnsupportedError',
          isRetryable: false,
        ),
      );
    }

    if (!format.isSupported) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unsupportedFormat,
          stage: 'validating',
          userMessage:
              format.unavailableReason ??
              'الصيغة المطلوبة غير مدعومة لهذا المصدر.',
          debugMessage: 'Selected unsupported format ${format.id.name}',
          originalExceptionType: 'UnsupportedError',
          isRetryable: false,
        ),
      );
    }

    if (source.type == MediaSourceType.localMediaFile) {
      return _importLocalMedia(
        source: source,
        format: format,
        jobId: jobId,
        onProgress: onProgress,
        onStageChanged: onStageChanged,
        isCancelled: isCancelled,
        saveToShared: saveToShared,
        onSaveProgress: onSaveProgress,
      );
    }

    return _importRemoteMedia(
      source: source,
      format: format,
      jobId: jobId,
      onProgress: onProgress,
      onStageChanged: onStageChanged,
      isCancelled: isCancelled,
      saveToShared: saveToShared,
      refreshFormat: refreshFormat,
      onMuxProgress: onMuxProgress,
      onSaveProgress: onSaveProgress,
    );
  }

  @override
  Future<void> cancelMux(String jobId) async {
    await _muxer.cancelMux(jobId);
    await _mergedYouTubeDownloader?.cancel(jobId);
  }

  Future<ImportedMediaResult> _importLocalMedia({
    required ResolvedMediaSource source,
    required MediaFormatOption format,
    required String jobId,
    required void Function(DownloadProgress progress) onProgress,
    required void Function(ImporterStage stage) onStageChanged,
    required bool Function() isCancelled,
    required bool saveToShared,
    void Function(double progress)? onSaveProgress,
  }) async {
    final workDir = await _storage.privateImportDirectory();
    final sourceExt = source.originalExtension ?? format.extension;
    final rawTempPath =
        '${workDir.path}${Platform.pathSeparator}tmp_${jobId}_src.$sourceExt';
    final convertedTempPath =
        '${workDir.path}${Platform.pathSeparator}tmp_${jobId}_out.${format.extension}';

    File? rawTempFile;
    File? convertedTempFile;
    try {
      onStageChanged(ImporterStage.downloading);
      if (isCancelled()) throw const DownloadCancelledException();

      if (source.normalizedUrl.startsWith('content://')) {
        rawTempFile = File(rawTempPath);
        final copied = await _storage.readContentUriToTemp(
          contentUri: source.normalizedUrl,
          tempFilePath: rawTempPath,
        );
        if (!copied || !await rawTempFile.exists()) {
          throw ImportException(
            ImportFailure(
              code: ImportErrorCode.permissionDenied,
              stage: 'downloading',
              userMessage: 'تعذر قراءة الملف المحلي المشترك.',
              debugMessage: 'readContentUriToTemp failed for content URI',
              originalExceptionType: 'FileSystemException',
              isRetryable: false,
            ),
          );
        }
      } else {
        final srcFile = File(source.normalizedUrl);
        if (!await srcFile.exists()) {
          throw ImportException(
            ImportFailure(
              code: ImportErrorCode.invalidShare,
              stage: 'downloading',
              userMessage: 'الملف المحلي غير موجود.',
              debugMessage: 'Missing local file: ${source.normalizedUrl}',
              originalExceptionType: 'FileSystemException',
              isRetryable: false,
            ),
          );
        }
        final total = await srcFile.length();
        if (total <= 0) {
          throw ImportException(
            ImportFailure(
              code: ImportErrorCode.corruptedMedia,
              stage: 'downloading',
              userMessage: 'الملف المحلي فارغ أو تالف (0 بايت).',
              debugMessage: 'Local file is 0 bytes',
              originalExceptionType: 'FormatException',
              isRetryable: false,
            ),
          );
        }
        await _ensureFreeSpace(estimatedBytes: total, shared: saveToShared);
        rawTempFile = File(rawTempPath);
        await _copyWithProgress(
          src: srcFile,
          dst: rawTempFile,
          totalBytes: total,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
      }

      if (isCancelled()) throw const DownloadCancelledException();
      final rawSize = await rawTempFile.length();
      if (rawSize <= 0) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.corruptedMedia,
            stage: 'downloading',
            userMessage: 'الملف المنسوخ فارغ (0 بايت).',
            debugMessage: 'Copied local temp file is 0 bytes',
            originalExceptionType: 'FormatException',
            isRetryable: false,
          ),
        );
      }

      var finalReadyPath = rawTempPath;
      if (format.requiresConversion && format.id == MediaFormatId.m4a) {
        onStageChanged(ImporterStage.converting);
        finalReadyPath = await _converter.extractM4aFromVideo(
          inputPath: rawTempPath,
          outputPath: convertedTempPath,
        );
        convertedTempFile = File(finalReadyPath);
        await _safeDelete(rawTempFile);
        rawTempFile = null;
      }

      if (isCancelled()) throw const DownloadCancelledException();
      onStageChanged(ImporterStage.saving);
      final targetName = MediaFileNameUtils.buildFileName(
        title: source.title,
        extension: format.extension,
      );
      final saved = await _storage.saveCompletedFile(
        tempFilePath: finalReadyPath,
        targetFileName: targetName,
        saveToShared: saveToShared,
        onSaveProgress: onSaveProgress,
      );
      rawTempFile = null;
      convertedTempFile = null;

      return ImportedMediaResult(
        filePath: saved.filePath,
        title: source.title,
        artist: (source.author ?? '').trim().isEmpty
            ? 'ملف محلي'
            : source.author!.trim(),
        durationMs: source.duration?.inMilliseconds,
        extension: format.extension,
        storageLocation: saved.storageLocation,
        mediaStoreUri: saved.mediaStoreUri,
        fileSizeBytes: saved.fileSizeBytes,
      );
    } catch (_) {
      await _safeDelete(rawTempFile);
      await _safeDelete(convertedTempFile);
      rethrow;
    }
  }

  Future<ImportedMediaResult> _importRemoteMedia({
    required ResolvedMediaSource source,
    required MediaFormatOption format,
    required String jobId,
    required void Function(DownloadProgress progress) onProgress,
    required void Function(ImporterStage stage) onStageChanged,
    required bool Function() isCancelled,
    required bool saveToShared,
    Future<MediaFormatOption?> Function(MediaFormatOption current)?
    refreshFormat,
    void Function(double progress)? onMuxProgress,
    void Function(double progress)? onSaveProgress,
  }) async {
    final downloadUrl = (format.downloadUrl ?? source.normalizedUrl).trim();
    final initialUri = Uri.tryParse(downloadUrl);
    if (initialUri == null || !initialUri.hasScheme) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.invalidUrl,
          stage: 'validating',
          userMessage: 'رابط التنزيل غير صالح.',
          debugMessage:
              'Invalid download URL: ${ImportLogger.redactUrl(downloadUrl)}',
          originalExceptionType: 'FormatException',
          isRetryable: false,
        ),
      );
    }

    final isYouTube = source.type == MediaSourceType.youtubeLink;
    final estimatedBytes = format.estimatedBytes ?? source.contentLength;
    await _ensureFreeSpace(
      estimatedBytes: estimatedBytes,
      shared: saveToShared,
    );

    final workDir = await _storage.privateImportDirectory();
    Object? ytdlpPrimaryFailure;

    if (isYouTube &&
        format.mediaKind != MediaTrackKind.audio &&
        !preferDirectHttpForYouTube) {
      final downloader = _mergedYouTubeDownloader;
      if (downloader != null) {
        try {
          return await _importYouTubeVideoWithYtDlp(
            source: source,
            format: format,
            jobId: jobId,
            workDir: workDir,
            downloader: downloader,
            onProgress: onProgress,
            onStageChanged: onStageChanged,
            isCancelled: isCancelled,
            saveToShared: saveToShared,
            onSaveProgress: onSaveProgress,
          );
        } on DownloadCancelledException {
          rethrow;
        } catch (error) {
          if (isCancelled()) throw const DownloadCancelledException();
          ytdlpPrimaryFailure = error;
          ImportLogger.logError(
            jobId: jobId,
            stage: 'downloading',
            operation: 'youtube_ytdlp_primary_failed_using_http_fallback',
            sourceType: source.type.wireName,
            error: error,
          );
          // Keep the previous HTTP + mux pipeline as a secondary recovery path.
        }
      }
    }

    if (format.needsMux) {
      final ytdlpAlreadyFailedDownload =
          ytdlpPrimaryFailure is ImportException &&
          ytdlpPrimaryFailure.failure.code == ImportErrorCode.conversionFailed;
      try {
        return await _importDashMux(
          source: source,
          format: format,
          jobId: jobId,
          workDir: workDir,
          isYouTube: isYouTube,
          onProgress: onProgress,
          onStageChanged: onStageChanged,
          isCancelled: isCancelled,
          saveToShared: saveToShared,
          refreshFormat: refreshFormat,
          onMuxProgress: onMuxProgress,
          onSaveProgress: onSaveProgress,
          allowYtDlpMuxFallback: !ytdlpAlreadyFailedDownload,
        );
      } catch (fallbackError, fallbackStack) {
        if (ytdlpPrimaryFailure != null) {
          ImportLogger.logError(
            jobId: jobId,
            stage: 'downloading',
            operation: 'youtube_http_fallback_failed_after_ytdlp',
            sourceType: source.type.wireName,
            error: fallbackError,
          );
          if (ytdlpPrimaryFailure is ImportException &&
              fallbackError is! ImportException) {
            Error.throwWithStackTrace(ytdlpPrimaryFailure, fallbackStack);
          }
        }
        Error.throwWithStackTrace(fallbackError, fallbackStack);
      }
    }

    final streamHeaders = buildEffectiveHeaders(
      format.headers,
      youtube: isYouTube,
    );
    ImportLogger.logInfo(
      jobId: jobId,
      stage: 'downloading',
      operation: 'stream_headers_prepared',
      sourceType: source.type.wireName,
      message: 'User-Agent=${streamHeaders['User-Agent']}',
    );
    final rawExt = format.requiresConversion ? 'mp4' : format.extension;
    final partPath =
        '${workDir.path}${Platform.pathSeparator}dl_$jobId.$rawExt.part';
    final rawTempPath =
        '${workDir.path}${Platform.pathSeparator}dl_$jobId.$rawExt';
    final convertedTempPath =
        '${workDir.path}${Platform.pathSeparator}dl_${jobId}_out.${format.extension}';

    final partFile = File(partPath);
    File? rawTempFile;
    File? convertedTempFile;

    try {
      onStageChanged(ImporterStage.downloading);

      await _downloadStreamToPart(
        initialUri: initialUri,
        partFile: partFile,
        supportsRange:
            source.supportsRange &&
            !(isYouTube && format.mediaKind == MediaTrackKind.audio),
        estimatedBytes: estimatedBytes,
        headers: streamHeaders,
        jobId: jobId,
        sourceType: source.type.wireName,
        isYouTube: isYouTube,
        applyIssuanceDelay:
            isYouTube && format.mediaKind != MediaTrackKind.audio,
        currentFormat: format,
        refreshFormat: refreshFormat,
        onProgress: onProgress,
        isCancelled: isCancelled,
        streamKind: format.mediaKind == MediaTrackKind.audio
            ? 'audio-only'
            : 'video',
        isVideoStream: format.mediaKind != MediaTrackKind.audio,
      );

      if (isCancelled()) throw const DownloadCancelledException();
      if (!await partFile.exists() || await partFile.length() <= 0) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.corruptedMedia,
            stage: 'downloading',
            userMessage: 'الملف المنزَّل فارغ أو تالف (0 بايت).',
            debugMessage: 'Downloaded .part file missing or 0 bytes',
            originalExceptionType: 'FormatException',
            isRetryable: true,
          ),
        );
      }

      if (rawTempPath != partPath) {
        rawTempFile = await partFile.rename(rawTempPath);
      } else {
        rawTempFile = partFile;
      }

      var finalReadyPath = rawTempFile.path;
      if (format.requiresConversion && format.id == MediaFormatId.m4a) {
        onStageChanged(ImporterStage.converting);
        finalReadyPath = await _converter.extractM4aFromVideo(
          inputPath: rawTempFile.path,
          outputPath: convertedTempPath,
        );
        convertedTempFile = File(finalReadyPath);
        await _safeDelete(rawTempFile);
        rawTempFile = null;
      }

      if (isCancelled()) throw const DownloadCancelledException();
      onStageChanged(ImporterStage.saving);
      final targetName = MediaFileNameUtils.buildFileName(
        title: source.title,
        sourceId: source.videoId,
        extension: format.extension,
      );
      final saved = await _storage.saveCompletedFile(
        tempFilePath: finalReadyPath,
        targetFileName: targetName,
        saveToShared: saveToShared,
        onSaveProgress: onSaveProgress,
      );
      rawTempFile = null;
      convertedTempFile = null;

      return ImportedMediaResult(
        filePath: saved.filePath,
        title: source.title,
        artist: (source.author ?? '').trim().isEmpty
            ? source.sourceDisplayName
            : source.author!.trim(),
        durationMs: source.duration?.inMilliseconds,
        extension: format.extension,
        storageLocation: saved.storageLocation,
        mediaStoreUri: saved.mediaStoreUri,
        fileSizeBytes: saved.fileSizeBytes,
      );
    } catch (error, stack) {
      await _safeDelete(partFile);
      await _safeDelete(rawTempFile);
      await _safeDelete(convertedTempFile);
      if (ytdlpPrimaryFailure != null) {
        ImportLogger.logError(
          jobId: jobId,
          stage: 'downloading',
          operation: 'youtube_http_fallback_failed_after_ytdlp',
          sourceType: source.type.wireName,
          error: error,
        );
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<ImportedMediaResult> _importYouTubeVideoWithYtDlp({
    required ResolvedMediaSource source,
    required MediaFormatOption format,
    required String jobId,
    required Directory workDir,
    required MergedYouTubeVideoDownloader downloader,
    required void Function(DownloadProgress progress) onProgress,
    required void Function(ImporterStage stage) onStageChanged,
    required bool Function() isCancelled,
    required bool saveToShared,
    void Function(double progress)? onSaveProgress,
  }) async {
    final maxHeight =
        int.tryParse(
          RegExp(r'(\d+)').firstMatch(format.qualityLabel ?? '')?.group(1) ??
              '',
        ) ??
        720;
    final providedUrl = source.normalizedUrl;
    final pageUrl =
        YouTubeVideoPageUrl.build(
          videoId: source.videoId,
          candidateUrl: source.rawInput,
        ) ??
        YouTubeVideoPageUrl.build(candidateUrl: source.normalizedUrl);
    if (pageUrl == null || !YouTubeVideoPageUrl.isYouTubePage(pageUrl)) {
      ImportLogger.logInfo(
        jobId: jobId,
        stage: 'downloading',
        operation: 'youtube_ytdlp_url_guard_blocked',
        sourceType: source.type.wireName,
        message:
            'provided=${YouTubeVideoPageUrl.describe(providedUrl)} '
            'raw=${YouTubeVideoPageUrl.describe(source.rawInput)} '
            'built=${YouTubeVideoPageUrl.describe(pageUrl)} '
            'fallback=http_dash ytdlpStarted=false',
      );
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.invalidUrl,
          stage: 'validating',
          userMessage: YtDlpVideoFailureMessage.forStage('url_guard'),
          debugMessage:
              'yt-dlp URL guard blocked non-YouTube page URL '
              '(provided=${YouTubeVideoPageUrl.describe(providedUrl)} '
              'raw=${YouTubeVideoPageUrl.describe(source.rawInput)} '
              'built=${YouTubeVideoPageUrl.describe(pageUrl)})',
          originalExceptionType: 'StateError',
          isRetryable: false,
        ),
      );
    }
    ImportLogger.logInfo(
      jobId: jobId,
      stage: 'downloading',
      operation: 'youtube_ytdlp_url_canonical',
      sourceType: source.type.wireName,
      message:
          'provided=${YouTubeVideoPageUrl.describe(providedUrl)} '
          'selected=${YouTubeVideoPageUrl.describe(pageUrl)}',
    );
    final cacheRoot = await _temporaryDirectoryProvider();
    final cacheDir = Directory(
      '${cacheRoot.path}${Platform.pathSeparator}melo_ytdlp',
    );
    await cacheDir.create(recursive: true);
    final basePath =
        '${cacheDir.path}${Platform.pathSeparator}yt_dlp_video_$jobId';
    final expectedOutput = File('$basePath.mp4');
    await _safeDelete(expectedOutput);
    onStageChanged(ImporterStage.downloading);
    ImportLogger.logInfo(
      jobId: jobId,
      stage: 'downloading',
      operation: 'youtube_ytdlp_primary_start',
      sourceType: source.type.wireName,
      message:
          'height=$maxHeight formatSelector=${YouTubeVideoFormatSelector.primaryBranch} '
          'branches=${YouTubeVideoFormatSelector.branchNames.join(",")}',
    );
    late final String outputPath;
    // yt-dlp downloads the video and audio streams separately for a merged
    // video and reports progress per stream, so the percentage restarts at 0
    // when the second stream begins. Map both streams onto one continuous,
    // monotonic 0-100% range instead of letting progress drop back to zero.
    const expectedDownloadSegments = 2;
    var segmentIndex = 0;
    var segmentLastPercent = 0.0;
    var maxReportedFraction = 0.0;
    double? lastEtaSeconds;
    void emitFraction(double fraction) {
      final clamped = fraction.clamp(0.0, 1.0).toDouble();
      final monotonic = clamped < maxReportedFraction
          ? maxReportedFraction
          : clamped;
      maxReportedFraction = monotonic;
      final estimate = format.estimatedBytes ?? source.contentLength;
      onProgress(
        DownloadProgress(
          bytesReceived: estimate == null ? 0 : (estimate * monotonic).round(),
          totalBytes: estimate,
          progressFraction: monotonic,
          estimatedRemaining: lastEtaSeconds == null
              ? null
              : Duration(seconds: lastEtaSeconds!.round()),
        ),
      );
    }

    try {
      outputPath = await downloader.downloadMerged(
        url: pageUrl,
        maxHeight: maxHeight,
        outputBasePath: basePath,
        processId: jobId,
        onProgress: (percent, eta) {
          if (isCancelled()) return;
          if (percent < 0) return;
          final rawPercent = percent.clamp(0.0, 100.0).toDouble();
          if (eta != null) lastEtaSeconds = eta.inMilliseconds / 1000.0;
          if (rawPercent <= 5.0 && segmentLastPercent >= 25.0) {
            if (segmentIndex < expectedDownloadSegments - 1) {
              segmentIndex++;
            }
            segmentLastPercent = rawPercent;
          } else if (rawPercent > segmentLastPercent) {
            segmentLastPercent = rawPercent;
          }
          final fraction =
              (segmentIndex + rawPercent / 100.0) / expectedDownloadSegments;
          emitFraction(fraction);
        },
      );
    } catch (_) {
      for (final file in cacheDir.listSync().whereType<File>()) {
        if (file.path == '$basePath.mp4' || file.path.startsWith('$basePath.')) {
          await _safeDelete(file);
        }
      }
      rethrow;
    }
    if (isCancelled()) throw const DownloadCancelledException();
    final output = File(outputPath);
    if (!await output.exists() || await output.length() <= 0) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.corruptedMedia,
          stage: 'converting',
          userMessage: 'لم يُنشئ محرك YouTube ملف فيديو صالحًا.',
          debugMessage: 'yt-dlp primary output missing or empty',
          originalExceptionType: 'FormatException',
          isRetryable: true,
        ),
      );
    }
    if (maxReportedFraction < 1.0) {
      emitFraction(1.0);
    }
    ImportLogger.logInfo(
      jobId: jobId,
      stage: 'downloading',
      operation: 'youtube_ytdlp_primary_done',
      sourceType: source.type.wireName,
      message: 'bytes=${await output.length()}',
    );
    onStageChanged(ImporterStage.saving);
    final targetName = MediaFileNameUtils.buildFileName(
      title: source.title,
      sourceId: source.videoId,
      extension: output.path.split('.').last.toLowerCase(),
    );
    ImportLogger.logInfo(
      jobId: jobId,
      stage: 'saving',
      operation: 'diagnostic_video_save_target',
      sourceType: source.type.wireName,
      message:
          'collection=${saveToShared ? "Video" : "private"} '
          'relativePath=${saveToShared ? "Movies/Voxa" : "app-documents/Voxa"} '
          'mimeType=${mediaMimeTypeForFileName(targetName, isVideo: true)} '
          'codePath=MediaStorage.saveCompletedFile',
    );
    final saved = await _storage.saveCompletedFile(
      tempFilePath: output.path,
      targetFileName: targetName,
      saveToShared: saveToShared,
      isVideo: true,
      onSaveProgress: onSaveProgress,
    );
    ImportLogger.logInfo(
      jobId: jobId,
      stage: 'saving',
      operation: 'diagnostic_video_saved',
      sourceType: source.type.wireName,
      message:
          'storage=${saved.storageLocation.name} '
          'contentUri=${saved.mediaStoreUri != null} '
          'mimeType=${mediaMimeTypeForFileName(targetName, isVideo: true)} '
          'size=${saved.fileSizeBytes}',
    );
    for (final file in cacheDir.listSync().whereType<File>()) {
      if (file.uri.pathSegments.last.startsWith('yt_dlp_video_$jobId.')) {
        await _safeDelete(file);
      }
    }
    return ImportedMediaResult(
      filePath: saved.filePath,
      title: source.title,
      artist: (source.author ?? '').trim().isEmpty
          ? source.sourceDisplayName
          : source.author!.trim(),
      durationMs: source.duration?.inMilliseconds,
      extension: output.path.split('.').last.toLowerCase(),
      storageLocation: saved.storageLocation,
      mediaStoreUri: saved.mediaStoreUri,
      fileSizeBytes: saved.fileSizeBytes,
    );
  }

  /// Downloads one stream into [partFile], applying the Round 7 protections:
  /// the post-issuance delay, bounded Range requests, the required headers and
  /// a single 403 retry after re-resolving the stream URL.
  /// Downloads one stream into [partFile], applying the Round 7 protections:
  /// the post-issuance delay, bounded Range requests and the required headers,
  /// plus a bounded recovery policy for expired source URLs and transient
  /// network/server failures.
  Future<void> _downloadStreamToPart({
    required Uri initialUri,
    required File partFile,
    required bool supportsRange,
    required int? estimatedBytes,
    required Map<String, String> headers,
    required String jobId,
    required String sourceType,
    required bool isYouTube,
    required bool applyIssuanceDelay,
    required MediaFormatOption currentFormat,
    required Future<MediaFormatOption?> Function(MediaFormatOption current)?
    refreshFormat,
    required void Function(DownloadProgress progress) onProgress,
    required bool Function() isCancelled,
    String streamKind = 'audio-only',
    bool isVideoStream = false,
  }) async {
    final streamClock = Stopwatch()..start();
    final useProbe =
        supportsRange &&
        (estimatedBytes == null || estimatedBytes >= parallelMinBytes);
    ImportLogger.logInfo(
      jobId: jobId,
      stage: 'downloading',
      operation: 'stream_transfer_start',
      sourceType: sourceType,
      message:
          'streamType=$streamKind supportsRange=$supportsRange '
          'probe=${useProbe ? "enabled" : "not_used"}',
    );
    final speedDetector = DownloadSpeedDropDetector();
    final transferClock = Stopwatch()..start();
    var firstByteLogged = false;
    var lastThroughputAt = Duration.zero;
    var lastThroughputBytes = 0;
    void reportProgress(DownloadProgress progress) {
      if (!firstByteLogged && progress.bytesReceived > 0) {
        firstByteLogged = true;
        ImportLogger.logInfo(
          jobId: jobId,
          stage: 'downloading',
          operation: 'diagnostic_first_byte',
          sourceType: sourceType,
          message:
              'streamType=$streamKind elapsedMs=${streamClock.elapsedMilliseconds}',
        );
      }
      // Measured throughput every 5 s; the User-Agent is reduced to its kind.
      final elapsed = transferClock.elapsed;
      final sinceLast = elapsed - lastThroughputAt;
      if (sinceLast >= const Duration(seconds: 5)) {
        final deltaBytes = progress.bytesReceived - lastThroughputBytes;
        final bytesPerSecond = deltaBytes * 1000 ~/ sinceLast.inMilliseconds;
        ImportLogger.logInfo(
          jobId: jobId,
          stage: 'downloading',
          operation: 'diagnostic_throughput',
          sourceType: sourceType,
          message:
              'streamType=$streamKind bytesPerSec=$bytesPerSecond '
              'windowMs=${sinceLast.inMilliseconds} '
              'totalBytes=${progress.bytesReceived} '
              'uaKind=${_userAgentKind(headers)}',
        );
        lastThroughputAt = elapsed;
        lastThroughputBytes = progress.bytesReceived;
      }
      if (speedDetector.addSample(
        elapsed: transferClock.elapsed,
        bytesReceived: progress.bytesReceived,
      )) {
        ImportLogger.logInfo(
          jobId: jobId,
          stage: 'downloading',
          operation: 'stream_speed_drop_telemetry',
          sourceType: sourceType,
          message:
              'streamType=$streamKind priorFastBps='
              '${speedDetector.lastFastBps} slowBps='
              '${speedDetector.lastSlowBps} slowMs='
              '${speedDetector.slowDuration.inMilliseconds} '
              'urlRotation=none',
        );
      }
      onProgress(progress);
    }

    if (applyIssuanceDelay && isYouTube) {
      // Freshly extracted googlevideo URLs answer HTTP 403 until YouTube's
      // CDN activates them; wait once per stream before the first request.
      await Future<void>.delayed(postIssuanceDelay);
      if (isCancelled()) throw const DownloadCancelledException();
    }

    var effectiveUri = initialUri;
    var effectiveHeaders = headers;
    var activeFormat = currentFormat;
    var refreshCount = 0;
    var transientRetries = 0;
    var parallelFallbackUsed = false;
    final mirrorCandidates = YouTubeUrlUtils.alternateGoogleVideoUris(
      effectiveUri,
    );
    var mirrorIndex = 0;
    const maxRefreshAttempts = 1;
    const maxOuterTransientRetries = 2;

    while (true) {
      try {
        int? exactTotalBytes;
        var canParallelRange = false;
        if (useProbe) {
          final probe = await _probeStreamHead(
            initialUri: effectiveUri,
            headers: effectiveHeaders,
            jobId: jobId,
            sourceType: sourceType,
          );
          ImportLogger.logInfo(
            jobId: jobId,
            stage: 'downloading',
            operation: 'stream_probe_result',
            sourceType: sourceType,
            httpStatus: probe.statusCode,
            message:
                'streamType=$streamKind probeUsed=true result=accepted '
                'acceptsRange=${probe.acceptsRange}',
          );
          effectiveUri = probe.finalUri;
          exactTotalBytes = probe.contentLength;
          canParallelRange =
              probe.acceptsRange &&
              exactTotalBytes != null &&
              exactTotalBytes >= parallelMinBytes;
        }

        if (canParallelRange) {
          try {
            await _downloadParallelChunks(
              uri: effectiveUri,
              partFile: partFile,
              totalBytes: exactTotalBytes!,
              headers: effectiveHeaders,
              jobId: jobId,
              sourceType: sourceType,
              onProgress: reportProgress,
              isCancelled: isCancelled,
            );
          } on ImportException catch (e) {
            final status = e.failure.httpStatus;
            final rangeProblem =
                status == 416 ||
                e.failure.code == ImportErrorCode.downloadInterrupted;
            if (!e.failure.isRetryable ||
                !rangeProblem ||
                parallelFallbackUsed ||
                status == 403 ||
                status == 410) {
              rethrow;
            }
            // A server that mishandles Range requests must not fail the whole
            // download: restart once through the validated single stream path.
            parallelFallbackUsed = true;
            ImportLogger.logInfo(
              jobId: jobId,
              stage: 'downloading',
              operation: 'parallel_fallback_single',
              sourceType: sourceType,
              httpStatus: status,
              message:
                  'streamType=$streamKind parallelRangeFailed=true '
                  'fallback=single-connection',
            );
            await _safeDelete(partFile);
            await _downloadWithRetries(
              initialUri: effectiveUri,
              partFile: partFile,
              supportsRange: supportsRange,
              expectedTotalBytes: exactTotalBytes ?? estimatedBytes,
              headers: effectiveHeaders,
              jobId: jobId,
              sourceType: sourceType,
              onProgress: reportProgress,
              isCancelled: isCancelled,
            );
          }
        } else {
          await _downloadWithRetries(
            initialUri: effectiveUri,
            partFile: partFile,
            supportsRange: supportsRange,
            expectedTotalBytes: exactTotalBytes ?? estimatedBytes,
            headers: effectiveHeaders,
            jobId: jobId,
            sourceType: sourceType,
            onProgress: reportProgress,
            isCancelled: isCancelled,
          );
        }
        ImportLogger.logInfo(
          jobId: jobId,
          stage: 'downloading',
          operation: 'diagnostic_stream_done',
          sourceType: sourceType,
          message:
              'streamType=$streamKind elapsedMs=${streamClock.elapsedMilliseconds} bytes=${await partFile.length()}',
        );
        return;
      } on ImportException catch (e) {
        if (isCancelled()) throw const DownloadCancelledException();
        final status = e.failure.httpStatus;
        // 410 Gone is the same class of failure as 403 for signed media URLs:
        // the issued URL is no longer valid and must be re-resolved.
        final sourceRejected = status == 403 || status == 410;

        if (sourceRejected && mirrorIndex < mirrorCandidates.length) {
          final nextMirror = mirrorCandidates[mirrorIndex++];
          effectiveUri = nextMirror;
          ImportLogger.logInfo(
            jobId: jobId,
            stage: 'downloading',
            operation: 'googlevideo_mirror_failover',
            sourceType: sourceType,
            httpStatus: status,
            message:
                'streamType=$streamKind mirrorIndex=$mirrorIndex '
                'totalMirrors=${mirrorCandidates.length}',
          );
          speedDetector.resetForRetry();
          continue;
        }

        if (sourceRejected && isYouTube) {
          if (refreshCount >= maxRefreshAttempts) {
            await _safeDelete(partFile);
            ImportLogger.logInfo(
              jobId: jobId,
              stage: 'downloading',
              operation: 'http_403_persistent',
              sourceType: sourceType,
              httpStatus: status,
              message:
                  'streamType=$streamKind refreshAttempts=$refreshCount '
                  'finalFailureCode=remote_http_error',
            );
            throw ImportException(
              ImportFailure(
                code: ImportErrorCode.remoteHttpError,
                stage: 'downloading',
                httpStatus: status,
                userMessage: isVideoStream
                    ? videoSourceForbiddenMessage
                    : 'تعذر التنزيل بسبب حماية YouTube، حاول لاحقًا',
                debugMessage:
                    'HTTP $status persisted after refreshing the stream URL '
                    '(streamType=$streamKind)',
                originalExceptionType: 'HttpException',
                isRetryable: true,
              ),
            );
          }
          refreshCount++;
          ImportLogger.logInfo(
            jobId: jobId,
            stage: 'downloading',
            operation: 'http_403_wait_and_refresh',
            sourceType: sourceType,
            httpStatus: status,
            message:
                'streamType=$streamKind HTTP $status; waiting '
                '${forbiddenRetryDelay.inMilliseconds}ms then re-resolving '
                'the stream URL (attempt $refreshCount)',
          );
          await Future<void>.delayed(forbiddenRetryDelay);
          if (isCancelled()) throw const DownloadCancelledException();

          final refreshed = await refreshFormat?.call(activeFormat);
          final refreshedMuxAudio = (refreshed?.muxAudioUrl ?? '').trim();
          // For DASH audio, the refreshed muxAudioUrl is the equivalent
          // stream; refreshed.downloadUrl belongs to the video stream.
          final useMuxAudio = !isVideoStream && refreshedMuxAudio.isNotEmpty;
          final freshUrl =
              (useMuxAudio ? refreshedMuxAudio : (refreshed?.downloadUrl ?? ''))
                  .trim();
          ImportLogger.logInfo(
            jobId: jobId,
            stage: 'downloading',
            operation: 'http_403_refresh_result',
            sourceType: sourceType,
            message:
                'streamType=$streamKind refreshed=${freshUrl.isNotEmpty} '
                'attempt=$refreshCount',
          );
          if (refreshed != null) activeFormat = refreshed;

          var refreshedUriApplied = false;
          if (freshUrl.isNotEmpty) {
            final parsed = Uri.tryParse(freshUrl);
            if (parsed != null && parsed.hasScheme) {
              effectiveUri = parsed;
              final hasMuxHeaders =
                  useMuxAudio && refreshed!.muxAudioHeaders.isNotEmpty;
              effectiveHeaders = buildEffectiveHeaders(
                hasMuxHeaders
                    ? refreshed.muxAudioHeaders
                    : (refreshed?.headers ?? effectiveHeaders),
                youtube: isYouTube,
              );
              refreshedUriApplied = true;
            }
          }
          if (refreshedUriApplied) {
            // A newly issued URL is not immediately usable: give it the same
            // activation window as the initial resolution instead of spending
            // the retry on a guaranteed 403.
            ImportLogger.logInfo(
              jobId: jobId,
              stage: 'downloading',
              operation: 'source_activation_wait',
              sourceType: sourceType,
              message:
                  'streamType=$streamKind waitMs='
                  '${postIssuanceDelay.inMilliseconds}',
            );
            await Future<void>.delayed(postIssuanceDelay);
            if (isCancelled()) throw const DownloadCancelledException();
          }
          speedDetector.resetForRetry();
          await _safeDelete(partFile);
          continue;
        }

        if (sourceRejected) {
          await _safeDelete(partFile);
          rethrow;
        }

        if (e.failure.isRetryable &&
            transientRetries < maxOuterTransientRetries) {
          transientRetries++;
          final delay = retryBaseDelay * transientRetries;
          ImportLogger.logInfo(
            jobId: jobId,
            stage: 'downloading',
            operation: 'transient_retry',
            sourceType: sourceType,
            httpStatus: status,
            message:
                'streamType=$streamKind retry=$transientRetries '
                'delayMs=${delay.inMilliseconds}',
          );
          await Future<void>.delayed(delay);
          if (isCancelled()) throw const DownloadCancelledException();
          continue;
        }
        rethrow;
      }
    }
  }

  /// DASH pipeline: download video-only + best AAC audio, mux to MP4, verify,
  /// then publish through the normal MediaStore flow.
  Future<ImportedMediaResult> _importDashMux({
    required ResolvedMediaSource source,
    required MediaFormatOption format,
    required String jobId,
    required Directory workDir,
    required bool isYouTube,
    required void Function(DownloadProgress progress) onProgress,
    required void Function(ImporterStage stage) onStageChanged,
    required bool Function() isCancelled,
    required bool saveToShared,
    Future<MediaFormatOption?> Function(MediaFormatOption current)?
    refreshFormat,
    void Function(double progress)? onMuxProgress,
    void Function(double progress)? onSaveProgress,
    bool allowYtDlpMuxFallback = true,
  }) async {
    final muxPipelineClock = Stopwatch()..start();
    final audioUrl = (format.muxAudioUrl ?? '').trim();
    if (audioUrl.isEmpty) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.unsupportedFormat,
          stage: 'validating',
          userMessage: 'لا يتوفر مسار صوتي للدمج مع هذا الفيديو.',
          debugMessage: 'needsMux format is missing muxAudioUrl',
          originalExceptionType: 'StateError',
          isRetryable: false,
        ),
      );
    }
    final videoUri = Uri.tryParse(
      (format.downloadUrl ?? source.normalizedUrl).trim(),
    );
    final audioUri = Uri.tryParse(audioUrl);
    if (videoUri == null ||
        !videoUri.hasScheme ||
        audioUri == null ||
        !audioUri.hasScheme) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.invalidUrl,
          stage: 'validating',
          userMessage: 'رابط الدمج غير صالح.',
          debugMessage: 'Invalid DASH mux URL (video or audio)',
          originalExceptionType: 'FormatException',
          isRetryable: false,
        ),
      );
    }

    final separator = Platform.pathSeparator;
    final videoPart = File('${workDir.path}${separator}dl_$jobId.v.mp4.part');
    final videoFile = File('${workDir.path}${separator}dl_$jobId.v.mp4');
    final audioPart = File('${workDir.path}${separator}dl_$jobId.a.m4a.part');
    final audioFile = File('${workDir.path}${separator}dl_$jobId.a.m4a');
    final muxedFile = File('${workDir.path}${separator}dl_${jobId}_muxed.mp4');
    final ytDlpFallbackBase =
        '${workDir.path}${separator}dl_${jobId}_yt_dlp_fallback';
    final ytDlpFallbackFile = File('$ytDlpFallbackBase.mp4');
    var usedMergedFallback = false;

    final combinedEstimate = format.estimatedBytes ?? source.contentLength;
    final audioEstimate = format.muxAudioEstimatedBytes;
    final videoEstimate =
        (combinedEstimate != null &&
            audioEstimate != null &&
            combinedEstimate > audioEstimate)
        ? combinedEstimate - audioEstimate
        : null;

    final videoHeaders = buildEffectiveHeaders(
      format.headers,
      youtube: isYouTube,
    );
    final audioHeaders = buildEffectiveHeaders(
      format.muxAudioHeaders,
      youtube: isYouTube,
    );

    final audioFormatOption = MediaFormatOption(
      id: MediaFormatId.m4a,
      label: 'M4A (AAC)',
      extension: 'm4a',
      mediaKind: MediaTrackKind.audio,
      downloadUrl: audioUrl,
      mimeType: 'audio/mp4',
      headers: format.muxAudioHeaders,
      estimatedBytes: audioEstimate,
    );

    var keepPartsForMuxRetry = false;
    try {
      onStageChanged(ImporterStage.downloading);
      ImportLogger.logInfo(
        jobId: jobId,
        stage: 'downloading',
        operation: 'diagnostic_dash_parts_start',
        sourceType: source.type.wireName,
        message:
            'videoEstimate=${videoEstimate ?? -1} audioEstimate=${audioEstimate ?? -1}',
      );
      final videoAlreadyComplete =
          await videoFile.exists() && await videoFile.length() > 0;
      if (videoAlreadyComplete) {
        final existingBytes = await videoFile.length();
        ImportLogger.logInfo(
          jobId: jobId,
          stage: 'downloading',
          operation: 'dash_reuse_completed_video_part',
          sourceType: source.type.wireName,
          message: 'bytes=$existingBytes',
        );
        onProgress(
          DownloadProgress(
            bytesReceived: existingBytes,
            totalBytes: combinedEstimate ?? existingBytes,
          ),
        );
      } else {
        await _downloadStreamToPart(
          initialUri: videoUri,
          partFile: videoPart,
          supportsRange: source.supportsRange,
          estimatedBytes: videoEstimate,
          headers: videoHeaders,
          jobId: jobId,
          sourceType: source.type.wireName,
          isYouTube: isYouTube,
          applyIssuanceDelay: true,
          currentFormat: format,
          refreshFormat: refreshFormat,
          onProgress: (p) {
            onProgress(
              DownloadProgress(
                bytesReceived: p.bytesReceived,
                totalBytes: combinedEstimate,
                bytesPerSecond: p.bytesPerSecond,
                estimatedRemaining: p.estimatedRemaining,
              ),
            );
          },
          isCancelled: isCancelled,
          streamKind: 'video-only',
          isVideoStream: true,
        );
        if (isCancelled()) throw const DownloadCancelledException();
        await _finalizeDownloadedPart(partFile: videoPart, target: videoFile);
      }

      final actualVideoBytes = await videoFile.length();
      final videoDoneBytes = math.max(videoEstimate ?? 0, actualVideoBytes);
      final audioAlreadyComplete =
          await audioFile.exists() && await audioFile.length() > 0;
      if (audioAlreadyComplete) {
        final existingAudio = await audioFile.length();
        ImportLogger.logInfo(
          jobId: jobId,
          stage: 'downloading',
          operation: 'dash_reuse_completed_audio_part',
          sourceType: source.type.wireName,
          message: 'bytes=$existingAudio',
        );
        onProgress(
          DownloadProgress(
            bytesReceived: videoDoneBytes + existingAudio,
            totalBytes: combinedEstimate ?? (videoDoneBytes + existingAudio),
            progressFraction: 1.0,
          ),
        );
      } else {
        await _downloadStreamToPart(
          initialUri: audioUri,
          partFile: audioPart,
          supportsRange: source.supportsRange,
          estimatedBytes: audioEstimate,
          headers: audioHeaders,
          jobId: jobId,
          sourceType: source.type.wireName,
          isYouTube: isYouTube,
          applyIssuanceDelay: false,
          currentFormat: audioFormatOption,
          refreshFormat: refreshFormat,
          onProgress: (p) {
            final audioTotal = p.totalBytes ?? audioEstimate;
            final total =
                combinedEstimate ??
                (audioTotal != null ? videoDoneBytes + audioTotal : null);
            final received = videoDoneBytes + p.bytesReceived;
            onProgress(
              DownloadProgress(
                bytesReceived: received,
                totalBytes: total,
                progressFraction: total != null && total > 0
                    ? (received / total).clamp(0.0, 1.0).toDouble()
                    : p.progressFraction,
                bytesPerSecond: p.bytesPerSecond,
                estimatedRemaining: p.estimatedRemaining,
              ),
            );
          },
          isCancelled: isCancelled,
          streamKind: 'audio-only',
          isVideoStream: false,
        );
        if (isCancelled()) throw const DownloadCancelledException();
        await _finalizeDownloadedPart(partFile: audioPart, target: audioFile);
      }

      onStageChanged(ImporterStage.muxing);
      ImportLogger.logInfo(
        jobId: jobId,
        stage: 'muxing',
        operation: 'diagnostic_mux_start',
        sourceType: source.type.wireName,
        message: 'downloadPartsMs=${muxPipelineClock.elapsedMilliseconds}',
      );
      if (isCancelled()) throw const DownloadCancelledException();
      final videoPartInfo = await _describeMuxInput(videoFile);
      final audioPartInfo = await _describeMuxInput(audioFile);
      ImportLogger.logInfo(
        jobId: jobId,
        stage: 'muxing',
        operation: 'diagnostic_mux_inputs',
        sourceType: source.type.wireName,
        message: 'video=$videoPartInfo audio=$audioPartInfo',
      );
      try {
        await _muxer.muxToMp4(
          videoPath: videoFile.path,
          audioPath: audioFile.path,
          outputPath: muxedFile.path,
          jobId: jobId,
          expectedDuration: source.duration,
          onProgress: onMuxProgress,
          isCancelled: isCancelled,
        );
      } catch (muxError, muxStack) {
        final mergedDownloader = _mergedYouTubeDownloader;
        if (!allowYtDlpMuxFallback || !isYouTube || mergedDownloader == null) {
          Error.throwWithStackTrace(muxError, muxStack);
        }
        if (isCancelled()) throw const DownloadCancelledException();
        final providedUrl = source.normalizedUrl;
        final pageUrl =
            YouTubeVideoPageUrl.build(
              videoId: source.videoId,
              candidateUrl: source.rawInput,
            ) ??
            YouTubeVideoPageUrl.build(candidateUrl: source.normalizedUrl);
        if (pageUrl == null || !YouTubeVideoPageUrl.isYouTubePage(pageUrl)) {
          ImportLogger.logInfo(
            jobId: jobId,
            stage: 'muxing',
            operation: 'youtube_ytdlp_url_guard_blocked',
            sourceType: source.type.wireName,
            message:
                'provided=${YouTubeVideoPageUrl.describe(providedUrl)} '
                'raw=${YouTubeVideoPageUrl.describe(source.rawInput)} '
                'built=${YouTubeVideoPageUrl.describe(pageUrl)} '
                'fallback=none ytdlpStarted=false',
          );
          Error.throwWithStackTrace(muxError, muxStack);
        }
        ImportLogger.logInfo(
          jobId: jobId,
          stage: 'muxing',
          operation: 'youtube_ytdlp_merge_fallback',
          sourceType: source.type.wireName,
          message:
              'manualMuxFailed=true fallback=yt-dlp '
              'url=${YouTubeVideoPageUrl.describe(pageUrl)}',
        );
        final requestedHeight =
            int.tryParse(
              RegExp(r'(\d+)')
                      .firstMatch(format.qualityLabel ?? '')
                      ?.group(1) ??
                  '',
            ) ??
            720;
        late final String fallbackPath;
        try {
          fallbackPath = await mergedDownloader.downloadMerged(
            url: pageUrl,
            maxHeight: requestedHeight,
            outputBasePath: ytDlpFallbackBase,
            processId: jobId,
          );
        } catch (_) {
          if (isCancelled()) throw const DownloadCancelledException();
          rethrow;
        }
        if (isCancelled()) throw const DownloadCancelledException();
        final fallbackOutput = File(fallbackPath);
        if (!await fallbackOutput.exists() ||
            await fallbackOutput.length() <= 0) {
          throw ImportException(
            ImportFailure(
              code: ImportErrorCode.corruptedMedia,
              stage: 'converting',
              userMessage: 'تعذر إنشاء فيديو MP4 صالح بعد محاولة إصلاح الدمج.',
              debugMessage: 'yt-dlp fallback output missing or empty',
              originalExceptionType: 'FormatException',
              isRetryable: true,
            ),
          );
        }
        await _safeDelete(muxedFile);
        if (fallbackOutput.path != muxedFile.path) {
          await fallbackOutput.rename(muxedFile.path);
        }
        usedMergedFallback = true;
      }
      if (isCancelled()) throw const DownloadCancelledException();
      final muxedBytes = await muxedFile.exists()
          ? await muxedFile.length()
          : 0;
      final videoBytes = await videoFile.length();
      final audioBytes = await audioFile.length();
      // A valid mux must contain both inputs: it can never be smaller than
      // either stream on its own. This catches truncated or audio-less output
      // before it is published as a successful download.
      if (muxedBytes <= 0 ||
          (!usedMergedFallback &&
              (muxedBytes < videoBytes || muxedBytes < audioBytes))) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.conversionFailed,
            stage: 'converting',
            userMessage: 'ملف الفيديو المدمج فارغ أو تالف.',
            debugMessage:
                'Invalid muxed MP4: output=$muxedBytes bytes, '
                'video=$videoBytes, audio=$audioBytes',
            originalExceptionType: 'FormatException',
            isRetryable: true,
          ),
        );
      }
      ImportLogger.logInfo(
        jobId: jobId,
        stage: 'muxing',
        operation: 'mux_result',
        sourceType: source.type.wireName,
        message:
            'muxSucceeded=true ytDlpFallback=$usedMergedFallback '
            'outputBytes=$muxedBytes '
            'videoBytes=$videoBytes audioBytes=$audioBytes',
      );

      onStageChanged(ImporterStage.saving);
      final targetName = MediaFileNameUtils.buildFileName(
        title: source.title,
        sourceId: source.videoId,
        extension: 'mp4',
      );
      final saved = await _storage.saveCompletedFile(
        tempFilePath: muxedFile.path,
        targetFileName: targetName,
        saveToShared: saveToShared,
        isVideo: true,
        onSaveProgress: onSaveProgress,
      );

      return ImportedMediaResult(
        filePath: saved.filePath,
        title: source.title,
        artist: (source.author ?? '').trim().isEmpty
            ? source.sourceDisplayName
            : source.author!.trim(),
        durationMs: source.duration?.inMilliseconds,
        extension: 'mp4',
        storageLocation: saved.storageLocation,
        mediaStoreUri: saved.mediaStoreUri,
        fileSizeBytes: saved.fileSizeBytes,
      );
    } catch (error) {
      await _safeDelete(muxedFile);
      // Keep verified video/audio streams on disk for retryable mux failures
      // so the next retry re-runs muxing without re-downloading gigabytes.
      if (error is ImportException && error.failure.isRetryable) {
        final hasVideo = await videoFile.exists() && await videoFile.length() > 0;
        final hasAudio = await audioFile.exists() && await audioFile.length() > 0;
        keepPartsForMuxRetry = hasVideo && hasAudio;
      }
      rethrow;
    } finally {
      await _safeDelete(ytDlpFallbackFile);
      if (!keepPartsForMuxRetry) {
        await _safeDelete(videoPart);
        await _safeDelete(videoFile);
        await _safeDelete(audioPart);
        await _safeDelete(audioFile);
      } else {
        await _safeDelete(videoPart);
        await _safeDelete(audioPart);
      }
    }
  }

  Future<String> _describeMuxInput(File file) async {
    try {
      final exists = await file.exists();
      if (!exists) return 'exists=false size=0 readable=false';
      final size = await file.length();
      var readable = false;
      var header = 'empty';
      if (size > 0) {
        RandomAccessFile? raf;
        try {
          raf = await file.open(mode: FileMode.read);
          readable = true;
          final length = size < 12 ? size : 12;
          final bytes = await raf.read(length);
          header = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        } catch (_) {
          readable = false;
        } finally {
          try {
            await raf?.close();
          } catch (_) {}
        }
      }
      return 'exists=true size=$size readable=$readable headerHex=$header';
    } catch (_) {
      return 'exists=unknown error=true';
    }
  }

  Future<void> _finalizeDownloadedPart({
    required File partFile,
    required File target,
  }) async {
    if (!await partFile.exists() || await partFile.length() <= 0) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.corruptedMedia,
          stage: 'downloading',
          userMessage: 'الملف المنزَّل فارغ أو تالف (0 بايت).',
          debugMessage: 'Downloaded .part file missing or 0 bytes',
          originalExceptionType: 'FormatException',
          isRetryable: true,
        ),
      );
    }
    await _safeDelete(target);
    await partFile.rename(target.path);
  }

  Future<_HeadProbeResult> _probeStreamHead({
    required Uri initialUri,
    required Map<String, String> headers,
    required String jobId,
    required String sourceType,
  }) async {
    var currentUri = initialUri;
    try {
      for (var hop = 0; hop < 5; hop++) {
        final req = http.Request('HEAD', currentUri)
          ..followRedirects = false
          ..headers.addAll(headers)
          // Bounded range: googlevideo rejects requests without Range.
          ..headers['Range'] = 'bytes=0-0';
        final streamed = await _http.send(req).timeout(connectTimeout);
        await streamed.stream.drain<void>();

        if (_isRedirect(streamed.statusCode)) {
          final location = streamed.headers['location'];
          if (location == null || location.trim().isEmpty) break;
          currentUri = currentUri.resolve(location.trim());
          continue;
        }

        if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
          final contentType = _cleanMimeType(streamed.headers['content-type']);
          if (contentType == 'text/html' ||
              contentType == 'application/xhtml+xml' ||
              contentType == 'text/plain') {
            throw ImportException(
              ImportFailure(
                code: ImportErrorCode.unsupportedSource,
                stage: 'downloading',
                userMessage: 'أعاد الخادم صفحة HTML بدل ملف الوسائط.',
                debugMessage: 'HEAD probe returned Content-Type=$contentType',
                originalExceptionType: 'FormatException',
                httpStatus: streamed.statusCode,
                isRetryable: false,
              ),
            );
          }

          final totalBytes = _resolveServerTotalBytes(
            headers: streamed.headers,
            statusCode: streamed.statusCode,
            resumingOffset: 0,
          );
          final acceptsRange =
              (streamed.headers['accept-ranges'] ?? '').toLowerCase().contains(
                'bytes',
              ) ||
              streamed.statusCode == 206;
          return _HeadProbeResult(
            finalUri: currentUri,
            contentLength: totalBytes,
            acceptsRange: acceptsRange,
            statusCode: streamed.statusCode,
          );
        }

        // Terminal HTTP errors during HEAD (404 / 403 / 429) should fail fast,
        // except 405/501 where servers reject HEAD and allow GET.
        if (streamed.statusCode == 404 ||
            streamed.statusCode == 403 ||
            streamed.statusCode == 429) {
          throw ImportException(_httpStatusFailure(streamed.statusCode));
        }
        return _HeadProbeResult(
          finalUri: currentUri,
          statusCode: streamed.statusCode,
        );
      }
    } on ImportException {
      rethrow;
    } catch (e, st) {
      ImportLogger.logError(
        jobId: jobId,
        stage: 'downloading',
        operation: 'head_probe_fallback_to_single_stream',
        sourceType: sourceType,
        error: e,
        stackTrace: st,
      );
    }
    return _HeadProbeResult(finalUri: currentUri);
  }

  /// Adaptive chunk plan for active parallel downloads:
  /// - `< 4 MB`: keeps the classic `computeByteChunks` split (4 workers).
  /// - `4 MB .. 32 MB`: ~2 MB Range chunks with up to 8 concurrent workers.
  /// - `> 32 MB`: ~2 MB Range chunks (capped at 512 chunks) with up to 16
  ///   concurrent workers so large `googlevideo` downloads stay in the fast
  ///   burst window instead of sitting on a few throttled connections.
  static ({List<ByteChunkRange> chunks, int workers}) computeParallelPlan(
    int totalBytes, {
    int targetChunks = 6,
  }) {
    if (totalBytes < parallelLargeFileThresholdBytes) {
      final chunks = computeByteChunks(totalBytes, targetChunks: targetChunks);
      return (chunks: chunks, workers: math.min(4, chunks.length));
    }
    var count = (totalBytes / parallelTargetChunkBytes).ceil();
    final minWorkers = totalBytes >= parallelHugeFileThresholdBytes ? 16 : 8;
    count = count.clamp(minWorkers, parallelMaxChunks);
    count = math.min(count, totalBytes);
    final baseSize = totalBytes ~/ count;
    final remainder = totalBytes % count;
    final chunks = <ByteChunkRange>[];
    var offset = 0;
    for (var i = 0; i < count; i++) {
      final len = baseSize + (i < remainder ? 1 : 0);
      chunks.add(
        ByteChunkRange(index: i, start: offset, endExclusive: offset + len),
      );
      offset += len;
    }
    final workers = math.min(
      math.min(minWorkers, maxConcurrentParallelWorkers),
      chunks.length,
    );
    return (chunks: chunks, workers: workers);
  }

  Future<void> _downloadParallelChunks({
    required Uri uri,
    required File partFile,
    required int totalBytes,
    required Map<String, String> headers,
    required String jobId,
    required String sourceType,
    required void Function(DownloadProgress progress) onProgress,
    required bool Function() isCancelled,
  }) async {
    final plan = computeParallelPlan(
      totalBytes,
      targetChunks: defaultParallelChunks,
    );
    final mirrorUris = <Uri>[uri, ...YouTubeUrlUtils.alternateGoogleVideoUris(uri)];
    final activeChunks = <_DynamicChunk>[
      for (final c in plan.chunks)
        _DynamicChunk(index: c.index, start: c.start, endExclusive: c.endExclusive),
    ];
    final speedTracker = _SpeedTracker();
    var maxReportedBytes = 0;
    const minSplitBytes = 1024 * 1024; // 1 MB (aligned to 4 KB)
    const splitAlign = 4096;
    ImportLogger.logInfo(
      jobId: jobId,
      stage: 'downloading',
      operation: 'parallel_plan',
      sourceType: sourceType,
      message:
          'totalBytes=$totalBytes chunks=${activeChunks.length} '
          'workers=${plan.workers} mirrors=${mirrorUris.length}',
    );

    final raf = await partFile.open(mode: FileMode.write);
    try {
      await raf.truncate(totalBytes);

      void emitAggregatedProgress() {
        var totalGot = 0;
        for (final c in activeChunks) {
          totalGot += c.written;
        }
        if (totalGot > maxReportedBytes) {
          maxReportedBytes = totalGot;
        }
        final reported = maxReportedBytes;
        final stats = speedTracker.update(reported, totalBytes: totalBytes);
        onProgress(
          DownloadProgress(
            bytesReceived: reported,
            totalBytes: totalBytes,
            bytesPerSecond: stats.bps,
            estimatedRemaining: stats.eta,
          ),
        );
      }

      // Dynamic work-stealing: once queued chunks are all assigned, a free
      // worker splits the upper half of the largest in-flight chunk so slow
      // tail connections never stall the download.
      _DynamicChunk? nextChunkOrSteal() {
        for (final c in activeChunks) {
          if (!c.assigned && !c.done) {
            c.assigned = true;
            return c;
          }
        }
        _DynamicChunk? donor;
        var largestRemaining = 0;
        for (final c in activeChunks) {
          if (!c.assigned || c.done) continue;
          final remaining = c.length - c.written;
          if (remaining >= minSplitBytes && remaining > largestRemaining) {
            largestRemaining = remaining;
            donor = c;
          }
        }
        if (donor == null) return null;
        final rawSplit = donor.start + donor.written + (largestRemaining ~/ 2);
        final aligned = (rawSplit ~/ splitAlign) * splitAlign;
        if (aligned <= donor.start + donor.written ||
            aligned >= donor.endExclusive) {
          return null;
        }
        final upperEnd = donor.endExclusive;
        donor.endExclusive = aligned;
        final stolen = _DynamicChunk(
          index: activeChunks.length,
          start: aligned,
          endExclusive: upperEnd,
          assigned: true,
        );
        activeChunks.add(stolen);
        return stolen;
      }

      final workerCount = plan.workers;
      Object? firstError;
      StackTrace? firstStack;

      Future<void> runWorker() async {
        while (firstError == null) {
          final chunk = nextChunkOrSteal();
          if (chunk == null) return;
          try {
            await _downloadSingleChunkWithRetries(
              uri: uri,
              mirrorUris: mirrorUris,
              chunk: chunk,
              raf: raf,
              headers: headers,
              jobId: jobId,
              sourceType: sourceType,
              isCancelled: isCancelled,
              onChunkProgress: (receivedInChunk) {
                chunk.written = receivedInChunk;
                emitAggregatedProgress();
              },
            );
            chunk.done = true;
          } catch (e, st) {
            firstError ??= e;
            firstStack ??= st;
            return;
          }
        }
      }

      await Future.wait([for (var w = 0; w < workerCount; w++) runWorker()]);
      if (firstError != null && firstStack != null) {
        Error.throwWithStackTrace(firstError!, firstStack!);
      }

      await raf.flush();
    } finally {
      await raf.close();
    }

    final actualSize = await partFile.length();
    if (actualSize != totalBytes) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.downloadInterrupted,
          stage: 'downloading',
          userMessage:
              'انقطع التنزيل قبل اكتمال الملف ($actualSize / $totalBytes).',
          debugMessage:
              'Parallel file size mismatch: got $actualSize, expected $totalBytes',
          originalExceptionType: 'HttpException',
          isRetryable: true,
        ),
      );
    }
  }

  Future<void> _downloadSingleChunkWithRetries({
    required Uri uri,
    required List<Uri> mirrorUris,
    required _DynamicChunk chunk,
    required RandomAccessFile raf,
    required Map<String, String> headers,
    required String jobId,
    required String sourceType,
    required bool Function() isCancelled,
    required void Function(int receivedInChunk) onChunkProgress,
  }) async {
    final maxAttempts = chunkRetryDelays.length + 1;
    Object? lastError;
    StackTrace? lastStack;
    var resumeOffset = 0;
    final mirrors = mirrorUris.isEmpty ? <Uri>[uri] : mirrorUris;
    var activeMirrorIndex = 0;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (isCancelled()) throw const DownloadCancelledException();
      if (attempt > 0) {
        if (mirrors.length > 1) {
          activeMirrorIndex = (activeMirrorIndex + 1) % mirrors.length;
        }
        final delay = chunkRetryDelays[attempt - 1];
        ImportLogger.logInfo(
          jobId: jobId,
          stage: 'downloading',
          operation: 'chunk_${chunk.index}_retry_$attempt',
          sourceType: sourceType,
          message:
              'Retrying chunk ${chunk.index} (${chunk.start + resumeOffset}-${chunk.endExclusive - 1}) '
              'mirror=$activeMirrorIndex/${mirrors.length} after ${delay.inMilliseconds}ms',
        );
        await Future<void>.delayed(delay);
        if (isCancelled()) throw const DownloadCancelledException();
      }

      try {
        await _parallelPermits.acquire();
        int wrote;
        try {
          if (isCancelled()) throw const DownloadCancelledException();
          wrote = await _executeChunkTransfer(
            uri: mirrors[activeMirrorIndex],
            chunk: chunk,
            resumeOffset: resumeOffset,
            raf: raf,
            headers: headers,
            isCancelled: isCancelled,
            onChunkProgress: onChunkProgress,
          );
        } finally {
          _parallelPermits.release();
        }
        resumeOffset = wrote;
        return;
      } on DownloadCancelledException {
        rethrow;
      } on _ChunkTransferError catch (err) {
        final shouldReset =
            err.error is ImportException &&
            ((err.error as ImportException).failure.debugMessage.contains(
                  'Content-Range mismatch',
                ) ||
                (err.error as ImportException).failure.debugMessage.contains(
                  'Expected 206 Partial Content',
                ));
        resumeOffset = shouldReset ? 0 : err.writtenInChunk;
        if (shouldReset) onChunkProgress(0);
        lastError = err.error;
        lastStack = err.stackTrace;
        if (err.error is ImportException) {
          final e = err.error as ImportException;
          if (!e.failure.isRetryable || attempt >= maxAttempts - 1) {
            Error.throwWithStackTrace(e, err.stackTrace);
          }
        } else {
          final mapped = _mapUnexpectedDownloadError(err.error, err.stackTrace);
          if (!mapped.failure.isRetryable || attempt >= maxAttempts - 1) {
            throw mapped;
          }
        }
      } on ImportException catch (e, st) {
        lastError = e;
        lastStack = st;
        if (!e.failure.isRetryable || attempt >= maxAttempts - 1) {
          rethrow;
        }
      } catch (e, st) {
        lastError = e;
        lastStack = st;
        final mapped = _mapUnexpectedDownloadError(e, st);
        if (!mapped.failure.isRetryable || attempt >= maxAttempts - 1) {
          throw mapped;
        }
      }
    }

    if (lastError != null && lastStack != null) {
      Error.throwWithStackTrace(lastError, lastStack);
    }
  }

  Future<int> _executeChunkTransfer({
    required Uri uri,
    required _DynamicChunk chunk,
    int resumeOffset = 0,
    required RandomAccessFile raf,
    required Map<String, String> headers,
    required bool Function() isCancelled,
    required void Function(int receivedInChunk) onChunkProgress,
  }) async {
    final safeResume = resumeOffset.clamp(0, chunk.length).toInt();
    final expectedStart = chunk.start + safeResume;
    final expectedEnd = chunk.endExclusive - 1;
    final remainingLength = chunk.length - safeResume;
    if (remainingLength <= 0) return chunk.length;
    final rangeHeader = 'bytes=$expectedStart-$expectedEnd';

    var currentUri = uri;
    http.StreamedResponse? response;
    for (var hop = 0; hop < 5; hop++) {
      final req = http.Request('GET', currentUri)
        ..followRedirects = false
        ..headers.addAll(headers)
        ..headers['Range'] = rangeHeader;
      final streamed = await _http.send(req).timeout(connectTimeout);
      if (_isRedirect(streamed.statusCode)) {
        await streamed.stream.drain<void>();
        final location = streamed.headers['location'];
        if (location == null || location.trim().isEmpty) {
          response = streamed;
          break;
        }
        currentUri = currentUri.resolve(location.trim());
        continue;
      }
      response = streamed;
      break;
    }

    if (response == null) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.remoteHttpError,
          stage: 'downloading',
          userMessage: 'تجاوز الرابط الحد الأقصى لإعادة التوجيه.',
          debugMessage: 'Too many redirects in chunk ${chunk.index}',
          originalExceptionType: 'HttpException',
          isRetryable: false,
        ),
      );
    }

    if (response.statusCode >= 400) {
      await response.stream.drain<void>();
      throw ImportException(_httpStatusFailure(response.statusCode));
    }

    if (response.statusCode != 206) {
      await response.stream.drain<void>();
      throw _ChunkTransferError(
        ImportException(
          ImportFailure(
            code: ImportErrorCode.downloadInterrupted,
            stage: 'downloading',
            httpStatus: response.statusCode,
            userMessage: 'لم يدعم الخادم طلب النطاق الجزئي (Range).',
            debugMessage:
                'Expected 206 Partial Content for chunk ${chunk.index}, got ${response.statusCode}',
            originalExceptionType: 'HttpException',
            isRetryable: true,
          ),
        ),
        StackTrace.current,
        safeResume,
      );
    }

    // A 206 response is only usable when it describes exactly the requested
    // byte range. Writing a mismatched range at expectedStart would silently
    // corrupt the file while still passing the size check.
    final contentRange = response.headers['content-range'];
    if (contentRange != null) {
      final match = RegExp(r'bytes\s+(\d+)-(\d+)/(\d+|\*)')
          .firstMatch(contentRange.trim());
      if (match != null) {
        final start = int.tryParse(match.group(1) ?? '');
        final end = int.tryParse(match.group(2) ?? '');
        if (start != expectedStart || end != expectedEnd) {
          await response.stream.drain<void>();
          throw _ChunkTransferError(
            ImportException(
              ImportFailure(
                code: ImportErrorCode.downloadInterrupted,
                stage: 'downloading',
                httpStatus: response.statusCode,
                userMessage: 'استجابة النطاق من الخادم غير متوافقة مع الطلب.',
                debugMessage:
                    'Content-Range mismatch for chunk ${chunk.index}: '
                    'requested $rangeHeader, '
                    'got ${match.group(0)}',
                originalExceptionType: 'HttpException',
                isRetryable: true,
              ),
            ),
            StackTrace.current,
            safeResume,
          );
        }
      }
    }

    var writtenInChunk = safeResume;
    var writePos = expectedStart;
    final buffer = BytesBuilder(copy: false);
    final completer = Completer<void>();
    late StreamSubscription<List<int>> sub;
    Timer? idleTimer;

    final chunkIdle = readTimeout < parallelChunkIdleTimeout
        ? readTimeout
        : parallelChunkIdleTimeout;

    void resetIdleTimer() {
      idleTimer?.cancel();
      idleTimer = Timer(chunkIdle, () {
        if (!completer.isCompleted) {
          completer.completeError(
            TimeoutException(
              'Chunk ${chunk.index} read timed out',
              chunkIdle,
            ),
          );
          unawaited(sub.cancel());
        }
      });
    }

    void flushBufferSync() {
      if (buffer.isEmpty) return;
      final data = buffer.takeBytes();
      // Read chunk.length dynamically because a free worker may have stolen
      // the upper half of this chunk while bytes were in flight.
      final remainingAllowed = chunk.length - writtenInChunk;
      if (remainingAllowed <= 0) {
        if (!completer.isCompleted) {
          completer.complete();
        }
        unawaited(sub.cancel());
        return;
      }
      final slice = data.length > remainingAllowed
          ? Uint8List.sublistView(data, 0, remainingAllowed)
          : data;
      raf.setPositionSync(writePos);
      raf.writeFromSync(slice);
      writePos += slice.length;
      writtenInChunk += slice.length;
      onChunkProgress(writtenInChunk);
      if (writtenInChunk >= chunk.length) {
        idleTimer?.cancel();
        if (!completer.isCompleted) {
          completer.complete();
        }
        unawaited(sub.cancel());
      }
    }

    resetIdleTimer();
    sub = response.stream.listen(
      (data) {
        if (isCancelled()) {
          idleTimer?.cancel();
          if (!completer.isCompleted) {
            completer.completeError(const DownloadCancelledException());
          }
          unawaited(sub.cancel());
          return;
        }
        resetIdleTimer();
        buffer.add(data);
        if (buffer.length >= parallelFlushBufferBytes) {
          flushBufferSync();
        }
      },
      onError: (Object error, StackTrace st) {
        idleTimer?.cancel();
        if (!completer.isCompleted) {
          completer.completeError(error, st);
        }
      },
      onDone: () {
        idleTimer?.cancel();
        try {
          flushBufferSync();
          if (!completer.isCompleted) {
            completer.complete();
          }
        } catch (e, st) {
          if (!completer.isCompleted) {
            completer.completeError(e, st);
          }
        }
      },
      cancelOnError: true,
    );

    try {
      await completer.future;
    } on DownloadCancelledException {
      rethrow;
    } catch (error, st) {
      throw _ChunkTransferError(error, st, writtenInChunk);
    }

    if (writtenInChunk != chunk.length) {
      throw _ChunkTransferError(
        ImportException(
          ImportFailure(
            code: writtenInChunk == 0
                ? ImportErrorCode.networkUnavailable
                : ImportErrorCode.downloadInterrupted,
            stage: 'downloading',
            userMessage:
                'انقطع تنزيل جزء من الملف ($writtenInChunk / ${chunk.length}).',
            debugMessage:
                'Chunk ${chunk.index} incomplete: wrote $writtenInChunk of ${chunk.length} bytes',
            originalExceptionType: 'HttpException',
            isRetryable: true,
          ),
        ),
        StackTrace.current,
        writtenInChunk,
      );
    }
    return writtenInChunk;
  }

  Future<void> _downloadWithRetries({
    required Uri initialUri,
    required File partFile,
    required bool supportsRange,
    required int? expectedTotalBytes,
    required Map<String, String> headers,
    required String jobId,
    required String sourceType,
    required void Function(DownloadProgress progress) onProgress,
    required bool Function() isCancelled,
  }) async {
    Object? lastError;
    StackTrace? lastStack;

    for (var attempt = 0; attempt <= maxTransientRetries; attempt++) {
      if (isCancelled()) throw const DownloadCancelledException();
      if (attempt > 0) {
        final delay = retryBaseDelay * attempt;
        ImportLogger.logInfo(
          jobId: jobId,
          stage: 'downloading',
          operation: 'retry_download_attempt_$attempt',
          sourceType: sourceType,
          message: 'Retrying transient failure after ${delay.inMilliseconds}ms',
        );
        await Future<void>.delayed(delay);
        if (isCancelled()) throw const DownloadCancelledException();
      }

      try {
        await _singleDownloadAttempt(
          initialUri: initialUri,
          partFile: partFile,
          supportsRange: supportsRange,
          expectedTotalBytes: expectedTotalBytes,
          headers: headers,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
        return;
      } on DownloadCancelledException {
        rethrow;
      } on ImportException catch (e, st) {
        lastError = e;
        lastStack = st;
        if (!e.failure.isRetryable || attempt >= maxTransientRetries) {
          rethrow;
        }
        ImportLogger.logFailure(
          e.failure,
          jobId: jobId,
          operation: 'download_transient_retry',
          sourceType: sourceType,
        );
      } catch (e, st) {
        lastError = e;
        lastStack = st;
        final mapped = _mapUnexpectedDownloadError(e, st);
        if (!mapped.failure.isRetryable || attempt >= maxTransientRetries) {
          throw mapped;
        }
        ImportLogger.logFailure(
          mapped.failure,
          jobId: jobId,
          operation: 'download_transient_retry',
          sourceType: sourceType,
        );
      }
    }

    if (lastError != null && lastStack != null) {
      Error.throwWithStackTrace(lastError, lastStack);
    }
  }

  /// Sequential bounded-Range downloader used when a parallel split is not
  /// possible. Every request carries an explicit `bytes=start-end` range:
  /// googlevideo rejects requests without Range or with open-ended `bytes=N-`
  /// using HTTP 403.
  Future<void> _singleDownloadAttempt({
    required Uri initialUri,
    required File partFile,
    required bool supportsRange,
    required int? expectedTotalBytes,
    required Map<String, String> headers,
    required void Function(DownloadProgress progress) onProgress,
    required bool Function() isCancelled,
  }) async {
    final existingBytes = await partFile.exists() ? await partFile.length() : 0;
    if (expectedTotalBytes != null &&
        expectedTotalBytes > 0 &&
        existingBytes >= expectedTotalBytes) {
      onProgress(
        DownloadProgress(
          bytesReceived: existingBytes,
          totalBytes: expectedTotalBytes,
        ),
      );
      return;
    }

    // Resume only when the server supports ranges; otherwise stale partial
    // bytes are discarded.
    var offset = supportsRange ? existingBytes : 0;
    if (offset == 0 && existingBytes > 0) {
      await partFile.writeAsBytes(const [], flush: true);
    }

    var sink = partFile.openWrite(
      mode: offset > 0 ? FileMode.append : FileMode.write,
    );
    var received = offset;
    int? serverTotalBytes;
    var checkedHeaderBytes = offset > 0;
    final speedTracker = _SpeedTracker();

    Future<void> restartFromZero() async {
      await sink.close();
      await partFile.writeAsBytes(const [], flush: true);
      sink = partFile.openWrite();
      offset = 0;
      received = 0;
      checkedHeaderBytes = false;
    }

    try {
      while (true) {
        if (isCancelled()) throw const DownloadCancelledException();
        if (serverTotalBytes != null && offset >= serverTotalBytes) break;

        final requestedEnd = math.min(
          offset + singleStreamRangeChunkBytes,
          serverTotalBytes ??
              expectedTotalBytes ??
              (offset + singleStreamRangeChunkBytes),
        );
        if (requestedEnd <= offset) break;

        var currentUri = initialUri;
        http.StreamedResponse? response;
        for (var hop = 0; hop < 5; hop++) {
          final request = http.Request('GET', currentUri)
            ..followRedirects = false
            ..headers.addAll(headers)
            ..headers['Range'] = 'bytes=$offset-${requestedEnd - 1}';
          final streamed = await _http.send(request).timeout(connectTimeout);
          if (_isRedirect(streamed.statusCode)) {
            await streamed.stream.drain<void>();
            final location = streamed.headers['location'];
            if (location == null || location.trim().isEmpty) {
              response = streamed;
              break;
            }
            currentUri = currentUri.resolve(location.trim());
            continue;
          }
          response = streamed;
          break;
        }

        if (response == null) {
          throw ImportException(
            ImportFailure(
              code: ImportErrorCode.remoteHttpError,
              stage: 'downloading',
              userMessage: 'تجاوز الرابط الحد الأقصى لإعادة التوجيه.',
              debugMessage: 'Too many redirects during download',
              originalExceptionType: 'HttpException',
              isRetryable: false,
            ),
          );
        }

        final status = response.statusCode;
        if (status == 416) {
          await response.stream.drain<void>();
          final total = _resolveServerTotalBytes(
            headers: response.headers,
            statusCode: 416,
            resumingOffset: 0,
          );
          if (total != null && offset >= total) break;
          if (offset > 0) {
            await restartFromZero();
            continue;
          }
          throw ImportException(
            ImportFailure(
              code: ImportErrorCode.downloadInterrupted,
              stage: 'downloading',
              httpStatus: 416,
              userMessage: 'نطاق التنزيل غير صالح على الخادم.',
              debugMessage:
                  'HTTP 416 for Range bytes=$offset-${requestedEnd - 1}',
              originalExceptionType: 'HttpException',
              isRetryable: true,
            ),
          );
        }
        if (status >= 400) {
          await response.stream.drain<void>();
          throw ImportException(_httpStatusFailure(status));
        }

        final contentType = _cleanMimeType(response.headers['content-type']);
        if (contentType == 'text/html' ||
            contentType == 'application/xhtml+xml' ||
            contentType == 'text/plain') {
          await response.stream.drain<void>();
          throw ImportException(
            ImportFailure(
              code: ImportErrorCode.unsupportedSource,
              stage: 'downloading',
              userMessage: 'أعاد الخادم صفحة HTML بدل ملف الوسائط.',
              debugMessage: 'Unexpected Content-Type during GET: $contentType',
              originalExceptionType: 'FormatException',
              httpStatus: status,
              isRetryable: false,
            ),
          );
        }

        // 200 means the server ignored Range and is sending the whole file.
        final ignoredRange = status != 206;
        if (ignoredRange && offset > 0) {
          await response.stream.drain<void>();
          await restartFromZero();
          continue;
        }

        final resolvedTotal = _resolveServerTotalBytes(
          headers: response.headers,
          statusCode: status,
          resumingOffset: ignoredRange ? 0 : offset,
        );
        if (resolvedTotal != null && resolvedTotal > 0) {
          serverTotalBytes = resolvedTotal;
        }

        final writeBuffer = BytesBuilder(copy: false);
        var unflushedBytes = 0;
        var bytesThisResponse = 0;
        try {
          await for (final chunk in response.stream.timeout(readTimeout)) {
            if (isCancelled()) throw const DownloadCancelledException();
            if (!checkedHeaderBytes && chunk.isNotEmpty) {
              checkedHeaderBytes = true;
              final prefixText = utf8
                  .decode(chunk.take(128).toList(), allowMalformed: true)
                  .trimLeft()
                  .toLowerCase();
              if (prefixText.startsWith('<!doctype') ||
                  prefixText.startsWith('<html') ||
                  prefixText.startsWith('<head')) {
                throw ImportException(
                  ImportFailure(
                    code: ImportErrorCode.unsupportedSource,
                    stage: 'downloading',
                    userMessage: 'أعاد الخادم صفحة HTML بدل ملف الوسائط.',
                    debugMessage: 'HTML payload detected in stream prefix',
                    originalExceptionType: 'FormatException',
                    isRetryable: false,
                  ),
                );
              }
            }

            writeBuffer.add(chunk);
            bytesThisResponse += chunk.length;
            received += chunk.length;
            offset += chunk.length;
            unflushedBytes += chunk.length;

            if (writeBuffer.length >= singleStreamBufferBytes) {
              sink.add(writeBuffer.takeBytes());
            }
            if (unflushedBytes >= singleStreamFlushIntervalBytes) {
              await sink.flush();
              unflushedBytes = 0;
            }

            final stats = speedTracker.update(
              received,
              totalBytes: serverTotalBytes,
            );
            onProgress(
              DownloadProgress(
                bytesReceived: received,
                totalBytes: serverTotalBytes,
                bytesPerSecond: stats.bps,
                estimatedRemaining: stats.eta,
              ),
            );
          }
        } catch (_) {
          // Keep the bytes that were already received so the retry can resume
          // from the real file length instead of restarting.
          try {
            if (writeBuffer.isNotEmpty) {
              sink.add(writeBuffer.takeBytes());
              await sink.flush();
            }
          } catch (_) {}
          rethrow;
        }

        if (writeBuffer.isNotEmpty) {
          sink.add(writeBuffer.takeBytes());
        }
        await sink.flush();

        if (ignoredRange) break;
        if (bytesThisResponse <= 0) break;
        if (serverTotalBytes != null && offset >= serverTotalBytes) break;
      }

      await sink.flush();

      if (received <= 0) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.corruptedMedia,
            stage: 'downloading',
            userMessage: 'الملف المنزَّل فارغ (0 بايت).',
            debugMessage: 'Received 0 bytes from stream',
            originalExceptionType: 'FormatException',
            isRetryable: true,
          ),
        );
      }

      if (serverTotalBytes != null &&
          serverTotalBytes > 0 &&
          received < serverTotalBytes) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.downloadInterrupted,
            stage: 'downloading',
            userMessage:
                'انقطع التنزيل قبل اكتمال الملف ($received / $serverTotalBytes).',
            debugMessage:
                'Truncated stream: received $received of $serverTotalBytes bytes',
            originalExceptionType: 'HttpException',
            isRetryable: true,
          ),
        );
      }

      await sink.close();
    } catch (err) {
      try {
        await sink.close();
      } catch (e, st) {
        ImportLogger.logError(
          stage: 'downloading',
          operation: 'close_sink_on_error',
          error: e,
          stackTrace: st,
        );
      }
      rethrow;
    }
  }

  Future<void> _copyWithProgress({
    required File src,
    required File dst,
    required int totalBytes,
    required void Function(DownloadProgress progress) onProgress,
    required bool Function() isCancelled,
  }) async {
    final sink = dst.openWrite();
    var received = 0;
    try {
      await for (final chunk in src.openRead()) {
        if (isCancelled()) throw const DownloadCancelledException();
        sink.add(chunk);
        received += chunk.length;
        onProgress(
          DownloadProgress(bytesReceived: received, totalBytes: totalBytes),
        );
      }
      await sink.flush();
      await sink.close();
    } catch (_) {
      try {
        await sink.close();
      } catch (e, st) {
        ImportLogger.logError(
          stage: 'downloading',
          operation: 'close_local_copy_sink',
          error: e,
          stackTrace: st,
        );
      }
      rethrow;
    }
  }

  Future<void> _ensureFreeSpace({
    required int? estimatedBytes,
    required bool shared,
  }) async {
    if (estimatedBytes == null || estimatedBytes <= 0) return;
    final free = await _storage.freeBytes(shared: shared);
    if (free == null) return;
    if (free < (estimatedBytes * 1.2)) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.insufficientStorage,
          stage: 'validating',
          userMessage: 'المساحة المتاحة غير كافية.',
          debugMessage: 'Free bytes $free < required 120% of $estimatedBytes',
          originalExceptionType: 'FileSystemException',
          isRetryable: false,
        ),
      );
    }
  }

  @override
  Future<void> deleteFile(String location) => _storage.deleteLocation(location);

  @override
  Future<bool> fileExists(String location) => _storage.locationExists(location);

  @override
  Future<bool> verifyReadable(String location) =>
      _storage.verifyReadable(location);

  static ImportException _mapUnexpectedDownloadError(
    Object error,
    StackTrace st,
  ) {
    final text = error.toString();
    final lower = text.toLowerCase();
    if (error is TimeoutException || lower.contains('timed out')) {
      return ImportException(
        ImportFailure(
          code: ImportErrorCode.connectionTimeout,
          stage: 'downloading',
          userMessage: 'انتهت مهلة الاتصال أثناء التنزيل.',
          debugMessage: text,
          originalExceptionType: error.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        ),
      );
    }
    if (error is HandshakeException || lower.contains('certificate')) {
      return ImportException(
        ImportFailure(
          code: ImportErrorCode.networkUnavailable,
          stage: 'downloading',
          userMessage: 'تعذر إنشاء اتصال آمن (TLS) مع الخادم.',
          debugMessage: text,
          originalExceptionType: error.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        ),
      );
    }
    if (error is SocketException ||
        error is http.ClientException ||
        text.contains('SocketException') ||
        text.contains('ClientException')) {
      final userMsg = lower.contains('failed host lookup') ||
              lower.contains('no address associated')
          ? 'تعذر العثور على الخادم (تحقق من DNS أو الإنترنت).'
          : lower.contains('connection reset')
          ? 'انقطع الاتصال بالخادم أثناء التنزيل. ستتم إعادة المحاولة.'
          : lower.contains('connection refused')
          ? 'رفض الخادم الاتصال.'
          : 'تعذر الوصول إلى المصدر. تحقق من الاتصال.';
      return ImportException(
        ImportFailure(
          code: ImportErrorCode.networkUnavailable,
          stage: 'downloading',
          userMessage: userMsg,
          debugMessage: text,
          originalExceptionType: error.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        ),
      );
    }
    if (lower.contains('no space left') || text.contains('ENOSPC')) {
      return ImportException(
        ImportFailure(
          code: ImportErrorCode.insufficientStorage,
          stage: 'downloading',
          userMessage: 'المساحة المتاحة غير كافية.',
          debugMessage: text,
          originalExceptionType: error.runtimeType.toString(),
          isRetryable: false,
          stackTrace: st.toString(),
        ),
      );
    }
    if (error is FileSystemException) {
      return ImportException(
        ImportFailure(
          code: ImportErrorCode.mediaStoreFailed,
          stage: 'saving',
          userMessage: 'تعذر حفظ الملف في مجلد Voxa.',
          debugMessage: text,
          originalExceptionType: error.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        ),
      );
    }
    return ImportException(
      ImportFailure(
        code: ImportErrorCode.downloadInterrupted,
        stage: 'downloading',
        userMessage: 'تعذر إكمال التنزيل بسبب خطأ غير متوقع.',
        debugMessage: text,
        originalExceptionType: error.runtimeType.toString(),
        isRetryable: true,
        stackTrace: st.toString(),
      ),
    );
  }

  static ImportFailure _httpStatusFailure(int status) {
    if (status == 404) {
      return ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: 'downloading',
        httpStatus: status,
        userMessage: 'الملف غير موجود على الخادم (404).',
        debugMessage: 'HTTP 404 Not Found',
        originalExceptionType: 'HttpException',
        isRetryable: false,
      );
    }
    if (status == 403) {
      return ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: 'downloading',
        httpStatus: status,
        userMessage: 'تم رفض التنزيل من المصدر (403).',
        debugMessage: 'HTTP 403 Forbidden',
        originalExceptionType: 'HttpException',
        isRetryable: false,
      );
    }
    if (status == 408) {
      return ImportFailure(
        code: ImportErrorCode.connectionTimeout,
        stage: 'downloading',
        httpStatus: status,
        userMessage: 'انتهت مهلة الطلب من الخادم (408).',
        debugMessage: 'HTTP 408 Request Timeout',
        originalExceptionType: 'HttpException',
        isRetryable: true,
      );
    }
    if (status == 410) {
      return ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: 'downloading',
        httpStatus: status,
        userMessage: 'انتهت صلاحية رابط التنزيل. سيُحدَّث الرابط تلقائيًا.',
        debugMessage: 'HTTP 410 Gone',
        originalExceptionType: 'HttpException',
        // Like 403, this is recovered by refreshing the signed source URL in
        // `_downloadStreamToPart`, not by blindly retrying the same URL.
        isRetryable: false,
      );
    }
    if (status == 416) {
      return ImportFailure(
        code: ImportErrorCode.downloadInterrupted,
        stage: 'downloading',
        httpStatus: status,
        userMessage: 'نطاق التنزيل غير صالح على الخادم.',
        debugMessage: 'HTTP 416 Range Not Satisfiable',
        originalExceptionType: 'HttpException',
        isRetryable: true,
      );
    }
    if (status == 429) {
      return ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: 'downloading',
        httpStatus: status,
        userMessage: 'الخادم يقيّد الطلبات مؤقتًا (429). حاول لاحقًا.',
        debugMessage: 'HTTP 429 Too Many Requests',
        originalExceptionType: 'HttpException',
        isRetryable: true,
      );
    }
    if (status >= 500) {
      return ImportFailure(
        code: ImportErrorCode.remoteHttpError,
        stage: 'downloading',
        httpStatus: status,
        userMessage: 'خطأ مؤقت في الخادم ($status). حاول لاحقًا.',
        debugMessage: 'HTTP $status Server Error',
        originalExceptionType: 'HttpException',
        isRetryable: true,
      );
    }
    return ImportFailure(
      code: ImportErrorCode.remoteHttpError,
      stage: 'downloading',
      httpStatus: status,
      userMessage: 'فشل التنزيل برمز HTTP $status.',
      debugMessage: 'HTTP $status',
      originalExceptionType: 'HttpException',
      isRetryable: false,
    );
  }

  static bool _isRedirect(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;

  static String? _cleanMimeType(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return raw.split(';').first.trim().toLowerCase();
  }

  static int? _resolveServerTotalBytes({
    required Map<String, String> headers,
    required int statusCode,
    required int resumingOffset,
  }) {
    final contentRange = headers['content-range'];
    if (contentRange != null) {
      final slash = contentRange.lastIndexOf('/');
      if (slash >= 0) {
        final total = int.tryParse(contentRange.substring(slash + 1).trim());
        if (total != null && total > 0) return total;
      }
    }
    final rawLen = headers['content-length'];
    if (rawLen != null) {
      final parsed = int.tryParse(rawLen.trim());
      if (parsed != null && parsed > 0) {
        return statusCode == 206 ? parsed + resumingOffset : parsed;
      }
    }
    return null;
  }

  Future<void> _safeDelete(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e, st) {
      ImportLogger.logError(
        stage: 'cleanup',
        operation: 'delete_temp_file',
        error: e,
        stackTrace: st,
      );
    }
  }
}

class _DynamicChunk {
  final int index;
  final int start;
  int endExclusive;
  int written = 0;
  bool assigned;
  bool done = false;

  _DynamicChunk({
    required this.index,
    required this.start,
    required this.endExclusive,
    this.assigned = false,
  });

  int get length => endExclusive - start;
}

class _AsyncPermitPool {
  final int maxPermits;
  int _inUse = 0;
  final List<Completer<void>> _waiters = [];

  _AsyncPermitPool(this.maxPermits);

  Future<void> acquire() {
    if (_inUse < maxPermits) {
      _inUse++;
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _waiters.add(completer);
    return completer.future;
  }

  void release() {
    if (_waiters.isNotEmpty) {
      final next = _waiters.removeAt(0);
      next.complete();
      return;
    }
    if (_inUse > 0) _inUse--;
  }
}

class _ChunkTransferError {
  final Object error;
  final StackTrace stackTrace;
  final int writtenInChunk;

  const _ChunkTransferError(this.error, this.stackTrace, this.writtenInChunk);
}

class _HeadProbeResult {
  final Uri finalUri;
  final int? contentLength;
  final bool acceptsRange;
  final int? statusCode;

  const _HeadProbeResult({
    required this.finalUri,
    this.contentLength,
    this.acceptsRange = false,
    this.statusCode,
  });
}

class _SpeedTracker {
  DateTime _windowStart = DateTime.now();
  int _lastTotal = 0;
  double? _smoothedBps;
  DateTime _lastMeasureTime = DateTime.now();

  ({double? bps, Duration? eta}) update(int totalReceived, {int? totalBytes}) {
    final now = DateTime.now();
    final elapsedMs = now.difference(_windowStart).inMilliseconds;
    if (elapsedMs >= 1000) {
      final deltaBytes = totalReceived - _lastTotal;
      if (deltaBytes >= 0) {
        final instantBps = deltaBytes * 1000.0 / elapsedMs;
        _smoothedBps = _smoothedBps == null
            ? instantBps
            : (_smoothedBps! * 0.55 + instantBps * 0.45);
      }
      _windowStart = now;
      _lastTotal = totalReceived;
      _lastMeasureTime = now;
    } else if (_smoothedBps == null &&
        totalReceived > 0 &&
        now.difference(_lastMeasureTime).inMilliseconds >= 300) {
      final dt = now.difference(_lastMeasureTime).inMilliseconds;
      _smoothedBps = totalReceived * 1000.0 / dt;
    }

    Duration? eta;
    if (totalBytes != null &&
        totalBytes > totalReceived &&
        _smoothedBps != null &&
        _smoothedBps! > 1) {
      final remainingSec = ((totalBytes - totalReceived) / _smoothedBps!)
          .round();
      if (remainingSec >= 0) eta = Duration(seconds: remainingSec);
    }
    return (bps: _smoothedBps, eta: eta);
  }
}

/// User-Agent family only; the header value itself is never logged.
String _userAgentKind(Map<String, String> headers) {
  var ua = '';
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == 'user-agent') {
      ua = entry.value.toLowerCase();
      break;
    }
  }
  if (ua.isEmpty) return 'none';
  if (ua.contains('visionos')) {
    return 'visionos';
  }
  if (ua.contains('com.google.android') || ua.contains('android')) {
    return 'android';
  }
  if (ua.contains('com.google.ios') ||
      ua.contains('iphone') ||
      ua.contains('ipad') ||
      ua.contains('ios')) {
    return 'ios';
  }
  if (ua.contains('cobalt') || ua.contains('smart-tv') || ua.contains('tv')) {
    return 'tv';
  }
  return 'web';
}

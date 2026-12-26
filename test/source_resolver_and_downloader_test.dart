import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:voxa/core/services/ffmpeg_mux_runner.dart';
import 'package:voxa/core/services/import_failure.dart';
import 'package:voxa/core/services/import_logger.dart';
import 'package:voxa/core/services/media_download_service.dart';
import 'package:voxa/core/services/media_source.dart';
import 'package:voxa/core/services/media_storage_service.dart';
import 'package:voxa/core/services/source_resolver.dart';
import 'package:voxa/core/services/youtube_stream_resolver.dart';
import 'package:voxa/core/services/youtube_url_utils.dart';

class _FakeYouTubeStreamResolver implements YouTubeStreamResolver {
  YouTubeResolutionResult? next;
  Object? error;
  int calls = 0;

  @override
  Future<YouTubeResolutionResult> resolve({
    required String videoId,
    required String url,
  }) async {
    calls++;
    if (error != null) throw error!;
    return next ??
        const YouTubeResolutionResult(
          title: 'مقطع تجريبي',
          author: 'قناة تجريبية',
          durationMs: 195000,
          thumbnailUrl: 'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
          audioStreams: [
            YouTubeAudioStreamOption(
              url: 'https://cdn.example.com/audio.m4a',
              mimeType: 'audio/mp4',
              bitrateKbps: 128,
              approxBytes: 3120000,
              isM4a: true,
              label: 'M4A • 128 kbps',
            ),
            YouTubeAudioStreamOption(
              url: 'https://cdn.example.com/audio.webm',
              mimeType: 'audio/webm',
              bitrateKbps: 160,
              approxBytes: 3900000,
              isM4a: false,
              label: 'WebM • 160 kbps',
            ),
          ],
          videoStreams: [
            YouTubeVideoStreamOption(
              url: 'https://cdn.example.com/video720.mp4',
              mimeType: 'video/mp4',
              heightP: 720,
              approxBytes: 18500000,
              isVideoOnly: false,
              label: 'MP4 • 720p',
            ),
          ],
        );
  }
}

class _FakeYouTubeMetadata implements YouTubeMetadataClient {
  YouTubeVideoMetadata? next;
  Object? error;
  int calls = 0;

  @override
  Future<YouTubeVideoMetadata> fetchMetadata(String videoId) async {
    calls++;
    if (error != null) throw error!;
    return next ??
        YouTubeVideoMetadata(
          title: 'مقطع تجريبي',
          author: 'قناة تجريبية',
          duration: const Duration(minutes: 3, seconds: 15),
          thumbnailUrl: 'https://img.youtube.com/vi/$videoId/hqdefault.jpg',
        );
  }
}

class _FakeMediaStorage implements MediaStorage {
  final Directory workDir;
  int? freeSpaceBytes = 100 * 1024 * 1024;
  bool shouldFailSave = false;
  bool shouldReturnUnreadable = false;
  List<double> saveProgressSteps = const [];
  Duration saveStepDelay = Duration.zero;
  int saveCompletedCalls = 0;
  final List<String> deleted = [];

  _FakeMediaStorage(this.workDir);

  @override
  Future<Directory> privateImportDirectory() async {
    if (!await workDir.exists()) await workDir.create(recursive: true);
    return workDir;
  }

  @override
  Future<int?> freeBytes({required bool shared}) async => freeSpaceBytes;

  @override
  Future<SavedMediaFile> saveCompletedFile({
    required String tempFilePath,
    required String targetFileName,
    required bool saveToShared,
    bool isVideo = false,
    void Function(double progress)? onSaveProgress,
  }) async {
    saveCompletedCalls++;
    if (shouldFailSave) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.mediaStoreFailed,
          stage: 'saving',
          userMessage: 'تعذر حفظ الملف في مجلد Voxa.',
          debugMessage: 'Simulated MediaStore failure',
          originalExceptionType: 'PlatformException',
          isRetryable: true,
        ),
      );
    }
    final src = File(tempFilePath);
    final size = await src.length();
    final dst = File('${workDir.path}${Platform.pathSeparator}$targetFileName');
    if (src.path != dst.path) {
      await src.rename(dst.path);
    }
    for (final step in saveProgressSteps) {
      onSaveProgress?.call(step);
      if (saveStepDelay > Duration.zero) {
        await Future<void>.delayed(saveStepDelay);
      }
    }
    return SavedMediaFile(
      filePath: dst.path,
      storageLocation: saveToShared
          ? ImportStorageLocation.shared
          : ImportStorageLocation.private,
      mediaStoreUri: saveToShared
          ? 'content://media/external/audio/media/999'
          : null,
      fileSizeBytes: size,
    );
  }

  @override
  Future<bool> readContentUriToTemp({
    required String contentUri,
    required String tempFilePath,
  }) async => false;

  @override
  Future<void> deleteLocation(String location) async {
    deleted.add(location);
    final f = File(location);
    if (await f.exists()) await f.delete();
  }

  @override
  Future<bool> deleteAudioFile(String location) async {
    await deleteLocation(location);
    return true;
  }

  @override
  Future<bool> locationExists(String location) async =>
      File(location).existsSync();

  @override
  Future<bool> verifyReadable(String location) async {
    if (shouldReturnUnreadable) return false;
    final f = File(location);
    return await f.exists() && await f.length() > 0;
  }
}

class _FakeConverter implements AudioFormatConverter {
  bool shouldFail = false;

  @override
  Future<String> extractM4aFromVideo({
    required String inputPath,
    required String outputPath,
  }) async {
    if (shouldFail) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.conversionFailed,
          stage: 'converting',
          userMessage: 'تعذر استخراج مسار الصوت AAC من الفيديو.',
          debugMessage: 'Simulated conversion failure',
          originalExceptionType: 'PlatformException',
          isRetryable: false,
        ),
      );
    }
    final out = File(outputPath);
    await out.writeAsBytes(utf8.encode('FAKE_M4A_AUDIO_PAYLOAD'));
    return outputPath;
  }
}

class _FakeDashMuxer implements DashMuxer {
  int calls = 0;
  int cancelCalls = 0;
  String? lastJobId;
  Duration? lastExpectedDuration;
  void Function(double progress)? lastOnProgress;
  bool Function()? lastIsCancelled;
  String? videoPath;
  String? audioPath;
  String? outputPath;
  String? videoContents;
  String? audioContents;
  Object? error;
  Future<void> Function()? onMux;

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
    calls++;
    lastJobId = jobId;
    lastExpectedDuration = expectedDuration;
    lastOnProgress = onProgress;
    lastIsCancelled = isCancelled;
    this.videoPath = videoPath;
    this.audioPath = audioPath;
    this.outputPath = outputPath;
    videoContents = await File(videoPath).readAsString();
    audioContents = await File(audioPath).readAsString();
    await onMux?.call();
    if (error != null) throw error!;
    await File(outputPath).writeAsBytes(utf8.encode('FAKE_MUXED_MP4_BYTES'));
  }

  @override
  Future<void> cancelMux(String jobId) async {
    cancelCalls++;
  }
}

class _FakeMergedYouTubeVideoDownloader
    implements MergedYouTubeVideoDownloader {
  int calls = 0;
  int? maxHeight;
  String? url;

  @override
  Future<String> downloadMerged({
    required String url,
    required int maxHeight,
    required String outputBasePath,
    required String processId,
    void Function(double percent, Duration? eta)? onProgress,
  }) async {
    calls++;
    this.url = url;
    this.maxHeight = maxHeight;
    final output = File('$outputBasePath.mp4');
    await output.writeAsBytes(utf8.encode('YT_DLP_MERGED_MP4_BYTES'));
    onProgress?.call(100, Duration.zero);
    return output.path;
  }

  @override
  Future<void> cancel(String processId) async {}
}

class _StubHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  handler;

  _StubHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      handler(request);
}

http.StreamedResponse _streamResponse({
  int statusCode = 200,
  Map<String, String> headers = const {},
  List<List<int>> chunks = const [],
  Object? streamError,
}) {
  late Stream<List<int>> stream;
  if (streamError != null) {
    stream = (() async* {
      for (final c in chunks) {
        yield c;
      }
      throw streamError;
    })();
  } else {
    stream = Stream<List<int>>.fromIterable(chunks);
  }
  return http.StreamedResponse(stream, statusCode, headers: headers);
}

/// Native resolver payload with mixed H.264/HEVC (muxable) and VP9/AV1/WebM
/// (unsupported for Android DASH muxing) video streams.
Map<String, dynamic> _mixedCodecNativeMap() => {
  'title': 'Codec Fixture',
  'author': 'Channel',
  'durationMs': 200000,
  'audioStreams': [
    {
      'url': 'https://rr1.example.com/a_m4a_64.m4a',
      'mimeType': 'audio/mp4',
      'bitrateKbps': 64,
      'approxBytes': 1000,
      'isM4a': true,
    },
    {
      'url': 'https://rr1.example.com/a_m4a_128.m4a',
      'mimeType': 'audio/mp4',
      'bitrateKbps': 128,
      'approxBytes': 2000,
      'isM4a': true,
    },
    {
      'url': 'https://rr1.example.com/a_opus_160.webm',
      'mimeType': 'audio/webm',
      'bitrateKbps': 160,
      'approxBytes': 3000,
      'isM4a': false,
    },
  ],
  'videoStreams': [
    {
      'url': 'https://rr1.example.com/v720_muxed.mp4',
      'mimeType': 'video/mp4',
      'heightP': 720,
      'approxBytes': 18000,
      'isVideoOnly': false,
      'codecs': 'avc1.4d401f, mp4a.40.2',
      'isMuxable': true,
    },
    {
      'url': 'https://rr1.example.com/v1440_hev.mp4',
      'mimeType': 'video/mp4',
      'heightP': 1440,
      'approxBytes': 50000,
      'isVideoOnly': true,
      'codecs': 'hev1.1.6.L93.B0',
      'isMuxable': true,
    },
    {
      'url': 'https://rr1.example.com/v1080_avc.mp4',
      'mimeType': 'video/mp4',
      'heightP': 1080,
      'approxBytes': 40000,
      'isVideoOnly': true,
      'codecs': 'avc1.640028',
      'isMuxable': true,
    },
    {
      'url': 'https://rr1.example.com/v720_avc.mp4',
      'mimeType': 'video/mp4',
      'heightP': 720,
      'approxBytes': 25000,
      'isVideoOnly': true,
      'codecs': 'avc1.4d401f',
      'isMuxable': true,
    },
    {
      'url': 'https://rr1.example.com/v480_hvc.mp4',
      'mimeType': 'video/mp4',
      'heightP': 480,
      'approxBytes': 12000,
      'isVideoOnly': true,
      'codecs': 'hvc1.1.6.L93.B0',
      'isMuxable': true,
    },
    {
      'url': 'https://rr1.example.com/v1440_av1.webm',
      'mimeType': 'video/webm',
      'heightP': 1440,
      'approxBytes': 45000,
      'isVideoOnly': true,
      'codecs': 'av01.0.04M.08',
      'isMuxable': false,
    },
    {
      'url': 'https://rr1.example.com/v1080_vp9.webm',
      'mimeType': 'video/webm',
      'heightP': 1080,
      'approxBytes': 35000,
      'isVideoOnly': true,
      'codecs': 'vp9',
      'isMuxable': false,
    },
    {
      'url': 'https://rr1.example.com/v720_vp9.webm',
      'mimeType': 'video/webm',
      'heightP': 720,
      'approxBytes': 22000,
      'isVideoOnly': true,
      'codecs': 'vp9',
      'isMuxable': false,
    },
  ],
};

void main() {
  late Directory tempDir;
  late _FakeMediaStorage storage;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('melo_import_test_');
    storage = _FakeMediaStorage(tempDir);
    ImportLogger.clear();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('YouTube yt-dlp video format selector', () {
    for (final height in [360, 480, 720, 1080]) {
      test('prefers AVC1 and M4A at $height p', () {
        final selector = YouTubeVideoFormatSelector.build(height);
        expect(selector, contains('bv*[height<=$height][vcodec^=avc1]'));
        expect(selector, contains('ba[acodec^=mp4a]'));
        expect(selector, contains('b[ext=mp4][height<=$height][acodec^=mp4a]'));
        expect(selector, isNot(contains('bv*[height<=$height]+ba/b')));
        expect(selector, isNot(contains('webm')));
      });
    }

    test('fallback chain ends in bv*+ba/b and keeps named branches', () {
      for (final height in [360, 480, 720, 1080]) {
        final candidates = YouTubeVideoFormatSelector.candidates(height);
        expect(candidates, hasLength(3));
        expect(candidates.first, YouTubeVideoFormatSelector.build(height));
        expect(candidates[1], YouTubeVideoFormatSelector.mp4Fallback(height));
        expect(candidates.last, 'bv*+ba/b');
        expect(candidates[1], contains('bv*[height<=$height][ext=mp4]'));
        expect(candidates[1], isNot(contains('webm')));
      }
      expect(YouTubeVideoFormatSelector.branchNames, const [
        'avc1_m4a_preferred',
        'mp4_aac_fallback',
        'merge_best_fallback',
      ]);
      expect(YouTubeVideoFormatSelector.branchNameAt(0), 'avc1_m4a_preferred');
      expect(YouTubeVideoFormatSelector.branchNameAt(1), 'mp4_aac_fallback');
      expect(YouTubeVideoFormatSelector.branchNameAt(2), 'merge_best_fallback');
    });

    test('rejects an output that is missing video or AAC audio tracks', () {
      expect(
        YtDlpVideoTrackReport.fromNative({
          'hasVideoTrack': true,
          'hasAacAudioTrack': true,
        }).isComplete,
        isTrue,
      );
      expect(
        YtDlpVideoTrackReport.fromNative({
          'hasVideoTrack': true,
          'hasAacAudioTrack': false,
        }).isComplete,
        isFalse,
      );
    });

    test(
      'maps extraction, transfer, and merge failures to short Arabic labels',
      () {
        expect(
          YtDlpVideoFailureMessage.forStage('extract'),
          'فشل استخراج الفيديو',
        );
        expect(
          YtDlpVideoFailureMessage.forStage('download'),
          'فشل تنزيل الفيديو',
        );
        expect(YtDlpVideoFailureMessage.forStage('merge'), 'فشل دمج الفيديو');
        expect(YtDlpVideoFailureMessage.forStage('merge'), 'فشل دمج الفيديو');
        expect(
          YtDlpVideoFailureMessage.forStage('format_selection'),
          'تعذر اختيار جودة الفيديو',
        );
        expect(
          YtDlpVideoFailureMessage.forStage('url_guard'),
          'رابط الفيديو غير صالح لمحرك التنزيل',
        );
      },
    );
  });

  group('YouTubeVideoPageUrl yt-dlp URL guard', () {
    const canonical = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';

    test('builds the canonical watch URL from watch/youtu.be/shorts/id', () {
      expect(YouTubeVideoPageUrl.build(candidateUrl: canonical), canonical);
      expect(
        YouTubeVideoPageUrl.build(
          candidateUrl: 'https://youtu.be/dQw4w9WgXcQ?t=42',
        ),
        canonical,
      );
      expect(
        YouTubeVideoPageUrl.build(
          candidateUrl: 'https://www.youtube.com/shorts/dQw4w9WgXcQ',
        ),
        canonical,
      );
      expect(
        YouTubeVideoPageUrl.build(
          candidateUrl: 'https://m.youtube.com/watch?v=dQw4w9WgXcQ',
        ),
        canonical,
      );
      expect(
        YouTubeVideoPageUrl.build(
          candidateUrl: 'https://www.youtube.com/live/dQw4w9WgXcQ',
        ),
        canonical,
      );
      expect(YouTubeVideoPageUrl.build(videoId: 'dQw4w9WgXcQ'), canonical);
      // An already known videoId wins even when the candidate is a stream URL.
      expect(
        YouTubeVideoPageUrl.build(
          videoId: 'dQw4w9WgXcQ',
          candidateUrl: 'https://rr1---sn.googlevideo.com/videoplayback?sig=x',
        ),
        canonical,
      );
      expect(
        YouTubeVideoPageUrl.build(
          candidateUrl: 'https://rr1---sn.googlevideo.com/videoplayback?sig=x',
        ),
        isNull,
      );
      expect(
        YouTubeVideoPageUrl.build(candidateUrl: 'https://example.com/v.mp4'),
        isNull,
      );
    });

    test('classifies youtube page, googlevideo and other hosts', () {
      expect(YouTubeVideoPageUrl.classify(canonical), YtDlpUrlKind.youtubePage);
      expect(
        YouTubeVideoPageUrl.classify(
          'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=secret',
        ),
        YtDlpUrlKind.googlevideo,
      );
      expect(
        YouTubeVideoPageUrl.classify('https://cdn.example.com/video.mp4'),
        YtDlpUrlKind.other,
      );
      expect(
        YouTubeVideoPageUrl.classify(
          'https://www.youtube.com/feed/subscriptions',
        ),
        YtDlpUrlKind.other,
      );
      expect(YouTubeVideoPageUrl.classify('not a url'), YtDlpUrlKind.other);
      expect(YouTubeVideoPageUrl.isYouTubePage(canonical), isTrue);
      expect(
        YouTubeVideoPageUrl.isYouTubePage(
          'https://rr1---sn.googlevideo.com/videoplayback?expire=1',
        ),
        isFalse,
      );
    });

    test('describe exposes only kind and host family, never the URL', () {
      final googlevideo = YouTubeVideoPageUrl.describe(
        'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=secret',
      );
      expect(googlevideo, 'kind=googlevideo host=googlevideo');
      expect(googlevideo, isNot(contains('sig')));
      expect(googlevideo, isNot(contains('expire')));
      expect(googlevideo, isNot(contains('googlevideo.com')));

      final page = YouTubeVideoPageUrl.describe(canonical);
      expect(page, 'kind=youtubePage host=www.youtube.com');
      expect(page, isNot(contains('dQw4w9WgXcQ')));

      expect(
        YouTubeVideoPageUrl.describe('https://cdn.example.com/v.mp4'),
        'kind=other host=other',
      );
      expect(YouTubeVideoPageUrl.describe(null), 'kind=other host=none');
    });
  });

  group('AndroidMergedYouTubeVideoDownloader channel contract', () {
    test('sends selector chain and reports format_selection branch', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.example.melo/youtube_resolver');
      Map<Object?, Object?>? capturedArgs;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'downloadMergedVideo') {
              capturedArgs = Map<Object?, Object?>.from(call.arguments as Map);
              return {
                'success': false,
                'errorCode': 'ytdlp_download_failed',
                'errorStage': 'format_selection',
                'stageLabel': 'تعذر اختيار جودة الفيديو',
                'selectorBranch': 'merge_best_fallback',
                'selectorAttempts': 3,
                'usedInfoJson': true,
                'detail': 'Requested format is not available',
              };
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final downloader = AndroidMergedYouTubeVideoDownloader();
      await expectLater(
        downloader.downloadMerged(
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          maxHeight: 480,
          outputBasePath: '/tmp/dl_job',
          processId: 'job-channel-1',
        ),
        throwsA(
          isA<ImportException>()
              .having(
                (e) => e.failure.userMessage,
                'userMessage',
                'تعذر اختيار جودة الفيديو',
              )
              .having(
                (e) => e.failure.debugMessage,
                'debugMessage',
                allOf(
                  contains('stage=format_selection'),
                  contains('branch=merge_best_fallback'),
                  contains('attempts=3'),
                  contains('detail=Requested format is not available'),
                  contains('kind=youtubePage'),
                ),
              ),
        ),
      );

      expect(
        capturedArgs?['url'],
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(capturedArgs?['height'], 480);
      expect(
        capturedArgs?['formatSelector'],
        YouTubeVideoFormatSelector.build(480),
      );
      expect(
        capturedArgs?['formatCandidates'],
        YouTubeVideoFormatSelector.candidates(480),
      );
      expect(
        capturedArgs?['formatBranches'],
        YouTubeVideoFormatSelector.branchNames,
      );
    });
  });

  group('SourceResolver', () {
    test(
      'resolves YouTube link as preview-only when experimental toggle is OFF',
      () async {
        final ytMeta = _FakeYouTubeMetadata();
        final ytStreams = _FakeYouTubeStreamResolver();
        final resolver = SourceResolver(
          httpClient: _StubHttpClient(
            (_) async => _streamResponse(statusCode: 500),
          ),
          youtubeMetadataClient: ytMeta,
          youtubeStreamResolver: ytStreams,
          isYoutubeDownloadEnabled: () => false,
        );

        final resolved = await resolver.resolve(
          'https://youtu.be/dQw4w9WgXcQ?t=12',
        );
        expect(resolved.type, MediaSourceType.youtubeLink);
        expect(resolved.videoId, 'dQw4w9WgXcQ');
        expect(resolved.isDownloadable, isFalse);
        expect(resolved.formatOptions, isEmpty);
        expect(
          resolved.availabilityReason,
          contains('YouTube لا يوفّر تنزيلًا مباشرًا'),
        );
        expect(resolved.externalOpenUrl, 'https://youtu.be/dQw4w9WgXcQ?t=12');
        expect(ytMeta.calls, 1);
        expect(ytStreams.calls, 0);
      },
    );

    test(
      'still surfaces honest YouTube preview if metadata fetch fails',
      () async {
        final ytMeta = _FakeYouTubeMetadata()
          ..error = const SocketException('offline');
        final resolver = SourceResolver(
          httpClient: _StubHttpClient(
            (_) async => _streamResponse(statusCode: 500),
          ),
          youtubeMetadataClient: ytMeta,
          isYoutubeDownloadEnabled: () => false,
        );

        final resolved = await resolver.resolve(
          'https://m.youtube.com/watch?v=dQw4w9WgXcQ',
        );
        expect(resolved.type, MediaSourceType.youtubeLink);
        expect(resolved.isDownloadable, isFalse);
        expect(resolved.metadataWarning, isNotEmpty);
        expect(
          resolved.availabilityReason,
          contains('YouTube لا يوفّر تنزيلًا مباشرًا'),
        );
      },
    );

    test('resolves YouTube streams into M4A, WebM, and muxed MP4 options (never fake MP3)', () async {
      final ytStreams = _FakeYouTubeStreamResolver();
      final resolver = SourceResolver(
        httpClient: _StubHttpClient(
          (_) async => _streamResponse(statusCode: 500),
        ),
        youtubeStreamResolver: ytStreams,
      );

      final resolved = await resolver.resolve('https://youtu.be/dQw4w9WgXcQ');
      expect(resolved.type, MediaSourceType.youtubeLink);
      expect(resolved.isDownloadable, isTrue);
      expect(resolved.title, 'مقطع تجريبي');
      expect(resolved.externalOpenUrl, 'https://youtu.be/dQw4w9WgXcQ');
      final ids = resolved.formatOptions.map((f) => f.id).toList();
      expect(
        ids,
        containsAll([MediaFormatId.m4a, MediaFormatId.webm, MediaFormatId.mp4]),
      );
      expect(ids, isNot(contains(MediaFormatId.mp3)));
    });

    test(
      'adds M4A extraction option when only muxed MP4 is available',
      () async {
        final ytStreams = _FakeYouTubeStreamResolver()
          ..next = const YouTubeResolutionResult(
            title: 'Video Only Muxed',
            author: 'Channel',
            audioStreams: [],
            videoStreams: [
              YouTubeVideoStreamOption(
                url: 'https://cdn.example.com/muxed.mp4',
                mimeType: 'video/mp4',
                heightP: 720,
                approxBytes: 4000000,
                isVideoOnly: false,
                label: 'MP4 • 720p',
              ),
            ],
          );
        final resolver = SourceResolver(
          httpClient: _StubHttpClient(
            (_) async => _streamResponse(statusCode: 500),
          ),
          youtubeStreamResolver: ytStreams,
          canExtractM4a: () => true,
        );

        final resolved = await resolver.resolve('https://youtu.be/dQw4w9WgXcQ');
        expect(resolved.isDownloadable, isTrue);
        final m4a = resolved.formatOptions.firstWhere(
          (f) => f.id == MediaFormatId.m4a,
        );
        expect(m4a.requiresConversion, isTrue);
        expect(m4a.isSupported, isTrue);
        expect(m4a.downloadUrl, 'https://cdn.example.com/muxed.mp4');
      },
    );

    test('falls back to honest preview with specific failure code when YouTube resolution fails', () async {
      final ytMeta = _FakeYouTubeMetadata();
      final ytStreams = _FakeYouTubeStreamResolver()
        ..error = ImportException(
          ImportFailure(
            code: ImportErrorCode.permissionDenied,
            stage: 'resolving',
            userMessage: 'الفيديو مقيّد بالعمر ويتطلب تسجيل الدخول في YouTube.',
            debugMessage: 'AgeRestrictedContentException',
            originalExceptionType: 'AgeRestrictedContentException',
            isRetryable: false,
          ),
        );
      final resolver = SourceResolver(
        httpClient: _StubHttpClient(
          (_) async => _streamResponse(statusCode: 500),
        ),
        youtubeMetadataClient: ytMeta,
        youtubeStreamResolver: ytStreams,
      );

      final resolved = await resolver.resolve('https://youtu.be/dQw4w9WgXcQ');
      expect(resolved.type, MediaSourceType.youtubeLink);
      expect(resolved.isDownloadable, isFalse);
      expect(
        resolved.resolutionFailure?.code,
        ImportErrorCode.permissionDenied,
      );
      expect(resolved.availabilityReason, contains('مقيّد بالعمر'));
      expect(resolved.externalOpenUrl, 'https://youtu.be/dQw4w9WgXcQ');
    });

    test('resolves direct MP4 URL with dynamic MP4, M4A, and Original options (no MP3)', () async {
      final client = _StubHttpClient((req) async {
        expect(req.method, 'HEAD');
        return _streamResponse(
          statusCode: 200,
          headers: {
            'content-type': 'video/mp4',
            'content-length': '4096',
            'accept-ranges': 'bytes',
          },
        );
      });
      final resolver = SourceResolver(
        httpClient: client,
        canExtractM4a: () => true,
      );

      final resolved = await resolver.resolve(
        'https://cdn.example.com/clip.mp4',
      );
      expect(resolved.type, MediaSourceType.directMediaUrl);
      expect(resolved.isDownloadable, isTrue);
      expect(resolved.supportsRange, isTrue);
      expect(resolved.contentLength, 4096);
      final ids = resolved.formatOptions.map((f) => f.id).toList();
      expect(
        ids,
        containsAll([
          MediaFormatId.m4a,
          MediaFormatId.mp4,
          MediaFormatId.original,
        ]),
      );
      expect(ids, isNot(contains(MediaFormatId.mp3)));
    });

    test('resolves direct MP3 URL without fake MP4 option', () async {
      final client = _StubHttpClient((req) async {
        return _streamResponse(
          statusCode: 200,
          headers: {'content-type': 'audio/mpeg', 'content-length': '2048'},
        );
      });
      final resolver = SourceResolver(httpClient: client);

      final resolved = await resolver.resolve(
        'https://cdn.example.com/song.mp3',
      );
      expect(resolved.type, MediaSourceType.directMediaUrl);
      expect(resolved.isDownloadable, isTrue);
      final ids = resolved.formatOptions.map((f) => f.id).toList();
      expect(ids, containsAll([MediaFormatId.mp3, MediaFormatId.original]));
      expect(ids, isNot(contains(MediaFormatId.mp4)));
    });

    test('rejects HTML page disguised with .mp4 extension', () async {
      final client = _StubHttpClient((req) async {
        if (req.method == 'HEAD') {
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': 'application/octet-stream'},
          );
        }
        return _streamResponse(
          statusCode: 200,
          headers: {'content-type': 'application/octet-stream'},
          chunks: [
            utf8.encode('<!DOCTYPE html><html><body>Not a video</body></html>'),
          ],
        );
      });
      final resolver = SourceResolver(httpClient: client);

      await expectLater(
        () => resolver.resolve('https://example.com/fake.mp4'),
        throwsA(
          isA<ImportException>().having(
            (e) => e.failure.code,
            'code',
            ImportErrorCode.unsupportedSource,
          ),
        ),
      );
    });

    test('maps HTTP 404, 403, 429, TimeoutException, and SocketException accurately', () async {
      Future<ImportFailure> expectFailureFor(
        Future<http.StreamedResponse> Function(http.BaseRequest) handler,
      ) async {
        final resolver = SourceResolver(httpClient: _StubHttpClient(handler));
        try {
          await resolver.resolve('https://cdn.example.com/track.mp3');
          fail('Expected ImportException');
        } on ImportException catch (e) {
          return e.failure;
        }
      }

      final f404 = await expectFailureFor(
        (_) async => _streamResponse(statusCode: 404),
      );
      expect(f404.code, ImportErrorCode.remoteHttpError);
      expect(f404.httpStatus, 404);
      expect(f404.isRetryable, isFalse);

      final f403 = await expectFailureFor(
        (_) async => _streamResponse(statusCode: 403),
      );
      expect(f403.code, ImportErrorCode.remoteHttpError);
      expect(f403.httpStatus, 403);

      final f429 = await expectFailureFor(
        (_) async => _streamResponse(statusCode: 429),
      );
      expect(f429.code, ImportErrorCode.remoteHttpError);
      expect(f429.httpStatus, 429);
      expect(f429.isRetryable, isTrue);

      final fTimeout = await expectFailureFor(
        (_) async => throw TimeoutException('timed out'),
      );
      expect(fTimeout.code, ImportErrorCode.connectionTimeout);
      expect(fTimeout.isRetryable, isTrue);

      final fSocket = await expectFailureFor(
        (_) async => throw const SocketException('no route'),
      );
      expect(fSocket.code, ImportErrorCode.networkUnavailable);
      expect(fSocket.isRetryable, isTrue);
    });

    test('resolves local media file and rejects 0-byte local file', () async {
      final goodFile = File(
        '${tempDir.path}${Platform.pathSeparator}local_song.m4a',
      );
      await goodFile.writeAsBytes(Uint8List.fromList([1, 2, 3, 4, 5]));
      final resolver = SourceResolver(canExtractM4a: () => true);

      final resolved = await resolver.resolve(goodFile.path);
      expect(resolved.type, MediaSourceType.localMediaFile);
      expect(resolved.isDownloadable, isTrue);
      expect(resolved.contentLength, 5);

      final emptyFile = File(
        '${tempDir.path}${Platform.pathSeparator}empty.mp3',
      );
      await emptyFile.writeAsBytes(const []);
      await expectLater(
        () => resolver.resolve(emptyFile.path),
        throwsA(
          isA<ImportException>().having(
            (e) => e.failure.code,
            'code',
            ImportErrorCode.corruptedMedia,
          ),
        ),
      );
    });
  });

  group('RealMediaImporter', () {
    test(
      'YouTube video uses yt-dlp primary without HTTP or mux path',
      () async {
        var httpCalls = 0;
        final client = _StubHttpClient((_) async {
          httpCalls++;
          throw StateError('HTTP fallback should not run');
        });
        final downloader = _FakeMergedYouTubeVideoDownloader();
        final muxer = _FakeDashMuxer();
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          muxer: muxer,
          mergedYouTubeDownloader: downloader,
          temporaryDirectoryProvider: () async => tempDir,
        );
        const format = MediaFormatOption(
          id: MediaFormatId.mp4,
          label: 'MP4 (480p)',
          extension: 'mp4',
          mediaKind: MediaTrackKind.video,
          qualityLabel: '480p',
          downloadUrl: 'https://cdn.example.com/video.mp4',
          mimeType: 'video/mp4',
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://youtu.be/test1234567',
          normalizedUrl: 'https://www.youtube.com/watch?v=test1234567',
          videoId: 'test1234567',
          title: 'yt-dlp primary test',
          isDownloadable: true,
          formatOptions: [format],
        );
        final progresses = <DownloadProgress>[];

        final result = await importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-ytdlp-primary',
          onProgress: progresses.add,
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        );

        expect(downloader.calls, 1);
        expect(downloader.maxHeight, 480);
        expect(downloader.url, source.normalizedUrl);
        expect(httpCalls, 0);
        expect(muxer.calls, 0);
        expect(progresses.last.progressFraction, 1);
        expect(result.extension, 'mp4');
      },
    );

    test(
      'YouTube yt-dlp primary canonicalizes a googlevideo normalizedUrl',
      () async {
        final downloader = _FakeMergedYouTubeVideoDownloader();
        final importer = RealMediaImporter(
          httpClient: _StubHttpClient((_) async {
            throw StateError('HTTP fallback should not run');
          }),
          storage: storage,
          muxer: _FakeDashMuxer(),
          mergedYouTubeDownloader: downloader,
          temporaryDirectoryProvider: () async => tempDir,
        );
        const format = MediaFormatOption(
          id: MediaFormatId.mp4,
          label: 'MP4 (480p)',
          extension: 'mp4',
          mediaKind: MediaTrackKind.video,
          qualityLabel: '480p',
          downloadUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=secret',
          mimeType: 'video/mp4',
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://youtu.be/dQw4w9WgXcQ',
          normalizedUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=secret',
          videoId: 'dQw4w9WgXcQ',
          title: 'googlevideo normalizedUrl test',
          isDownloadable: true,
          formatOptions: [format],
        );

        final result = await importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-ytdlp-canonical',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        );

        expect(downloader.calls, 1);
        expect(downloader.url, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
        expect(result.extension, 'mp4');
        final report = ImportLogger.buildRedactedReport();
        expect(report, contains('youtube_ytdlp_url_canonical'));
        expect(report, contains('kind=youtubePage host=www.youtube.com'));
        expect(report, isNot(contains('sig=secret')));
      },
    );

    test(
      'YouTube yt-dlp primary guard blocks stream URLs without a video id',
      () async {
        final payload = utf8.encode('FAKE_VIDEO_BYTES');
        final downloader = _FakeMergedYouTubeVideoDownloader();
        final importer = RealMediaImporter(
          httpClient: _StubHttpClient((_) async {
            return _streamResponse(
              statusCode: 200,
              headers: {'content-type': 'video/mp4'},
              chunks: [payload],
            );
          }),
          storage: storage,
          muxer: _FakeDashMuxer(),
          mergedYouTubeDownloader: downloader,
          temporaryDirectoryProvider: () async => tempDir,
        );
        const format = MediaFormatOption(
          id: MediaFormatId.mp4,
          label: 'MP4 (480p)',
          extension: 'mp4',
          mediaKind: MediaTrackKind.video,
          qualityLabel: '480p',
          downloadUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=secret',
          mimeType: 'video/mp4',
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=secret',
          normalizedUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=secret',
          title: 'googlevideo guard test',
          isDownloadable: true,
          formatOptions: [format],
        );

        final result = await importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-ytdlp-guard',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        );

        expect(downloader.calls, 0);
        expect(result.extension, 'mp4');
        final report = ImportLogger.buildRedactedReport();
        expect(report, contains('youtube_ytdlp_url_guard_blocked'));
        expect(report, contains('ytdlpStarted=false'));
        expect(report, contains('kind=googlevideo host=googlevideo'));
      },
    );

    test(
      'downloads direct audio with redirects and missing Content-Length',
      () async {
        final payload = utf8.encode('REAL_MP3_BYTES_1234567890');
        var hopCount = 0;
        final client = _StubHttpClient((req) async {
          hopCount++;
          if (hopCount == 1) {
            return _streamResponse(
              statusCode: 302,
              headers: {'location': 'https://cdn2.example.com/final.mp3'},
            );
          }
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': 'audio/mpeg'},
            chunks: [payload.sublist(0, 10), payload.sublist(10)],
          );
        });

        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          converter: _FakeConverter(),
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.directMediaUrl,
          rawInput: 'https://cdn1.example.com/track.mp3',
          normalizedUrl: 'https://cdn1.example.com/track.mp3',
          title: 'Redirected Track',
          mimeType: 'audio/mpeg',
          originalExtension: 'mp3',
          isDownloadable: true,
          formatOptions: [
            MediaFormatOption(
              id: MediaFormatId.mp3,
              label: 'MP3',
              extension: 'mp3',
              mediaKind: MediaTrackKind.audio,
            ),
          ],
        );

        final stages = <ImporterStage>[];
        final result = await importer.importMedia(
          source: source,
          format: source.formatOptions.first,
          jobId: 'job-redirect',
          onProgress: (_) {},
          onStageChanged: stages.add,
          isCancelled: () => false,
          saveToShared: true,
        );

        expect(hopCount, 2);
        expect(stages, [ImporterStage.downloading, ImporterStage.saving]);
        expect(result.fileSizeBytes, payload.length);
        expect(File(result.filePath).readAsBytesSync(), payload);
      },
    );

    test(
      'resumes partial download via HTTP Range after mid-stream network drop',
      () async {
        final fullPayload = utf8.encode('ABCDEFGHIJKLMNOPQRST');
        var attempts = 0;
        String? seenRangeHeader;
        final client = _StubHttpClient((req) async {
          attempts++;
          seenRangeHeader = req.headers['Range'];
          if (attempts == 1) {
            return _streamResponse(
              statusCode: 200,
              headers: {
                'content-type': 'audio/mpeg',
                'content-length': '${fullPayload.length}',
                'accept-ranges': 'bytes',
              },
              chunks: [fullPayload.sublist(0, 8)],
              streamError: const SocketException('connection reset'),
            );
          }
          return _streamResponse(
            statusCode: 206,
            headers: {
              'content-type': 'audio/mpeg',
              'content-range':
                  'bytes 8-${fullPayload.length - 1}/${fullPayload.length}',
              'content-length': '${fullPayload.length - 8}',
            },
            chunks: [fullPayload.sublist(8)],
          );
        });

        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          retryBaseDelay: const Duration(milliseconds: 5),
        );
        final source = ResolvedMediaSource(
          type: MediaSourceType.directMediaUrl,
          rawInput: 'https://cdn.example.com/resume.mp3',
          normalizedUrl: 'https://cdn.example.com/resume.mp3',
          title: 'Resumed Song',
          mimeType: 'audio/mpeg',
          originalExtension: 'mp3',
          contentLength: fullPayload.length,
          supportsRange: true,
          isDownloadable: true,
          formatOptions: const [
            MediaFormatOption(
              id: MediaFormatId.mp3,
              label: 'MP3',
              extension: 'mp3',
              mediaKind: MediaTrackKind.audio,
            ),
          ],
        );

        final result = await importer.importMedia(
          source: source,
          format: source.formatOptions.first,
          jobId: 'job-resume',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        );

        expect(attempts, 2);
        expect(seenRangeHeader, 'bytes=8-19');
        expect(File(result.filePath).readAsBytesSync(), fullPayload);
      },
    );

    test('refreshes the stream URL once after HTTP 403 and succeeds', () async {
      final payload = utf8.encode('FORBIDDEN_THEN_FRESH_BYTES');
      final requested = <String>[];
      final client = _StubHttpClient((req) async {
        requested.add(req.url.toString());
        if (req.url.host == 'old.example.com') {
          return _streamResponse(statusCode: 403);
        }
        return _streamResponse(
          statusCode: 200,
          headers: {
            'content-type': 'audio/mpeg',
            'content-length': '${payload.length}',
          },
          chunks: [payload],
        );
      });
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        postIssuanceDelay: Duration.zero,
        forbiddenRetryDelay: const Duration(milliseconds: 5),
      );
      const staleFormat = MediaFormatOption(
        id: MediaFormatId.mp3,
        label: 'MP3',
        extension: 'mp3',
        mediaKind: MediaTrackKind.audio,
        downloadUrl: 'https://old.example.com/track.mp3',
        headers: {'User-Agent': 'TestUA/1.0'},
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'Forbidden Song',
        isDownloadable: true,
        formatOptions: [staleFormat],
      );
      var refreshes = 0;

      final result = await importer.importMedia(
        source: source,
        format: staleFormat,
        jobId: 'job-403-refresh',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
        refreshFormat: (current) async {
          refreshes++;
          return const MediaFormatOption(
            id: MediaFormatId.mp3,
            label: 'MP3',
            extension: 'mp3',
            mediaKind: MediaTrackKind.audio,
            downloadUrl: 'https://fresh.example.com/track.mp3',
            headers: {'User-Agent': 'TestUA/1.0'},
          );
        },
      );

      expect(refreshes, 1);
      expect(requested, [
        'https://old.example.com/track.mp3',
        'https://fresh.example.com/track.mp3',
      ]);
      expect(File(result.filePath).readAsBytesSync(), payload);
    });

    test(
      'fails with the YouTube protection message when 403 persists',
      () async {
        final client = _StubHttpClient(
          (req) async => _streamResponse(statusCode: 403),
        );
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          postIssuanceDelay: Duration.zero,
          forbiddenRetryDelay: const Duration(milliseconds: 5),
        );
        const format = MediaFormatOption(
          id: MediaFormatId.mp3,
          label: 'MP3',
          extension: 'mp3',
          mediaKind: MediaTrackKind.audio,
          downloadUrl: 'https://old.example.com/track.mp3',
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://youtu.be/dQw4w9WgXcQ',
          normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          videoId: 'dQw4w9WgXcQ',
          title: 'Blocked Song',
          isDownloadable: true,
          formatOptions: [format],
        );

        await expectLater(
          () => importer.importMedia(
            source: source,
            format: format,
            jobId: 'job-403-persistent',
            onProgress: (_) {},
            onStageChanged: (_) {},
            isCancelled: () => false,
            saveToShared: false,
            refreshFormat: (current) async => format,
          ),
          throwsA(
            isA<ImportException>().having(
              (e) => e.failure.userMessage,
              'userMessage',
              'تعذر التنزيل بسبب حماية YouTube، حاول لاحقًا',
            ),
          ),
        );
      },
    );

    test(
      'fails with insufficientStorage when free space is below 120%',
      () async {
        storage.freeSpaceBytes = 500;
        final importer = RealMediaImporter(
          httpClient: _StubHttpClient((_) async => _streamResponse()),
          storage: storage,
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.directMediaUrl,
          rawInput: 'https://cdn.example.com/big.mp3',
          normalizedUrl: 'https://cdn.example.com/big.mp3',
          title: 'Big Song',
          originalExtension: 'mp3',
          contentLength: 1000,
          isDownloadable: true,
          formatOptions: [
            MediaFormatOption(
              id: MediaFormatId.mp3,
              label: 'MP3',
              extension: 'mp3',
              mediaKind: MediaTrackKind.audio,
              estimatedBytes: 1000,
            ),
          ],
        );

        await expectLater(
          () => importer.importMedia(
            source: source,
            format: source.formatOptions.first,
            jobId: 'job-space',
            onProgress: (_) {},
            onStageChanged: (_) {},
            isCancelled: () => false,
            saveToShared: true,
          ),
          throwsA(
            isA<ImportException>().having(
              (e) => e.failure.code,
              'code',
              ImportErrorCode.insufficientStorage,
            ),
          ),
        );
      },
    );

    test(
      'fails with corruptedMedia on 0-byte download and cleans up temp',
      () async {
        final client = _StubHttpClient(
          (_) async => _streamResponse(
            statusCode: 200,
            headers: {'content-type': 'audio/mpeg'},
            chunks: const [],
          ),
        );
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.directMediaUrl,
          rawInput: 'https://cdn.example.com/empty.mp3',
          normalizedUrl: 'https://cdn.example.com/empty.mp3',
          title: 'Empty',
          originalExtension: 'mp3',
          isDownloadable: true,
          formatOptions: [
            MediaFormatOption(
              id: MediaFormatId.mp3,
              label: 'MP3',
              extension: 'mp3',
              mediaKind: MediaTrackKind.audio,
            ),
          ],
        );

        await expectLater(
          () => importer.importMedia(
            source: source,
            format: source.formatOptions.first,
            jobId: 'job-empty',
            onProgress: (_) {},
            onStageChanged: (_) {},
            isCancelled: () => false,
            saveToShared: false,
          ),
          throwsA(
            isA<ImportException>().having(
              (e) => e.failure.code,
              'code',
              ImportErrorCode.corruptedMedia,
            ),
          ),
        );
        expect(tempDir.listSync(), isEmpty);
      },
    );

    test('handles conversion failure and MediaStore failure cleanly', () async {
      final converter = _FakeConverter()..shouldFail = true;
      final client = _StubHttpClient(
        (_) async => _streamResponse(
          statusCode: 200,
          headers: {'content-type': 'video/mp4'},
          chunks: [utf8.encode('FAKE_MP4_VIDEO_DATA')],
        ),
      );
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        converter: converter,
      );
      const mp4Source = ResolvedMediaSource(
        type: MediaSourceType.directMediaUrl,
        rawInput: 'https://cdn.example.com/video.mp4',
        normalizedUrl: 'https://cdn.example.com/video.mp4',
        title: 'Video',
        originalExtension: 'mp4',
        isDownloadable: true,
        formatOptions: [
          MediaFormatOption(
            id: MediaFormatId.m4a,
            label: 'M4A',
            extension: 'm4a',
            mediaKind: MediaTrackKind.audio,
            requiresConversion: true,
          ),
        ],
      );

      await expectLater(
        () => importer.importMedia(
          source: mp4Source,
          format: mp4Source.formatOptions.first,
          jobId: 'job-conv-fail',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        ),
        throwsA(
          isA<ImportException>().having(
            (e) => e.failure.code,
            'code',
            ImportErrorCode.conversionFailed,
          ),
        ),
      );

      // Now allow conversion but fail MediaStore saving.
      converter.shouldFail = false;
      storage.shouldFailSave = true;
      await expectLater(
        () => importer.importMedia(
          source: mp4Source,
          format: mp4Source.formatOptions.first,
          jobId: 'job-save-fail',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: true,
        ),
        throwsA(
          isA<ImportException>().having(
            (e) => e.failure.code,
            'code',
            ImportErrorCode.mediaStoreFailed,
          ),
        ),
      );
    });
  });

  group('ImportLogger secret redaction', () {
    test('redacts tokens, signatures, cookies, and authorization headers', () {
      const sensitiveUrl =
          'https://cdn.example.com/media.mp4?token=secret123&sig=abc&keep=1';
      final redactedUrl = ImportLogger.redactUrl(sensitiveUrl);
      expect(redactedUrl, isNot(contains('secret123')));
      expect(redactedUrl, isNot(contains('abc')));
      expect(redactedUrl, contains('REDACTED'));
      expect(redactedUrl, contains('keep=1'));

      ImportLogger.logFailure(
        ImportFailure(
          code: ImportErrorCode.remoteHttpError,
          stage: 'downloading',
          userMessage: 'خطأ',
          debugMessage:
              'Authorization: Bearer myTopSecretToken99 Cookie: sid=xyz123 '
              'at https://api.example.com/file?access_token=tok999',
          originalExceptionType: 'HttpException',
          isRetryable: false,
        ),
        jobId: 'j1',
      );
      final report = ImportLogger.buildRedactedReport();
      expect(report, isNot(contains('myTopSecretToken99')));
      expect(report, isNot(contains('xyz123')));
      expect(report, isNot(contains('tok999')));
      expect(report, contains('REDACTED'));
    });
  });

  group('YouTubeStreamResolver & YouTube Download Pipeline', () {
    test('maps all native NewPipe JSON audio and video streams (including DASH video-only)', () {
      final result = YouTubeResolutionResult.fromNativeMap({
        'title': 'أغنية اختبار',
        'author': 'القناة',
        'durationMs': 240000,
        'thumbnailUrl': 'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
        'audioStreams': [
          {
            'url': 'https://rr1.googlevideo.com/videoplayback?mime=audio/mp4',
            'mimeType': 'audio/mp4',
            'bitrateKbps': 128,
            'approxBytes': 3840000,
            'isM4a': true,
            'label': 'M4A • 128 kbps',
          },
          {
            'url': 'https://rr1.googlevideo.com/videoplayback?mime=audio/webm',
            'mimeType': 'audio/webm',
            'bitrateKbps': 160,
            'approxBytes': 4800000,
            'isM4a': false,
            'label': 'WebM • 160 kbps',
          },
        ],
        'videoStreams': [
          {
            'url': 'https://rr1.googlevideo.com/videoplayback?itag=22',
            'mimeType': 'video/mp4',
            'heightP': 720,
            'approxBytes': 15000000,
            'isVideoOnly': false,
            'label': 'MP4 • 720p',
          },
          {
            'url': 'https://rr1.googlevideo.com/videoplayback?itag=137',
            'mimeType': 'video/mp4',
            'heightP': 1080,
            'approxBytes': 25000000,
            'isVideoOnly': true,
            'label': 'MP4 • 1080p',
          },
        ],
      });

      expect(result.title, 'أغنية اختبار');
      expect(result.durationMs, 240000);
      expect(result.audioStreams, hasLength(2));
      expect(result.audioStreams[0].isM4a, isTrue);
      expect(result.audioStreams[0].bitrateKbps, 128);
      expect(result.audioStreams[1].isM4a, isFalse);
      expect(result.audioStreams[1].bitrateKbps, 160);
      // Both the 1080p DASH video-only and 720p muxed streams are kept;
      // muxed streams come before muxable video-only streams.
      expect(result.videoStreams, hasLength(2));
      expect(result.videoStreams[0].heightP, 720);
      expect(result.videoStreams[0].isVideoOnly, isFalse);
      expect(result.videoStreams[1].heightP, 1080);
      expect(result.videoStreams[1].isVideoOnly, isTrue);
      expect(result.videoStreams[1].isMuxable, isTrue);
    });

    test('maps yt-dlp format URLs, headers and DASH fields', () {
      final result = YouTubeResolutionResult.fromNativeMap({
        'resolverBackend': 'yt-dlp',
        'title': 'yt-dlp sample',
        'author': 'channel',
        'durationMs': 60000,
        'audioStreams': [
          {
            'url': 'https://cdn.example.com/audio.m4a',
            'mimeType': 'audio/mp4',
            'bitrateKbps': 128,
            'isM4a': true,
            'headers': {'User-Agent': 'yt-dlp-agent'},
          },
        ],
        'videoStreams': [
          {
            'url': 'https://cdn.example.com/video-720.mp4',
            'mimeType': 'video/mp4',
            'heightP': 720,
            'isVideoOnly': true,
            'codecs': 'avc1.64001f',
            'isMuxable': true,
            'headers': {'Referer': 'https://www.youtube.com/'},
          },
        ],
      });

      expect(result.resolverBackend, 'yt-dlp');
      expect(result.audioStreams.single.url, contains('audio.m4a'));
      expect(result.audioStreams.single.headers['User-Agent'], 'yt-dlp-agent');
      expect(result.videoStreams.single.isVideoOnly, isTrue);
      expect(result.videoStreams.single.isMuxable, isTrue);
      expect(
        result.videoStreams.single.headers['Referer'],
        'https://www.youtube.com/',
      );
      final formats = SourceResolver.buildYouTubeFormatOptions(
        result,
        canExtractM4a: true,
      );
      final videoFormat = formats.singleWhere(
        (format) => format.mediaKind == MediaTrackKind.audioAndVideo,
      );
      expect(videoFormat.downloadUrl, contains('video-720.mp4'));
      expect(videoFormat.headers['Referer'], 'https://www.youtube.com/');
      expect(videoFormat.needsMux, isTrue);
      expect(videoFormat.muxAudioUrl, contains('audio.m4a'));
      expect(videoFormat.muxAudioHeaders['User-Agent'], 'yt-dlp-agent');
    });

    test(
      'uses NewPipe metadata when yt-dlp fails and Piped supplies formats',
      () async {
        final primary = _FakeYouTubeStreamResolver()
          ..next = const YouTubeResolutionResult(
            title: 'Metadata from NewPipe',
            author: 'NewPipe channel',
            durationMs: 120000,
            thumbnailUrl: 'https://img.example.com/fallback.jpg',
            audioStreams: [],
            videoStreams: [],
            resolverBackend: 'newpipe_metadata',
          );
        final fallback = _FakeYouTubeStreamResolver()
          ..next = const YouTubeResolutionResult(
            title: 'فيديو يوتيوب',
            author: 'YouTube',
            audioStreams: [
              YouTubeAudioStreamOption(
                url: 'https://cdn.example.com/fallback.m4a',
                mimeType: 'audio/mp4',
                isM4a: true,
                label: 'M4A',
              ),
            ],
            videoStreams: [],
            resolverBackend: 'piped',
          );

        final result =
            await CompositeYouTubeStreamResolver(
              primary: primary,
              fallback: fallback,
            ).resolve(
              videoId: 'dQw4w9WgXcQ',
              url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
            );

        expect(result.title, 'Metadata from NewPipe');
        expect(result.author, 'NewPipe channel');
        expect(result.durationMs, 120000);
        expect(result.audioStreams.single.url, contains('fallback.m4a'));
        expect(result.resolverBackend, 'piped');
      },
    );

    test(
      'native yt-dlp failure response keeps NewPipe metadata for Piped',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        const channel = MethodChannel('com.example.melo/youtube_resolver');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              expect(call.method, 'resolve');
              return {
                'errorCode': 'yt_dlp_failed',
                'errorMessage': 'yt-dlp unavailable',
                'metadataOnly': true,
                'resolverBackend': 'newpipe_metadata',
                'title': 'Native NewPipe title',
                'author': 'Native channel',
                'durationMs': 90000,
                'thumbnailUrl': 'https://img.example.com/native.jpg',
                'audioStreams': <Map<String, Object?>>[],
                'videoStreams': <Map<String, Object?>>[],
              };
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final fallback = _FakeYouTubeStreamResolver()
          ..next = const YouTubeResolutionResult(
            title: 'فيديو يوتيوب',
            author: 'YouTube',
            audioStreams: [
              YouTubeAudioStreamOption(
                url: 'https://cdn.example.com/piped-audio.m4a',
                mimeType: 'audio/mp4',
                isM4a: true,
                label: 'M4A',
              ),
            ],
            videoStreams: [],
            resolverBackend: 'piped',
          );
        final result =
            await CompositeYouTubeStreamResolver(
              primary: const YouTubeNativeResolver(),
              fallback: fallback,
            ).resolve(
              videoId: 'dQw4w9WgXcQ',
              url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
            );

        expect(result.title, 'Native NewPipe title');
        expect(result.author, 'Native channel');
        expect(result.durationMs, 90000);
        expect(result.thumbnailUrl, 'https://img.example.com/native.jpg');
        expect(result.audioStreams.single.url, contains('piped-audio.m4a'));
      },
    );

    test('CompositeYouTubeStreamResolver falls back to Piped on non-terminal error only', () async {
      final pipedClient = _StubHttpClient((req) async {
        expect(req.url.path, '/streams/dQw4w9WgXcQ');
        return _streamResponse(
          statusCode: 200,
          headers: {'content-type': 'application/json'},
          chunks: [
            utf8.encode(
              jsonEncode({
                'title': 'Piped Title',
                'uploader': 'Piped Channel',
                'duration': 180,
                'livestream': false,
                'audioStreams': [
                  {
                    'url': 'https://piped-audio.example.com/a.m4a',
                    'mimeType': 'audio/mp4',
                    'bitrate': 128000,
                    'contentLength': 2880000,
                  },
                ],
                'videoStreams': [
                  {
                    'url': 'https://piped-video.example.com/v720.mp4',
                    'mimeType': 'video/mp4',
                    'height': 720,
                    'videoOnly': false,
                    'contentLength': 12000000,
                  },
                ],
              }),
            ),
          ],
        );
      });

      final failingPrimary = _FakeYouTubeStreamResolver()
        ..error = ImportException(
          ImportFailure(
            code: ImportErrorCode.metadataResolutionFailed,
            stage: 'resolving',
            userMessage: 'فشل مؤقت',
            debugMessage: 'ParsingException',
            originalExceptionType: 'ParsingException',
            isRetryable: true,
          ),
        );

      final composite = CompositeYouTubeStreamResolver(
        primary: failingPrimary,
        fallback: PipedYouTubeFallbackResolver(httpClient: pipedClient),
      );

      final resolved = await composite.resolve(
        videoId: 'dQw4w9WgXcQ',
        url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(resolved.resolverBackend, 'piped');
      expect(resolved.title, 'Piped Title');
      expect(resolved.audioStreams.single.isM4a, isTrue);
      expect(resolved.videoStreams.single.heightP, 720);

      // Terminal age-restricted error must NOT hit fallback.
      final strictFallback = _FakeYouTubeStreamResolver();
      final ageRestrictedPrimary = _FakeYouTubeStreamResolver()
        ..error = ImportException(
          ImportFailure(
            code: ImportErrorCode.permissionDenied,
            stage: 'resolving',
            userMessage: 'الفيديو مقيّد بالعمر',
            debugMessage: 'AgeRestricted',
            originalExceptionType: 'AgeRestrictedContentException',
            isRetryable: false,
          ),
        );
      final strictComposite = CompositeYouTubeStreamResolver(
        primary: ageRestrictedPrimary,
        fallback: strictFallback,
      );
      await expectLater(
        () => strictComposite.resolve(
          videoId: 'dQw4w9WgXcQ',
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        ),
        throwsA(isA<ImportException>()),
      );
      expect(strictFallback.calls, 0);
    });

    test('downloads YouTube M4A directly and extracts M4A from muxed MP4 when requested', () async {
      final requestedUrls = <String>[];
      final client = _StubHttpClient((req) async {
        requestedUrls.add(req.url.toString());
        return _streamResponse(
          statusCode: 200,
          headers: {'content-type': 'audio/mp4'},
          chunks: [utf8.encode('YOUTUBE_STREAM_BYTES')],
        );
      });
      final converter = _FakeConverter();
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        converter: converter,
      );

      final m4aOption = const MediaFormatOption(
        id: MediaFormatId.m4a,
        label: 'M4A (AAC)',
        extension: 'm4a',
        mediaKind: MediaTrackKind.audio,
        downloadUrl: 'https://rr1.example.com/audio.m4a',
        mimeType: 'audio/mp4',
      );
      final ytSource = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'YouTube Song',
        author: 'Channel',
        isDownloadable: true,
        externalOpenUrl: 'https://youtu.be/dQw4w9WgXcQ',
        formatOptions: [m4aOption],
      );

      final directRes = await importer.importMedia(
        source: ytSource,
        format: m4aOption,
        jobId: 'yt-m4a',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: true,
      );
      expect(requestedUrls.single, 'https://rr1.example.com/audio.m4a');
      expect(directRes.extension, 'm4a');
      expect(File(directRes.filePath).existsSync(), isTrue);

      // Now verify conversion stage runs when M4A extraction from MP4 is chosen.
      const extractOption = MediaFormatOption(
        id: MediaFormatId.m4a,
        label: 'M4A (استخراج الصوت)',
        extension: 'm4a',
        mediaKind: MediaTrackKind.audio,
        requiresConversion: true,
        isSupported: true,
        downloadUrl: 'https://rr1.example.com/muxed720.mp4',
        mimeType: 'audio/mp4',
      );
      final stages = <ImporterStage>[];
      final extractedRes = await importer.importMedia(
        source: ytSource,
        format: extractOption,
        jobId: 'yt-extract',
        onProgress: (_) {},
        onStageChanged: stages.add,
        isCancelled: () => false,
        saveToShared: false,
      );
      expect(requestedUrls.last, 'https://rr1.example.com/muxed720.mp4');
      expect(stages, [
        ImporterStage.downloading,
        ImporterStage.converting,
        ImporterStage.saving,
      ]);
      expect(extractedRes.extension, 'm4a');
      expect(
        File(extractedRes.filePath).readAsBytesSync(),
        utf8.encode('FAKE_M4A_AUDIO_PAYLOAD'),
      );
    });
  });

  group('Round 6 — Format Deduplication & Parallel Range Downloader', () {
    test(
      'keeps every native audio stream but shows one audio row per container',
      () {
        final resolved = YouTubeResolutionResult.fromNativeMap({
          'title': 'Dedup Test',
          'author': 'Channel',
          'durationMs': 180000,
          'audioStreams': [
            {
              'url': 'https://rr1.example.com/m4a_64',
              'mimeType': 'audio/mp4',
              'bitrateKbps': 64,
              'approxBytes': 1200000,
              'isM4a': true,
            },
            {
              'url': 'https://rr1.example.com/m4a_128',
              'mimeType': 'audio/mp4',
              'bitrateKbps': 128,
              'approxBytes': 2400000,
              'isM4a': true,
            },
            {
              'url': 'https://rr1.example.com/webm_48',
              'mimeType': 'audio/webm',
              'bitrateKbps': 48,
              'approxBytes': 900000,
              'isM4a': false,
            },
            {
              'url': 'https://rr1.example.com/webm_96',
              'mimeType': 'audio/webm',
              'bitrateKbps': 96,
              'approxBytes': 1800000,
              'isM4a': false,
            },
            {
              'url': 'https://rr1.example.com/webm_160',
              'mimeType': 'audio/webm',
              'bitrateKbps': 160,
              'approxBytes': 3000000,
              'isM4a': false,
            },
          ],
          'videoStreams': [
            {
              'url': 'https://rr1.example.com/v720_low',
              'mimeType': 'video/mp4',
              'heightP': 720,
              'bitrateKbps': 800,
              'isVideoOnly': false,
            },
            {
              'url': 'https://rr1.example.com/v720_high',
              'mimeType': 'video/mp4',
              'heightP': 720,
              'bitrateKbps': 1400,
              'isVideoOnly': false,
            },
          ],
        });

        expect(resolved.audioStreams, hasLength(5));
        expect(
          resolved.audioStreams.map(
            (s) => '${s.isM4a ? 'm4a' : 'webm'}:${s.bitrateKbps}',
          ),
          ['m4a:128', 'm4a:64', 'webm:160', 'webm:96', 'webm:48'],
        );
        expect(resolved.videoStreams, hasLength(1));
        expect(
          resolved.videoStreams.single.url,
          'https://rr1.example.com/v720_high',
        );

        final options = SourceResolver.buildYouTubeFormatOptions(
          resolved,
          canExtractM4a: true,
        );
        final displayedAudio = options
            .where((o) => o.mediaKind == MediaTrackKind.audio)
            .map((o) => '${o.id.name}:${o.bitrateBps! ~/ 1000}')
            .toList();
        expect(displayedAudio, ['m4a:128', 'm4a:64', 'webm:160']);
        expect(options, hasLength(4));
        expect(
          options.where((o) => o.mediaKind == MediaTrackKind.audio),
          hasLength(3),
        );
        expect(
          options.where((o) => o.mediaKind != MediaTrackKind.audio),
          hasLength(1),
        );
      },
    );

    test('audio short list keeps best M4A, a lower M4A and best Opus', () {
      final resolved = YouTubeResolutionResult.fromNativeMap({
        'title': 'Audio Dedup',
        'author': 'Channel',
        'audioStreams': [
          {
            'url': 'https://rr1.example.com/m4a_64',
            'mimeType': 'audio/mp4',
            'bitrateKbps': 64,
            'isM4a': true,
          },
          {
            'url': 'https://rr1.example.com/m4a_128',
            'mimeType': 'audio/mp4',
            'bitrateKbps': 128,
            'isM4a': true,
          },
          {
            'url': 'https://rr1.example.com/opus_48',
            'mimeType': 'audio/webm',
            'bitrateKbps': 48,
            'isM4a': false,
          },
          {
            'url': 'https://rr1.example.com/opus_160',
            'mimeType': 'audio/webm',
            'bitrateKbps': 160,
            'isM4a': false,
          },
        ],
        'videoStreams': [
          {
            'url': 'https://rr1.example.com/v360.mp4',
            'mimeType': 'video/mp4',
            'heightP': 360,
            'isVideoOnly': false,
          },
        ],
      });
      final options = SourceResolver.buildYouTubeFormatOptions(
        resolved,
        canExtractM4a: true,
      );
      final audio = options
          .where((o) => o.mediaKind == MediaTrackKind.audio)
          .toList();
      expect(audio.map((o) => o.downloadUrl), [
        'https://rr1.example.com/m4a_128',
        'https://rr1.example.com/m4a_64',
        'https://rr1.example.com/opus_160',
      ]);
    });

    test('prefers the muxed progressive row for one resolution', () {
      final resolved = YouTubeResolutionResult.fromNativeMap({
        'title': 'Video Dedup',
        'author': 'Channel',
        'audioStreams': [
          {
            'url': 'https://rr1.example.com/a128.m4a',
            'mimeType': 'audio/mp4',
            'bitrateKbps': 128,
            'isM4a': true,
          },
        ],
        'videoStreams': [
          {
            'url': 'https://rr1.example.com/v360_muxed.mp4',
            'mimeType': 'video/mp4',
            'heightP': 360,
            'bitrateKbps': 500,
            'approxBytes': 5000,
            'isVideoOnly': false,
          },
          {
            'url': 'https://rr1.example.com/v360_dash.mp4',
            'mimeType': 'video/mp4',
            'heightP': 360,
            'bitrateKbps': 900,
            'approxBytes': 9000,
            'isVideoOnly': true,
          },
        ],
      });
      final options = SourceResolver.buildYouTubeFormatOptions(
        resolved,
        canExtractM4a: true,
      );
      final video = options
          .where((o) => o.mediaKind == MediaTrackKind.audioAndVideo)
          .toList();
      expect(video, hasLength(1));
      expect(
        video.single.downloadUrl,
        'https://rr1.example.com/v360_muxed.mp4',
      );
      expect(video.single.needsMux, isFalse);
      expect(video.single.isSupported, isTrue);
      expect(video.single.muxAudioUrl, isNull);
    });

    test(
      'duplicate MP4 resolution keeps the muxed row when no AAC audio exists',
      () {
        final resolved = YouTubeResolutionResult.fromNativeMap({
          'title': 'Video Dedup No AAC',
          'author': 'Channel',
          'audioStreams': [
            {
              'url': 'https://rr1.example.com/opus_160',
              'mimeType': 'audio/webm',
              'bitrateKbps': 160,
              'isM4a': false,
            },
          ],
          'videoStreams': [
            {
              'url': 'https://rr1.example.com/v360_muxed.mp4',
              'mimeType': 'video/mp4',
              'heightP': 360,
              'bitrateKbps': 500,
              'approxBytes': 5000,
              'isVideoOnly': false,
            },
            {
              'url': 'https://rr1.example.com/v360_dash.mp4',
              'mimeType': 'video/mp4',
              'heightP': 360,
              'bitrateKbps': 900,
              'approxBytes': 9000,
              'isVideoOnly': true,
            },
          ],
        });
        final options = SourceResolver.buildYouTubeFormatOptions(
          resolved,
          canExtractM4a: true,
        );
        final video = options
            .where((o) => o.mediaKind == MediaTrackKind.audioAndVideo)
            .toList();
        expect(video, hasLength(1));
        expect(
          video.single.downloadUrl,
          'https://rr1.example.com/v360_muxed.mp4',
        );
        expect(video.single.needsMux, isFalse);
        expect(video.single.isSupported, isTrue);
      },
    );

    test(
      'CompositeYouTubeStreamResolver never touches Piped when native succeeds',
      () async {
        final primary = _FakeYouTubeStreamResolver();
        final fallback = _FakeYouTubeStreamResolver();
        final composite = CompositeYouTubeStreamResolver(
          primary: primary,
          fallback: fallback,
        );

        final result = await composite.resolve(
          videoId: 'dQw4w9WgXcQ',
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        );
        expect(result.resolverBackend, 'newpipe');
        expect(primary.calls, 1);
        expect(fallback.calls, 0);
      },
    );

    test(
      'native resolver caches a successful resolution per videoId',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        YouTubeNativeResolver.clearCache();
        const channel = MethodChannel('com.example.melo/youtube_resolver');
        var calls = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls++;
              final args = (call.arguments as Map).cast<Object?, Object?>();
              expect(args['videoId'], 'dQw4w9WgXcQ');
              expect(args.containsKey('backend'), isTrue);
              return {
                'title': 'Cached title',
                'author': 'Channel',
                'resolverBackend': 'newpipe',
                'audioStreams': [
                  {
                    'url': 'https://rr1.example.com/a.m4a',
                    'mimeType': 'audio/mp4',
                    'isM4a': true,
                  },
                ],
                'videoStreams': [
                  {
                    'url': 'https://rr1.example.com/v720.mp4',
                    'mimeType': 'video/mp4',
                    'heightP': 720,
                  },
                ],
              };
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          YouTubeNativeResolver.clearCache();
        });

        const resolver = YouTubeNativeResolver();
        final first = await resolver.resolve(
          videoId: 'dQw4w9WgXcQ',
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        );
        final second = await resolver.resolve(
          videoId: 'dQw4w9WgXcQ',
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        );

        expect(calls, 1);
        expect(first.title, 'Cached title');
        expect(second.videoStreams, hasLength(1));
      },
    );

    test('computeByteChunks splits 2,400,000 bytes into 4 exact 600,000-byte ranges', () {
      final chunks = RealMediaImporter.computeByteChunks(2400000);
      expect(chunks, const [
        ByteChunkRange(index: 0, start: 0, endExclusive: 600000),
        ByteChunkRange(index: 1, start: 600000, endExclusive: 1200000),
        ByteChunkRange(index: 2, start: 1200000, endExclusive: 1800000),
        ByteChunkRange(index: 3, start: 1800000, endExclusive: 2400000),
      ]);
    });

    test('propagates stream headers, downloads in parallel chunks, aggregates progress, and retries failed chunk', () async {
      const totalBytes = 2400000;
      final fullPayload = Uint8List.fromList(
        List<int>.generate(totalBytes, (i) => i & 0xFF),
      );
      final capturedUserAgents = <String?>[];
      final capturedReferers = <String?>[];
      final capturedRanges = <String?>[];
      var chunk0Attempts = 0;

      final client = _StubHttpClient((req) async {
        capturedUserAgents.add(req.headers['User-Agent']);
        capturedReferers.add(req.headers['Referer']);
        if (req.method == 'HEAD') {
          return _streamResponse(
            statusCode: 200,
            headers: {
              'content-type': 'audio/mp4',
              'content-length': '$totalBytes',
              'accept-ranges': 'bytes',
            },
          );
        }
        final range = req.headers['Range'];
        capturedRanges.add(range);
        final match = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range ?? '');
        if (match == null) {
          return _streamResponse(statusCode: 400);
        }
        final start = int.parse(match.group(1)!);
        final end = int.parse(match.group(2)!);
        if (start == 0 && chunk0Attempts++ == 0) {
          return _streamResponse(statusCode: 503);
        }
        final slice = fullPayload.sublist(start, end + 1);
        return _streamResponse(
          statusCode: 206,
          headers: {
            'content-type': 'audio/mp4',
            'content-range': 'bytes $start-$end/$totalBytes',
            'content-length': '${slice.length}',
          },
          chunks: [
            slice.sublist(0, slice.length ~/ 2),
            slice.sublist(slice.length ~/ 2),
          ],
        );
      });

      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        chunkRetryDelays: const [Duration(milliseconds: 5)],
      );

      const streamHeaders = {
        'User-Agent':
            'com.google.android.youtube/19.29.37 (Linux; U; Android 14)',
        'Referer': 'https://www.youtube.com/',
      };
      const format = MediaFormatOption(
        id: MediaFormatId.m4a,
        label: 'M4A (AAC)',
        extension: 'm4a',
        mediaKind: MediaTrackKind.audio,
        estimatedBytes: totalBytes,
        downloadUrl: 'https://rr1.example.com/parallel.m4a',
        mimeType: 'audio/mp4',
        headers: streamHeaders,
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.directMediaUrl,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'Parallel Audio',
        author: 'Channel',
        contentLength: totalBytes,
        supportsRange: true,
        isDownloadable: true,
        formatOptions: [format],
      );

      final progressEvents = <DownloadProgress>[];
      final res = await importer.importMedia(
        source: source,
        format: format,
        jobId: 'job-parallel',
        onProgress: progressEvents.add,
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
      );

      // Every request (HEAD + Range GETs + chunk 0 retry) forwarded exact headers.
      expect(
        capturedUserAgents.every((ua) => ua == streamHeaders['User-Agent']),
        isTrue,
      );
      expect(
        capturedReferers.every((ref) => ref == streamHeaders['Referer']),
        isTrue,
      );
      expect(chunk0Attempts, 2);
      expect(
        capturedRanges,
        containsAll([
          'bytes=0-599999',
          'bytes=600000-1199999',
          'bytes=1200000-1799999',
          'bytes=1800000-2399999',
        ]),
      );
      expect(progressEvents.last.bytesReceived, totalBytes);
      expect(progressEvents.last.totalBytes, totalBytes);
      expect(File(res.filePath).readAsBytesSync(), fullPayload);
    });

    test('parallel chunk retry resumes from written offset and keeps progress monotonic', () async {
      const totalBytes = 1200000;
      final fullPayload = Uint8List.fromList(
        List<int>.generate(totalBytes, (i) => (i * 7) & 0xFF),
      );
      final chunk0Ranges = <String>[];
      var chunk0Attempts = 0;

      final client = _StubHttpClient((req) async {
        if (req.method == 'HEAD') {
          return _streamResponse(
            statusCode: 200,
            headers: {
              'content-type': 'video/mp4',
              'content-length': '$totalBytes',
              'accept-ranges': 'bytes',
            },
          );
        }
        final range = req.headers['Range'] ?? '';
        final match = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range);
        if (match == null) return _streamResponse(statusCode: 400);
        final start = int.parse(match.group(1)!);
        final end = int.parse(match.group(2)!);
        if (end < 300000) {
          chunk0Ranges.add(range);
          chunk0Attempts++;
          if (chunk0Attempts == 1) {
            final partial = fullPayload.sublist(start, start + 150000);
            return _streamResponse(
              statusCode: 206,
              headers: {
                'content-type': 'video/mp4',
                'content-range': 'bytes $start-$end/$totalBytes',
                'content-length': '${end - start + 1}',
              },
              chunks: [partial],
            );
          }
        }
        final slice = fullPayload.sublist(start, end + 1);
        return _streamResponse(
          statusCode: 206,
          headers: {
            'content-type': 'video/mp4',
            'content-range': 'bytes $start-$end/$totalBytes',
            'content-length': '${slice.length}',
          },
          chunks: [slice],
        );
      });

      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        chunkRetryDelays: const [Duration(milliseconds: 5)],
      );

      const format = MediaFormatOption(
        id: MediaFormatId.mp4,
        label: 'MP4',
        extension: 'mp4',
        mediaKind: MediaTrackKind.video,
        estimatedBytes: totalBytes,
        downloadUrl: 'https://cdn.example.com/big-video.mp4',
        mimeType: 'video/mp4',
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.directMediaUrl,
        rawInput: 'https://cdn.example.com/big-video.mp4',
        normalizedUrl: 'https://cdn.example.com/big-video.mp4',
        title: 'Resumed Video',
        author: 'CDN',
        contentLength: totalBytes,
        supportsRange: true,
        isDownloadable: true,
        formatOptions: [format],
      );

      final progressEvents = <DownloadProgress>[];
      final res = await importer.importMedia(
        source: source,
        format: format,
        jobId: 'job-chunk-resume',
        onProgress: progressEvents.add,
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
      );

      expect(chunk0Ranges, ['bytes=0-299999', 'bytes=150000-299999']);
      for (var i = 1; i < progressEvents.length; i++) {
        expect(
          progressEvents[i].bytesReceived,
          greaterThanOrEqualTo(progressEvents[i - 1].bytesReceived),
        );
      }
      expect(progressEvents.last.bytesReceived, totalBytes);
      expect(File(res.filePath).readAsBytesSync(), fullPayload);
    });

    test('computeParallelPlan scales chunks and workers for large videos', () {
      final small = RealMediaImporter.computeParallelPlan(1200000);
      expect(small.chunks.length, 4);
      expect(small.workers, 4);

      final medium = RealMediaImporter.computeParallelPlan(20 * 1024 * 1024);
      expect(medium.chunks.length, 10);
      expect(medium.workers, 8);

      final huge = RealMediaImporter.computeParallelPlan(1159263031);
      expect(huge.chunks.length, 512);
      expect(huge.workers, 16);
      expect(huge.chunks.first.start, 0);
      expect(huge.chunks.last.endExclusive, 1159263031);
    });

    test('concurrent parallel downloads share global permit cap and both succeed', () async {
      const totalBytes = 40 * 1024 * 1024;
      const samplePayload = [1, 2, 3, 4];
      var activeRangeRequests = 0;
      var peakRangeRequests = 0;

      final client = _StubHttpClient((req) async {
        if (req.method == 'HEAD') {
          return _streamResponse(
            statusCode: 200,
            headers: {
              'content-type': 'video/mp4',
              'content-length': '$totalBytes',
              'accept-ranges': 'bytes',
            },
          );
        }
        activeRangeRequests++;
        if (activeRangeRequests > peakRangeRequests) {
          peakRangeRequests = activeRangeRequests;
        }
        final match = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(
          req.headers['Range'] ?? '',
        );
        final start = int.parse(match!.group(1)!);
        final end = int.parse(match.group(2)!);
        final len = end - start + 1;
        await Future<void>.delayed(const Duration(milliseconds: 2));
        activeRangeRequests--;
        final body = Uint8List(len);
        for (var i = 0; i < len && i < samplePayload.length; i++) {
          body[i] = samplePayload[i];
        }
        return _streamResponse(
          statusCode: 206,
          headers: {
            'content-type': 'video/mp4',
            'content-range': 'bytes $start-$end/$totalBytes',
            'content-length': '$len',
          },
          chunks: [body],
        );
      });

      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
      );

      ResolvedMediaSource makeSource(String id) => ResolvedMediaSource(
        type: MediaSourceType.directMediaUrl,
        rawInput: 'https://cdn.example.com/$id.mp4',
        normalizedUrl: 'https://cdn.example.com/$id.mp4',
        title: 'Concurrent $id',
        author: 'CDN',
        contentLength: totalBytes,
        supportsRange: true,
        isDownloadable: true,
        formatOptions: [
          MediaFormatOption(
            id: MediaFormatId.mp4,
            label: 'MP4',
            extension: 'mp4',
            mediaKind: MediaTrackKind.video,
            estimatedBytes: totalBytes,
            downloadUrl: 'https://cdn.example.com/$id.mp4',
            mimeType: 'video/mp4',
          ),
        ],
      );

      final s1 = makeSource('v1');
      final s2 = makeSource('v2');
      final results = await Future.wait([
        importer.importMedia(
          source: s1,
          format: s1.formatOptions.first,
          jobId: 'job-concurrent-1',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        ),
        importer.importMedia(
          source: s2,
          format: s2.formatOptions.first,
          jobId: 'job-concurrent-2',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        ),
      ]);

      expect(results, hasLength(2));
      expect(results[0].fileSizeBytes, totalBytes);
      expect(results[1].fileSizeBytes, totalBytes);
      expect(
        peakRangeRequests,
        lessThanOrEqualTo(RealMediaImporter.maxGlobalParallelConnections),
      );
    });

    test('falls back to single-stream GET with stream headers when Accept-Ranges is absent', () async {
      const totalBytes = 300000; // >= 256 KB
      final payload = Uint8List.fromList(List<int>.filled(totalBytes, 42));
      final methods = <String>[];
      final capturedUa = <String?>[];

      final client = _StubHttpClient((req) async {
        methods.add(req.method);
        capturedUa.add(req.headers['User-Agent']);
        if (req.method == 'HEAD') {
          return _streamResponse(
            statusCode: 200,
            headers: {
              'content-type': 'audio/mp4',
              'content-length': '$totalBytes',
              // Deliberately no Accept-Ranges header.
            },
          );
        }
        expect(req.headers['Range'], 'bytes=0-299999');
        return _streamResponse(
          statusCode: 200,
          headers: {
            'content-type': 'audio/mp4',
            'content-length': '$totalBytes',
          },
          chunks: [payload],
        );
      });

      final importer = RealMediaImporter(httpClient: client, storage: storage);
      const format = MediaFormatOption(
        id: MediaFormatId.m4a,
        label: 'M4A (AAC)',
        extension: 'm4a',
        mediaKind: MediaTrackKind.audio,
        estimatedBytes: totalBytes,
        downloadUrl: 'https://rr1.example.com/no_range.m4a',
        mimeType: 'audio/mp4',
        headers: {'User-Agent': 'CustomSingleStreamUA/1.0'},
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.directMediaUrl,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'No Range Audio',
        supportsRange: true,
        isDownloadable: true,
        formatOptions: [format],
      );

      final res = await importer.importMedia(
        source: source,
        format: format,
        jobId: 'job-single-fallback',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
      );

      expect(methods, ['HEAD', 'GET']);
      expect(capturedUa, [
        'CustomSingleStreamUA/1.0',
        'CustomSingleStreamUA/1.0',
      ]);
      expect(File(res.filePath).readAsBytesSync(), payload);
    });
  });

  group('Round 8A — Full format list & DASH mux pipeline', () {
    test('buildYouTubeFormatOptions lists all bitrates/resolutions with needsMux flags', () {
      const resolved = YouTubeResolutionResult(
        title: 'DASH Song',
        author: 'Channel',
        durationMs: 200000,
        audioStreams: [
          YouTubeAudioStreamOption(
            url: 'https://rr1.example.com/a_m4a_64.m4a',
            mimeType: 'audio/mp4',
            bitrateKbps: 64,
            approxBytes: 1000,
            isM4a: true,
            label: 'M4A • 64 kbps',
          ),
          YouTubeAudioStreamOption(
            url: 'https://rr1.example.com/a_m4a_128.m4a',
            mimeType: 'audio/mp4',
            bitrateKbps: 128,
            approxBytes: 2000,
            isM4a: true,
            label: 'M4A • 128 kbps',
          ),
          YouTubeAudioStreamOption(
            url: 'https://rr1.example.com/a_webm_160.webm',
            mimeType: 'audio/webm',
            bitrateKbps: 160,
            approxBytes: 3000,
            isM4a: false,
            label: 'WebM • 160 kbps',
          ),
          YouTubeAudioStreamOption(
            url: 'https://rr1.example.com/a_webm_48.webm',
            mimeType: 'audio/webm',
            bitrateKbps: 48,
            approxBytes: 900,
            isM4a: false,
            label: 'WebM • 48 kbps',
          ),
        ],
        videoStreams: [
          YouTubeVideoStreamOption(
            url: 'https://rr1.example.com/v360.mp4',
            mimeType: 'video/mp4',
            heightP: 360,
            bitrateKbps: 500,
            approxBytes: 5000,
            isVideoOnly: false,
            label: 'MP4 • 360p',
          ),
          YouTubeVideoStreamOption(
            url: 'https://rr1.example.com/v720.mp4',
            mimeType: 'video/mp4',
            heightP: 720,
            bitrateKbps: 1500,
            approxBytes: 10000,
            isVideoOnly: true,
            label: 'MP4 • 720p',
          ),
          YouTubeVideoStreamOption(
            url: 'https://rr1.example.com/v1080.webm',
            mimeType: 'video/webm',
            heightP: 1080,
            bitrateKbps: 2500,
            approxBytes: 20000,
            isVideoOnly: true,
            label: 'WebM • 1080p',
          ),
          YouTubeVideoStreamOption(
            url: 'https://rr1.example.com/v1080_muxed.mp4',
            mimeType: 'video/mp4',
            heightP: 1080,
            bitrateKbps: 3000,
            approxBytes: 30000,
            isVideoOnly: false,
            label: 'MP4 • 1080p',
          ),
        ],
      );

      final options = SourceResolver.buildYouTubeFormatOptions(
        resolved,
        canExtractM4a: true,
      );

      final audio = options
          .where((o) => o.mediaKind == MediaTrackKind.audio)
          .toList();
      expect(audio, hasLength(3));
      expect(audio.map((o) => '${o.id.name}:${o.bitrateBps! ~/ 1000}'), [
        'm4a:128',
        'm4a:64',
        'webm:160',
      ]);
      expect(audio.every((o) => !o.needsMux && o.isSupported), isTrue);

      final video = options
          .where((o) => o.mediaKind == MediaTrackKind.audioAndVideo)
          .toList();
      expect(video, hasLength(3));
      expect(video.map((o) => '${o.label}:${o.needsMux}'), [
        'MP4 (1080p):false',
        'MP4 (720p):true',
        'MP4 (360p):false',
      ]);

      final muxed1080 = video[0];
      expect(muxed1080.isSupported, isTrue);
      expect(muxed1080.estimatedBytes, 30000);
      expect(muxed1080.unsupportedForMux, isFalse);
      expect(muxed1080.muxAudioUrl, isNull);

      final mp4720Only = video[1];
      expect(mp4720Only.id, MediaFormatId.mp4);
      expect(mp4720Only.isSupported, isTrue);
      expect(mp4720Only.unsupportedForMux, isFalse);
      expect(mp4720Only.downloadUrl, 'https://rr1.example.com/v720.mp4');
      expect(mp4720Only.muxAudioUrl, 'https://rr1.example.com/a_m4a_128.m4a');
      expect(mp4720Only.muxAudioEstimatedBytes, 2000);
      expect(mp4720Only.estimatedBytes, 12000);

      final muxed360 = video[2];
      expect(muxed360.needsMux, isFalse);
      expect(muxed360.unsupportedForMux, isFalse);
      expect(muxed360.muxAudioUrl, isNull);
      expect(muxed360.estimatedBytes, 5000);
    });

    test('DASH video-only downloads video + best AAC audio, muxes, verifies and cleans temps', () async {
      final requested = <String>[];
      final client = _StubHttpClient((req) async {
        requested.add(req.url.toString());
        final isVideo = req.url.path.contains('v1080');
        return _streamResponse(
          statusCode: 200,
          headers: {
            'content-type': isVideo ? 'video/mp4' : 'audio/mp4',
            'content-length': isVideo ? '13' : '10',
          },
          chunks: [utf8.encode(isVideo ? 'VIDEO_ONLY_13' : 'AUDIO_ONLY')],
        );
      });
      final muxer = _FakeDashMuxer();
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        muxer: muxer,
        postIssuanceDelay: Duration.zero,
      );

      const format = MediaFormatOption(
        id: MediaFormatId.mp4,
        label: 'MP4 (1080p)',
        extension: 'mp4',
        mediaKind: MediaTrackKind.audioAndVideo,
        qualityLabel: '1080p',
        estimatedBytes: 300,
        needsMux: true,
        downloadUrl: 'https://rr1.example.com/v1080.mp4',
        mimeType: 'video/mp4',
        headers: {'User-Agent': 'MuxUA/1.0'},
        muxAudioUrl: 'https://rr1.example.com/a128.m4a',
        muxAudioHeaders: {'User-Agent': 'AudioUA/2.0'},
        muxAudioEstimatedBytes: 100,
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'DASH Song',
        author: 'DASH Channel',
        isDownloadable: true,
        formatOptions: [format],
      );

      final stages = <ImporterStage>[];
      final progress = <DownloadProgress>[];
      final result = await importer.importMedia(
        source: source,
        format: format,
        jobId: 'job-mux',
        onProgress: progress.add,
        onStageChanged: stages.add,
        isCancelled: () => false,
        saveToShared: true,
      );

      expect(requested, [
        'https://rr1.example.com/v1080.mp4',
        'https://rr1.example.com/a128.m4a',
      ]);
      expect(muxer.calls, 1);
      expect(muxer.videoContents, 'VIDEO_ONLY_13');
      expect(muxer.audioContents, 'AUDIO_ONLY');
      expect(stages, [
        ImporterStage.downloading,
        ImporterStage.muxing,
        ImporterStage.saving,
      ]);
      expect(result.extension, 'mp4');
      expect(result.fileSizeBytes, utf8.encode('FAKE_MUXED_MP4_BYTES').length);
      expect(result.mediaStoreUri, 'content://media/external/audio/media/999');
      expect(File(result.filePath).readAsStringSync(), 'FAKE_MUXED_MP4_BYTES');
      expect(progress.last.totalBytes, 300);
      expect(progress.last.bytesReceived, 200 + 10);

      final leftovers = tempDir
          .listSync()
          .map((e) => e.path)
          .where((p) => !p.contains('DASH Song'))
          .toList();
      expect(leftovers, isEmpty);
    });

    test(
      'mux failure surfaces the Kotlin Arabic message and removes temp files',
      () async {
        final client = _StubHttpClient((req) async {
          final isVideo = req.url.path.contains('v1080');
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': isVideo ? 'video/mp4' : 'audio/mp4'},
            chunks: [utf8.encode(isVideo ? 'VIDEO_ONLY' : 'AUDIO_ONLY')],
          );
        });
        final muxer = _FakeDashMuxer()
          ..error = ImportException(
            ImportFailure(
              code: ImportErrorCode.conversionFailed,
              stage: 'converting',
              userMessage: 'صيغة الفيديو هذه غير مدعومة للدمج على هذا الجهاز',
              debugMessage: 'Native muxDashMp4 failed: unsupported_codec',
              originalExceptionType: 'PlatformException',
              isRetryable: false,
            ),
          );
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          muxer: muxer,
          postIssuanceDelay: Duration.zero,
        );

        const format = MediaFormatOption(
          id: MediaFormatId.mp4,
          label: 'MP4 (1080p)',
          extension: 'mp4',
          mediaKind: MediaTrackKind.audioAndVideo,
          qualityLabel: '1080p',
          needsMux: true,
          downloadUrl: 'https://rr1.example.com/v1080.mp4',
          mimeType: 'video/mp4',
          muxAudioUrl: 'https://rr1.example.com/a128.m4a',
          muxAudioEstimatedBytes: 100,
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://youtu.be/dQw4w9WgXcQ',
          normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          videoId: 'dQw4w9WgXcQ',
          title: 'DASH Failure',
          isDownloadable: true,
          formatOptions: [format],
        );

        final stages = <ImporterStage>[];
        await expectLater(
          () => importer.importMedia(
            source: source,
            format: format,
            jobId: 'job-mux-fail',
            onProgress: (_) {},
            onStageChanged: stages.add,
            isCancelled: () => false,
            saveToShared: false,
          ),
          throwsA(
            isA<ImportException>().having(
              (e) => e.failure.userMessage,
              'userMessage',
              'صيغة الفيديو هذه غير مدعومة للدمج على هذا الجهاز',
            ),
          ),
        );
        expect(stages, [ImporterStage.downloading, ImporterStage.muxing]);
        expect(tempDir.listSync(), isEmpty);
      },
    );

    test(
      'cancel during mux aborts and deletes downloaded and partial muxed files',
      () async {
        final client = _StubHttpClient((req) async {
          final isVideo = req.url.path.contains('v1080');
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': isVideo ? 'video/mp4' : 'audio/mp4'},
            chunks: [utf8.encode(isVideo ? 'VIDEO_ONLY' : 'AUDIO_ONLY')],
          );
        });
        var cancelled = false;
        final muxer = _FakeDashMuxer()
          ..onMux = () async {
            cancelled = true;
          };
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          muxer: muxer,
          postIssuanceDelay: Duration.zero,
        );

        const format = MediaFormatOption(
          id: MediaFormatId.mp4,
          label: 'MP4 (1080p)',
          extension: 'mp4',
          mediaKind: MediaTrackKind.audioAndVideo,
          qualityLabel: '1080p',
          needsMux: true,
          downloadUrl: 'https://rr1.example.com/v1080.mp4',
          mimeType: 'video/mp4',
          muxAudioUrl: 'https://rr1.example.com/a128.m4a',
          muxAudioEstimatedBytes: 100,
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://youtu.be/dQw4w9WgXcQ',
          normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          videoId: 'dQw4w9WgXcQ',
          title: 'DASH Cancel',
          isDownloadable: true,
          formatOptions: [format],
        );

        await expectLater(
          () => importer.importMedia(
            source: source,
            format: format,
            jobId: 'job-mux-cancel',
            onProgress: (_) {},
            onStageChanged: (_) {},
            isCancelled: () => cancelled,
            saveToShared: false,
          ),
          throwsA(isA<DownloadCancelledException>()),
        );
        expect(muxer.calls, 1);
        expect(tempDir.listSync(), isEmpty);
      },
    );

    test('keeps all bitrates and 6 distinct video rows with correct needsMux flags', () {
      final resolved = YouTubeResolutionResult.fromNativeMap({
        'title': 'Round 8A-fix Fixture',
        'author': 'Channel',
        'durationMs': 200000,
        'audioStreams': [
          {
            'url': 'https://rr1.example.com/a_m4a_128.m4a',
            'mimeType': 'audio/mp4',
            'bitrateKbps': 128,
            'approxBytes': 3200000,
            'isM4a': true,
          },
          {
            'url': 'https://rr1.example.com/a_m4a_64.m4a',
            'mimeType': 'audio/mp4',
            'bitrateKbps': 64,
            'approxBytes': 1600000,
            'isM4a': true,
          },
          {
            'url': 'https://rr1.example.com/a_webm_160.webm',
            'mimeType': 'audio/webm',
            'bitrateKbps': 160,
            'approxBytes': 4000000,
            'isM4a': false,
          },
          {
            'url': 'https://rr1.example.com/a_webm_96.webm',
            'mimeType': 'audio/webm',
            'bitrateKbps': 96,
            'approxBytes': 2400000,
            'isM4a': false,
          },
          {
            'url': 'https://rr1.example.com/a_webm_48.webm',
            'mimeType': 'audio/webm',
            'bitrateKbps': 48,
            'approxBytes': 1200000,
            'isM4a': false,
          },
        ],
        'videoStreams': [
          {
            'url': 'https://rr1.example.com/v1440_only.mp4',
            'mimeType': 'video/mp4',
            'heightP': 1440,
            'bitrateKbps': 4000,
            'approxBytes': 40000,
            'isVideoOnly': true,
          },
          {
            'url': 'https://rr1.example.com/v1080_muxed.mp4',
            'mimeType': 'video/mp4',
            'heightP': 1080,
            'bitrateKbps': 3000,
            'approxBytes': 30000,
            'isVideoOnly': false,
          },
          {
            'url': 'https://rr1.example.com/v1080_only.mp4',
            'mimeType': 'video/mp4',
            'heightP': 1080,
            'bitrateKbps': 2500,
            'approxBytes': 25000,
            'isVideoOnly': true,
          },
          {
            'url': 'https://rr1.example.com/v720_muxed.mp4',
            'mimeType': 'video/mp4',
            'heightP': 720,
            'bitrateKbps': 1800,
            'approxBytes': 18000,
            'isVideoOnly': false,
          },
          {
            'url': 'https://rr1.example.com/v720_only.mp4',
            'mimeType': 'video/mp4',
            'heightP': 720,
            'bitrateKbps': 1500,
            'approxBytes': 15000,
            'isVideoOnly': true,
          },
          {
            'url': 'https://rr1.example.com/v480_only.mp4',
            'mimeType': 'video/mp4',
            'heightP': 480,
            'bitrateKbps': 900,
            'approxBytes': 9000,
            'isVideoOnly': true,
          },
        ],
      });

      expect(resolved.audioStreams, hasLength(5));
      expect(resolved.videoStreams, hasLength(6));
      final muxed = resolved.videoStreams.where((v) => !v.isVideoOnly);
      final videoOnly = resolved.videoStreams.where((v) => v.isVideoOnly);
      expect(muxed.length, 2);
      expect(videoOnly.length, 4);

      final options = SourceResolver.buildYouTubeFormatOptions(
        resolved,
        canExtractM4a: true,
      );
      final audio = options
          .where((o) => o.mediaKind == MediaTrackKind.audio)
          .toList();
      final video = options
          .where((o) => o.mediaKind == MediaTrackKind.audioAndVideo)
          .toList();
      expect(audio, hasLength(3));
      expect(video, hasLength(4));
      expect(
        video.map((v) => '${v.qualityLabel}:${v.needsMux}:${v.isSupported}'),
        [
          '1440p:true:true',
          '1080p:false:true',
          '720p:false:true',
          '480p:true:true',
        ],
      );
      for (final option in video.where((v) => v.needsMux)) {
        expect(option.muxAudioUrl, 'https://rr1.example.com/a_m4a_128.m4a');
        expect(option.extension, 'mp4');
      }
      for (final option in video.where((v) => !v.needsMux)) {
        expect(option.muxAudioUrl, isNull);
      }
    });

    test(
      'video-only option invokes native mux channel and saves the muxed MP4',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        const channel = MethodChannel('com.example.melo/media_tools');
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              if (call.method == 'muxDashMp4') {
                final args = (call.arguments as Map).cast<String, dynamic>();
                await File(args['outputPath'] as String)
                    .writeAsBytes(utf8.encode('FAKE_MUXED_MP4_BYTES'));
                return {'success': true};
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final client = _StubHttpClient((req) async {
          final isVideo = req.url.path.contains('v1080');
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': isVideo ? 'video/mp4' : 'audio/mp4'},
            chunks: [utf8.encode(isVideo ? 'VIDEO_ONLY' : 'AUDIO_ONLY')],
          );
        });
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          muxer: AndroidDashMuxer(channel: channel, isAndroid: () => true),
          postIssuanceDelay: Duration.zero,
        );

        const format = MediaFormatOption(
          id: MediaFormatId.mp4,
          label: 'MP4 (1080p)',
          extension: 'mp4',
          mediaKind: MediaTrackKind.audioAndVideo,
          qualityLabel: '1080p',
          needsMux: true,
          downloadUrl: 'https://rr1.example.com/v1080.mp4',
          mimeType: 'video/mp4',
          muxAudioUrl: 'https://rr1.example.com/a128.m4a',
          muxAudioEstimatedBytes: 100,
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://youtu.be/dQw4w9WgXcQ',
          normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          videoId: 'dQw4w9WgXcQ',
          title: 'DASH Channel Test',
          isDownloadable: true,
          formatOptions: [format],
        );

        final stages = <ImporterStage>[];
        final result = await importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-mux-channel',
          onProgress: (_) {},
          onStageChanged: stages.add,
          isCancelled: () => false,
          saveToShared: false,
        );
        expect(stages, [
          ImporterStage.downloading,
          ImporterStage.muxing,
          ImporterStage.saving,
        ]);
        final muxCall = calls.singleWhere((c) => c.method == 'muxDashMp4');
        final args = (muxCall.arguments as Map).cast<String, dynamic>();
        expect(args['videoPath'], endsWith('.mp4'));
        expect(args['audioPath'], endsWith('.m4a'));
        expect(args['outputPath'], endsWith('.mp4'));
        expect(
          File(result.filePath).readAsStringSync(),
          'FAKE_MUXED_MP4_BYTES',
        );
      },
    );

    test(
      'YouTube DASH uses yt-dlp merged download if device muxing fails',
      () async {
        final client = _StubHttpClient((req) async {
          final isVideo = req.url.path.contains('v1080');
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': isVideo ? 'video/mp4' : 'audio/mp4'},
            chunks: [utf8.encode(isVideo ? 'VIDEO_ONLY' : 'AUDIO_ONLY')],
          );
        });
        final muxer = _FakeDashMuxer()..error = StateError('bad fragment');
        final mergedFallback = _FakeMergedYouTubeVideoDownloader();
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          muxer: muxer,
          mergedYouTubeDownloader: mergedFallback,
          postIssuanceDelay: Duration.zero,
        );
        const format = MediaFormatOption(
          id: MediaFormatId.mp4,
          label: 'MP4 (1080p)',
          extension: 'mp4',
          mediaKind: MediaTrackKind.audioAndVideo,
          qualityLabel: '1080p',
          needsMux: true,
          downloadUrl: 'https://rr1.example.com/v1080.mp4',
          mimeType: 'video/mp4',
          muxAudioUrl: 'https://rr1.example.com/a128.m4a',
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://youtu.be/dQw4w9WgXcQ',
          normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          videoId: 'dQw4w9WgXcQ',
          title: 'DASH fallback test',
          isDownloadable: true,
          formatOptions: [format],
        );

        final result = await importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-ytdlp-merge-fallback',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        );

        expect(mergedFallback.calls, 1);
        expect(mergedFallback.maxHeight, 1080);
        expect(mergedFallback.url, source.normalizedUrl);
        expect(result.extension, 'mp4');
        expect(
          File(result.filePath).readAsStringSync(),
          'YT_DLP_MERGED_MP4_BYTES',
        );
      },
    );

    test(
      'YouTube DASH yt-dlp fallback canonicalizes a googlevideo normalizedUrl',
      () async {
        final client = _StubHttpClient((req) async {
          final isVideo = req.url.path.contains('v1080');
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': isVideo ? 'video/mp4' : 'audio/mp4'},
            chunks: [utf8.encode(isVideo ? 'VIDEO_ONLY' : 'AUDIO_ONLY')],
          );
        });
        final muxer = _FakeDashMuxer()..error = StateError('bad fragment');
        final mergedFallback = _FakeMergedYouTubeVideoDownloader();
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          muxer: muxer,
          mergedYouTubeDownloader: mergedFallback,
          postIssuanceDelay: Duration.zero,
        );
        const format = MediaFormatOption(
          id: MediaFormatId.mp4,
          label: 'MP4 (1080p)',
          extension: 'mp4',
          mediaKind: MediaTrackKind.audioAndVideo,
          qualityLabel: '1080p',
          needsMux: true,
          downloadUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=vsecret',
          mimeType: 'video/mp4',
          muxAudioUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=asecret',
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://www.youtube.com/shorts/dQw4w9WgXcQ',
          normalizedUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=vsecret',
          videoId: 'dQw4w9WgXcQ',
          title: 'DASH fallback canonical URL test',
          isDownloadable: true,
          formatOptions: [format],
        );

        final result = await importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-ytdlp-dash-canonical',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        );

        expect(mergedFallback.calls, 1);
        expect(
          mergedFallback.url,
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        );
        expect(result.extension, 'mp4');
        final report = ImportLogger.buildRedactedReport();
        expect(report, contains('youtube_ytdlp_merge_fallback'));
        expect(report, contains('kind=youtubePage host=www.youtube.com'));
        expect(report, isNot(contains('vsecret')));
        expect(report, isNot(contains('asecret')));
      },
    );

    test('YouTube DASH yt-dlp fallback guard blocks stream URLs without a video id', () async {
      final client = _StubHttpClient((req) async {
        final isVideo = req.url.path.contains('v1080');
        return _streamResponse(
          statusCode: 200,
          headers: {'content-type': isVideo ? 'video/mp4' : 'audio/mp4'},
          chunks: [utf8.encode(isVideo ? 'VIDEO_ONLY' : 'AUDIO_ONLY')],
        );
      });
      final muxer = _FakeDashMuxer()..error = StateError('bad fragment');
      final mergedFallback = _FakeMergedYouTubeVideoDownloader();
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        muxer: muxer,
        mergedYouTubeDownloader: mergedFallback,
        postIssuanceDelay: Duration.zero,
      );
      const format = MediaFormatOption(
        id: MediaFormatId.mp4,
        label: 'MP4 (1080p)',
        extension: 'mp4',
        mediaKind: MediaTrackKind.audioAndVideo,
        qualityLabel: '1080p',
        needsMux: true,
        downloadUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=vsecret',
        mimeType: 'video/mp4',
        muxAudioUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=asecret',
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=vsecret',
        normalizedUrl: 'https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=vsecret',
        title: 'DASH fallback guard test',
        isDownloadable: true,
        formatOptions: [format],
      );

      await expectLater(
        importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-ytdlp-dash-guard',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        ),
        throwsA(isA<ImportException>()),
      );

      expect(mergedFallback.calls, 0);
      final report = ImportLogger.buildRedactedReport();
      expect(report, contains('youtube_ytdlp_url_guard_blocked'));
      expect(report, contains('fallback=none ytdlpStarted=false'));
    });
  });

  group('Round 8A-fix-2 — Codec-aware video-only options', () {
    test('mixed native codec fixture maps isMuxable flags and groups video options', () {
      final resolved = YouTubeResolutionResult.fromNativeMap(
        _mixedCodecNativeMap(),
      );
      expect(resolved.videoStreams, hasLength(8));
      final byUrl = {
        for (final video in resolved.videoStreams) video.url: video,
      };
      expect(
        byUrl['https://rr1.example.com/v720_muxed.mp4']!.isMuxable,
        isTrue,
      );
      expect(byUrl['https://rr1.example.com/v1440_hev.mp4']!.isMuxable, isTrue);
      expect(byUrl['https://rr1.example.com/v1080_avc.mp4']!.isMuxable, isTrue);
      expect(byUrl['https://rr1.example.com/v720_avc.mp4']!.isMuxable, isTrue);
      expect(byUrl['https://rr1.example.com/v480_hvc.mp4']!.isMuxable, isTrue);
      for (final url in [
        'https://rr1.example.com/v1440_av1.webm',
        'https://rr1.example.com/v1080_vp9.webm',
        'https://rr1.example.com/v720_vp9.webm',
      ]) {
        final stream = byUrl[url]!;
        expect(stream.codecs, isNotEmpty);
        expect(stream.isMuxable, isFalse);
        expect(stream.unsupportedForMux, isTrue);
      }

      final sections = SourceResolver.buildYouTubeFormatSections(
        resolved,
        canExtractM4a: true,
      );
      final options = sections.recommended;
      final more = sections.more;
      final audio = options
          .where((o) => o.mediaKind == MediaTrackKind.audio)
          .toList();
      expect(audio.map((o) => '${o.id.name}:${o.bitrateBps! ~/ 1000}'), [
        'm4a:128',
        'm4a:64',
        'webm:160',
      ]);

      final video = options
          .where((o) => o.mediaKind == MediaTrackKind.audioAndVideo)
          .toList();
      expect(video, hasLength(4));
      expect(
        video.map(
          (o) =>
              '${o.label}:${o.needsMux}:${o.unsupportedForMux}:${o.isSupported}',
        ),
        [
          'MP4 (1440p):true:false:true',
          'MP4 (1080p):true:false:true',
          'MP4 (720p):false:false:true',
          'MP4 (480p):true:false:true',
        ],
      );

      for (final option in video.where(
        (o) => o.needsMux && !o.unsupportedForMux,
      )) {
        expect(option.isSupported, isTrue);
        expect(option.extension, 'mp4');
        expect(option.muxAudioUrl, 'https://rr1.example.com/a_m4a_128.m4a');
      }
      for (final option in more.where((o) => o.unsupportedForMux)) {
        expect(option.isSupported, isFalse);
        expect(option.needsMux, isTrue);
        expect(option.muxAudioUrl, isNull);
        expect(
          option.unavailableReason,
          'صيغة الفيديو هذه غير مدعومة للدمج على هذا الجهاز',
        );
      }

      expect(more.any((o) => o.label == 'WebM (720p)'), isTrue);
      expect(more.any((o) => o.label == 'WebM (1080p)'), isTrue);
      expect(more.any((o) => o.label == 'WebM (1440p)'), isTrue);
    });

    test('derives isMuxable from codecs when the native flag is absent', () {
      final resolved = YouTubeResolutionResult.fromNativeMap({
        'videoStreams': [
          {
            'url': 'https://rr1.example.com/avc.mp4',
            'mimeType': 'video/mp4',
            'heightP': 1080,
            'isVideoOnly': true,
            'codecs': 'avc1.640028',
          },
          {
            'url': 'https://rr1.example.com/hev.mp4',
            'mimeType': 'video/mp4',
            'heightP': 720,
            'isVideoOnly': true,
            'codecs': 'hev1.1.6.L93.B0',
          },
          {
            'url': 'https://rr1.example.com/hvc.mp4',
            'mimeType': 'video/mp4',
            'heightP': 480,
            'isVideoOnly': true,
            'codecs': 'hvc1.1.6.L93.B0',
          },
          {
            'url': 'https://rr1.example.com/vp9.webm',
            'mimeType': 'video/webm',
            'heightP': 1080,
            'isVideoOnly': true,
            'codecs': 'vp9',
          },
          {
            'url': 'https://rr1.example.com/av1.webm',
            'mimeType': 'video/webm',
            'heightP': 720,
            'isVideoOnly': true,
            'codecs': 'av01.0.04M.08',
          },
          {
            'url': 'https://rr1.example.com/vp9_in_mp4.mp4',
            'mimeType': 'video/mp4',
            'heightP': 360,
            'isVideoOnly': true,
            'codecs': 'vp9',
          },
        ],
      });
      final byUrl = {
        for (final video in resolved.videoStreams) video.url: video,
      };
      expect(byUrl['https://rr1.example.com/avc.mp4']!.isMuxable, isTrue);
      expect(byUrl['https://rr1.example.com/hev.mp4']!.isMuxable, isTrue);
      expect(byUrl['https://rr1.example.com/hvc.mp4']!.isMuxable, isTrue);
      for (final url in [
        'https://rr1.example.com/vp9.webm',
        'https://rr1.example.com/av1.webm',
        'https://rr1.example.com/vp9_in_mp4.mp4',
      ]) {
        expect(byUrl[url]!.isMuxable, isFalse);
        expect(byUrl[url]!.unsupportedForMux, isTrue);
      }
    });

    test(
      'mux pipeline downloads highest AAC M4A and never WebM Opus',
      () async {
        final resolved = YouTubeResolutionResult.fromNativeMap(
          _mixedCodecNativeMap(),
        );
        final options = SourceResolver.buildYouTubeFormatOptions(
          resolved,
          canExtractM4a: true,
        );
        final format = options.singleWhere(
          (o) =>
              o.mediaKind == MediaTrackKind.audioAndVideo &&
              o.qualityLabel == '1080p' &&
              o.needsMux &&
              !o.unsupportedForMux,
        );
        expect(format.muxAudioUrl, 'https://rr1.example.com/a_m4a_128.m4a');
        expect(format.muxAudioEstimatedBytes, 2000);

        final requested = <String>[];
        final client = _StubHttpClient((req) async {
          requested.add(req.url.toString());
          final isVideo = req.url.path.contains('v1080_avc');
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': isVideo ? 'video/mp4' : 'audio/mp4'},
            chunks: [utf8.encode(isVideo ? 'VIDEO_ONLY_12' : 'AUDIO_ONLY')],
          );
        });
        final muxer = _FakeDashMuxer();
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          muxer: muxer,
          postIssuanceDelay: Duration.zero,
        );
        final source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: 'https://youtu.be/dQw4w9WgXcQ',
          normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          videoId: 'dQw4w9WgXcQ',
          title: 'Codec DASH',
          isDownloadable: true,
          formatOptions: options,
        );

        final result = await importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-codec-mux',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        );

        expect(requested, [
          'https://rr1.example.com/v1080_avc.mp4',
          'https://rr1.example.com/a_m4a_128.m4a',
        ]);
        expect(
          requested.any((url) => url.contains('webm') || url.contains('opus')),
          isFalse,
        );
        expect(muxer.calls, 1);
        expect(muxer.videoContents, 'VIDEO_ONLY_12');
        expect(muxer.audioContents, 'AUDIO_ONLY');
        expect(result.extension, 'mp4');
        expect(
          File(result.filePath).readAsStringSync(),
          'FAKE_MUXED_MP4_BYTES',
        );
      },
    );
  });

  group('Round 9 Phase 2 — FFmpeg primary DASH muxer', () {
    test('builds exact stream-copy FFmpeg arguments', () async {
      final executor = _FakeFFmpegExecutor();
      final muxer = FFmpegDashMuxer(executor: executor);
      await muxer.muxToMp4(
        videoPath: '/tmp/dl_job.v.mp4',
        audioPath: '/tmp/dl_job.a.m4a',
        outputPath: '/tmp/dl_job_muxed.mp4',
        jobId: 'job-args',
        expectedDuration: const Duration(seconds: 10),
      );

      expect(executor.commands, [
        [
          '-y',
          '-i',
          '/tmp/dl_job.v.mp4',
          '-i',
          '/tmp/dl_job.a.m4a',
          '-c',
          'copy',
          '-map',
          '0:v:0',
          '-map',
          '1:a:0',
          '-shortest',
          '-movflags',
          '+faststart',
          '/tmp/dl_job_muxed.mp4',
        ],
      ]);
    });

    test(
      'command-level fixtures cover H.264 MP4+M4A and VP9 WebM+M4A to MP4',
      () async {
        final executor = _FakeFFmpegExecutor();
        final muxer = FFmpegDashMuxer(executor: executor);
        const fixtures = [
          (
            name: 'h264-mp4-m4a',
            video: '/tmp/dl_h264.v.mp4',
            audio: '/tmp/dl_h264.a.m4a',
            output: '/tmp/dl_h264_muxed.mp4',
          ),
          (
            name: 'vp9-webm-m4a',
            video: '/tmp/dl_vp9.v.webm',
            audio: '/tmp/dl_vp9.a.m4a',
            output: '/tmp/dl_vp9_muxed.mp4',
          ),
        ];
        for (final fixture in fixtures) {
          await muxer.muxToMp4(
            videoPath: fixture.video,
            audioPath: fixture.audio,
            outputPath: fixture.output,
            jobId: 'job-${fixture.name}',
            expectedDuration: const Duration(seconds: 10),
          );
        }

        expect(executor.commands, hasLength(2));
        for (var i = 0; i < fixtures.length; i++) {
          final fixture = fixtures[i];
          expect(fixture.output, endsWith('.mp4'));
          expect(executor.commands[i], [
            '-y',
            '-i',
            fixture.video,
            '-i',
            fixture.audio,
            '-c',
            'copy',
            '-map',
            '0:v:0',
            '-map',
            '1:a:0',
            '-shortest',
            '-movflags',
            '+faststart',
            fixture.output,
          ]);
        }
      },
    );

    test(
      'reports determinate 0-100% progress from FFmpeg statistics',
      () async {
        final executor = _FakeFFmpegExecutor();
        final muxer = FFmpegDashMuxer(executor: executor);
        final progress = <double>[];
        executor.handler = (arguments, onProgress, onStarted) async {
          onStarted(_FakeFFmpegExecution(() async {}));
          onProgress(0);
          onProgress(2500);
          onProgress(2500);
          onProgress(5000);
          onProgress(13000);
          onProgress(7500);
          return 0;
        };

        await muxer.muxToMp4(
          videoPath: '/tmp/dl_progress.v.mp4',
          audioPath: '/tmp/dl_progress.a.m4a',
          outputPath: '/tmp/dl_progress_muxed.mp4',
          jobId: 'job-progress',
          expectedDuration: const Duration(seconds: 10),
          onProgress: progress.add,
        );

        expect(progress, [0.0, 0.25, 0.5, 1.0]);
      },
    );

    test(
      'emits 100% on success when statistics never reach duration',
      () async {
        final executor = _FakeFFmpegExecutor();
        final muxer = FFmpegDashMuxer(executor: executor);
        final progress = <double>[];
        executor.handler = (arguments, onProgress, onStarted) async {
          onStarted(_FakeFFmpegExecution(() async {}));
          onProgress(3000);
          return 0;
        };

        await muxer.muxToMp4(
          videoPath: '/tmp/dl_progress2.v.mp4',
          audioPath: '/tmp/dl_progress2.a.m4a',
          outputPath: '/tmp/dl_progress2_muxed.mp4',
          jobId: 'job-progress2',
          expectedDuration: const Duration(seconds: 10),
          onProgress: progress.add,
        );

        expect(progress, [0.0, 0.3, 1.0]);
      },
    );

    test('cancel during mux cancels FFmpeg session, skips fallback and throws cancelled', () async {
      final executor = _FakeFFmpegExecutor();
      final fallback = _FakeDashMuxer();
      final muxer = FFmpegDashMuxer(executor: executor, fallback: fallback);
      final started = Completer<void>();
      final done = Completer<int>();
      var cancelCalled = false;
      executor.handler = (arguments, onProgress, onStarted) async {
        onStarted(
          _FakeFFmpegExecution(() async {
            cancelCalled = true;
            if (!done.isCompleted) {
              done.complete(FFmpegDashMuxer.cancelReturnCode);
            }
          }),
        );
        onProgress(1000);
        started.complete();
        return done.future;
      };
      final progress = <double>[];
      final future = muxer.muxToMp4(
        videoPath: '/tmp/dl_cancel.v.mp4',
        audioPath: '/tmp/dl_cancel.a.m4a',
        outputPath: '/tmp/dl_cancel_muxed.mp4',
        jobId: 'job-mux-cancel',
        expectedDuration: const Duration(seconds: 10),
        onProgress: progress.add,
      );
      final expectation = expectLater(
        future,
        throwsA(isA<DownloadCancelledException>()),
      );

      await started.future;
      await muxer.cancelMux('job-mux-cancel');
      await expectation;

      expect(cancelCalled, isTrue);
      expect(fallback.calls, 0);
      expect(progress, [0.0, 0.1]);
    });

    test(
      'cancel before the FFmpeg session starts cancels it once started',
      () async {
        final executor = _FakeFFmpegExecutor();
        final muxer = FFmpegDashMuxer(executor: executor);
        final started = Completer<void>();
        final released = Completer<void>();
        final done = Completer<int>();
        var cancelCalled = false;
        executor.handler = (arguments, onProgress, onStarted) async {
          started.complete();
          await released.future;
          onStarted(
            _FakeFFmpegExecution(() async {
              cancelCalled = true;
              if (!done.isCompleted) {
                done.complete(FFmpegDashMuxer.cancelReturnCode);
              }
            }),
          );
          return done.future;
        };
        final future = muxer.muxToMp4(
          videoPath: '/tmp/dl_cancel_early.v.mp4',
          audioPath: '/tmp/dl_cancel_early.a.m4a',
          outputPath: '/tmp/dl_cancel_early_muxed.mp4',
          jobId: 'job-mux-cancel-early',
          expectedDuration: const Duration(seconds: 10),
        );
        final expectation = expectLater(
          future,
          throwsA(isA<DownloadCancelledException>()),
        );

        await started.future;
        await muxer.cancelMux('job-mux-cancel-early');
        released.complete();
        await expectation;

        expect(cancelCalled, isTrue);
      },
    );

    test('non-zero FFmpeg exit deletes partial output and falls back to MediaMuxer', () async {
      final dir = await Directory.systemTemp.createTemp(
        'melo_ffmpeg_fallback_',
      );
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final separator = Platform.pathSeparator;
      final video = File('${dir.path}${separator}dl_job.v.mp4');
      final audio = File('${dir.path}${separator}dl_job.a.m4a');
      final output = File('${dir.path}${separator}dl_job_muxed.mp4');
      await video.writeAsString('VIDEO_ONLY');
      await audio.writeAsString('AUDIO_ONLY');

      final executor = _FakeFFmpegExecutor();
      executor.handler = (arguments, onProgress, onStarted) async {
        onStarted(_FakeFFmpegExecution(() async {}));
        await File(arguments.last).writeAsString('PARTIAL_FFMPEG_OUTPUT');
        return 1;
      };
      final fallback = _FakeDashMuxer();
      final muxer = FFmpegDashMuxer(executor: executor, fallback: fallback);
      final progress = <double>[];

      await muxer.muxToMp4(
        videoPath: video.path,
        audioPath: audio.path,
        outputPath: output.path,
        jobId: 'job-fallback',
        expectedDuration: const Duration(seconds: 10),
        onProgress: progress.add,
        isCancelled: () => false,
      );

      expect(executor.commands, hasLength(1));
      expect(fallback.calls, 1);
      expect(fallback.lastJobId, 'job-fallback');
      expect(fallback.lastExpectedDuration, const Duration(seconds: 10));
      expect(fallback.lastIsCancelled, isNotNull);
      expect(output.readAsStringSync(), 'FAKE_MUXED_MP4_BYTES');
    });

    test('FFmpeg cancel return code never falls back to MediaMuxer', () async {
      final executor = _FakeFFmpegExecutor();
      executor.handler = (arguments, onProgress, onStarted) async {
        onStarted(_FakeFFmpegExecution(() async {}));
        return FFmpegDashMuxer.cancelReturnCode;
      };
      final fallback = _FakeDashMuxer();
      final muxer = FFmpegDashMuxer(executor: executor, fallback: fallback);

      await expectLater(
        muxer.muxToMp4(
          videoPath: '/tmp/dl_255.v.mp4',
          audioPath: '/tmp/dl_255.a.m4a',
          outputPath: '/tmp/dl_255_muxed.mp4',
          jobId: 'job-255',
          expectedDuration: const Duration(seconds: 10),
        ),
        throwsA(isA<DownloadCancelledException>()),
      );
      expect(fallback.calls, 0);
    });

    test('RealMediaImporter with FFmpegDashMuxer reports mux progress and cleans temps on cancel', () async {
      final client = _StubHttpClient((req) async {
        final isVideo = req.url.path.contains('v1080');
        return _streamResponse(
          statusCode: 200,
          headers: {'content-type': isVideo ? 'video/mp4' : 'audio/mp4'},
          chunks: [utf8.encode(isVideo ? 'VIDEO_ONLY_13' : 'AUDIO_ONLY')],
        );
      });
      final executor = _FakeFFmpegExecutor();
      final started = Completer<void>();
      final done = Completer<int>();
      var cancelCalled = false;
      executor.handler = (arguments, onProgress, onStarted) async {
        onStarted(
          _FakeFFmpegExecution(() async {
            cancelCalled = true;
            if (!done.isCompleted) {
              done.complete(FFmpegDashMuxer.cancelReturnCode);
            }
          }),
        );
        onProgress(2500);
        started.complete();
        return done.future;
      };
      final fallback = _FakeDashMuxer();
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        muxer: FFmpegDashMuxer(executor: executor, fallback: fallback),
        postIssuanceDelay: Duration.zero,
      );
      const format = MediaFormatOption(
        id: MediaFormatId.mp4,
        label: 'MP4 (1080p)',
        extension: 'mp4',
        mediaKind: MediaTrackKind.audioAndVideo,
        qualityLabel: '1080p',
        estimatedBytes: 300,
        needsMux: true,
        downloadUrl: 'https://rr1.example.com/v1080.mp4',
        mimeType: 'video/mp4',
        muxAudioUrl: 'https://rr1.example.com/a128.m4a',
        muxAudioEstimatedBytes: 100,
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'FFmpeg DASH Cancel',
        isDownloadable: true,
        duration: Duration(seconds: 10),
        formatOptions: [format],
      );
      final stages = <ImporterStage>[];
      final muxProgress = <double>[];
      final future = importer.importMedia(
        source: source,
        format: format,
        jobId: 'job-ffmpeg-cancel',
        onProgress: (_) {},
        onStageChanged: stages.add,
        isCancelled: () => false,
        saveToShared: false,
        onMuxProgress: muxProgress.add,
      );
      final expectation = expectLater(
        future,
        throwsA(isA<DownloadCancelledException>()),
      );

      await started.future;
      await importer.cancelMux('job-ffmpeg-cancel');
      await expectation;

      final separator = Platform.pathSeparator;
      expect(stages, [ImporterStage.downloading, ImporterStage.muxing]);
      expect(muxProgress, [0.0, 0.25]);
      expect(cancelCalled, isTrue);
      expect(fallback.calls, 0);
      expect(executor.commands.single, [
        '-y',
        '-i',
        '${tempDir.path}${separator}dl_job-ffmpeg-cancel.v.mp4',
        '-i',
        '${tempDir.path}${separator}dl_job-ffmpeg-cancel.a.m4a',
        '-c',
        'copy',
        '-map',
        '0:v:0',
        '-map',
        '1:a:0',
        '-shortest',
        '-movflags',
        '+faststart',
        '${tempDir.path}${separator}dl_job-ffmpeg-cancel_muxed.mp4',
      ]);
      expect(tempDir.listSync(), isEmpty);
    });
  });

  group('Round 9 Phase 2.5 — fast save & non-blocking indexing', () {
    test('moveOrCopyFile prefers atomic rename on same volume and skips copy', () async {
      final src = File('${tempDir.path}${Platform.pathSeparator}src.bin');
      final dst = File(
        '${tempDir.path}${Platform.pathSeparator}nested${Platform.pathSeparator}dst.bin',
      );
      final bytes = List<int>.generate(128, (i) => i % 251);
      await src.writeAsBytes(bytes);
      var renameCalls = 0;
      var copyCalls = 0;
      final progress = <double>[];
      final result = await moveOrCopyFile(
        source: src,
        target: dst,
        onSaveProgress: progress.add,
        renameFile: (source, newPath) async {
          renameCalls++;
          return source.rename(newPath);
        },
        copyFile: (source, target, totalBytes, onProgress) async {
          copyCalls++;
        },
      );
      expect(result.method, FileMoveMethod.rename);
      expect(renameCalls, 1);
      expect(copyCalls, 0);
      expect(progress, isEmpty);
      expect(await src.exists(), isFalse);
      expect(dst.readAsBytesSync(), bytes);
    });

    test('moveOrCopyFile falls back to 1 MB buffered copy with progress and removes source', () async {
      expect(mediaCopyBufferBytes, 1024 * 1024);
      final src = File('${tempDir.path}${Platform.pathSeparator}src_large.bin');
      final dst = File(
        '${tempDir.path}${Platform.pathSeparator}copy${Platform.pathSeparator}dst_large.bin',
      );
      final bytes = List<int>.generate(
        mediaCopyBufferBytes * 2 + 12345,
        (i) => i % 251,
      );
      await src.writeAsBytes(bytes);
      final progress = <double>[];
      final result = await moveOrCopyFile(
        source: src,
        target: dst,
        onSaveProgress: progress.add,
        renameFile: (source, newPath) async {
          throw FileSystemException('Cross-device link', source.path);
        },
      );
      expect(result.method, FileMoveMethod.copy);
      expect(await src.exists(), isFalse);
      expect(await dst.length(), bytes.length);
      expect(await dst.readAsBytes(), bytes);
      expect(progress.length, greaterThanOrEqualTo(2));
      expect(progress.last, 1.0);
      expect(progress.every((p) => p >= 0.0 && p <= 1.0), isTrue);
    });

    test('volume heuristic distinguishes different Windows drives', () async {
      if (Platform.isWindows) {
        expect(
          pathsLikelyOnSameVolume(r'C:\melo\a.m4a', r'D:\melo\b.m4a'),
          isFalse,
        );
        expect(
          pathsLikelyOnSameVolume(r'C:\melo\a.m4a', r'C:\melo\b.m4a'),
          isTrue,
        );
      } else {
        expect(
          pathsLikelyOnSameVolume('/data/a.m4a', '/storage/emulated/b.m4a'),
          isTrue,
        );
      }
    });

    test(
      'slow storage emits saving sub-stage progress and completes import',
      () async {
        storage
          ..saveProgressSteps = [0.1, 0.45, 0.8, 1.0]
          ..saveStepDelay = const Duration(milliseconds: 5);
        final payload = utf8.encode('SLOW_STORAGE_AUDIO');
        final client = _StubHttpClient(
          (req) async => _streamResponse(
            statusCode: 200,
            headers: {'content-type': 'audio/mpeg'},
            chunks: [payload],
          ),
        );
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.directMediaUrl,
          rawInput: 'https://cdn.example.com/slow.mp3',
          normalizedUrl: 'https://cdn.example.com/slow.mp3',
          title: 'Slow Save Song',
          mimeType: 'audio/mpeg',
          originalExtension: 'mp3',
          contentLength: 18,
          isDownloadable: true,
          formatOptions: [
            MediaFormatOption(
              id: MediaFormatId.mp3,
              label: 'MP3',
              extension: 'mp3',
              mediaKind: MediaTrackKind.audio,
            ),
          ],
        );

        final stages = <ImporterStage>[];
        final saveProgress = <double>[];
        final result = await importer.importMedia(
          source: source,
          format: source.formatOptions.first,
          jobId: 'job-slow-save',
          onProgress: (_) {},
          onStageChanged: stages.add,
          isCancelled: () => false,
          saveToShared: true,
          onSaveProgress: saveProgress.add,
        );

        expect(stages, [ImporterStage.downloading, ImporterStage.saving]);
        expect(saveProgress, [0.1, 0.45, 0.8, 1.0]);
        expect(storage.saveCompletedCalls, 1);
        expect(result.storageLocation, ImportStorageLocation.shared);
        expect(
          result.mediaStoreUri,
          'content://media/external/audio/media/999',
        );
        expect(File(result.filePath).readAsBytesSync(), payload);
        final leftovers = tempDir
            .listSync()
            .map((e) => e.path)
            .where((p) => p.contains('dl_') || p.contains('tmp_'))
            .toList();
        expect(leftovers, isEmpty);
      },
    );
  });

  group('Round 10 — bounded DASH 403 and speed-drop telemetry', () {
    test('DownloadSpeedDropDetector requires a recent fast rate followed by sustained slow rate', () {
      final detector = DownloadSpeedDropDetector();
      expect(
        detector.addSample(elapsed: Duration.zero, bytesReceived: 0),
        isFalse,
      );
      // 1s at 400 KiB/s: prior fast rate.
      expect(
        detector.addSample(
          elapsed: const Duration(seconds: 1),
          bytesReceived: 400 * 1024,
        ),
        isFalse,
      );
      // 50 KiB/s slow samples started at t=1.0s.
      expect(
        detector.addSample(
          elapsed: const Duration(milliseconds: 1500),
          bytesReceived: 425 * 1024,
        ),
        isFalse,
      );
      expect(
        detector.addSample(
          elapsed: const Duration(milliseconds: 2500),
          bytesReceived: 475 * 1024,
        ),
        isFalse,
      );
      expect(
        detector.addSample(
          elapsed: const Duration(seconds: 3),
          bytesReceived: 500 * 1024,
        ),
        isTrue,
      );
      expect(detector.emitted, isTrue);
      expect(detector.lastFastBps, 400 * 1024);
      expect(detector.lastSlowBps, closeTo(50 * 1024, 1024));
      expect(detector.slowDuration, const Duration(seconds: 2));

      // At most one emission per stream, even if slow continues.
      expect(
        detector.addSample(
          elapsed: const Duration(seconds: 4),
          bytesReceived: 550 * 1024,
        ),
        isFalse,
      );
    });

    test('DownloadSpeedDropDetector ignores stale fast history and handles threshold boundaries', () {
      final stale = DownloadSpeedDropDetector();
      stale.addSample(elapsed: Duration.zero, bytesReceived: 0);
      stale.addSample(
        elapsed: const Duration(seconds: 1),
        bytesReceived: 400 * 1024,
      );
      stale.addSample(
        elapsed: const Duration(seconds: 17),
        bytesReceived: 400 * 1024 + 16 * 1024,
      );
      stale.addSample(
        elapsed: const Duration(seconds: 19),
        bytesReceived: 400 * 1024 + 18 * 1024,
      );
      expect(stale.emitted, isFalse);

      // Exactly 300 KiB/s counts as fast, but exactly 100 KiB/s is not slow.
      final boundary = DownloadSpeedDropDetector();
      boundary.addSample(elapsed: Duration.zero, bytesReceived: 0);
      boundary.addSample(
        elapsed: const Duration(seconds: 1),
        bytesReceived: 300 * 1024,
      );
      boundary.addSample(
        elapsed: const Duration(milliseconds: 1500),
        bytesReceived: 350 * 1024,
      );
      boundary.addSample(
        elapsed: const Duration(seconds: 2),
        bytesReceived: 400 * 1024,
      );
      expect(boundary.emitted, isFalse);

      // A restarted stream (negative byte delta) clears prior rate history.
      final restarted = DownloadSpeedDropDetector();
      restarted.addSample(elapsed: Duration.zero, bytesReceived: 0);
      restarted.addSample(
        elapsed: const Duration(seconds: 1),
        bytesReceived: 400 * 1024,
      );
      restarted.addSample(
        elapsed: const Duration(milliseconds: 1500),
        bytesReceived: 425 * 1024,
      );
      restarted.addSample(
        elapsed: const Duration(milliseconds: 1600),
        bytesReceived: 4096,
      );
      restarted.addSample(
        elapsed: const Duration(seconds: 2),
        bytesReceived: 12 * 1024,
      );
      restarted.addSample(
        elapsed: const Duration(seconds: 4),
        bytesReceived: 14 * 1024,
      );
      expect(restarted.emitted, isFalse);
    });

    test('DownloadSpeedDropDetector resetForRetry clears rate history but keeps at-most-once emission', () {
      final detector = DownloadSpeedDropDetector();
      detector.addSample(elapsed: Duration.zero, bytesReceived: 0);
      detector.addSample(
        elapsed: const Duration(seconds: 1),
        bytesReceived: 400 * 1024,
      );
      detector.addSample(
        elapsed: const Duration(milliseconds: 1500),
        bytesReceived: 425 * 1024,
      );
      detector.resetForRetry();

      // Without a new fast sample after reset, sustained slow must not emit.
      detector.addSample(
        elapsed: const Duration(seconds: 2),
        bytesReceived: 1024 * 1024,
      );
      detector.addSample(
        elapsed: const Duration(milliseconds: 2400),
        bytesReceived: 1030 * 1024,
      );
      detector.addSample(
        elapsed: const Duration(milliseconds: 4400),
        bytesReceived: 1050 * 1024,
      );
      expect(detector.emitted, isFalse);

      // A fresh fast-then-slow sequence after reset emits once.
      detector.addSample(
        elapsed: const Duration(seconds: 5),
        bytesReceived: 1050 * 1024 + 400 * 1024,
      );
      detector.addSample(
        elapsed: const Duration(milliseconds: 5500),
        bytesReceived: 1050 * 1024 + 425 * 1024,
      );
      expect(
        detector.addSample(
          elapsed: const Duration(milliseconds: 7500),
          bytesReceived: 1050 * 1024 + 475 * 1024,
        ),
        isTrue,
      );
      detector.resetForRetry();
      detector.addSample(elapsed: const Duration(seconds: 8), bytesReceived: 0);
      detector.addSample(
        elapsed: const Duration(seconds: 9),
        bytesReceived: 400 * 1024,
      );
      detector.addSample(
        elapsed: const Duration(seconds: 10),
        bytesReceived: 410 * 1024,
      );
      detector.addSample(
        elapsed: const Duration(seconds: 12),
        bytesReceived: 420 * 1024,
      );
      expect(detector.emitted, isTrue);
      expect(
        detector.addSample(
          elapsed: const Duration(seconds: 13),
          bytesReceived: 430 * 1024,
        ),
        isFalse,
      );
    });

    test('DASH video-only 403 is bounded to one refresh, uses the video message, and cleans temps', () async {
      final requested = <String>[];
      final client = _StubHttpClient((req) async {
        requested.add(req.url.toString());
        return _streamResponse(statusCode: 403);
      });
      final muxer = _FakeDashMuxer();
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        muxer: muxer,
        postIssuanceDelay: Duration.zero,
        forbiddenRetryDelay: const Duration(milliseconds: 1),
      );
      const initialFormat = MediaFormatOption(
        id: MediaFormatId.mp4,
        label: 'MP4 (1080p)',
        extension: 'mp4',
        mediaKind: MediaTrackKind.video,
        qualityLabel: '1080p',
        estimatedBytes: 300,
        needsMux: true,
        downloadUrl: 'https://old.example.com/video.mp4?sig=OLDSIGSECRET',
        mimeType: 'video/mp4',
        headers: {'User-Agent': 'TestUA/1.0'},
        muxAudioUrl: 'https://audio.example.com/audio.m4a?sig=AUDIOSIGSECRET',
        muxAudioEstimatedBytes: 100,
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'DASH Forbidden Video',
        isDownloadable: true,
        duration: Duration(seconds: 10),
        formatOptions: [initialFormat],
      );
      var refreshes = 0;

      await expectLater(
        () => importer.importMedia(
          source: source,
          format: initialFormat,
          jobId: 'job-dash-403',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
          refreshFormat: (current) async {
            refreshes++;
            return const MediaFormatOption(
              id: MediaFormatId.mp4,
              label: 'MP4 (1080p)',
              extension: 'mp4',
              mediaKind: MediaTrackKind.video,
              qualityLabel: '1080p',
              estimatedBytes: 300,
              needsMux: true,
              downloadUrl:
                  'https://fresh.example.com/video.mp4?token=TOPSECRET',
              mimeType: 'video/mp4',
              headers: {'User-Agent': 'TestUA/1.0'},
              muxAudioUrl:
                  'https://fresh.example.com/audio.m4a?token=AUDIOTOKEN',
              muxAudioEstimatedBytes: 100,
            );
          },
        ),
        throwsA(
          isA<ImportException>()
              .having(
                (e) => e.failure.userMessage,
                'userMessage',
                videoSourceForbiddenMessage,
              )
              .having((e) => e.failure.httpStatus, 'httpStatus', 403)
              .having(
                (e) => e.failure.code,
                'code',
                ImportErrorCode.remoteHttpError,
              ),
        ),
      );

      expect(refreshes, 1);
      expect(requested, [
        'https://old.example.com/video.mp4?sig=OLDSIGSECRET',
        'https://fresh.example.com/video.mp4?token=TOPSECRET',
      ]);
      expect(requested.where((u) => u.contains('audio.example.com')), isEmpty);
      expect(muxer.calls, 0);
      expect(tempDir.listSync(), isEmpty);

      final report = ImportLogger.buildRedactedReport();
      expect(report, contains('http_403_wait_and_refresh'));
      expect(report, contains('http_403_persistent'));
      expect(report, contains('streamType=video-only'));
      expect(report, isNot(contains('OLDSIGSECRET')));
      expect(report, isNot(contains('TOPSECRET')));
      expect(report, isNot(contains('AUDIOTOKEN')));
    });

    test('DASH audio 403 refresh reuses the refreshed muxAudioUrl instead of the video URL', () async {
      final requested = <String>[];
      final videoPayload = utf8.encode('FRESH_VIDEO_BYTES');
      final audioPayload = utf8.encode('FRESH_AUDIO_BYTES');
      final client = _StubHttpClient((req) async {
        final url = req.url.toString();
        requested.add(url);
        if (url.contains('video-old.mp4')) {
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': 'video/mp4'},
            chunks: [videoPayload],
          );
        }
        if (url.contains('audio-old.m4a')) {
          return _streamResponse(statusCode: 403);
        }
        if (url.contains('audio-fresh.m4a')) {
          return _streamResponse(
            statusCode: 200,
            headers: {'content-type': 'audio/mp4'},
            chunks: [audioPayload],
          );
        }
        return _streamResponse(statusCode: 404);
      });
      final muxer = _FakeDashMuxer();
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        muxer: muxer,
        postIssuanceDelay: Duration.zero,
        forbiddenRetryDelay: const Duration(milliseconds: 1),
      );
      const initialFormat = MediaFormatOption(
        id: MediaFormatId.mp4,
        label: 'MP4 (1080p)',
        extension: 'mp4',
        mediaKind: MediaTrackKind.video,
        qualityLabel: '1080p',
        estimatedBytes: 300,
        needsMux: true,
        downloadUrl: 'https://cdn.example.com/video-old.mp4',
        mimeType: 'video/mp4',
        muxAudioUrl: 'https://cdn.example.com/audio-old.m4a',
        muxAudioEstimatedBytes: 100,
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'DASH Audio Refresh',
        isDownloadable: true,
        duration: Duration(seconds: 10),
        formatOptions: [initialFormat],
      );
      var refreshes = 0;

      final result = await importer.importMedia(
        source: source,
        format: initialFormat,
        jobId: 'job-dash-audio-403',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
        refreshFormat: (current) async {
          refreshes++;
          return const MediaFormatOption(
            id: MediaFormatId.mp4,
            label: 'MP4 (1080p)',
            extension: 'mp4',
            mediaKind: MediaTrackKind.video,
            qualityLabel: '1080p',
            estimatedBytes: 300,
            needsMux: true,
            downloadUrl: 'https://cdn.example.com/video-fresh.mp4',
            mimeType: 'video/mp4',
            muxAudioUrl: 'https://cdn.example.com/audio-fresh.m4a',
            muxAudioEstimatedBytes: 100,
          );
        },
      );

      expect(refreshes, 1);
      expect(requested, [
        'https://cdn.example.com/video-old.mp4',
        'https://cdn.example.com/audio-old.m4a',
        'https://cdn.example.com/audio-fresh.m4a',
      ]);
      expect(muxer.calls, 1);
      expect(muxer.videoContents, 'FRESH_VIDEO_BYTES');
      expect(muxer.audioContents, 'FRESH_AUDIO_BYTES');
      expect(File(result.filePath).lengthSync(), greaterThan(0));
    });

    test('HTTP 410 refreshes the signed URL once and succeeds', () async {
      final requested = <String>[];
      final payload = utf8.encode('FRESH_AUDIO');
      final client = _StubHttpClient((req) async {
        final url = req.url.toString();
        requested.add(url);
        if (url.contains('expired')) return _streamResponse(statusCode: 410);
        if (url.contains('fresh')) {
          return _streamResponse(
            statusCode: 200,
            headers: {
              'content-type': 'audio/mp4',
              'content-length': '${payload.length}',
            },
            chunks: [payload],
          );
        }
        return _streamResponse(statusCode: 404);
      });
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        postIssuanceDelay: Duration.zero,
        forbiddenRetryDelay: const Duration(milliseconds: 1),
        retryBaseDelay: const Duration(milliseconds: 1),
      );
      const initialFormat = MediaFormatOption(
        id: MediaFormatId.m4a,
        label: 'M4A (AAC)',
        extension: 'm4a',
        mediaKind: MediaTrackKind.audio,
        downloadUrl: 'https://cdn.example.com/expired.m4a?sig=OLDSIG',
        estimatedBytes: 11,
        mimeType: 'audio/mp4',
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'Expired URL',
        isDownloadable: true,
        formatOptions: [initialFormat],
      );
      var refreshes = 0;

      final result = await importer.importMedia(
        source: source,
        format: initialFormat,
        jobId: 'job-410-refresh',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
        refreshFormat: (current) async {
          refreshes++;
          return const MediaFormatOption(
            id: MediaFormatId.m4a,
            label: 'M4A (AAC)',
            extension: 'm4a',
            mediaKind: MediaTrackKind.audio,
            downloadUrl: 'https://cdn.example.com/fresh.m4a?sig=NEWSIG',
            estimatedBytes: 11,
            mimeType: 'audio/mp4',
          );
        },
      );

      expect(refreshes, 1);
      expect(requested, [
        'https://cdn.example.com/expired.m4a?sig=OLDSIG',
        'https://cdn.example.com/fresh.m4a?sig=NEWSIG',
      ]);
      expect(File(result.filePath).lengthSync(), payload.length);

      final report = ImportLogger.buildRedactedReport();
      expect(report, contains('source_activation_wait'));
      expect(report, isNot(contains('OLDSIG')));
      expect(report, isNot(contains('NEWSIG')));
    });

    test('transient HTTP 503 recovers automatically', () async {
      var attempts = 0;
      final payload = utf8.encode('RECOVERED');
      final client = _StubHttpClient((req) async {
        attempts++;
        if (attempts <= 3) return _streamResponse(statusCode: 503);
        return _streamResponse(
          statusCode: 200,
          headers: {
            'content-type': 'audio/mpeg',
            'content-length': '${payload.length}',
          },
          chunks: [payload],
        );
      });
      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        retryBaseDelay: const Duration(milliseconds: 1),
      );
      const format = MediaFormatOption(
        id: MediaFormatId.mp3,
        label: 'MP3',
        extension: 'mp3',
        mediaKind: MediaTrackKind.audio,
        downloadUrl: 'https://cdn.example.com/transient.mp3',
        estimatedBytes: 9,
        mimeType: 'audio/mpeg',
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.directMediaUrl,
        rawInput: 'https://cdn.example.com/transient.mp3',
        normalizedUrl: 'https://cdn.example.com/transient.mp3',
        title: 'Transient',
        isDownloadable: true,
        formatOptions: [format],
      );

      final result = await importer.importMedia(
        source: source,
        format: format,
        jobId: 'job-transient-503',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
      );

      expect(attempts, 4);
      expect(File(result.filePath).lengthSync(), payload.length);
    });

    test(
      'mismatched Content-Range falls back to a safe single connection',
      () async {
        const totalBytes = 300000;
        final payload = Uint8List.fromList(
          List<int>.generate(totalBytes, (i) => i & 0xFF),
        );
        final requestedRanges = <String?>[];
        final client = _StubHttpClient((req) async {
          if (req.method == 'HEAD') {
            return _streamResponse(
              statusCode: 200,
              headers: {
                'content-type': 'audio/mp4',
                'content-length': '$totalBytes',
                'accept-ranges': 'bytes',
              },
            );
          }
          final range = req.headers['Range'];
          requestedRanges.add(range);
          final match = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range ?? '');
          final start = int.parse(match!.group(1)!);
          final end = int.parse(match.group(2)!);
          final slice = payload.sublist(start, end + 1);
          final isWholeFileRequest = range == 'bytes=0-${totalBytes - 1}';
          return _streamResponse(
            statusCode: 206,
            headers: {
              'content-type': 'audio/mp4',
              // Parallel chunks deliberately report an off-by-one range.
              'content-range': isWholeFileRequest
                  ? 'bytes $start-$end/$totalBytes'
                  : 'bytes ${start + 1}-${end + 1}/$totalBytes',
              'content-length': '${slice.length}',
            },
            chunks: [slice],
          );
        });
        final importer = RealMediaImporter(
          httpClient: client,
          storage: storage,
          chunkRetryDelays: const [],
        );
        const format = MediaFormatOption(
          id: MediaFormatId.m4a,
          label: 'M4A (AAC)',
          extension: 'm4a',
          mediaKind: MediaTrackKind.audio,
          estimatedBytes: totalBytes,
          downloadUrl: 'https://rr1.example.com/range-mismatch.m4a',
          mimeType: 'audio/mp4',
        );
        const source = ResolvedMediaSource(
          type: MediaSourceType.directMediaUrl,
          rawInput: 'https://youtu.be/dQw4w9WgXcQ',
          normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          videoId: 'dQw4w9WgXcQ',
          title: 'Range mismatch',
          contentLength: totalBytes,
          supportsRange: true,
          isDownloadable: true,
          formatOptions: [format],
        );

        final result = await importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-range-mismatch',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        );

        expect(requestedRanges, contains('bytes=0-${totalBytes - 1}'));
        expect(
          ImportLogger.buildRedactedReport(),
          contains('parallel_fallback_single'),
        );
        expect(File(result.filePath).readAsBytesSync(), payload);
      },
    );

    test('speed drop telemetry logs once and never rotates URLs or leaks query secrets', () async {
      final requested = <String>[];
      const mediaUrl =
          'https://cdn.example.com/slow.mp3?token=TOPSECRET&sig=SIGSECRET';
      final client = _StubHttpClient((req) async {
        requested.add(req.url.toString());
        final stream = (() async* {
          yield List<int>.filled(1024, 1);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          yield List<int>.filled(400 * 1024, 2);
          for (var i = 0; i < 11; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 210));
            yield List<int>.filled(8 * 1024, 3);
          }
        })();
        return http.StreamedResponse(
          stream,
          200,
          headers: {'content-type': 'audio/mpeg'},
        );
      });
      final importer = RealMediaImporter(httpClient: client, storage: storage);
      const source = ResolvedMediaSource(
        type: MediaSourceType.directMediaUrl,
        rawInput: mediaUrl,
        normalizedUrl: mediaUrl,
        title: 'Speed Drop Song',
        mimeType: 'audio/mpeg',
        originalExtension: 'mp3',
        isDownloadable: true,
        formatOptions: [
          MediaFormatOption(
            id: MediaFormatId.mp3,
            label: 'MP3',
            extension: 'mp3',
            mediaKind: MediaTrackKind.audio,
            downloadUrl: mediaUrl,
          ),
        ],
      );

      final result = await importer.importMedia(
        source: source,
        format: source.formatOptions.first,
        jobId: 'job-speed-drop',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
      );

      expect(requested, [mediaUrl]);
      expect(File(result.filePath).lengthSync(), greaterThan(400 * 1024));
      final telemetry = ImportLogger.entries
          .where((e) => e.operation == 'stream_speed_drop_telemetry')
          .toList();
      expect(telemetry, hasLength(1));
      expect(telemetry.single.message, contains('urlRotation=none'));
      expect(telemetry.single.message, contains('streamType=audio-only'));
      expect(telemetry.single.message, contains('slowMs='));
      final report = ImportLogger.buildRedactedReport();
      expect(report, contains('stream_speed_drop_telemetry'));
      expect(report, isNot(contains('TOPSECRET')));
      expect(report, isNot(contains('SIGSECRET')));
    });
  });

  group('MDM-inspired download reliability upgrades', () {
    late Directory tempDir;
    late _FakeMediaStorage storage;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('voxa_mdm_test_');
      storage = _FakeMediaStorage(tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('alternateGoogleVideoUris builds mn= mirror hosts cleanly', () {
      final primary = Uri.parse(
        'https://rr1---sn-aaaa.googlevideo.com/videoplayback?mn=sn-aaaa,sn-bbbb,sn-cccc,invalid_host&sig=123',
      );
      final mirrors = YouTubeUrlUtils.alternateGoogleVideoUris(primary);
      expect(mirrors.map((u) => u.host).toList(), [
        'rr1---sn-bbbb.googlevideo.com',
        'rr1---sn-cccc.googlevideo.com',
      ]);
      expect(mirrors.first.queryParameters['sig'], '123');

      final nonGoogle = Uri.parse(
        'https://cdn.example.com/video.mp4?mn=sn-a,sn-b',
      );
      expect(YouTubeUrlUtils.alternateGoogleVideoUris(nonGoogle), isEmpty);
    });

    test('rotates to googlevideo mn= mirror on 403 before refreshing URL', () async {
      final payload = utf8.encode('MIRROR_AUDIO_OK_1234567890');
      final requestedHosts = <String>[];
      var refreshCalls = 0;

      final client = _StubHttpClient((req) async {
        requestedHosts.add(req.url.host);
        if (req.url.host == 'rr1---sn-aaaa.googlevideo.com') {
          return _streamResponse(statusCode: 403);
        }
        return _streamResponse(
          statusCode: 200,
          headers: {
            'content-type': 'audio/mp4',
            'content-length': '${payload.length}',
          },
          chunks: [payload],
        );
      });

      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        postIssuanceDelay: Duration.zero,
        forbiddenRetryDelay: Duration.zero,
      );
      const url =
          'https://rr1---sn-aaaa.googlevideo.com/videoplayback?mn=sn-aaaa,sn-bbbb&sig=secret';
      const format = MediaFormatOption(
        id: MediaFormatId.m4a,
        label: 'M4A',
        extension: 'm4a',
        mediaKind: MediaTrackKind.audio,
        downloadUrl: url,
        mimeType: 'audio/mp4',
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'Mirror Audio',
        isDownloadable: true,
        supportsRange: false,
        formatOptions: [format],
      );

      final result = await importer.importMedia(
        source: source,
        format: format,
        jobId: 'job-mirror-failover',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
        refreshFormat: (_) async {
          refreshCalls++;
          return null;
        },
      );

      expect(requestedHosts, [
        'rr1---sn-aaaa.googlevideo.com',
        'rr1---sn-bbbb.googlevideo.com',
      ]);
      expect(refreshCalls, 0);
      expect(File(result.filePath).readAsBytesSync(), payload);
    });

    test('preferDirectHttpForYouTube skips yt-dlp primary on YouTube videos', () async {
      final payload = utf8.encode('DIRECT_VIDEO_BYTES_123456');
      final downloader = _FakeMergedYouTubeVideoDownloader();
      final client = _StubHttpClient((req) async {
        return _streamResponse(
          statusCode: 200,
          headers: {
            'content-type': 'video/mp4',
            'content-length': '${payload.length}',
          },
          chunks: [payload],
        );
      });

      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        mergedYouTubeDownloader: downloader,
        preferDirectHttpForYouTube: true,
        postIssuanceDelay: Duration.zero,
      );
      const format = MediaFormatOption(
        id: MediaFormatId.mp4,
        label: 'MP4 (720p)',
        extension: 'mp4',
        mediaKind: MediaTrackKind.video,
        qualityLabel: '720p',
        downloadUrl: 'https://cdn.example.com/direct.mp4',
        mimeType: 'video/mp4',
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'Direct First Video',
        isDownloadable: true,
        supportsRange: false,
        formatOptions: [format],
      );

      final result = await importer.importMedia(
        source: source,
        format: format,
        jobId: 'job-direct-first',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
      );

      expect(downloader.calls, 0);
      expect(File(result.filePath).readAsBytesSync(), payload);
    });

    test('retryable mux failure retains DASH parts and retry skips re-downloading', () async {
      final videoBytes = utf8.encode('VIDEO_BYTES');
      final audioBytes = utf8.encode('AUDIO_BYTES');
      var videoGets = 0;
      var audioGets = 0;
      var muxAttempt = 0;

      final client = _StubHttpClient((req) async {
        if (req.url.path.contains('v1080')) {
          videoGets++;
          return _streamResponse(
            statusCode: 200,
            headers: {
              'content-type': 'video/mp4',
              'content-length': '${videoBytes.length}',
            },
            chunks: [videoBytes],
          );
        }
        audioGets++;
        return _streamResponse(
          statusCode: 200,
          headers: {
            'content-type': 'audio/mp4',
            'content-length': '${audioBytes.length}',
          },
          chunks: [audioBytes],
        );
      });

      final muxer = _FakeDashMuxer()
        ..error = ImportException(
          ImportFailure(
            code: ImportErrorCode.conversionFailed,
            stage: 'converting',
            userMessage: 'فشل دمج مؤقت',
            debugMessage: 'Transient mux failure',
            originalExceptionType: 'FFmpegException',
            isRetryable: true,
          ),
        );
      muxer.onMux = () async {
        muxAttempt++;
        if (muxAttempt >= 2 && muxer.outputPath != null) {
          await File(muxer.outputPath!).writeAsBytes(
            [...videoBytes, ...audioBytes],
            flush: true,
          );
        }
      };

      final importer = RealMediaImporter(
        httpClient: client,
        storage: storage,
        muxer: muxer,
        preferDirectHttpForYouTube: true,
        postIssuanceDelay: Duration.zero,
      );
      const format = MediaFormatOption(
        id: MediaFormatId.mp4,
        label: 'MP4 (1080p)',
        extension: 'mp4',
        mediaKind: MediaTrackKind.video,
        qualityLabel: '1080p',
        needsMux: true,
        downloadUrl: 'https://cdn.example.com/v1080.mp4',
        muxAudioUrl: 'https://cdn.example.com/a128.m4a',
        mimeType: 'video/mp4',
      );
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: 'https://youtu.be/dQw4w9WgXcQ',
        normalizedUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoId: 'dQw4w9WgXcQ',
        title: 'Retained Mux Video',
        isDownloadable: true,
        supportsRange: false,
        formatOptions: [format],
      );

      await expectLater(
        () => importer.importMedia(
          source: source,
          format: format,
          jobId: 'job-retain-mux',
          onProgress: (_) {},
          onStageChanged: (_) {},
          isCancelled: () => false,
          saveToShared: false,
        ),
        throwsA(isA<ImportException>()),
      );
      expect(videoGets, 1);
      expect(audioGets, 1);

      muxer.error = null;
      final result = await importer.importMedia(
        source: source,
        format: format,
        jobId: 'job-retain-mux',
        onProgress: (_) {},
        onStageChanged: (_) {},
        isCancelled: () => false,
        saveToShared: false,
      );
      expect(videoGets, 1);
      expect(audioGets, 1);
      expect(muxAttempt, 2);
      expect(result.fileSizeBytes, greaterThan(0));
    });
  });
}

class _FakeFFmpegExecution implements FFmpegExecution {
  final Future<void> Function() _onCancel;

  _FakeFFmpegExecution(this._onCancel);

  @override
  Future<void> cancel() => _onCancel();
}

typedef _FakeFFmpegHandler = Future<int> Function(
  List<String> arguments,
  void Function(int timeMs) onProgress,
  void Function(FFmpegExecution execution) onStarted,
);

class _FakeFFmpegExecutor implements FFmpegExecutor {
  final List<List<String>> commands = [];
  _FakeFFmpegHandler? handler;

  @override
  Future<int> execute(
    List<String> arguments, {
    required void Function(int timeMs) onProgress,
    required void Function(FFmpegExecution execution) onStarted,
  }) {
    commands.add(List<String>.unmodifiable(arguments));
    final current = handler;
    if (current == null) return Future<int>.value(0);
    return current(arguments, onProgress, onStarted);
  }
}

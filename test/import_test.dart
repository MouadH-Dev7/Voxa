import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/core/services/import_failure.dart';
import 'package:voxa/core/services/import_notifications.dart';
import 'package:voxa/core/services/media_download_service.dart';
import 'package:voxa/core/services/media_source.dart';
import 'package:voxa/core/services/music_scanner_service.dart';
import 'package:voxa/core/services/network_info.dart';
import 'package:voxa/core/services/share_coordinator.dart';
import 'package:voxa/core/services/share_intent_service.dart';
import 'package:voxa/core/services/source_resolver.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/core/services/youtube_download_service.dart';
import 'package:voxa/core/services/youtube_stream_resolver.dart';
import 'package:voxa/core/services/youtube_url_utils.dart';
import 'package:voxa/data/models/models.dart';
import 'package:voxa/features/import/screens/import_center_screen.dart';
import 'package:voxa/features/import/widgets/format_selector_sheet.dart';
import 'package:voxa/features/settings/screens/settings_screen.dart';
import 'package:voxa/providers/import_provider.dart';
import 'package:voxa/providers/library_provider.dart';
import 'package:voxa/providers/settings_provider.dart';

const _videoId = 'dQw4w9WgXcQ';
const _canonicalYt = 'https://www.youtube.com/watch?v=$_videoId';
const _directMp3Url = 'https://cdn.example.com/song.mp3';
const _directMp4Url = 'https://cdn.example.com/clip.mp4';

class _FakeCall {
  final ResolvedMediaSource source;
  final MediaFormatOption format;
  final String jobId;
  final void Function(DownloadProgress progress) onProgress;
  final void Function(ImporterStage stage) onStageChanged;
  final void Function(double progress)? onMuxProgress;
  final void Function(double progress)? onSaveProgress;
  final bool Function() isCancelled;
  final bool saveToShared;
  final Completer<ImportedMediaResult> completer =
      Completer<ImportedMediaResult>();

  _FakeCall({
    required this.source,
    required this.format,
    required this.jobId,
    required this.onProgress,
    required this.onStageChanged,
    required this.onMuxProgress,
    required this.onSaveProgress,
    required this.isCancelled,
    required this.saveToShared,
  });
}

class _FakeImporter implements MediaImporter {
  final List<_FakeCall> calls = [];
  final List<String> deleted = [];
  final List<String> cancelMuxCalls = [];
  final Set<String> missing = {};
  final Set<String> unreadable = {};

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
  }) {
    final call = _FakeCall(
      source: source,
      format: format,
      jobId: jobId,
      onProgress: onProgress,
      onStageChanged: onStageChanged,
      onMuxProgress: onMuxProgress,
      onSaveProgress: onSaveProgress,
      isCancelled: isCancelled,
      saveToShared: saveToShared,
    );
    calls.add(call);
    return call.completer.future;
  }

  @override
  Future<void> cancelMux(String jobId) async {
    cancelMuxCalls.add(jobId);
  }

  @override
  Future<void> deleteFile(String location) async {
    deleted.add(location);
  }

  @override
  Future<bool> fileExists(String location) async => !missing.contains(location);

  @override
  Future<bool> verifyReadable(String location) async =>
      !unreadable.contains(location) && !missing.contains(location);
}

class _FakeResolver extends SourceResolver {
  final Map<String, ResolvedMediaSource> responses = {};
  final Map<String, Object> errors = {};
  bool youtubeDownloadable = false;

  @override
  Future<ResolvedMediaSource> resolve(
    String rawInput, {
    String? hintMimeType,
  }) async {
    final key = rawInput.trim();
    if (errors.containsKey(key)) {
      throw errors[key]!;
    }
    if (responses.containsKey(key)) {
      return responses[key]!;
    }
    if (YouTubeUrlUtils.extractUrl(key) != null) {
      final id = YouTubeUrlUtils.videoIdFromUrl(
        YouTubeUrlUtils.extractUrl(key)!,
      )!;
      if (youtubeDownloadable) {
        return ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: key,
          normalizedUrl: YouTubeUrlUtils.canonicalUrl(id),
          videoId: id,
          title: 'فيديو يوتيوب قابل للتنزيل',
          author: 'قناة الاختبار',
          duration: const Duration(minutes: 4, seconds: 10),
          thumbnailUrl: 'https://img.youtube.com/vi/$id/hqdefault.jpg',
          isDownloadable: true,
          externalOpenUrl: YouTubeUrlUtils.extractOriginalUrl(key),
          providerName: 'YouTube',
          formatOptions: const [
            MediaFormatOption(
              id: MediaFormatId.m4a,
              label: 'M4A (AAC)',
              extension: 'm4a',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '128 kbps',
              bitrateBps: 128000,
              estimatedBytes: 4000000,
              downloadUrl: 'https://rr1.example.com/yt.m4a',
              mimeType: 'audio/mp4',
            ),
            MediaFormatOption(
              id: MediaFormatId.webm,
              label: 'WebM (Opus)',
              extension: 'webm',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '160 kbps',
              bitrateBps: 160000,
              estimatedBytes: 5000000,
              downloadUrl: 'https://rr1.example.com/yt.webm',
              mimeType: 'audio/webm',
            ),
            MediaFormatOption(
              id: MediaFormatId.mp4,
              label: 'MP4 (720p)',
              extension: 'mp4',
              mediaKind: MediaTrackKind.audioAndVideo,
              qualityLabel: '720p',
              estimatedBytes: 22000000,
              downloadUrl: 'https://rr1.example.com/yt720.mp4',
              mimeType: 'video/mp4',
            ),
          ],
        );
      }
      return ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: key,
        normalizedUrl: YouTubeUrlUtils.canonicalUrl(id),
        videoId: id,
        title: 'فيديو يوتيوب تجريبي',
        author: 'قناة الاختبار',
        duration: const Duration(minutes: 4, seconds: 10),
        thumbnailUrl: 'https://img.youtube.com/vi/$id/hqdefault.jpg',
        isDownloadable: false,
        availabilityReason: SourceResolver.youtubeUnavailableMessage,
        externalOpenUrl: YouTubeUrlUtils.extractOriginalUrl(key),
        providerName: 'YouTube',
      );
    }
    return ResolvedMediaSource(
      type: MediaSourceType.directMediaUrl,
      rawInput: key,
      normalizedUrl: key,
      title: 'أغنية مباشرة',
      author: 'cdn.example.com',
      mimeType: 'audio/mpeg',
      originalExtension: 'mp3',
      contentLength: 1024,
      isDownloadable: true,
      externalOpenUrl: key,
      providerName: 'رابط مباشر',
      formatOptions: SourceResolver.buildFormatOptions(
        extension: 'mp3',
        mimeType: 'audio/mpeg',
        contentLength: 1024,
        downloadUrl: key,
        canExtractM4a: true,
      ),
    );
  }
}

class _FakeNetwork implements NetworkInfo {
  final bool mobile;
  _FakeNetwork({required this.mobile});

  @override
  Future<bool> isMobileData() async => mobile;
}

class _FakeNotifications implements ImportNotifications {
  final StreamController<void> _cancel = StreamController<void>.broadcast();
  final List<String> shown = [];
  final List<String?> shownExpanded = [];
  final List<double?> shownProgress = [];
  final List<bool> shownIndeterminate = [];

  @override
  Stream<void> get cancelRequests => _cancel.stream;

  @override
  Future<void> show({
    required String title,
    required String text,
    String? expandedText,
    double? progress,
    bool indeterminate = false,
  }) async {
    shown.add('$title|$text');
    shownExpanded.add(expandedText);
    shownProgress.add(progress);
    shownIndeterminate.add(indeterminate);
  }

  @override
  Future<void> hide() async {}

  void pressCancel() => _cancel.add(null);

  Future<void> dispose() => _cancel.close();
}

class _SlowLibraryCacheStorage extends StorageService {
  final Completer<void> cacheWriteStarted = Completer<void>();
  final Completer<void> releaseCacheWrite = Completer<void>();
  int cacheWriteCalls = 0;

  @override
  Future<void> saveCachedTracks(List<Track> tracks) async {
    cacheWriteCalls++;
    if (!cacheWriteStarted.isCompleted) cacheWriteStarted.complete();
    await releaseCacheWrite.future;
  }
}

class _FakeShareIntentService extends ShareIntentService {
  List<SharedMediaInput> initial = const [];
  final StreamController<List<SharedMediaInput>> controller =
      StreamController<List<SharedMediaInput>>.broadcast();

  @override
  Future<List<SharedMediaInput>> initialSharedItems() async => initial;

  @override
  Stream<List<SharedMediaInput>> sharedItemsStream() => controller.stream;
}

ResolvedMediaSource _directSource(
  String url, {
  String ext = 'mp3',
  bool canExtractM4a = true,
}) {
  return ResolvedMediaSource(
    type: MediaSourceType.directMediaUrl,
    rawInput: url,
    normalizedUrl: url,
    title: 'عنوان الاختبار',
    author: 'فنان الاختبار',
    duration: const Duration(minutes: 2),
    mimeType: ext == 'mp4' ? 'video/mp4' : 'audio/mpeg',
    originalExtension: ext,
    contentLength: 4096,
    isDownloadable: true,
    externalOpenUrl: url,
    formatOptions: SourceResolver.buildFormatOptions(
      extension: ext,
      mimeType: ext == 'mp4' ? 'video/mp4' : 'audio/mpeg',
      contentLength: 4096,
      downloadUrl: url,
      canExtractM4a: canExtractM4a,
    ),
  );
}

ImportedMediaResult _result(String path, {String ext = 'mp3'}) =>
    ImportedMediaResult(
      filePath: path,
      title: 'عنوان الاختبار',
      artist: 'فنان الاختبار',
      durationMs: 120000,
      extension: ext,
      fileSizeBytes: 2048,
    );

MediaFormatOption _historyFormat(String ext) => MediaFormatOption(
  id: ext == 'mp4' ? MediaFormatId.mp4 : MediaFormatId.m4a,
  label: ext == 'mp4' ? 'MP4 (720p)' : 'M4A (AAC)',
  extension: ext,
  mediaKind: ext == 'mp4' ? MediaTrackKind.audioAndVideo : MediaTrackKind.audio,
  qualityLabel: ext == 'mp4' ? '720p' : '128 kbps',
  downloadUrl: 'https://rr1.example.com/file.$ext',
);

ImportJob _historyJob({
  required String id,
  String ext = 'm4a',
  String? filePath = '/tmp/saved.m4a',
  String? mediaStoreUri,
  ImportStatus status = ImportStatus.completed,
}) => ImportJob(
  id: id,
  sourceUrl: _canonicalYt,
  createdAt: DateTime.now(),
  sourceType: MediaSourceType.youtubeLink,
  videoId: _videoId,
  title: 'عنصر محفوظ $id',
  status: status,
  filePath: filePath,
  mediaStoreUri: mediaStoreUri,
  extension: ext,
  selectedFormat: _historyFormat(ext),
  completedAt: DateTime.now(),
  totalBytes: 2048,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('YouTube URL extraction', () {
    test('normalizes watch, youtu.be, m.youtube, shorts and strips params', () {
      final inputs = <String>[
        'https://www.youtube.com/watch?v=$_videoId&list=RD123&t=42s&si=abc',
        'https://youtu.be/$_videoId?si=xyz&t=10',
        'https://m.youtube.com/watch?v=$_videoId&feature=share',
        'https://music.youtube.com/watch?v=$_videoId&si=q',
        'https://www.youtube.com/shorts/$_videoId?feature=share',
        'https://www.youtube.com/live/$_videoId?si=live',
        'https://www.youtube.com/embed/$_videoId',
        'youtube.com/watch?v=$_videoId',
        'شاهد الفيديو: https://youtu.be/$_videoId?t=5 ثم شاركه',
      ];
      for (final input in inputs) {
        expect(YouTubeUrlUtils.extractUrl(input), _canonicalYt, reason: input);
      }
      expect(YouTubeUrlUtils.extractUrl(_videoId), _canonicalYt);
      expect(
        YouTubeUrlUtils.extractOriginalUrl(
          'شاهد: https://youtu.be/$_videoId?t=5',
        ),
        'https://youtu.be/$_videoId?t=5',
      );
    });

    test('returns null for non-YouTube or malformed links', () {
      final inputs = <String>[
        '',
        '   ',
        'مرحبا بالعالم',
        'https://example.com/watch?v=$_videoId',
        'https://notyoutube.com/watch?v=$_videoId',
        'https://www.youtube.com/watch?v=short',
        'https://youtu.be/',
        'https://www.youtube.com/channel/UC12345678901',
      ];
      for (final input in inputs) {
        expect(YouTubeUrlUtils.extractUrl(input), isNull, reason: input);
      }
      expect(ShareIntentService.extractYouTubeUrl(null), isNull);
      expect(
        ShareIntentService.extractYouTubeUrl('https://example.com/audio'),
        isNull,
      );
    });
  });

  group('File name sanitization', () {
    test('removes reserved characters and keeps Arabic text', () {
      expect(
        YouTubeDownloadService.sanitizeFileName('  a/b\\c:d*e?f"g<h>i|j  '),
        'a b c d e f g h i j',
      );
      expect(
        YouTubeDownloadService.sanitizeFileName('أغنية عربية / رائعة'),
        'أغنية عربية رائعة',
      );
      expect(
        YouTubeDownloadService.sanitizeFileName('..اسم.ملف...'),
        'اسم.ملف',
      );
      expect(YouTubeDownloadService.sanitizeFileName('   '), 'youtube_audio');
    });

    test('strips percent/hash/ampersand/bang and control characters', () {
      expect(
        MediaFileNameUtils.sanitizeFileName(
          'أغنية 100% #1 & رائعة!\x01\x7F\u0085',
        ),
        'أغنية 100 1 رائعة',
      );
      expect(
        YouTubeDownloadService.sanitizeFileName('%#&! <>:"/\\|?*'),
        'youtube_audio',
      );
    });

    test('avoids Windows reserved device names while keeping extensions', () {
      expect(MediaFileNameUtils.sanitizeFileName('CON'), 'CON_');
      expect(MediaFileNameUtils.sanitizeFileName('con.txt'), 'con_.txt');
      expect(MediaFileNameUtils.sanitizeFileName('NUL.mp3'), 'NUL_.mp3');
      expect(MediaFileNameUtils.sanitizeFileName('COM9'), 'COM9_');
      expect(
        MediaFileNameUtils.sanitizeFileName('LPT1.tar.gz'),
        'LPT1_.tar.gz',
      );
      expect(MediaFileNameUtils.sanitizeFileName('console.txt'), 'console.txt');
    });

    test(
      'truncates by Unicode code points without splitting surrogate pairs',
      () {
        final emoji = '😀' * 120;
        final sanitized = MediaFileNameUtils.sanitizeFileName(emoji);
        expect(sanitized.runes.length, 80);
        expect(sanitized.length, 160);
        expect(sanitized.contains('\uFFFD'), isFalse);

        final built = YouTubeDownloadService.buildFileName(
          title: '$emoji 100%',
          videoId: _videoId,
          extension: 'm4a',
        );
        expect(built.endsWith(' [$_videoId].m4a'), isTrue);
        expect(built.contains('%'), isFalse);
        final titlePart = built.substring(
          0,
          built.lastIndexOf(' [$_videoId].m4a'),
        );
        expect(titlePart.runes.length, 80);
      },
    );

    test('truncates long names and builds unique filenames', () {
      final long = YouTubeDownloadService.sanitizeFileName('ا' * 200);
      expect(long.length, lessThanOrEqualTo(80));
      expect(long.isNotEmpty, isTrue);

      final plain = YouTubeDownloadService.buildFileName(
        title: 'My Song',
        videoId: _videoId,
        extension: 'm4a',
      );
      expect(plain, 'My Song [$_videoId].m4a');

      final colliding = YouTubeDownloadService.buildFileName(
        title: 'My Song',
        videoId: _videoId,
        extension: 'm4a',
        existing: {'My Song [$_videoId].m4a', 'My Song [$_videoId] (2).m4a'},
      );
      expect(colliding, 'My Song [$_videoId] (3).m4a');
    });
  });

  group('Round 10 library indexing robustness', () {
    test('extractVideoFormatTag scans raw filenames with percent/Arabic/emoji and never throws', () {
      expect(
        LibraryProvider.extractVideoFormatTagForTest(
          'أغنية 100% رائعة! #1 [$_videoId].m4a',
        ),
        '$_videoId:m4a',
      );
      expect(
        LibraryProvider.extractVideoFormatTagForTest(
          r'C:\Music\ملف 50% [dQw4w9WgXcQ] (2).mp4',
        ),
        'dQw4w9WgXcQ:mp4',
      );
      expect(
        LibraryProvider.extractVideoFormatTagForTest('%E0%A4%A [dQw4w9WgXcQ]'),
        'dQw4w9WgXcQ',
      );
      expect(
        LibraryProvider.extractVideoFormatTagForTest(
          '🎵 [aaaaaaaaaaa] title [dQw4w9WgXcQ].m4a',
        ),
        'dQw4w9WgXcQ:m4a',
      );
      expect(
        LibraryProvider.extractVideoFormatTagForTest('100% bad %ZZ'),
        isNull,
      );
      expect(
        LibraryProvider.extractVideoFormatTagForTest('🎵 100% [dQw4w9WgXcQ]'),
        'dQw4w9WgXcQ',
      );
    });

    test('indexes multiple saved files containing percent/Arabic without ArgumentError', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.init();
      final library = LibraryProvider(MusicScannerService(), storage);

      const firstPath =
          '/data/melo_imports/أغنية 100% رائعة! #1 [$_videoId].m4a';
      const secondPath =
          '/data/melo_imports/أغنية 50% ثانية & أجمل! [9bZkp7q19f0].m4a';
      const duplicatePath =
          '/data/melo_imports/أغنية 100% رائعة! #1 (2) [$_videoId].m4a';

      expect(
        await library.addImportedTrack(
          filePath: firstPath,
          title: 'أغنية 100% رائعة! #1',
          artist: 'فنان',
          durationMs: 120000,
          videoId: _videoId,
          formatLabel: 'M4A (AAC)',
        ),
        isTrue,
      );
      // The second add scans the first imported track (whose path contains
      // "%" and Arabic); this used to throw ArgumentError from Uri.decodeFull.
      expect(
        await library.addImportedTrack(
          filePath: secondPath,
          title: 'أغنية 50% ثانية & أجمل!',
          artist: 'فنان',
          durationMs: 120000,
          videoId: '9bZkp7q19f0',
          formatLabel: 'M4A (AAC)',
        ),
        isTrue,
      );
      expect(
        await library.addImportedTrack(
          filePath: duplicatePath,
          title: 'أغنية 100% رائعة! #1',
          artist: 'فنان',
          durationMs: 120000,
          videoId: _videoId,
          formatLabel: 'M4A (AAC)',
        ),
        isFalse,
      );
      expect(library.tracks, hasLength(2));
      expect(library.tracks.every((t) => t.title.contains('%')), isTrue);
    });

    test(
      'indexImportedTrack returns typed added and alreadyExists outcomes',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final library = LibraryProvider(MusicScannerService(), storage);

        const path = '/data/melo_imports/مسار 75% [9bZkp7q19f0].mp3';
        const duplicatePath =
            '/data/melo_imports/مسار 75% (2) [9bZkp7q19f0].mp3';

        expect(
          await library.indexImportedTrack(
            filePath: path,
            title: 'مسار 75%',
            artist: 'فنان',
            durationMs: 90000,
            videoId: '9bZkp7q19f0',
          ),
          LibraryIndexOutcome.added,
        );
        expect(
          await library.indexImportedTrack(
            filePath: duplicatePath,
            title: 'مسار 75%',
            artist: 'فنان',
            durationMs: 90000,
            videoId: '9bZkp7q19f0',
          ),
          LibraryIndexOutcome.alreadyExists,
        );
        expect(library.tracks, hasLength(1));
      },
    );
  });

  group('Import history round-trip', () {
    test(
      'ImportJob map round-trip keeps every field including ImportFailure',
      () {
        final failure = ImportFailure(
          code: ImportErrorCode.remoteHttpError,
          stage: 'downloading',
          userMessage: 'فشل',
          debugMessage: 'HTTP 404',
          originalExceptionType: 'HttpException',
          isRetryable: false,
          httpStatus: 404,
        );
        final job = ImportJob(
          id: 'job-1',
          sourceUrl: _directMp3Url,
          sourceType: MediaSourceType.directMediaUrl,
          createdAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
          title: 'أغنية',
          artist: 'فنان',
          durationMs: 65000,
          filePath: '/data/melo_imports/أغنية.mp3',
          extension: 'mp3',
          storageLocation: 'shared',
          mediaStoreUri: 'content://media/external/audio/media/42',
          previousPath: '/data/old.mp3',
          failure: failure,
          error: failure.userMessage,
          debugError: failure.debugMessage,
          status: ImportStatus.completed,
          progress: 1.0,
          bytesReceived: 2048,
          totalBytes: 2048,
          completedAt: DateTime.fromMillisecondsSinceEpoch(1700000005000),
        );
        final restored = ImportJob.fromMap(job.toMap());
        expect(restored.id, job.id);
        expect(restored.sourceUrl, job.sourceUrl);
        expect(restored.sourceType, MediaSourceType.directMediaUrl);
        expect(restored.failure?.code, ImportErrorCode.remoteHttpError);
        expect(restored.failure?.httpStatus, 404);
        expect(restored.storageLocation, 'shared');
        expect(
          restored.mediaStoreUri,
          'content://media/external/audio/media/42',
        );
        expect(restored.status, ImportStatus.completed);
      },
    );

    test('ImportJob map round-trip preserves and backfills indexing warning fields', () {
      final warned = ImportJob(
        id: 'warned',
        sourceUrl: _directMp3Url,
        sourceType: MediaSourceType.directMediaUrl,
        createdAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
        status: ImportStatus.completed,
        filePath: '/tmp/warned.mp3',
        libraryIndexingFailed: true,
        libraryIndexingWarning: ImportJob.indexingWarningMessage,
      );
      final restored = ImportJob.fromMap(warned.toMap());
      expect(restored.libraryIndexingFailed, isTrue);
      expect(restored.libraryIndexingWarning, ImportJob.indexingWarningMessage);

      final legacyMap = warned.toMap()
        ..remove('libraryIndexingFailed')
        ..remove('libraryIndexingWarning');
      final legacy = ImportJob.fromMap(legacyMap);
      expect(legacy.libraryIndexingFailed, isFalse);
      expect(legacy.libraryIndexingWarning, isNull);
    });

    test('load() restores interrupted jobs as failed and removes missing completed files from history', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.init();
      final interrupted = ImportJob(
        id: 'interrupted',
        sourceUrl: _directMp3Url,
        sourceType: MediaSourceType.directMediaUrl,
        createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
        status: ImportStatus.downloading,
        progress: 0.4,
      );
      final gone = ImportJob(
        id: 'gone',
        sourceUrl: _directMp3Url,
        sourceType: MediaSourceType.directMediaUrl,
        createdAt: DateTime.fromMillisecondsSinceEpoch(2000),
        status: ImportStatus.completed,
        filePath: '/tmp/gone.mp3',
      );
      await storage.saveImportHistory([interrupted.toMap(), gone.toMap()]);

      final importer = _FakeImporter()..missing.add('/tmp/gone.mp3');
      final removed = <String>[];
      final provider = ImportProvider(
        storage,
        importer,
        resolver: _FakeResolver(),
      )..onMissingFile = (loc) async => removed.add(loc);
      addTearDown(provider.dispose);
      await provider.load();

      expect(provider.byId('interrupted')!.status, ImportStatus.failed);
      expect(provider.byId('gone'), isNull);
      expect(removed, ['/tmp/gone.mp3']);
    });

    test('load() keeps a completed video while either its path or MediaStore URI exists', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.init();
      final alive = ImportJob(
        id: 'alive',
        sourceUrl: _canonicalYt,
        sourceType: MediaSourceType.youtubeLink,
        videoId: _videoId,
        createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
        status: ImportStatus.completed,
        filePath: '/storage/emulated/0/Movies/Voxa/alive.mp4',
        mediaStoreUri: 'content://media/external/video/media/88',
        extension: 'mp4',
      );
      await storage.saveImportHistory([alive.toMap()]);
      final importer = _FakeImporter()
        ..missing.add('/storage/emulated/0/Movies/Voxa/alive.mp4');
      final provider = ImportProvider(
        storage,
        importer,
        resolver: _FakeResolver(),
      );
      addTearDown(provider.dispose);
      await provider.load();

      expect(provider.byId('alive'), isNotNull);
    });

    test(
      'pruneMissingHistory removes completed downloads deleted outside the app',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final gone = ImportJob(
          id: 'gone-video',
          sourceUrl: _canonicalYt,
          sourceType: MediaSourceType.youtubeLink,
          videoId: _videoId,
          createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
          status: ImportStatus.completed,
          filePath: '/storage/emulated/0/Movies/Voxa/gone.mp4',
          mediaStoreUri: 'content://media/external/video/media/77',
          extension: 'mp4',
        );
        final alive = ImportJob(
          id: 'alive-audio',
          sourceUrl: _directMp3Url,
          sourceType: MediaSourceType.directMediaUrl,
          createdAt: DateTime.fromMillisecondsSinceEpoch(2000),
          status: ImportStatus.completed,
          filePath: '/tmp/alive.mp3',
        );
        await storage.saveImportHistory([gone.toMap(), alive.toMap()]);
        final importer = _FakeImporter();
        final removedLocations = <String>[];
        final provider = ImportProvider(
          storage,
          importer,
          resolver: _FakeResolver(),
        )..onMissingFile = (loc) async => removedLocations.add(loc);
        addTearDown(provider.dispose);
        await provider.load();
        expect(provider.byId('gone-video'), isNotNull);

        // Simulate the user deleting the downloaded video from the device.
        importer.missing.addAll({
          '/storage/emulated/0/Movies/Voxa/gone.mp4',
          'content://media/external/video/media/77',
        });
        final revisionBefore = provider.historyRevision;
        await provider.pruneMissingHistory();

        expect(provider.byId('gone-video'), isNull);
        expect(provider.byId('alive-audio'), isNotNull);
        expect(provider.historyRevision, greaterThan(revisionBefore));
        expect(removedLocations, [
          '/storage/emulated/0/Movies/Voxa/gone.mp4',
          'content://media/external/video/media/77',
        ]);
        await provider.flush();
        final persisted = await storage.loadImportHistoryAsync();
        expect(persisted.map((m) => m['id']).toList(), ['alive-audio']);
      },
    );
  });

  group('ImportProvider lifecycle, YouTube policy, and indexing', () {
    late StorageService storage;
    late _FakeImporter importer;
    late _FakeResolver resolver;
    late ImportProvider provider;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = StorageService();
      await storage.init();
      importer = _FakeImporter();
      resolver = _FakeResolver();
      provider = ImportProvider(
        storage,
        importer,
        resolver: resolver,
        progressInterval: const Duration(milliseconds: 20),
      );
      await provider.load();
    });

    tearDown(() => provider.dispose());

    test(
      'YouTube link inspects to previewReady and NEVER queues download',
      () async {
        final inspection = await provider.inspectInput(
          'https://youtu.be/$_videoId',
        );
        expect(inspection.ok, isTrue);
        expect(provider.previewStatus, ImportStatus.previewReady);
        expect(provider.activePreview?.type, MediaSourceType.youtubeLink);
        expect(provider.activePreview?.isDownloadable, isFalse);
        expect(provider.activeJobs, isEmpty);

        final startRes = provider.startDownload(
          inspection.source!,
          const MediaFormatOption(
            id: MediaFormatId.mp3,
            label: 'MP3',
            extension: 'mp3',
            mediaKind: MediaTrackKind.audio,
          ),
        );
        expect(startRes.status, ImportStartStatus.unsupported);
        expect(importer.calls, isEmpty);
      },
    );

    test('completes full lifecycle through downloading, converting, saving, and indexing', () async {
      final source = _directSource(_directMp4Url, ext: 'mp4');
      final m4aFormat = source.formatOptions.firstWhere(
        (f) => f.id == MediaFormatId.m4a,
      );
      final statuses = <ImportStatus>[];
      provider.addListener(() {
        if (provider.jobs.isEmpty) return;
        final s = provider.jobs.first.status;
        if (statuses.isEmpty || statuses.last != s) statuses.add(s);
      });

      final library = LibraryProvider(MusicScannerService(), storage);
      provider.onTrackImported = library.addImportedTrack;

      final start = provider.startDownload(source, m4aFormat);
      expect(start.started, isTrue);
      await pumpEventQueue();

      final call = importer.calls.single;
      call.onStageChanged(ImporterStage.downloading);
      call.onProgress(
        const DownloadProgress(bytesReceived: 50, totalBytes: 100),
      );
      call.onStageChanged(ImporterStage.converting);
      call.onStageChanged(ImporterStage.saving);
      call.completer.complete(_result('/tmp/out.m4a', ext: 'm4a'));

      await pumpEventQueue();
      await provider.flush();

      expect(statuses, [
        ImportStatus.received,
        ImportStatus.validating,
        ImportStatus.downloading,
        ImportStatus.converting,
        ImportStatus.saving,
        ImportStatus.indexing,
        ImportStatus.completed,
      ]);
      expect(library.trackForLocation('/tmp/out.m4a'), isNotNull);
    });

    test('readability failure still fails, but indexing failure keeps the saved job completed with a retryable warning', () async {
      final source = _directSource(_directMp3Url);
      importer.unreadable.add('/tmp/unreadable.mp3');

      provider.startDownload(source, source.defaultFormat!);
      await pumpEventQueue();
      importer.calls.single.completer.complete(_result('/tmp/unreadable.mp3'));
      await pumpEventQueue();

      expect(provider.jobs.first.status, ImportStatus.failed);
      expect(
        provider.jobs.first.failure?.code,
        ImportErrorCode.mediaStoreFailed,
      );

      // The saved file is readable: an indexing exception must not discard a
      // successful download or mark the job as failed.
      importer.unreadable.clear();
      var indexCalls = 0;
      var failIndexing = true;
      provider.onTrackImported =
          ({
            required filePath,
            required title,
            artist,
            durationMs,
            mediaStoreUri,
            videoId,
            formatLabel,
            fileSizeBytes,
            isVideo,
          }) async {
            indexCalls++;
            if (failIndexing) throw StateError('index boom');
            return true;
          };

      provider.startDownload(
        _directSource('https://cdn.example.com/song2.mp3'),
        _directSource('https://cdn.example.com/song2.mp3').defaultFormat!,
      );
      await pumpEventQueue();
      importer.calls.last.completer.complete(_result('/tmp/good.mp3'));
      await pumpEventQueue();

      final job = provider.jobs.first;
      expect(job.status, ImportStatus.completed);
      expect(job.libraryIndexingFailed, isTrue);
      expect(job.libraryIndexingWarning, ImportJob.indexingWarningMessage);
      expect(job.failure, isNull);
      expect(job.filePath, '/tmp/good.mp3');
      expect(indexCalls, 1);

      // Retrying indexing while it still throws leaves the saved job intact.
      expect(await provider.retryIndex(job.id), isFalse);
      expect(indexCalls, 2);
      expect(job.status, ImportStatus.completed);
      expect(job.libraryIndexingFailed, isTrue);
      expect(job.libraryIndexingWarning, ImportJob.indexingWarningMessage);

      // Returning false means "already exists", which is indexing success.
      failIndexing = false;
      provider.onTrackImported =
          ({
            required filePath,
            required title,
            artist,
            durationMs,
            mediaStoreUri,
            videoId,
            formatLabel,
            fileSizeBytes,
            isVideo,
          }) async {
            indexCalls++;
            return false;
          };
      expect(await provider.retryIndex(job.id), isTrue);
      expect(indexCalls, 3);
      expect(job.status, ImportStatus.completed);
      expect(job.libraryIndexingFailed, isFalse);
      expect(job.libraryIndexingWarning, isNull);
      // retryIndex never downloads or saves the media again.
      expect(importer.calls, hasLength(2));
    });

    test(
      'retryIndex is safe when the saved file is missing or unreadable',
      () async {
        provider.onTrackImported = ({
          required filePath,
          required title,
          artist,
          durationMs,
          mediaStoreUri,
          videoId,
          formatLabel,
          fileSizeBytes,
          isVideo,
        }) async => throw StateError('index boom');

        final source = _directSource(_directMp3Url);
        provider.startDownload(source, source.defaultFormat!);
        await pumpEventQueue();
        importer.calls.single.completer.complete(_result('/tmp/saved.mp3'));
        await pumpEventQueue();

        final job = provider.jobs.first;
        expect(job.status, ImportStatus.completed);
        expect(job.libraryIndexingFailed, isTrue);
        expect(await provider.retryIndex(job.id), isFalse);

        importer.unreadable.add('/tmp/saved.mp3');
        expect(await provider.retryIndex(job.id), isFalse);
        expect(job.status, ImportStatus.completed);
        expect(job.libraryIndexingFailed, isTrue);
        expect(job.libraryIndexingWarning, ImportJob.indexingWarningMessage);
        expect(importer.calls, hasLength(1));
      },
    );

    test('indexing callback returning false (already exists) completes without warning', () async {
      var indexCalls = 0;
      provider.onTrackImported =
          ({
            required filePath,
            required title,
            artist,
            durationMs,
            mediaStoreUri,
            videoId,
            formatLabel,
            fileSizeBytes,
            isVideo,
          }) async {
            indexCalls++;
            return false;
          };

      final source = _directSource(_directMp3Url);
      provider.startDownload(source, source.defaultFormat!);
      await pumpEventQueue();
      importer.calls.single.completer.complete(_result('/tmp/existing.mp3'));
      await pumpEventQueue();

      final job = provider.jobs.first;
      expect(job.status, ImportStatus.completed);
      expect(job.libraryIndexingFailed, isFalse);
      expect(job.libraryIndexingWarning, isNull);
      expect(indexCalls, 1);
    });

    test(
      'indexing exception after the saved file disappears fails safely',
      () async {
        provider.onTrackImported =
            ({
              required filePath,
              required title,
              artist,
              durationMs,
              mediaStoreUri,
              videoId,
              formatLabel,
              fileSizeBytes,
              isVideo,
            }) async {
              importer.unreadable.add('/tmp/vanished.mp3');
              throw StateError('index boom');
            };

        final source = _directSource(_directMp3Url);
        provider.startDownload(source, source.defaultFormat!);
        await pumpEventQueue();
        importer.calls.single.completer.complete(_result('/tmp/vanished.mp3'));
        await pumpEventQueue();

        final job = provider.jobs.first;
        expect(job.status, ImportStatus.failed);
        expect(job.failure?.code, ImportErrorCode.indexingFailed);
        expect(job.libraryIndexingFailed, isFalse);
        expect(job.libraryIndexingWarning, isNull);
      },
    );

    test('blocks rapid duplicate of the same active format but allows different formats and forceRedownload', () async {
      final resolver = _FakeResolver()..youtubeDownloadable = true;
      final ytProvider = ImportProvider(storage, importer, resolver: resolver);
      addTearDown(ytProvider.dispose);
      await ytProvider.load();

      final ytInspection = await ytProvider.inspectInput(
        'https://youtu.be/$_videoId',
      );
      final ytSource = ytInspection.source!;
      final m4aFmt = ytSource.formatOptions.firstWhere(
        (f) => f.id == MediaFormatId.m4a,
      );
      final mp4Fmt = ytSource.formatOptions.firstWhere(
        (f) => f.id == MediaFormatId.mp4,
      );
      final webmFmt = ytSource.formatOptions.firstWhere(
        (f) => f.id == MediaFormatId.webm,
      );

      final first = ytProvider.startImport(ytSource, m4aFmt);
      expect(first.started, isTrue);
      // Rapid second tap before the queue pump runs must still be blocked.
      final duplicate = ytProvider.startImport(ytSource, m4aFmt);
      expect(duplicate.status, ImportStartStatus.alreadyInProgress);
      expect(duplicate.message, 'هذا الفيديو قيد التنزيل بالفعل');
      expect(ytProvider.jobs, hasLength(1));
      expect(ytProvider.highlightedJobId, first.job!.id);

      // A different format is not an equivalent job and may queue alongside.
      final mp4 = ytProvider.startImport(ytSource, mp4Fmt);
      expect(mp4.started, isTrue);
      expect(ytProvider.jobs, hasLength(2));
      final duplicateMp4 = ytProvider.startImport(ytSource, mp4Fmt);
      expect(duplicateMp4.status, ImportStartStatus.alreadyInProgress);
      expect(duplicateMp4.message, 'هذا الفيديو قيد التنزيل بالفعل');
      expect(ytProvider.jobs, hasLength(2));

      await pumpEventQueue();
      importer.calls[0].completer.complete(
        _result('/tmp/dup [$_videoId].m4a', ext: 'm4a'),
      );
      await pumpEventQueue();
      expect(importer.calls, hasLength(2));
      importer.calls[1].completer.complete(
        _result('/tmp/dup [$_videoId].mp4', ext: 'mp4'),
      );
      await pumpEventQueue();

      // Completed jobs block only the same source + format/quality.
      final afterM4a = ytProvider.startImport(ytSource, m4aFmt);
      expect(afterM4a.status, ImportStartStatus.alreadyDownloaded);
      expect(afterM4a.message, 'سبق تنزيل هذا الفيديو');
      final afterMp4 = ytProvider.startImport(ytSource, mp4Fmt);
      expect(afterMp4.status, ImportStartStatus.alreadyDownloaded);
      expect(ytProvider.jobs, hasLength(2));

      final forced = ytProvider.startImport(
        ytSource,
        mp4Fmt,
        forceRedownload: true,
      );
      expect(forced.started, isTrue);
      expect(ytProvider.jobs, hasLength(3));
      expect(
        ytProvider.jobs.where((j) => j.status == ImportStatus.completed),
        hasLength(2),
      );
      // A different format still starts while forced MP4 is active.
      final webm = ytProvider.startImport(ytSource, webmFmt);
      expect(webm.started, isTrue);
      await pumpEventQueue();
      expect(importer.calls, hasLength(3));
      importer.calls[2].completer.complete(
        _result('/tmp/forced [$_videoId].mp4', ext: 'mp4'),
      );
      await pumpEventQueue();
      expect(importer.calls, hasLength(4));
      importer.calls[3].completer.complete(
        _result('/tmp/webm [$_videoId].webm', ext: 'webm'),
      );
      await pumpEventQueue();
      expect(
        ytProvider.jobs.where((j) => j.status == ImportStatus.completed),
        hasLength(4),
      );
    });

    test(
      'dedupe keys distinguish quality variants of the same format',
      () async {
        final resolver = _FakeResolver()..youtubeDownloadable = true;
        final ytProvider = ImportProvider(
          storage,
          importer,
          resolver: resolver,
        );
        addTearDown(ytProvider.dispose);
        await ytProvider.load();

        final ytInspection = await ytProvider.inspectInput(
          'https://youtu.be/$_videoId',
        );
        final ytSource = ytInspection.source!;
        final m4a128 = ytSource.formatOptions.firstWhere(
          (f) => f.id == MediaFormatId.m4a,
        );
        const m4a64 = MediaFormatOption(
          id: MediaFormatId.m4a,
          label: 'M4A (AAC)',
          extension: 'm4a',
          mediaKind: MediaTrackKind.audio,
          qualityLabel: '64 kbps',
          bitrateBps: 64000,
          estimatedBytes: 2000000,
          downloadUrl: 'https://rr1.example.com/yt64.m4a',
          mimeType: 'audio/mp4',
        );

        final high = ytProvider.startImport(ytSource, m4a128);
        expect(high.started, isTrue);
        final low = ytProvider.startImport(ytSource, m4a64);
        expect(low.started, isTrue);
        expect(ytProvider.jobs, hasLength(2));
        expect(
          high.job!.effectiveDedupeKey,
          isNot(low.job!.effectiveDedupeKey),
        );

        final lowAgain = ytProvider.startImport(ytSource, m4a64);
        expect(lowAgain.status, ImportStartStatus.alreadyInProgress);
        expect(lowAgain.message, 'هذا الفيديو قيد التنزيل بالفعل');

        await ytProvider.cancel(high.job!.id);
        await ytProvider.cancel(low.job!.id);
        await pumpEventQueue();
        importer.calls.single.completer.completeError(
          const DownloadCancelledException(),
        );
        await pumpEventQueue();
      },
    );

    test(
      'failed and cancelled jobs never block re-downloading the same format',
      () async {
        final source = _directSource(_directMp3Url);
        final format = source.defaultFormat!;

        provider.startDownload(source, format);
        await pumpEventQueue();
        final cancelledJob = provider.jobs.first;
        await provider.cancel(cancelledJob.id);
        expect(cancelledJob.status, ImportStatus.cancelled);
        importer.calls.single.completer.completeError(
          const DownloadCancelledException(),
        );
        await pumpEventQueue();

        final afterCancel = provider.startDownload(source, format);
        expect(afterCancel.started, isTrue);
        await pumpEventQueue();
        expect(importer.calls, hasLength(2));
        importer.calls[1].completer.completeError(
          ImportException(
            ImportFailure(
              code: ImportErrorCode.remoteHttpError,
              stage: 'downloading',
              userMessage: 'فشل',
              debugMessage: 'HTTP 500',
              originalExceptionType: 'HttpException',
              isRetryable: true,
              httpStatus: 500,
            ),
          ),
        );
        await pumpEventQueue();
        expect(afterCancel.job!.status, ImportStatus.failed);

        final afterFailure = provider.startDownload(source, format);
        expect(afterFailure.started, isTrue);
        expect(provider.jobs, hasLength(3));
        await pumpEventQueue();
        expect(importer.calls, hasLength(3));
        importer.calls[2].completer.complete(_result('/tmp/retry.mp3'));
        await pumpEventQueue();
        expect(afterFailure.job!.status, ImportStatus.completed);
      },
    );

    test('LibraryProvider skips duplicate videoId+extension entries on forceRedownload', () async {
      final library = LibraryProvider(MusicScannerService(), storage);
      final firstAdded = await library.addImportedTrack(
        filePath: '/data/melo_imports/Song [$_videoId].m4a',
        title: 'Song',
      );
      expect(firstAdded, isTrue);

      final secondAdded = await library.addImportedTrack(
        filePath: '/data/melo_imports/Song [$_videoId] (2).m4a',
        title: 'Song',
      );
      expect(secondAdded, isFalse);
      expect(library.tracks, hasLength(1));
    });

    test(
      'retry after cancel ignores stale callbacks from old attempt',
      () async {
        final source = _directSource(_directMp3Url);
        provider.startDownload(source, source.defaultFormat!);
        await pumpEventQueue();
        final firstCall = importer.calls.first;
        final job = provider.jobs.first;

        await provider.cancel(job.id);
        expect(job.status, ImportStatus.cancelled);
        provider.retry(job.id);
        expect(job.status, ImportStatus.received);

        firstCall.onProgress(
          const DownloadProgress(bytesReceived: 50, totalBytes: 100),
        );
        expect(job.status, ImportStatus.received);

        firstCall.completer.completeError(const DownloadCancelledException());
        await pumpEventQueue();
        await pumpEventQueue();

        expect(importer.calls, hasLength(2));
        importer.calls[1].completer.complete(_result('/tmp/fresh.mp3'));
        await pumpEventQueue();
        expect(job.status, ImportStatus.completed);
      },
    );

    test('asks before mobile data and respects notification cancel', () async {
      final notifications = _FakeNotifications();
      final fresh = ImportProvider(
        storage,
        importer,
        resolver: resolver,
        notifications: notifications,
        networkInfo: _FakeNetwork(mobile: true),
      );
      addTearDown(fresh.dispose);
      addTearDown(notifications.dispose);
      await fresh.load();

      final source = _directSource(_directMp3Url);
      fresh.startDownload(source, source.defaultFormat!);
      await pumpEventQueue();
      expect(fresh.mobileDataPromptActive, isTrue);
      fresh.resolveMobileDataPrompt(true);
      await pumpEventQueue();
      expect(importer.calls, hasLength(1));

      notifications.pressCancel();
      await pumpEventQueue();
      expect(fresh.jobs.first.status, ImportStatus.cancelled);
    });

    test(
      'mux stage exposes determinate 0-100% progress in job and notification',
      () async {
        final notifications = _FakeNotifications();
        final fresh = ImportProvider(
          storage,
          importer,
          resolver: resolver,
          notifications: notifications,
          progressInterval: const Duration(milliseconds: 5),
        );
        addTearDown(fresh.dispose);
        addTearDown(notifications.dispose);
        await fresh.load();

        final source = _directSource(_directMp3Url);
        fresh.startDownload(source, source.defaultFormat!);
        await pumpEventQueue();

        final call = importer.calls.single;
        final job = fresh.jobs.first;
        call.onStageChanged(ImporterStage.muxing);

        expect(job.status, ImportStatus.muxing);
        expect(job.progress, 0.0);

        call.onMuxProgress!(0.25);
        expect(job.status, ImportStatus.muxing);
        expect(job.progress, 0.25);

        await Future<void>.delayed(const Duration(milliseconds: 25));
        expect(notifications.shown.last, contains('25%'));
        expect(notifications.shown.last, contains('دمج'));

        call.onMuxProgress!(0.6);
        await Future<void>.delayed(const Duration(milliseconds: 25));
        expect(job.progress, 0.6);
        expect(notifications.shown.last, contains('60%'));

        call.onMuxProgress!(1.0);
        await Future<void>.delayed(const Duration(milliseconds: 25));
        expect(job.progress, 1.0);
        expect(notifications.shown.last, contains('100%'));

        call.completer.completeError(const DownloadCancelledException());
        await pumpEventQueue();
      },
    );

    test(
      'cancel during mux asks the importer to stop FFmpeg and marks cancelled',
      () async {
        final source = _directSource(_directMp3Url);
        provider.startDownload(source, source.defaultFormat!);
        await pumpEventQueue();

        final call = importer.calls.single;
        final job = provider.jobs.first;
        call.onStageChanged(ImporterStage.muxing);
        call.onMuxProgress!(0.4);
        expect(job.progress, 0.4);

        await provider.cancel(job.id);

        expect(job.status, ImportStatus.cancelled);
        expect(job.progress, isNull);
        expect(importer.cancelMuxCalls, [job.id]);
        expect(call.isCancelled(), isTrue);
      },
    );

    test('saving stage reports sub-stage percent in job and notification, then switches to indexing', () async {
      final notifications = _FakeNotifications();
      final fresh = ImportProvider(
        storage,
        importer,
        resolver: resolver,
        notifications: notifications,
        progressInterval: const Duration(milliseconds: 5),
      );
      addTearDown(fresh.dispose);
      addTearDown(notifications.dispose);
      await fresh.load();

      final source = _directSource(_directMp3Url);
      fresh.startDownload(source, source.defaultFormat!);
      await pumpEventQueue();

      final call = importer.calls.single;
      final job = fresh.jobs.first;
      call.onStageChanged(ImporterStage.downloading);
      call.onProgress(
        const DownloadProgress(bytesReceived: 4096, totalBytes: 4096),
      );
      expect(job.progress, 1.0);

      // Entering saving resets progress instead of staying stuck at 100%.
      call.onStageChanged(ImporterStage.saving);
      expect(job.status, ImportStatus.saving);
      expect(job.progress, 0.0);

      call.onSaveProgress!(0.4);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(job.status, ImportStatus.saving);
      expect(job.progress, 0.4);
      expect(notifications.shown.last, contains('40%'));
      expect(notifications.shown.last, contains('جار الحفظ في مجلد Voxa'));
      expect(notifications.shownProgress.last, closeTo(0.4, 0.001));
      expect(notifications.shownIndeterminate.last, isFalse);

      call.onSaveProgress!(0.75);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(job.progress, 0.75);
      expect(notifications.shown.last, contains('75%'));

      call.completer.complete(_result('/tmp/saved.mp3'));
      await pumpEventQueue();
      await pumpEventQueue();
      expect(job.status, ImportStatus.completed);
      expect(job.progress, isNull);
      expect(
        notifications.shown.any((s) => s.contains('جار إضافة للمكتبة...')),
        isTrue,
      );
    });

    test('job completes after library insert without waiting for heavy library cache write', () async {
      final cacheStorage = _SlowLibraryCacheStorage();
      await cacheStorage.init();
      final library = LibraryProvider(MusicScannerService(), cacheStorage);
      final fresh = ImportProvider(storage, importer, resolver: resolver);
      addTearDown(fresh.dispose);
      await fresh.load();
      fresh.onTrackImported = library.addImportedTrack;

      final source = _directSource(_directMp3Url);
      fresh.startDownload(source, source.defaultFormat!);
      await pumpEventQueue();

      final call = importer.calls.single;
      call.onStageChanged(ImporterStage.saving);
      call.onSaveProgress!(0.5);
      call.completer.complete(_result('/data/melo_imports/done.mp3'));
      await pumpEventQueue();
      await pumpEventQueue();

      expect(fresh.jobs.single.status, ImportStatus.completed);
      expect(
        library.trackForLocation('/data/melo_imports/done.mp3'),
        isNotNull,
      );
      await cacheStorage.cacheWriteStarted.future.timeout(
        const Duration(seconds: 1),
      );
      expect(cacheStorage.cacheWriteCalls, 1);
      expect(cacheStorage.releaseCacheWrite.isCompleted, isFalse);
      cacheStorage.releaseCacheWrite.complete();
      await pumpEventQueue();
    });
  });

  group('ShareIntentCoordinator cold & warm start', () {
    testWidgets(
      'handles cold start YouTube share and warm start Direct URL share',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final settings = SettingsProvider(storage)..load();
        final importer = _FakeImporter();
        final resolver = _FakeResolver();
        final imports = ImportProvider(
          storage,
          importer,
          resolver: resolver,
          saveToSharedMusic: () => settings.settings.importSaveToSharedMusic,
        );
        addTearDown(imports.dispose);
        await imports.load();

        final shareService = _FakeShareIntentService()
          ..initial = [
            const SharedMediaInput(
              value: 'https://youtu.be/$_videoId?si=cold',
              type: SharedMediaType.text,
              mimeType: 'text/plain',
            ),
          ];

        final navKey = GlobalKey<NavigatorState>();
        final msgKey = GlobalKey<ScaffoldMessengerState>();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: settings),
              ChangeNotifierProvider.value(value: imports),
            ],
            child: MaterialApp(
              navigatorKey: navKey,
              scaffoldMessengerKey: msgKey,
              home: const Scaffold(body: Text('Home')),
            ),
          ),
        );

        final coordinator = ShareIntentCoordinator(
          service: shareService,
          imports: imports,
          settings: settings,
          navigatorKey: navKey,
          messengerKey: msgKey,
        );
        addTearDown(coordinator.dispose);
        await coordinator.start();
        await tester.pumpAndSettle();

        // Cold start YouTube share: opened ImportCenterScreen with preview only, no download!
        expect(find.byType(ImportCenterScreen), findsOneWidget);
        expect(imports.activePreview?.type, MediaSourceType.youtubeLink);
        expect(importer.calls, isEmpty);
        expect(find.text('المصدر غير مدعوم'), findsOneWidget);

        // Warm start Direct MP3 share with autoStartOnShare = true:
        // opens format picker FIRST instead of bypassing it!
        shareService.controller.add(const [
          SharedMediaInput(
            value: _directMp3Url,
            type: SharedMediaType.text,
            mimeType: 'text/plain',
          ),
        ]);
        await tester.pumpAndSettle();

        expect(importer.calls, isEmpty);
        expect(find.text('اختر الصيغة للتنزيل'), findsOneWidget);

        await tester.tap(find.text('MP3').last);
        await tester.pump();
        await tester.tap(find.text('بدء التنزيل'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(importer.calls, hasLength(1));
        expect(importer.calls.single.source.normalizedUrl, _directMp3Url);
        importer.calls.single.completer.complete(_result('/tmp/warm.mp3'));
        await tester.pumpAndSettle();
      },
    );

    test(
      'multi-item share respects autoStartDirect: false and does not auto-download',
      () async {
        const secondUrl = 'https://example.com/audio/second.mp3';
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final importer = _FakeImporter();
        final resolver = _FakeResolver();
        final imports = ImportProvider(
          storage,
          importer,
          resolver: resolver,
        );
        addTearDown(imports.dispose);
        await imports.load();

        final results = await imports.handleSharedInputs(
          const [
            SharedMediaInput(
              value: _directMp3Url,
              type: SharedMediaType.text,
              mimeType: 'text/plain',
            ),
            SharedMediaInput(
              value: secondUrl,
              type: SharedMediaType.text,
              mimeType: 'text/plain',
            ),
          ],
          autoStartDirect: false,
        );

        expect(results, hasLength(2));
        expect(results.every((r) => r.source?.isDownloadable == true), isTrue);
        expect(importer.calls, isEmpty);
      },
    );

    test(
      'keeps bytesReceived and progress monotonic when a retry emits lower values',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final importer = _FakeImporter();
        final resolver = _FakeResolver();
        final imports = ImportProvider(
          storage,
          importer,
          resolver: resolver,
        );
        addTearDown(imports.dispose);
        await imports.load();

        final source = _directSource(_directMp3Url);
        final job = imports.startDownload(source, source.formatOptions.first).job;
        expect(job, isNotNull);
        await pumpEventQueue();
        expect(importer.calls, hasLength(1));

        final call = importer.calls.single;
        call.onStageChanged(ImporterStage.downloading);
        call.onProgress(
          const DownloadProgress(bytesReceived: 2800, totalBytes: 4096),
        );
        expect(job!.bytesReceived, 2800);
        expect(job.totalBytes, 4096);
        expect(job.progress, closeTo(2800 / 4096, 0.001));

        call.onProgress(
          const DownloadProgress(bytesReceived: 1000, totalBytes: 2048),
        );
        expect(job.bytesReceived, 2800);
        expect(job.totalBytes, 4096);
        expect(job.progress, closeTo(2800 / 4096, 0.001));

        call.completer.complete(_result('/tmp/monotonic.mp3'));
        await pumpEventQueue();
      },
    );

    test(
      'multi-file notification shows expanded list of all active files and overall progress',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final importer = _FakeImporter();
        final resolver = _FakeResolver();
        final notifications = _FakeNotifications();
        final imports = ImportProvider(
          storage,
          importer,
          resolver: resolver,
          notifications: notifications,
          maxConcurrentAudioDownloads: () => 2,
          maxConcurrentVideoDownloads: () => 2,
        );
        addTearDown(imports.dispose);
        await imports.load();

        final s1 = _directSource('https://example.com/a.mp3');
        final s2 = _directSource('https://example.com/b.mp3');
        imports.startDownload(s1, s1.formatOptions.first);
        imports.startDownload(s2, s2.formatOptions.first);
        await pumpEventQueue();
        expect(importer.calls, hasLength(2));

        importer.calls[0].onStageChanged(ImporterStage.downloading);
        importer.calls[0].onProgress(
          const DownloadProgress(bytesReceived: 2048, totalBytes: 4096),
        );
        importer.calls[1].onStageChanged(ImporterStage.downloading);
        importer.calls[1].onProgress(
          const DownloadProgress(bytesReceived: 1024, totalBytes: 4096),
        );
        await Future<void>.delayed(const Duration(milliseconds: 250));

        expect(notifications.shown, isNotEmpty);
        expect(notifications.shown.last, contains('2 ملفات'));
        expect(notifications.shownExpanded.last, isNotNull);
        expect(notifications.shownExpanded.last!, contains('50%'));
        expect(notifications.shownExpanded.last!, contains('25%'));
        expect(notifications.shownIndeterminate.last, isFalse);
        expect(notifications.shownProgress.last, closeTo(0.375, 0.01));

        for (final c in importer.calls) {
          c.completer.complete(_result('/tmp/done.mp3'));
        }
        await pumpEventQueue();
      },
    );
  });

  group('ImportCenterScreen & FormatSelectorSheet UI', () {
    testWidgets('YouTube preview shows honest message and NO progress bar', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.init();
      final imports = ImportProvider(
        storage,
        _FakeImporter(),
        resolver: _FakeResolver(),
      );
      addTearDown(imports.dispose);
      await imports.load();

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: imports,
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: ImportCenterScreen(),
            ),
          ),
        ),
      );

      await tester.enterText(
        find.byType(TextField),
        'https://youtu.be/$_videoId?t=45',
      );
      await tester.tap(find.text('معاينة الوسائط'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('YouTube لا يوفّر تنزيلًا مباشرًا داخل Voxa'),
        findsOneWidget,
      );
      expect(find.text('المصدر غير مدعوم'), findsOneWidget);
      expect(find.text('اختيار جودة التنزيل'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets(
      'ActiveJobCard shows saving sub-stage percent and determinate progress',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final importer = _FakeImporter();
        final resolver = _FakeResolver();
        final imports = ImportProvider(storage, importer, resolver: resolver);
        addTearDown(imports.dispose);
        await imports.load();

        final source = _directSource(_directMp3Url);
        imports.startDownload(source, source.defaultFormat!);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: imports,
            child: const MaterialApp(
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: ImportCenterScreen(),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(importer.calls, hasLength(1));

        final call = importer.calls.single;
        call.onStageChanged(ImporterStage.saving);
        call.onSaveProgress!(0.42);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          find.textContaining('جار الحفظ في مجلد Voxa... 42%'),
          findsOneWidget,
        );
        final bar = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(bar.value, closeTo(0.42, 0.001));

        call.completer.complete(_result('/tmp/saved_ui.mp3'));
        await tester.pumpAndSettle();
        expect(imports.jobs.single.status, ImportStatus.completed);
      },
    );

    testWidgets(
      'Direct MP4 preview opens FormatSelectorSheet with dynamic options',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final importer = _FakeImporter();
        final resolver = _FakeResolver()
          ..responses[_directMp4Url] = _directSource(_directMp4Url, ext: 'mp4');
        final imports = ImportProvider(storage, importer, resolver: resolver);
        addTearDown(imports.dispose);
        await imports.load();
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: imports,
            child: const MaterialApp(
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: ImportCenterScreen(),
              ),
            ),
          ),
        );

        await tester.enterText(find.byType(TextField), _directMp4Url);
        await tester.tap(find.text('معاينة الوسائط'));
        await tester.pumpAndSettle();

        expect(find.text('متاح للتنزيل'), findsOneWidget);
        expect(find.text('اختيار جودة التنزيل'), findsOneWidget);

        await tester.tap(find.text('اختيار جودة التنزيل'));
        await tester.pumpAndSettle();

        expect(find.text('اختر الصيغة للتنزيل'), findsOneWidget);
        expect(find.text('تنزيل الصوت'), findsOneWidget);
        expect(find.text('تنزيل الفيديو'), findsOneWidget);
        expect(find.text('M4A (صوت فقط)'), findsOneWidget);
        expect(find.text('MP4'), findsOneWidget);
        expect(find.text('MP3'), findsNothing);

        await tester.tap(find.text('MP4'));
        await tester.pump();
        await tester.tap(find.text('بدء التنزيل'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(importer.calls, hasLength(1));
        expect(importer.calls.single.format.id, MediaFormatId.mp4);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        importer.calls.single.completer.complete(
          _result('/tmp/clip.mp4', ext: 'mp4'),
        );
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'FormatSelectorSheet lists every audio bitrate and flags muxed vs video-only rows',
      (tester) async {
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: _canonicalYt,
          normalizedUrl: _canonicalYt,
          videoId: _videoId,
          title: 'فيديو متعدد الجودات',
          duration: Duration(minutes: 3),
          isDownloadable: true,
          formatOptions: [
            MediaFormatOption(
              id: MediaFormatId.m4a,
              label: 'M4A (AAC)',
              extension: 'm4a',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '128 kbps',
              bitrateBps: 128000,
              estimatedBytes: 3000000,
              downloadUrl: 'https://rr1.example.com/a128.m4a',
            ),
            MediaFormatOption(
              id: MediaFormatId.m4a,
              label: 'M4A (AAC)',
              extension: 'm4a',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '64 kbps',
              bitrateBps: 64000,
              estimatedBytes: 1500000,
              downloadUrl: 'https://rr1.example.com/a64.m4a',
            ),
            MediaFormatOption(
              id: MediaFormatId.webm,
              label: 'WebM (Opus)',
              extension: 'webm',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '160 kbps',
              bitrateBps: 160000,
              estimatedBytes: 3600000,
              downloadUrl: 'https://rr1.example.com/a160.webm',
            ),
            MediaFormatOption(
              id: MediaFormatId.mp4,
              label: 'MP4 (720p)',
              extension: 'mp4',
              mediaKind: MediaTrackKind.audioAndVideo,
              qualityLabel: '720p',
              estimatedBytes: 20000000,
              downloadUrl: 'https://rr1.example.com/v720.mp4',
            ),
            MediaFormatOption(
              id: MediaFormatId.mp4,
              label: 'MP4 (1080p)',
              extension: 'mp4',
              mediaKind: MediaTrackKind.audioAndVideo,
              qualityLabel: '1080p',
              estimatedBytes: 42000000,
              needsMux: true,
              downloadUrl: 'https://rr1.example.com/v1080.mp4',
              muxAudioUrl: 'https://rr1.example.com/a128.m4a',
              muxAudioEstimatedBytes: 3000000,
            ),
          ],
        );
        MediaFormatOption? selected;
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () async {
                      selected = await FormatSelectorSheet.show(
                        context,
                        source: source,
                      );
                    },
                    child: const Text('فتح الصيغ'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('فتح الصيغ'));
        await tester.pumpAndSettle();

        expect(find.text('تنزيل الصوت'), findsOneWidget);
        expect(find.text('تنزيل الفيديو'), findsOneWidget);
        expect(find.text('3 صيغة صوتية • 2 فيديو'), findsOneWidget);
        expect(find.text('M4A (AAC)'), findsNWidgets(2));
        expect(find.text('WebM (Opus)'), findsOneWidget);
        expect(find.text('MP4 (720p)'), findsOneWidget);
        expect(find.text('MP4 (1080p)'), findsOneWidget);
        expect(find.textContaining('دمج'), findsOneWidget);
        expect(
          find.textContaining('الأفضل للتشغيل على الهاتف'),
          findsNWidgets(2),
        );
        expect(
          find.textContaining('الأفضل للتشغيل على الهاتف • Opus'),
          findsOneWidget,
        );
        expect(find.textContaining(RegExp(r'جودة عادية$')), findsOneWidget);

        await tester.tap(find.text('MP4 (1080p)'));
        await tester.pump();
        await tester.tap(find.text('بدء التنزيل'));
        await tester.pumpAndSettle();

        expect(selected?.qualityLabel, '1080p');
        expect(selected?.needsMux, isTrue);
        expect(selected?.muxAudioUrl, 'https://rr1.example.com/a128.m4a');
      },
    );

    testWidgets(
      'FormatSelectorSheet maps audio bitrates to Arabic labels and adds Opus note for WebM',
      (tester) async {
        const source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: _canonicalYt,
          normalizedUrl: _canonicalYt,
          videoId: _videoId,
          title: 'تسميات الصوت',
          isDownloadable: true,
          formatOptions: [
            MediaFormatOption(
              id: MediaFormatId.m4a,
              label: 'M4A (AAC)',
              extension: 'm4a',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '48 kbps',
              bitrateBps: 48000,
              estimatedBytes: 1000000,
              downloadUrl: 'https://rr1.example.com/a48.m4a',
            ),
            MediaFormatOption(
              id: MediaFormatId.m4a,
              label: 'M4A (AAC)',
              extension: 'm4a',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '64 kbps',
              bitrateBps: 64000,
              estimatedBytes: 1200000,
              downloadUrl: 'https://rr1.example.com/a64.m4a',
            ),
            MediaFormatOption(
              id: MediaFormatId.webm,
              label: 'WebM (Opus)',
              extension: 'webm',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '96 kbps',
              bitrateBps: 96000,
              estimatedBytes: 1600000,
              downloadUrl: 'https://rr1.example.com/a96.webm',
            ),
            MediaFormatOption(
              id: MediaFormatId.m4a,
              label: 'M4A (AAC)',
              extension: 'm4a',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '128 kbps',
              bitrateBps: 128000,
              estimatedBytes: 2000000,
              downloadUrl: 'https://rr1.example.com/a128.m4a',
            ),
            MediaFormatOption(
              id: MediaFormatId.webm,
              label: 'WebM (Opus)',
              extension: 'webm',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '160 kbps',
              bitrateBps: 160000,
              estimatedBytes: 2400000,
              downloadUrl: 'https://rr1.example.com/a160.webm',
            ),
            MediaFormatOption(
              id: MediaFormatId.m4a,
              label: 'M4A (AAC)',
              extension: 'm4a',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '192 kbps',
              bitrateBps: 192000,
              estimatedBytes: 3000000,
              downloadUrl: 'https://rr1.example.com/a192.m4a',
            ),
            MediaFormatOption(
              id: MediaFormatId.webm,
              label: 'WebM (Opus)',
              extension: 'webm',
              mediaKind: MediaTrackKind.audio,
              qualityLabel: '256 kbps',
              bitrateBps: 256000,
              estimatedBytes: 4000000,
              downloadUrl: 'https://rr1.example.com/a256.webm',
            ),
          ],
        );
        tester.view.physicalSize = const Size(900, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () =>
                        FormatSelectorSheet.show(context, source: source),
                    child: const Text('فتح الصيغ'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('فتح الصيغ'));
        await tester.pumpAndSettle();

        expect(find.textContaining(RegExp(r'حجم صغير جدًا$')), findsOneWidget);
        expect(find.textContaining(RegExp(r'جودة عادية$')), findsOneWidget);
        expect(
          find.textContaining(RegExp(r'جودة عادية • Opus$')),
          findsOneWidget,
        );
        expect(
          find.textContaining(RegExp(r'الأفضل للتشغيل على الهاتف$')),
          findsOneWidget,
        );
        expect(
          find.textContaining(RegExp(r'الأفضل للتشغيل على الهاتف • Opus$')),
          findsOneWidget,
        );
        expect(find.textContaining(RegExp(r'جودة عالية$')), findsOneWidget);
        expect(
          find.textContaining(RegExp(r'جودة عالية • Opus$')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'FormatSelectorSheet renders all 6 video rows from the full resolver fixture',
      (tester) async {
        final resolved = YouTubeResolutionResult.fromNativeMap({
          'title': 'فيديو كامل',
          'author': 'قناة',
          'durationMs': 180000,
          'audioStreams': [
            {
              'url': 'https://rr1.example.com/a1.m4a',
              'mimeType': 'audio/mp4',
              'bitrateKbps': 128,
              'approxBytes': 2000000,
              'isM4a': true,
            },
            {
              'url': 'https://rr1.example.com/a2.m4a',
              'mimeType': 'audio/mp4',
              'bitrateKbps': 64,
              'approxBytes': 1000000,
              'isM4a': true,
            },
            {
              'url': 'https://rr1.example.com/a3.webm',
              'mimeType': 'audio/webm',
              'bitrateKbps': 160,
              'approxBytes': 2500000,
              'isM4a': false,
            },
            {
              'url': 'https://rr1.example.com/a4.webm',
              'mimeType': 'audio/webm',
              'bitrateKbps': 96,
              'approxBytes': 1500000,
              'isM4a': false,
            },
            {
              'url': 'https://rr1.example.com/a5.webm',
              'mimeType': 'audio/webm',
              'bitrateKbps': 48,
              'approxBytes': 750000,
              'isM4a': false,
            },
          ],
          'videoStreams': [
            {
              'url': 'https://rr1.example.com/v1440.mp4',
              'mimeType': 'video/mp4',
              'heightP': 1440,
              'approxBytes': 50000000,
              'isVideoOnly': true,
            },
            {
              'url': 'https://rr1.example.com/v1080_muxed.mp4',
              'mimeType': 'video/mp4',
              'heightP': 1080,
              'approxBytes': 30000000,
              'isVideoOnly': false,
            },
            {
              'url': 'https://rr1.example.com/v1080_only.mp4',
              'mimeType': 'video/mp4',
              'heightP': 1080,
              'approxBytes': 25000000,
              'isVideoOnly': true,
            },
            {
              'url': 'https://rr1.example.com/v720_muxed.mp4',
              'mimeType': 'video/mp4',
              'heightP': 720,
              'approxBytes': 18000000,
              'isVideoOnly': false,
            },
            {
              'url': 'https://rr1.example.com/v720_only.mp4',
              'mimeType': 'video/mp4',
              'heightP': 720,
              'approxBytes': 15000000,
              'isVideoOnly': true,
            },
            {
              'url': 'https://rr1.example.com/v480_only.mp4',
              'mimeType': 'video/mp4',
              'heightP': 480,
              'approxBytes': 8000000,
              'isVideoOnly': true,
            },
          ],
        });
        final options = SourceResolver.buildYouTubeFormatOptions(
          resolved,
          canExtractM4a: true,
        );
        final source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: _canonicalYt,
          normalizedUrl: _canonicalYt,
          videoId: _videoId,
          title: resolved.title,
          duration: const Duration(milliseconds: 180000),
          isDownloadable: true,
          formatOptions: options,
        );
        MediaFormatOption? selected;
        tester.view.physicalSize = const Size(1000, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () async {
                      selected = await FormatSelectorSheet.show(
                        context,
                        source: source,
                      );
                    },
                    child: const Text('فتح الصيغ'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('فتح الصيغ'));
        await tester.pumpAndSettle();

        expect(find.text('3 صيغة صوتية • 4 فيديو'), findsOneWidget);
        expect(find.text('تنزيل الفيديو'), findsOneWidget);
        expect(find.text('M4A (AAC)'), findsOneWidget);
        expect(find.text('WebM (Opus)'), findsOneWidget);
        expect(find.text('MP4 (1440p)'), findsOneWidget);
        expect(find.text('MP4 (1080p)'), findsOneWidget);
        expect(find.text('MP4 (720p)'), findsOneWidget);
        expect(find.text('MP4 (480p)'), findsOneWidget);
        expect(find.textContaining('دمج'), findsNWidgets(2));

        await tester.tap(find.text('MP4 (1440p)'));
        await tester.pump();
        await tester.tap(find.text('بدء التنزيل'));
        await tester.pumpAndSettle();
        expect(selected?.needsMux, isTrue);
        expect(selected?.qualityLabel, '1440p');
        expect(selected?.muxAudioUrl, 'https://rr1.example.com/a1.m4a');
      },
    );

    testWidgets(
      'FormatSelectorSheet shows avc1 video-only as muxable and hides vp9 rows',
      (tester) async {
        final resolved = YouTubeResolutionResult.fromNativeMap({
          'title': 'فيديو بترميزات مختلفة',
          'author': 'قناة',
          'durationMs': 180000,
          'audioStreams': [
            {
              'url': 'https://rr1.example.com/a128.m4a',
              'mimeType': 'audio/mp4',
              'bitrateKbps': 128,
              'approxBytes': 2000000,
              'isM4a': true,
            },
            {
              'url': 'https://rr1.example.com/a160.webm',
              'mimeType': 'audio/webm',
              'bitrateKbps': 160,
              'approxBytes': 2500000,
              'isM4a': false,
            },
          ],
          'videoStreams': [
            {
              'url': 'https://rr1.example.com/v720_vp9.webm',
              'mimeType': 'video/webm',
              'heightP': 720,
              'approxBytes': 12000000,
              'isVideoOnly': true,
              'codecs': 'vp9',
              'isMuxable': false,
            },
            {
              'url': 'https://rr1.example.com/v720_avc.mp4',
              'mimeType': 'video/mp4',
              'heightP': 720,
              'approxBytes': 15000000,
              'isVideoOnly': true,
              'codecs': 'avc1.4d401f',
              'isMuxable': true,
            },
            {
              'url': 'https://rr1.example.com/v1080_vp9.webm',
              'mimeType': 'video/webm',
              'heightP': 1080,
              'approxBytes': 25000000,
              'isVideoOnly': true,
              'codecs': 'vp9',
              'isMuxable': false,
            },
          ],
        });
        final options = SourceResolver.buildYouTubeFormatOptions(
          resolved,
          canExtractM4a: true,
        );
        final source = ResolvedMediaSource(
          type: MediaSourceType.youtubeLink,
          rawInput: _canonicalYt,
          normalizedUrl: _canonicalYt,
          videoId: _videoId,
          title: resolved.title,
          duration: const Duration(milliseconds: 180000),
          isDownloadable: true,
          formatOptions: options,
        );
        MediaFormatOption? selected;
        tester.view.physicalSize = const Size(1000, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () async {
                      selected = await FormatSelectorSheet.show(
                        context,
                        source: source,
                      );
                    },
                    child: const Text('فتح الصيغ'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('فتح الصيغ'));
        await tester.pumpAndSettle();

        expect(find.text('2 صيغة صوتية • 1 فيديو'), findsOneWidget);
        expect(find.text('MP4 (720p)'), findsOneWidget);
        // VP9 video-only streams cannot be muxed with AAC on this device, so
        // they are hidden instead of offered as selectable options.
        expect(find.text('WebM (1080p)'), findsNothing);
        expect(find.text('WebM (720p)'), findsNothing);
        expect(find.text('غير مدعوم على هذا الجهاز'), findsNothing);
        expect(find.textContaining('صيغة فيديو غير متاحة'), findsOneWidget);
        expect(find.textContaining('دمج'), findsOneWidget);
        expect(find.text('اختر الصيغة للتنزيل'), findsOneWidget);

        await tester.tap(find.text('MP4 (720p)'));
        await tester.pump();
        await tester.tap(find.text('بدء التنزيل'));
        await tester.pumpAndSettle();
        expect(selected?.needsMux, isTrue);
        expect(selected?.unsupportedForMux, isFalse);
        expect(selected?.isSupported, isTrue);
        expect(selected?.muxAudioUrl, 'https://rr1.example.com/a128.m4a');
      },
    );

    testWidgets(
      'Downloadable YouTube preview shows Audio/Video format sections',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final importer = _FakeImporter();
        final resolver = _FakeResolver()..youtubeDownloadable = true;
        final imports = ImportProvider(storage, importer, resolver: resolver);
        addTearDown(imports.dispose);
        await imports.load();
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: imports,
            child: const MaterialApp(
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: ImportCenterScreen(),
              ),
            ),
          ),
        );

        await tester.enterText(
          find.byType(TextField),
          'https://youtu.be/$_videoId?t=10',
        );
        await tester.tap(find.text('معاينة الوسائط'));
        await tester.pumpAndSettle();

        expect(find.text('متاح للتنزيل'), findsOneWidget);
        expect(find.text('افتح في YouTube'), findsNothing);
        expect(find.text('اختيار جودة التنزيل'), findsOneWidget);
        expect(find.text('2 صيغ صوتية • 1 فيديو'), findsOneWidget);
        // Primary button must NOT bypass format selection.
        expect(find.text('تنزيل (M4A (AAC))'), findsNothing);

        // Open FormatSelectorSheet and tap MP4 (720p) directly to start download.
        await tester.tap(find.text('اختيار جودة التنزيل'));
        await tester.pumpAndSettle();

        expect(find.text('اختر الصيغة للتنزيل'), findsOneWidget);
        expect(find.text('تنزيل الصوت'), findsOneWidget);
        expect(find.text('تنزيل الفيديو'), findsOneWidget);
        expect(find.text('M4A (AAC)'), findsOneWidget);
        expect(find.text('WebM (Opus)'), findsOneWidget);
        expect(find.text('MP4 (720p)'), findsOneWidget);
        expect(find.text('1 صيغة صوتية • 1 فيديو'), findsNothing);
        expect(find.text('2 صيغة صوتية • 1 فيديو'), findsOneWidget);

        await tester.tap(find.text('MP4 (720p)'));
        await tester.pump();
        await tester.tap(find.text('بدء التنزيل'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(importer.calls, hasLength(1));
        expect(importer.calls.single.format.id, MediaFormatId.mp4);
        expect(
          importer.calls.single.format.downloadUrl,
          'https://rr1.example.com/yt720.mp4',
        );

        importer.calls.single.completer.complete(
          _result('/tmp/yt720.mp4', ext: 'mp4'),
        );
        await tester.pumpAndSettle();
      },
    );

    test('formatPreviewCountsSummary formats 2 audio + 1 video cleanly', () {
      const source = ResolvedMediaSource(
        type: MediaSourceType.youtubeLink,
        rawInput: _canonicalYt,
        normalizedUrl: _canonicalYt,
        videoId: _videoId,
        title: 'Test',
        isDownloadable: true,
        formatOptions: [
          MediaFormatOption(
            id: MediaFormatId.m4a,
            label: 'M4A (AAC)',
            extension: 'm4a',
            mediaKind: MediaTrackKind.audio,
          ),
          MediaFormatOption(
            id: MediaFormatId.webm,
            label: 'WebM (Opus)',
            extension: 'webm',
            mediaKind: MediaTrackKind.audio,
          ),
          MediaFormatOption(
            id: MediaFormatId.mp4,
            label: 'MP4 (720p)',
            extension: 'mp4',
            mediaKind: MediaTrackKind.audioAndVideo,
          ),
        ],
      );
      expect(formatPreviewCountsSummary(source), '2 صيغ صوتية • 1 فيديو');
    });

    testWidgets(
      'SettingsScreen includes experimental YouTube download toggle and persists it',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final settings = SettingsProvider(storage)..load();
        final library = LibraryProvider(MusicScannerService(), storage);

        expect(settings.settings.importEnableYoutubeDownload, isTrue);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: settings),
              ChangeNotifierProvider.value(value: library),
            ],
            child: const MaterialApp(
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(body: SettingsScreen()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggleFinder = find.text('تفعيل تنزيل YouTube (تجريبي)');
        await tester.scrollUntilVisible(toggleFinder, 200);
        await tester.pumpAndSettle();
        expect(toggleFinder, findsOneWidget);

        // Tap the Switch that belongs to the YouTube row, not the last Switch
        // on the page (other sections add switches below it).
        final youtubeSwitch = find.descendant(
          of: find.ancestor(of: toggleFinder, matching: find.byType(Row)).first,
          matching: find.byType(Switch),
        );
        await tester.ensureVisible(youtubeSwitch);
        await tester.pumpAndSettle();
        await tester.tap(youtubeSwitch);
        await tester.pumpAndSettle();

        expect(settings.settings.importEnableYoutubeDownload, isFalse);
      },
    );
  });

  group('ImportCenter redesign states', () {
    test(
      'history revision ignores progress ticks and changes on durable state',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final importer = _FakeImporter();
        final imports = ImportProvider(
          storage,
          importer,
          resolver: _FakeResolver(),
        );
        addTearDown(imports.dispose);
        await imports.load();

        final source = _directSource(_directMp3Url);
        imports.startDownload(source, source.defaultFormat!);
        await pumpEventQueue();
        final before = imports.historyRevision;

        importer.calls.single.onProgress(
          const DownloadProgress(bytesReceived: 1024, totalBytes: 4096),
        );
        expect(imports.historyRevision, before);

        importer.calls.single.completer.complete(_result('/tmp/hist.mp3'));
        await pumpEventQueue();
        expect(imports.historyRevision, greaterThan(before));
      },
    );

    Future<({ImportProvider imports, _FakeImporter importer})> pumpCenter(
      WidgetTester tester, {
      List<ImportJob> jobs = const [],
      Set<String> missing = const {},
    }) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.init();
      final importer = _FakeImporter()..missing.addAll(missing);
      final imports = ImportProvider(
        storage,
        importer,
        resolver: _FakeResolver(),
      );
      addTearDown(imports.dispose);
      await imports.load();
      imports.jobs.addAll(jobs);
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: imports,
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: ImportCenterScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (imports: imports, importer: importer);
    }

    testWidgets('empty center shows guidance, status, and RTL layout', (
      tester,
    ) async {
      await pumpCenter(tester);

      expect(find.text('لا توجد عمليات استيراد'), findsOneWidget);
      expect(
        find.text('ابدأ بإضافة رابط وسائط أو مشاركة ملف لاستيراده إلى Voxa.'),
        findsOneWidget,
      );
      expect(find.text('لا توجد عمليات تنزيل جارية'), findsOneWidget);
      expect(find.text('لا توجد تنزيلات نشطة'), findsOneWidget);
      expect(find.text('ألصق رابط الوسائط هنا...'), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byType(ImportCenterScreen))),
        TextDirection.rtl,
      );
    });

    testWidgets('removing history keeps the saved media file', (tester) async {
      final ctx = await pumpCenter(tester, jobs: [_historyJob(id: 'h1')]);

      await tester.tap(find.byTooltip('إزالة من السجل'));
      await tester.pumpAndSettle();

      expect(ctx.imports.byId('h1'), isNull);
      expect(ctx.importer.deleted, isEmpty);
      expect(
        find.text('أُزيل العنصر من السجل. الملف المحفوظ ما زال متاحًا.'),
        findsOneWidget,
      );
    });

    testWidgets('deleting the media file requires confirmation', (
      tester,
    ) async {
      final ctx = await pumpCenter(tester, jobs: [_historyJob(id: 'h1')]);

      await tester.tap(find.byTooltip('حذف الملف الصوتي'));
      await tester.pumpAndSettle();
      expect(find.text('حذف الملف الصوتي'), findsOneWidget);

      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(ctx.importer.deleted, isEmpty);
      expect(ctx.imports.byId('h1'), isNotNull);

      await tester.tap(find.byTooltip('حذف الملف الصوتي'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف'));
      await tester.pumpAndSettle();

      expect(ctx.importer.deleted, contains('/tmp/saved.m4a'));
      expect(ctx.imports.byId('h1'), isNull);
    });

    testWidgets('play is shown for both audio and video history', (
      tester,
    ) async {
      await pumpCenter(
        tester,
        jobs: [
          _historyJob(id: 'a1'),
          _historyJob(id: 'v1', ext: 'mp4', filePath: '/tmp/clip.mp4'),
        ],
      );

      expect(find.text('تشغيل'), findsNWidgets(2));
      expect(
        find.textContaining('التشغيل داخل Voxa متاح للصوت فقط'),
        findsNothing,
      );
    });

    testWidgets(
      'deleted downloaded videos disappear from history when the screen opens',
      (tester) async {
        const uri = 'content://media/external/video/media/77';
        final ctx = await pumpCenter(
          tester,
          jobs: [
            _historyJob(
              id: 'vid-gone',
              ext: 'mp4',
              filePath: '/tmp/gone-video.mp4',
              mediaStoreUri: uri,
            ),
            _historyJob(id: 'audio-alive'),
          ],
          missing: {'/tmp/gone-video.mp4', uri},
        );

        expect(ctx.imports.byId('vid-gone'), isNull);
        expect(ctx.imports.byId('audio-alive'), isNotNull);
        expect(find.text('عنصر محفوظ vid-gone'), findsNothing);
        expect(find.text('عنصر محفوظ audio-alive'), findsOneWidget);
      },
    );

    testWidgets('deleted downloaded videos disappear when the app resumes', (
      tester,
    ) async {
      const uri = 'content://media/external/video/media/78';
      final ctx = await pumpCenter(
        tester,
        jobs: [
          _historyJob(
            id: 'vid-gone',
            ext: 'mp4',
            filePath: '/tmp/gone-video.mp4',
            mediaStoreUri: uri,
          ),
        ],
      );
      expect(ctx.imports.byId('vid-gone'), isNotNull);

      // The user deletes the downloaded video from the device gallery while
      // Voxa is in the background, then returns to the app.
      ctx.importer.missing.addAll({'/tmp/gone-video.mp4', uri});
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(ctx.imports.byId('vid-gone'), isNull);
      expect(find.text('عنصر محفوظ vid-gone'), findsNothing);
    });

    testWidgets(
      'deleted downloaded videos disappear when the Import tab becomes active',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService();
        await storage.init();
        final importer = _FakeImporter();
        final imports = ImportProvider(
          storage,
          importer,
          resolver: _FakeResolver(),
        );
        addTearDown(imports.dispose);
        await imports.load();
        const uri = 'content://media/external/video/media/79';
        imports.jobs.add(
          _historyJob(
            id: 'vid-gone',
            ext: 'mp4',
            filePath: '/tmp/gone-video.mp4',
            mediaStoreUri: uri,
          ),
        );
        final active = ValueNotifier<bool>(false);
        addTearDown(active.dispose);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: imports,
            child: MaterialApp(
              home: ValueListenableBuilder<bool>(
                valueListenable: active,
                builder: (context, isActive, child) =>
                    ImportCenterScreen(active: isActive),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(imports.byId('vid-gone'), isNotNull);

        importer.missing.addAll({'/tmp/gone-video.mp4', uri});
        active.value = true;
        await tester.pumpAndSettle();

        expect(imports.byId('vid-gone'), isNull);
      },
    );
  });
}

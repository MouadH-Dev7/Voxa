import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/services/import_failure.dart';
import '../core/services/import_logger.dart';
import '../core/services/import_notifications.dart';
import '../core/services/media_download_service.dart';
import '../core/services/media_source.dart';
import '../core/services/media_storage_service.dart';
import '../core/services/network_info.dart';
import '../core/services/share_intent_service.dart';
import '../core/services/source_resolver.dart';
import '../core/services/storage_service.dart';
import '../core/services/youtube_url_utils.dart';

/// Complete, explicit lifecycle of an import task.
enum ImportStatus {
  received('received'),
  validating('validating'),
  resolving('resolving'),
  previewReady('preview_ready'),
  awaitingFormat('awaiting_format'),
  downloading('downloading'),
  muxing('muxing'),
  converting('converting'),
  saving('saving'),
  indexing('indexing'),
  completed('completed'),
  failed('failed'),
  cancelled('cancelled');

  final String wireName;
  const ImportStatus(this.wireName);

  static ImportStatus fromWireName(String? raw) {
    switch (raw) {
      case 'queued':
      case 'received':
        return ImportStatus.received;
      case 'validating':
        return ImportStatus.validating;
      case 'resolving':
        return ImportStatus.resolving;
      case 'preview_ready':
      case 'previewReady':
        return ImportStatus.previewReady;
      case 'awaiting_format':
      case 'awaitingFormat':
        return ImportStatus.awaitingFormat;
      case 'downloading':
        return ImportStatus.downloading;
      case 'muxing':
        return ImportStatus.muxing;
      case 'converting':
        return ImportStatus.converting;
      case 'processing':
      case 'saving':
        return ImportStatus.saving;
      case 'indexing':
        return ImportStatus.indexing;
      case 'completed':
        return ImportStatus.completed;
      case 'cancelled':
        return ImportStatus.cancelled;
      case 'failed':
      default:
        return ImportStatus.failed;
    }
  }
}

/// Outcome of queuing an import job.
enum ImportStartStatus {
  started,
  invalid,
  unsupported,
  alreadyDownloaded,
  alreadyInProgress,
}

/// Why an import did or did not queue, plus an Arabic message for the UI.
class ImportStartResult {
  final ImportStartStatus status;
  final String? message;
  final ImportJob? job;

  const ImportStartResult(this.status, {this.message, this.job});

  bool get started => status == ImportStartStatus.started;
}

/// Summary of inspecting a pasted or shared input before downloading.
class ImportInspectionResult {
  final ResolvedMediaSource? source;
  final ImportFailure? failure;

  const ImportInspectionResult({this.source, this.failure});

  bool get ok => source != null && failure == null;
}

/// Callback used during the `indexing` stage to insert the verified audio file
/// into the Voxa local library.
typedef TrackIndexCallback = Future<bool> Function({
  required String filePath,
  required String title,
  String? artist,
  int? durationMs,
  String? mediaStoreUri,
  String? videoId,
  String? formatLabel,
  int? fileSizeBytes,
  bool? isVideo,
});

/// A media import job, also persisted as a history entry.
class ImportJob {
  final String id;
  final String sourceUrl;
  final DateTime createdAt;

  MediaSourceType sourceType;
  String? videoId;
  String? dedupeKey;
  String? title;
  String? artist;
  int? durationMs;
  String? thumbnailUrl;
  String? externalOpenUrl;

  /// Selected format option used when downloading/retrying this job.
  MediaFormatOption? selectedFormat;

  /// Cached source snapshot for retries without re-entering format selection.
  String? resolvedDownloadUrl;
  String? originalExtension;
  String? mimeType;
  bool supportsRange;

  /// Playable location: a filesystem path or `content://` MediaStore URI.
  String? filePath;
  String? extension;

  /// `shared` (`Music/Voxa`) or `private` (app documents).
  String? storageLocation;
  String? mediaStoreUri;
  String? previousPath;

  ImportStatus status;
  double? progress;
  int bytesReceived;
  int? totalBytes;
  double? bytesPerSecond;
  Duration? estimatedRemaining;

  ImportFailure? failure;
  String? error;
  String? debugError;
  DateTime? completedAt;

  /// True when the media file was saved and verified, but automatic library
  /// indexing threw. The job stays [ImportStatus.completed] and can be
  /// re-indexed later with `ImportProvider.retryIndex` without downloading
  /// again.
  bool libraryIndexingFailed;

  /// Arabic warning shown for a completed job whose library indexing failed.
  String? libraryIndexingWarning;

  static const String indexingWarningMessage =
      'حُفظ الملف لكن تعذرت إضافته للمكتبة تلقائيًا';

  ImportJob({
    required this.id,
    required this.sourceUrl,
    required this.createdAt,
    this.sourceType = MediaSourceType.unknown,
    this.videoId,
    this.dedupeKey,
    this.title,
    this.artist,
    this.durationMs,
    this.thumbnailUrl,
    this.externalOpenUrl,
    this.selectedFormat,
    this.resolvedDownloadUrl,
    this.originalExtension,
    this.mimeType,
    this.supportsRange = false,
    this.filePath,
    this.extension,
    this.storageLocation,
    this.mediaStoreUri,
    this.previousPath,
    this.status = ImportStatus.received,
    this.progress,
    this.bytesReceived = 0,
    this.totalBytes,
    this.bytesPerSecond,
    this.estimatedRemaining,
    this.failure,
    this.error,
    this.debugError,
    this.completedAt,
    this.libraryIndexingFailed = false,
    this.libraryIndexingWarning,
  });

  bool get isActive =>
      status == ImportStatus.received ||
      status == ImportStatus.validating ||
      status == ImportStatus.resolving ||
      status == ImportStatus.downloading ||
      status == ImportStatus.muxing ||
      status == ImportStatus.converting ||
      status == ImportStatus.saving ||
      status == ImportStatus.indexing;

  bool get isCompleted => status == ImportStatus.completed;

  bool get canRetry =>
      (status == ImportStatus.failed && (failure?.isRetryable ?? true)) ||
      status == ImportStatus.cancelled;

  bool get isShared => storageLocation == ImportStorageLocation.shared.name;

  String get displayTitle {
    final t = title?.trim() ?? '';
    if (t.isNotEmpty) return t;
    return sourceType == MediaSourceType.youtubeLink
        ? 'فيديو يوتيوب'
        : 'ملف وسائط';
  }

  String get effectiveDedupeKey {
    if ((dedupeKey ?? '').isNotEmpty) return dedupeKey!;
    final fmt = selectedFormat?.id.name ?? 'default';
    final quality = (selectedFormat?.qualityLabel ?? '').trim();
    final suffix = quality.isEmpty ? fmt : '$fmt:$quality';
    if (videoId != null) return 'yt:$videoId:$suffix';
    return '${sourceType.wireName}:$sourceUrl:$suffix';
  }

  ResolvedMediaSource toResolvedSource() {
    final fmt =
        selectedFormat ??
        MediaFormatOption(
          id: MediaFormatId.original,
          label: 'Original',
          extension: originalExtension ?? extension ?? 'm4a',
          mediaKind: MediaTrackKind.audio,
          downloadUrl: resolvedDownloadUrl ?? sourceUrl,
          mimeType: mimeType,
        );
    final hasUrl = (fmt.downloadUrl ?? resolvedDownloadUrl ?? '').isNotEmpty;
    return ResolvedMediaSource(
      type: sourceType == MediaSourceType.unknown
          ? MediaSourceType.directMediaUrl
          : sourceType,
      rawInput: sourceUrl,
      normalizedUrl: resolvedDownloadUrl ?? sourceUrl,
      videoId: videoId,
      title: displayTitle,
      author: artist,
      duration: durationMs == null ? null : Duration(milliseconds: durationMs!),
      thumbnailUrl: thumbnailUrl,
      mimeType: mimeType,
      originalExtension: originalExtension ?? fmt.extension,
      contentLength: totalBytes,
      supportsRange: supportsRange,
      isDownloadable:
          hasUrl &&
          (sourceType != MediaSourceType.youtubeLink || selectedFormat != null),
      externalOpenUrl: externalOpenUrl ?? sourceUrl,
      formatOptions: [fmt],
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'sourceUrl': sourceUrl,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'sourceType': sourceType.wireName,
    'videoId': videoId,
    'dedupeKey': dedupeKey,
    'title': title,
    'artist': artist,
    'durationMs': durationMs,
    'thumbnailUrl': thumbnailUrl,
    'externalOpenUrl': externalOpenUrl,
    'selectedFormat': selectedFormat?.toMap(),
    'resolvedDownloadUrl': resolvedDownloadUrl,
    'originalExtension': originalExtension,
    'mimeType': mimeType,
    'supportsRange': supportsRange,
    'filePath': filePath,
    'extension': extension,
    'storageLocation': storageLocation,
    'mediaStoreUri': mediaStoreUri,
    'previousPath': previousPath,
    'status': status.wireName,
    'progress': progress,
    'bytesReceived': bytesReceived,
    'totalBytes': totalBytes,
    'failure': failure?.toMap(),
    'error': error,
    'debugError': debugError,
    'completedAt': completedAt?.millisecondsSinceEpoch,
    'libraryIndexingFailed': libraryIndexingFailed,
    'libraryIndexingWarning': libraryIndexingWarning,
  };

  factory ImportJob.fromMap(Map<String, dynamic> m) {
    final sourceUrl = (m['sourceUrl'] ?? '').toString();
    final failureMap = m['failure'];
    final failure = failureMap is Map
        ? ImportFailure.fromMap(failureMap.cast<String, dynamic>())
        : null;
    final formatMap = m['selectedFormat'];
    final selectedFormat = formatMap is Map
        ? MediaFormatOption.fromMap(formatMap.cast<String, dynamic>())
        : null;
    final rawType = m['sourceType'] as String?;
    final detectedVideoId =
        m['videoId'] as String? ?? YouTubeUrlUtils.videoIdFromUrl(sourceUrl);
    final sourceType = rawType != null
        ? MediaSourceType.fromWireName(rawType)
        : (detectedVideoId != null
              ? MediaSourceType.youtubeLink
              : MediaSourceType.directMediaUrl);

    return ImportJob(
      id: (m['id'] ?? '').toString(),
      sourceUrl: sourceUrl,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (m['createdAt'] as num?)?.toInt() ?? 0,
      ),
      sourceType: sourceType,
      videoId: detectedVideoId,
      dedupeKey: m['dedupeKey'] as String?,
      title: m['title'] as String?,
      artist: m['artist'] as String?,
      durationMs: (m['durationMs'] as num?)?.toInt(),
      thumbnailUrl: m['thumbnailUrl'] as String?,
      externalOpenUrl: m['externalOpenUrl'] as String?,
      selectedFormat: selectedFormat,
      resolvedDownloadUrl: m['resolvedDownloadUrl'] as String?,
      originalExtension: m['originalExtension'] as String?,
      mimeType: m['mimeType'] as String?,
      supportsRange: (m['supportsRange'] as bool?) ?? false,
      filePath: m['filePath'] as String?,
      extension: m['extension'] as String?,
      storageLocation: m['storageLocation'] as String?,
      mediaStoreUri: m['mediaStoreUri'] as String?,
      previousPath: m['previousPath'] as String?,
      status: ImportStatus.fromWireName((m['status'] ?? '').toString()),
      progress: (m['progress'] as num?)?.toDouble(),
      bytesReceived: (m['bytesReceived'] as num?)?.toInt() ?? 0,
      totalBytes: (m['totalBytes'] as num?)?.toInt(),
      failure: failure,
      error: failure?.userMessage ?? m['error'] as String?,
      debugError: failure?.debugMessage ?? m['debugError'] as String?,
      completedAt: m['completedAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              (m['completedAt'] as num).toInt(),
            ),
      libraryIndexingFailed: (m['libraryIndexingFailed'] as bool?) ?? false,
      libraryIndexingWarning: m['libraryIndexingWarning'] as String?,
    );
  }
}

/// Manages source inspection/preview, format selection, verified downloads,
/// persistence, diagnostics, and library indexing.
class ImportProvider extends ChangeNotifier {
  final StorageService _storage;
  final SourceResolver _resolver;
  final MediaImporter _importer;
  final ImportNotifications _notifications;
  final NetworkInfo? networkInfo;
  final bool Function() _saveToSharedMusic;
  final int Function() _maxConcurrentAudioDownloads;
  final int Function() _maxConcurrentVideoDownloads;
  final bool _parallelDownloadsConfigured;
  final Duration progressInterval;

  ImportProvider(
    this._storage,
    this._importer, {
    SourceResolver? resolver,
    this.progressInterval = const Duration(milliseconds: 200),
    ImportNotifications? notifications,
    this.networkInfo,
    bool Function()? saveToSharedMusic,
    int Function()? maxConcurrentAudioDownloads,
    int Function()? maxConcurrentVideoDownloads,
  }) : _resolver = resolver ?? SourceResolver(),
       _notifications = notifications ?? NoopImportNotifications(),
       _saveToSharedMusic = saveToSharedMusic ?? (() => true),
       _maxConcurrentAudioDownloads = maxConcurrentAudioDownloads ?? (() => 1),
       _maxConcurrentVideoDownloads = maxConcurrentVideoDownloads ?? (() => 1),
       _parallelDownloadsConfigured =
           maxConcurrentAudioDownloads != null ||
           maxConcurrentVideoDownloads != null {
    _cancelSubscription = _notifications.cancelRequests.listen((_) {
      final ids = activeJobs.map((job) => job.id).toList(growable: false);
      for (final id in ids) {
        unawaited(cancel(id));
      }
    });
  }

  static const int _maxHistory = 100;

  /// Called by [load] when a completed job's file no longer exists.
  Future<void> Function(String location)? onMissingFile;

  /// Called during the `indexing` stage before a job can reach `completed`.
  TrackIndexCallback? onTrackImported;

  List<ImportJob> jobs = [];

  /// Latest URL pushed from the share sheet; the UI watches [draftNonce].
  String draftUrl = '';
  int draftNonce = 0;

  /// Incremented when a share intent with auto-open enabled wants the UI to
  /// present the Format Selector immediately after inspection succeeds.
  int formatPickerNonce = 0;

  /// Current preview state (separated cleanly from download jobs).
  ImportStatus previewStatus = ImportStatus.received;
  ResolvedMediaSource? activePreview;
  MediaFormatOption? selectedPreviewFormat;
  ImportFailure? previewFailure;
  bool get isInspecting =>
      previewStatus == ImportStatus.validating ||
      previewStatus == ImportStatus.resolving;

  /// Set when a duplicate import attempt points at an existing job.
  String? highlightedJobId;

  /// True while the UI must ask whether downloading on mobile data is OK.
  bool mobileDataPromptActive = false;
  String? mobileDataPromptJobId;

  final Completer<void> _loadCompleter = Completer<void>();
  Future<void> get ready => _loadCompleter.future;

  final List<String> _queue = [];
  final Map<String, bool> _cancelFlags = {};
  final Map<String, int> _runTokens = {};
  final Map<String, ({MediaTrackKind kind, int token})> _runningJobs = {};
  int _sequence = 0;

  /// Monotonic counter bumped whenever durable job state is persisted.
  ///
  /// The Import Center uses it with `Selector` so the potentially long history
  /// list is not rebuilt on every 200 ms download-progress tick.
  int _historyRevision = 0;
  int get historyRevision => _historyRevision;
  int _inspectNonce = 0;
  Timer? _progressTimer;
  Future<void> _saveChain = Future<void>.value();
  Future<void>? _missingHistoryScan;
  StreamSubscription<void>? _cancelSubscription;
  Completer<bool>? _mobileDataCompleter;
  Future<bool>? _mobileDataDecision;
  bool _mobileDataAllowedThisSession = false;
  String? _lastNotificationSignature;

  List<ImportJob> get activeJobs =>
      jobs.where((j) => j.isActive).toList(growable: false);

  List<ImportJob> get history =>
      jobs.where((j) => !j.isActive).toList(growable: false);

  ImportJob? byId(String id) {
    for (final job in jobs) {
      if (job.id == id) return job;
    }
    return null;
  }

  /// Restores persisted history, marks interrupted active jobs as failed, and
  /// flags completed entries whose media file disappeared.
  Future<void> load() async {
    try {
      final restored = <ImportJob>[];
      final knownIds = {for (final job in jobs) job.id};
      final history = await _storage.loadImportHistoryAsync();
      for (final raw in history) {
        try {
          final job = ImportJob.fromMap(raw);
          if (!knownIds.contains(job.id)) restored.add(job);
        } catch (e, st) {
          ImportLogger.logError(
            stage: 'load',
            operation: 'parse_history_item',
            error: e,
            stackTrace: st,
          );
        }
      }

      var changed = false;
      final removedFromHistory = <ImportJob>[];
      for (final job in restored) {
        if (job.isActive) {
          final failure = ImportFailure(
            code: ImportErrorCode.downloadInterrupted,
            stage: job.status.wireName,
            userMessage: 'توقف الاستيراد قبل اكتماله.',
            debugMessage:
                'App restarted while job was in ${job.status.wireName}',
            originalExceptionType: 'InterruptedException',
            isRetryable: true,
          );
          job
            ..status = ImportStatus.failed
            ..failure = failure
            ..error = failure.userMessage
            ..debugError = failure.debugMessage
            ..progress = null
            ..completedAt = DateTime.now()
            ..libraryIndexingFailed = false
            ..libraryIndexingWarning = null;
          changed = true;
        } else if (job.status == ImportStatus.completed) {
          final exists = await _completedJobFileExists(job);
          if (!exists) {
            removedFromHistory.add(job);
            changed = true;
          }
        }
      }

      if (removedFromHistory.isNotEmpty) {
        restored.removeWhere(removedFromHistory.contains);
      }
      jobs = [...jobs, ...restored];
      if (changed) _persist();
      notifyListeners();

      await _notifyMissingLocations(removedFromHistory);
    } finally {
      if (!_loadCompleter.isCompleted) {
        _loadCompleter.complete();
      }
    }
  }

  /// Re-checks completed history entries against the device and removes any
  /// whose saved media file no longer exists.
  ///
  /// Downloaded files can be deleted outside Voxa (gallery, Files app, system
  /// storage). The Import Center calls this whenever it becomes visible or the
  /// app resumes so stale entries are gone before the user tries to play them.
  Future<void> pruneMissingHistory() {
    final running = _missingHistoryScan;
    if (running != null) return running;
    final scan = _runMissingHistoryScan();
    _missingHistoryScan = scan;
    return scan;
  }

  Future<void> _runMissingHistoryScan() async {
    try {
      await _pruneMissingHistoryNow();
    } finally {
      _missingHistoryScan = null;
    }
  }

  Future<void> _pruneMissingHistoryNow() async {
    final completed = jobs
        .where((job) => job.status == ImportStatus.completed)
        .toList(growable: false);
    if (completed.isEmpty) return;
    final removed = <ImportJob>[];
    for (final job in completed) {
      if (!jobs.contains(job) || job.status != ImportStatus.completed) continue;
      final exists = await _completedJobFileExists(job);
      if (exists) continue;
      if (!jobs.contains(job) || job.status != ImportStatus.completed) continue;
      removed.add(job);
    }
    if (removed.isEmpty) return;
    jobs.removeWhere(removed.contains);
    _persist();
    notifyListeners();
    await _notifyMissingLocations(removed);
  }

  /// Verifies one completed entry and removes it when its media file is gone.
  /// Returns true when the entry is still present in history afterwards.
  Future<bool> verifyCompletedJobExists(String id) async {
    final job = byId(id);
    if (job == null) return false;
    if (job.status != ImportStatus.completed) return true;
    final exists = await _completedJobFileExists(job);
    if (exists) return byId(id) != null;
    if (!jobs.contains(job) || job.status != ImportStatus.completed) {
      return byId(id) != null;
    }
    jobs.remove(job);
    _persist();
    notifyListeners();
    await _notifyMissingLocations([job]);
    return false;
  }

  Future<bool> _completedJobFileExists(ImportJob job) async {
    final locations = <String>[
      if (job.filePath?.trim().isNotEmpty ?? false) job.filePath!.trim(),
      if (job.mediaStoreUri?.trim().isNotEmpty ?? false)
        job.mediaStoreUri!.trim(),
    ];
    if (locations.isEmpty) return false;
    for (final location in locations) {
      try {
        if (await _importer.fileExists(location)) return true;
      } catch (e, st) {
        // An inconclusive platform check must not erase a valid entry.
        ImportLogger.logError(
          stage: 'indexing',
          operation: 'verify_history_file_exists',
          error: e,
          stackTrace: st,
        );
        return true;
      }
    }
    return false;
  }

  Future<void> _notifyMissingLocations(Iterable<ImportJob> removedJobs) async {
    final callback = onMissingFile;
    if (callback == null) return;
    final locations = <String>{};
    for (final job in removedJobs) {
      final path = job.filePath?.trim();
      if (path != null && path.isNotEmpty) locations.add(path);
      final uri = job.mediaStoreUri?.trim();
      if (uri != null && uri.isNotEmpty) locations.add(uri);
    }
    for (final location in locations) {
      try {
        await callback(location);
      } catch (e, st) {
        ImportLogger.logError(
          stage: 'indexing',
          operation: 'prune_missing_library_track',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  /// Updates the URL text field without starting a download.
  void prefill(String url) {
    draftUrl = url;
    draftNonce++;
    notifyListeners();
  }

  void clearPreview() {
    _inspectNonce++;
    previewStatus = ImportStatus.received;
    activePreview = null;
    selectedPreviewFormat = null;
    previewFailure = null;
    notifyListeners();
  }

  void selectPreviewFormat(MediaFormatOption option) {
    if (!option.isSupported) return;
    selectedPreviewFormat = option;
    notifyListeners();
  }

  /// Phase 1 of import: inspect and resolve the source capabilities/metadata
  /// BEFORE creating a download job or showing a progress bar.
  Future<ImportInspectionResult> inspectInput(
    String rawInput, {
    String? hintMimeType,
  }) async {
    final inspectionClock = Stopwatch()..start();
    final token = ++_inspectNonce;
    final trimmed = rawInput.trim();
    previewFailure = null;
    activePreview = null;
    selectedPreviewFormat = null;

    if (trimmed.isEmpty) {
      final failure = ImportFailure(
        code: ImportErrorCode.invalidUrl,
        stage: 'validating',
        userMessage: 'الصق رابط وسائط أو شارك ملفًا أولاً.',
        debugMessage: 'Empty input submitted for inspection',
        originalExceptionType: 'FormatException',
        isRetryable: false,
      );
      previewStatus = ImportStatus.failed;
      previewFailure = failure;
      notifyListeners();
      return ImportInspectionResult(failure: failure);
    }

    previewStatus = ImportStatus.validating;
    notifyListeners();

    previewStatus = ImportStatus.resolving;
    notifyListeners();
    ImportLogger.logInfo(
      stage: 'resolving',
      operation: 'diagnostic_inspection_start',
      message: 'inputKind=${hintMimeType ?? "link"}',
    );

    try {
      final resolved = await _resolver.resolve(
        trimmed,
        hintMimeType: hintMimeType,
      );
      ImportLogger.logInfo(
        stage: 'resolving',
        operation: 'diagnostic_inspection_done',
        sourceType: resolved.type.wireName,
        message:
            'elapsedMs=${inspectionClock.elapsedMilliseconds} '
            'audioFormats=${resolved.audioFormats.length} '
            'videoFormats=${resolved.videoFormats.length} '
            'downloadable=${resolved.isDownloadable}',
      );
      if (token != _inspectNonce) {
        return ImportInspectionResult(source: resolved);
      }

      activePreview = resolved;
      selectedPreviewFormat = resolved.defaultFormat;
      previewFailure = null;
      previewStatus = resolved.isDownloadable
          ? ImportStatus.awaitingFormat
          : ImportStatus.previewReady;
      notifyListeners();
      return ImportInspectionResult(source: resolved);
    } on ImportException catch (e) {
      ImportLogger.logInfo(
        stage: 'resolving',
        operation: 'diagnostic_inspection_failed',
        message:
            'elapsedMs=${inspectionClock.elapsedMilliseconds} '
            'failureCode=${e.failure.code.wireName}',
      );
      if (token != _inspectNonce) {
        return ImportInspectionResult(failure: e.failure);
      }
      ImportLogger.logFailure(e.failure, operation: 'inspect_input');
      previewStatus = ImportStatus.failed;
      previewFailure = e.failure;
      notifyListeners();
      return ImportInspectionResult(failure: e.failure);
    } catch (e, st) {
      final failure = ImportFailure(
        code: ImportErrorCode.unknownError,
        stage: 'resolving',
        userMessage: 'تعذر فحص المصدر. تحقق من الرابط وحاول مجددًا.',
        debugMessage: e.toString(),
        originalExceptionType: e.runtimeType.toString(),
        isRetryable: true,
        stackTrace: st.toString(),
      );
      if (token != _inspectNonce) {
        return ImportInspectionResult(failure: failure);
      }
      ImportLogger.logFailure(failure, operation: 'inspect_input');
      previewStatus = ImportStatus.failed;
      previewFailure = failure;
      notifyListeners();
      return ImportInspectionResult(failure: failure);
    }
  }

  /// Handles 1 or more items received from Android Share Intent.
  ///
  /// Resolves metadata/streams first. Single items NEVER bypass the format
  /// picker: when [autoStartDirect] is enabled and the source is downloadable,
  /// [formatPickerNonce] is incremented so the UI opens [FormatSelectorSheet]
  /// first so the user chooses a format before any download begins.
  /// Multi-item shares only start downloading with the default format when
  /// [autoStartDirect] is enabled.
  Future<List<ImportInspectionResult>> handleSharedInputs(
    List<SharedMediaInput> items, {
    required bool autoStartDirect,
  }) async {
    await ready;
    final results = <ImportInspectionResult>[];
    if (items.isEmpty) return results;

    if (items.first.value.isNotEmpty) {
      final ytUrl = YouTubeUrlUtils.extractOriginalUrl(items.first.value);
      prefill(ytUrl ?? items.first.value);
    }

    if (items.length == 1) {
      final inspection = await inspectInput(
        items.first.value,
        hintMimeType: items.first.mimeType,
      );
      results.add(inspection);
      final source = inspection.source;
      final shouldOpenYoutubeFormatPicker =
          source?.type == MediaSourceType.youtubeLink;
      if (source != null &&
          source.isDownloadable &&
          (autoStartDirect || shouldOpenYoutubeFormatPicker)) {
        formatPickerNonce++;
        notifyListeners();
      }
      return results;
    }

    for (final item in items) {
      final inspection = await inspectInput(
        item.value,
        hintMimeType: item.mimeType,
      );
      results.add(inspection);
      final source = inspection.source;
      if (source != null && source.isDownloadable && autoStartDirect) {
        final fmt = source.defaultFormat;
        if (fmt != null) {
          startDownload(source, fmt);
        }
      }
    }
    return results;
  }

  /// Returns an existing active or completed job matching [source] (by videoId
  /// when available, or by normalized URL). Failed and cancelled jobs are ignored.
  ImportJob? findMatchingJob(ResolvedMediaSource source) {
    final active = _findMatchingSourceJob(source, (j) => j.isActive);
    if (active != null) return active;
    return _findMatchingSourceJob(
      source,
      (j) => j.status == ImportStatus.completed,
    );
  }

  /// Queues a real download/import for a resolved downloadable source and format.
  ///
  /// Blocks duplicate active jobs (`alreadyInProgress`) and completed jobs for
  /// the same video/source unless [forceRedownload] (or [allowDuplicate]) is true.
  ImportStartResult startDownload(
    ResolvedMediaSource source,
    MediaFormatOption format, {
    bool allowDuplicate = false,
    bool forceRedownload = false,
  }) {
    if (!source.isDownloadable) {
      return ImportStartResult(
        ImportStartStatus.unsupported,
        message:
            source.availabilityReason ??
            SourceResolver.youtubeUnavailableMessage,
      );
    }
    if (!format.isSupported) {
      return ImportStartResult(
        ImportStartStatus.invalid,
        message:
            format.unavailableReason ??
            'الصيغة المختارة غير مدعومة لهذا المصدر.',
      );
    }

    final resolvedVideoId =
        source.videoId ??
        (source.type == MediaSourceType.youtubeLink
            ? YouTubeUrlUtils.videoIdFromUrl(source.normalizedUrl)
            : null);

    final qualityTag = (format.qualityLabel ?? '').trim();
    final dedupeKey = qualityTag.isEmpty
        ? '${source.dedupeKey}:${format.id.name}'
        : '${source.dedupeKey}:${format.id.name}:$qualityTag';

    // Only an active job for the same source AND the same format/quality
    // identity blocks a new attempt. Failed/cancelled jobs never match because
    // `isActive` excludes them, and a different format stays independently
    // downloadable.
    final active = _findMatchingSourceJob(
      source,
      (j) => j.isActive,
      dedupeKey: dedupeKey,
    );
    if (active != null) {
      highlightedJobId = active.id;
      notifyListeners();
      return ImportStartResult(
        ImportStartStatus.alreadyInProgress,
        message: 'هذا الفيديو قيد التنزيل بالفعل',
        job: active,
      );
    }

    final bypassCompleted = allowDuplicate || forceRedownload;
    if (!bypassCompleted) {
      final completed = _findMatchingSourceJob(
        source,
        (j) => j.status == ImportStatus.completed,
        dedupeKey: dedupeKey,
      );
      if (completed != null) {
        highlightedJobId = completed.id;
        notifyListeners();
        return ImportStartResult(
          ImportStartStatus.alreadyDownloaded,
          message: 'سبق تنزيل هذا الفيديو',
          job: completed,
        );
      }
    }

    final now = DateTime.now();
    final job = ImportJob(
      id: '${now.microsecondsSinceEpoch}_${_sequence++}',
      sourceUrl: source.normalizedUrl,
      createdAt: now,
      sourceType: source.type,
      videoId: resolvedVideoId,
      dedupeKey: dedupeKey,
      title: source.title,
      artist: source.author,
      durationMs: source.duration?.inMilliseconds,
      thumbnailUrl: source.thumbnailUrl,
      externalOpenUrl: source.externalOpenUrl,
      selectedFormat: format,
      resolvedDownloadUrl: format.downloadUrl ?? source.normalizedUrl,
      originalExtension: source.originalExtension,
      mimeType: source.mimeType,
      supportsRange: source.supportsRange,
      totalBytes: format.estimatedBytes ?? source.contentLength,
      status: ImportStatus.received,
    );
    jobs.insert(0, job);
    _queue.add(job.id);
    _persist();
    notifyListeners();
    unawaited(_pump());
    return ImportStartResult(ImportStartStatus.started, job: job);
  }

  /// Alias matching [startDownload] with [forceRedownload] flag.
  ImportStartResult startImport(
    ResolvedMediaSource source,
    MediaFormatOption format, {
    bool forceRedownload = false,
  }) => startDownload(source, format, forceRedownload: forceRedownload);

  void resolveMobileDataPrompt(bool allow) {
    final completer = _mobileDataCompleter;
    if (completer == null || completer.isCompleted) return;
    completer.complete(allow);
  }

  Future<void> cancel(String id) async {
    final job = byId(id);
    if (job == null || !job.isActive) return;
    _cancelFlags[id] = true;
    _queue.remove(id);
    final cancelMuxFuture = _importer.cancelMux(id);
    _finish(job, ImportStatus.cancelled);
    // A queued job that never started has no `_runJob` finally block to clear
    // its per-job flag. A running job keeps its flag until it exits so the
    // importer's `isCancelled` callback keeps observing it.
    if (!_runningJobs.containsKey(id)) _cancelFlags.remove(id);
    await cancelMuxFuture;
    final path = job.filePath;
    if (path != null) await _importer.deleteFile(path);
  }

  void retry(String id) {
    final job = byId(id);
    if (job == null || job.isActive) return;
    if (job.selectedFormat == null && job.resolvedDownloadUrl == null) return;

    final oldPath = job.filePath;
    if (oldPath != null) unawaited(_importer.deleteFile(oldPath));
    job
      ..status = ImportStatus.received
      ..progress = null
      ..bytesReceived = 0
      ..bytesPerSecond = null
      ..estimatedRemaining = null
      ..failure = null
      ..error = null
      ..debugError = null
      ..filePath = null
      ..extension = null
      ..storageLocation = null
      ..mediaStoreUri = null
      ..previousPath = null
      ..completedAt = null
      ..libraryIndexingFailed = false
      ..libraryIndexingWarning = null;
    _cancelFlags.remove(id);
    _runTokens[id] = (_runTokens[id] ?? 0) + 1;
    if (!_queue.contains(id)) _queue.add(id);
    _persist();
    notifyListeners();
    unawaited(_pump());
  }

  String? _formatLabelFor(ImportJob job) {
    final selectedFormat = job.selectedFormat;
    if (selectedFormat == null) return null;
    return [
      selectedFormat.label,
      selectedFormat.qualityLabel ?? '',
    ].where((s) => s.trim().isNotEmpty).join(' • ');
  }

  /// Retries ONLY library indexing for a completed job whose automatic
  /// indexing failed. Never downloads, converts, or deletes the media again.
  ///
  /// Returns `true` when the track is now in the library (freshly added or
  /// confirmed to already exist) and `false` when the file is missing/unreadable
  /// or indexing failed again. The job stays [ImportStatus.completed]
  /// throughout and keeps its warning until indexing actually succeeds.
  Future<bool> retryIndex(String id) async {
    final job = byId(id);
    if (job == null || job.status != ImportStatus.completed) return false;
    final indexer = onTrackImported;
    final path = (job.filePath ?? '').trim();
    if (indexer == null || path.isEmpty) return false;

    bool readable = false;
    try {
      readable = await _importer.verifyReadable(path);
    } catch (e, st) {
      ImportLogger.logError(
        jobId: job.id,
        stage: 'indexing',
        operation: 'retry_index_verify_file',
        sourceType: job.sourceType.wireName,
        error: e,
        stackTrace: st,
      );
      return false;
    }
    if (!readable) {
      ImportLogger.logInfo(
        jobId: job.id,
        stage: 'indexing',
        operation: 'retry_index_unavailable_file',
        sourceType: job.sourceType.wireName,
        message: 'Saved file is missing or unreadable; retryIndex aborted',
      );
      return false;
    }

    try {
      await indexer(
        filePath: path,
        title: job.displayTitle,
        artist: job.artist,
        durationMs: job.durationMs,
        mediaStoreUri: job.mediaStoreUri,
        videoId: job.videoId,
        formatLabel: _formatLabelFor(job),
        fileSizeBytes: job.totalBytes,
      );
    } catch (e, st) {
      ImportLogger.logError(
        jobId: job.id,
        stage: 'indexing',
        operation: 'retry_index_failed',
        sourceType: job.sourceType.wireName,
        error: e,
        stackTrace: st,
      );
      job
        ..libraryIndexingFailed = true
        ..libraryIndexingWarning = ImportJob.indexingWarningMessage;
      _persist();
      notifyListeners();
      return false;
    }

    job
      ..libraryIndexingFailed = false
      ..libraryIndexingWarning = null;
    _persist();
    notifyListeners();
    return true;
  }

  /// Removes a finished job from the import history only.
  ///
  /// The downloaded media file, its MediaStore entry, and its library track are
  /// left untouched. Active jobs are ignored; they must be cancelled first.
  void removeFromHistory(String id) {
    final job = byId(id);
    if (job == null || job.isActive) return;
    jobs.remove(job);
    _persist();
    notifyListeners();
  }

  Future<void> deleteJob(String id) async {
    var job = byId(id);
    if (job == null) return;
    if (job.isActive) {
      await cancel(id);
      job = byId(id);
      if (job == null) return;
    }
    jobs.remove(job);
    final locations = <String>{
      if (job.filePath != null) job.filePath!,
      if (job.mediaStoreUri != null) job.mediaStoreUri!,
    };
    _persist();
    notifyListeners();
    for (final location in locations) {
      await _importer.deleteFile(location);
    }
  }

  /// Removes matching completed history entries when their media file is
  /// deleted from anywhere else in the app (library, video player, group
  /// screens, bulk deletion, etc.).
  void markLocationDeleted(String uriOrPath) {
    final candidates = _locationCandidates(uriOrPath);
    final removed = <ImportJob>[];
    for (final job in jobs) {
      if (job.status != ImportStatus.completed) continue;
      final pathMatch =
          job.filePath != null && candidates.contains(job.filePath);
      final uriMatch =
          job.mediaStoreUri != null && candidates.contains(job.mediaStoreUri);
      if (!pathMatch && !uriMatch) continue;
      removed.add(job);
    }
    if (removed.isEmpty) return;
    jobs.removeWhere(removed.contains);
    _persist();
    notifyListeners();
  }

  static Set<String> _locationCandidates(String location) {
    final set = <String>{location};
    if (location.startsWith('file://')) {
      try {
        set.add(Uri.parse(location).toFilePath());
      } catch (_) {}
    } else if (!location.startsWith('content://')) {
      try {
        set.add(Uri.file(location).toString());
      } catch (_) {}
    }
    return set;
  }

  Future<void> flush() => _saveChain;

  /// Re-resolves a YouTube source so a 403 can be retried with a fresh
  /// googlevideo URL. Returns null when refresh is not possible.
  Future<MediaFormatOption?> _refreshFormat(
    ImportJob job,
    MediaFormatOption current,
  ) async {
    if (job.sourceType != MediaSourceType.youtubeLink) return null;
    try {
      final resolved = await _resolver.resolve(job.sourceUrl);
      final supported = resolved.formatOptions
          .where((o) => o.isSupported)
          .toList(growable: false);
      for (final option in supported) {
        if (option.downloadUrl == current.downloadUrl) return option;
      }
      for (final option in supported) {
        if (option.id == current.id &&
            option.qualityLabel == current.qualityLabel &&
            option.needsMux == current.needsMux) {
          return option;
        }
      }
      for (final option in supported) {
        if (option.id == current.id && option.needsMux == current.needsMux) {
          return option;
        }
      }
      for (final option in supported) {
        if (option.id == current.id) return option;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  ImportJob? _findMatchingSourceJob(
    ResolvedMediaSource source,
    bool Function(ImportJob) test, {
    String? dedupeKey,
  }) {
    final targetVideoId =
        source.videoId ??
        (source.type == MediaSourceType.youtubeLink
            ? YouTubeUrlUtils.videoIdFromUrl(source.normalizedUrl)
            : null);
    for (final job in jobs) {
      if (!test(job)) continue;
      if (dedupeKey != null && job.effectiveDedupeKey != dedupeKey) continue;
      if (targetVideoId != null && targetVideoId.isNotEmpty) {
        final jobVid =
            job.videoId ?? YouTubeUrlUtils.videoIdFromUrl(job.sourceUrl);
        if (jobVid == targetVideoId) return job;
      } else if (job.sourceUrl == source.normalizedUrl) {
        return job;
      }
    }
    return null;
  }

  Future<void> _pump() async {
    _launchQueuedJobs();
  }

  void _launchQueuedJobs() {
    if (_queue.isEmpty) {
      if (_runningJobs.isEmpty) _maybeStopNotification();
      return;
    }
    if (!_parallelDownloadsConfigured && _runningJobs.isNotEmpty) return;
    final audioLimit = _maxConcurrentAudioDownloads().clamp(1, 16).toInt();
    final videoLimit = _maxConcurrentVideoDownloads().clamp(1, 16).toInt();
    final queued = List<String>.of(_queue);
    for (final id in queued) {
      final job = byId(id);
      if (job == null || job.status != ImportStatus.received) {
        _queue.remove(id);
        continue;
      }
      final kind = _downloadKindFor(job);
      final limit = kind == MediaTrackKind.video ? videoLimit : audioLimit;
      final running = _runningJobs.values
          .where((entry) => entry.kind == kind)
          .length;
      if (running >= limit) continue;
      _queue.remove(id);
      _startJob(job, kind);
      if (!_parallelDownloadsConfigured) return;
    }
  }

  void _startJob(ImportJob job, MediaTrackKind kind) {
    final token = (_runTokens[job.id] ?? 0) + 1;
    _runTokens[job.id] = token;
    _runningJobs[job.id] = (kind: kind, token: token);
    unawaited(_runManagedJob(job, token));
  }

  Future<void> _runManagedJob(ImportJob job, int token) async {
    try {
      await _runJob(job, token);
    } catch (e, st) {
      // _runJob handles its own failures; this guard guarantees the queue
      // keeps processing subsequent jobs even if something unexpected
      // escaped.
      ImportLogger.logError(
        jobId: job.id,
        stage: job.status.wireName,
        operation: 'pump_unhandled_job_error',
        sourceType: job.sourceType.wireName,
        error: e,
        stackTrace: st,
      );
      if (job.isActive) {
        _finish(
          job,
          ImportStatus.failed,
          failure: ImportFailure(
            code: ImportErrorCode.unknownError,
            stage: job.status.wireName,
            userMessage: 'تعذر إكمال استيراد الملف.',
            debugMessage: e.toString(),
            originalExceptionType: e.runtimeType.toString(),
            isRetryable: true,
            stackTrace: st.toString(),
          ),
        );
      }
    } finally {
      final running = _runningJobs[job.id];
      if (running != null && running.token == token) {
        _runningJobs.remove(job.id);
      }
      _queue.removeWhere((id) {
        final queuedJob = byId(id);
        return queuedJob == null || !queuedJob.isActive;
      });
      unawaited(_pump());
      if (_runningJobs.isEmpty && _queue.isEmpty) {
        _maybeStopNotification();
      }
    }
  }

  MediaTrackKind _downloadKindFor(ImportJob job) {
    final format = job.selectedFormat;
    if (format != null) {
      return format.mediaKind == MediaTrackKind.audio
          ? MediaTrackKind.audio
          : MediaTrackKind.video;
    }
    final ext = (job.extension ?? '').trim().toLowerCase();
    const videoContainers = {'mp4', 'mov', 'mkv', 'm4v', 'avi', 'webm'};
    if (videoContainers.contains(ext)) return MediaTrackKind.video;
    return MediaTrackKind.audio;
  }

  Future<void> _runJob(ImportJob job, int token) async {
    bool stale() => _runTokens[job.id] != token;

    _cancelProgressTimer();

    job
      ..status = ImportStatus.validating
      ..failure = null
      ..error = null
      ..debugError = null
      ..completedAt = null
      ..progress = null
      ..bytesReceived = 0
      ..bytesPerSecond = null
      ..estimatedRemaining = null
      ..libraryIndexingFailed = false
      ..libraryIndexingWarning = null;
    notifyListeners();
    _updateNotification(force: true);

    try {
      if (job.sourceType != MediaSourceType.localMediaFile &&
          !await _confirmNetwork(job)) {
        if (!stale() && job.status != ImportStatus.cancelled) {
          _finish(job, ImportStatus.cancelled);
        }
        return;
      }

      final source = job.toResolvedSource();
      final format = job.selectedFormat ?? source.defaultFormat!;
      final result = await _importer.importMedia(
        source: source,
        format: format,
        jobId: job.id,
        saveToShared: _saveToSharedMusic(),
        refreshFormat: (current) => _refreshFormat(job, current),
        onStageChanged: (stage) {
          if (stale() || job.status == ImportStatus.cancelled) return;
          final nextStatus = switch (stage) {
            ImporterStage.downloading => ImportStatus.downloading,
            ImporterStage.muxing => ImportStatus.muxing,
            ImporterStage.converting => ImportStatus.converting,
            ImporterStage.saving => ImportStatus.saving,
          };
          if (nextStatus == ImportStatus.muxing &&
              job.status != ImportStatus.muxing) {
            job.progress = 0.0;
          }
          if (nextStatus == ImportStatus.saving &&
              job.status != ImportStatus.saving) {
            job.progress = 0.0;
            job.bytesPerSecond = null;
            job.estimatedRemaining = null;
          }
          job.status = nextStatus;
          _cancelProgressTimer();
          notifyListeners();
          _updateNotification();
        },
        onProgress: (p) {
          if (stale() || job.status == ImportStatus.cancelled) return;
          final enteredDownloading = job.status != ImportStatus.downloading;
          final computedProgress = (p.totalBytes != null && p.totalBytes! > 0)
              ? (p.bytesReceived / p.totalBytes!).clamp(0.0, 1.0).toDouble()
              : p.progressFraction?.clamp(0.0, 1.0).toDouble();
          // A retry, chunk reset, or second internal stream must never make
          // the visible download progress or byte counter jump backwards
          // within the same downloading stage.
          final previousProgress = enteredDownloading ? null : job.progress;
          final nextProgress =
              (previousProgress != null &&
                  computedProgress != null &&
                  computedProgress < previousProgress)
              ? previousProgress
              : computedProgress;
          final nextBytes =
              (!enteredDownloading && p.bytesReceived < job.bytesReceived)
              ? job.bytesReceived
              : p.bytesReceived;
          final incomingTotal = p.totalBytes;
          final nextTotal =
              (!enteredDownloading &&
                  incomingTotal != null &&
                  job.totalBytes != null &&
                  incomingTotal < job.totalBytes!)
              ? job.totalBytes
              : (incomingTotal ?? job.totalBytes);
          job
            ..status = ImportStatus.downloading
            ..bytesReceived = nextBytes
            ..totalBytes = nextTotal
            ..bytesPerSecond = p.bytesPerSecond
            ..estimatedRemaining = p.estimatedRemaining
            ..progress = nextProgress;
          if (enteredDownloading) {
            _cancelProgressTimer();
            notifyListeners();
            _updateNotification();
          } else {
            _scheduleProgressNotify();
          }
        },
        onMuxProgress: (progress) {
          if (stale() || job.status == ImportStatus.cancelled) return;
          final value = progress.clamp(0.0, 1.0).toDouble();
          final enteredMuxing = job.status != ImportStatus.muxing;
          if (enteredMuxing) {
            job.status = ImportStatus.muxing;
            _cancelProgressTimer();
          }
          job.progress = value;
          if (enteredMuxing) {
            notifyListeners();
            _updateNotification();
          } else {
            _scheduleProgressNotify();
          }
        },
        onSaveProgress: (progress) {
          if (stale() || job.status == ImportStatus.cancelled) return;
          final value = progress.clamp(0.0, 1.0).toDouble();
          final enteredSaving = job.status != ImportStatus.saving;
          if (enteredSaving) {
            job.status = ImportStatus.saving;
            _cancelProgressTimer();
          }
          job.progress = value;
          if (enteredSaving) {
            notifyListeners();
            _updateNotification();
          } else {
            _scheduleProgressNotify();
          }
        },
        isCancelled: () => stale() || _cancelFlags[job.id] == true,
      );

      if (stale() ||
          job.status == ImportStatus.cancelled ||
          _cancelFlags[job.id] == true) {
        await _importer.deleteFile(result.filePath);
        return;
      }

      // Completion gate: verify file existence & readability before indexing.
      final verifyClock = Stopwatch()..start();
      final readable = await _importer.verifyReadable(result.filePath);
      ImportLogger.logInfo(
        jobId: job.id,
        stage: 'saving',
        operation: 'diagnostic_verify_done',
        sourceType: job.sourceType.wireName,
        message:
            'elapsedMs=${verifyClock.elapsedMilliseconds} readable=$readable',
      );
      if (!readable) {
        throw ImportException(
          ImportFailure(
            code: ImportErrorCode.mediaStoreFailed,
            stage: 'saving',
            userMessage: 'تعذر التحقق من صلاحية الملف المحفوظ في مجلد Voxa.',
            debugMessage:
                'verifyReadable returned false for ${result.filePath}',
            originalExceptionType: 'FileSystemException',
            isRetryable: true,
          ),
        );
      }

      job
        ..filePath = result.filePath
        ..storageLocation = result.storageLocation.name
        ..mediaStoreUri = result.mediaStoreUri
        ..title ??= result.title
        ..artist ??= result.artist
        ..durationMs ??= result.durationMs
        ..extension = result.extension
        ..bytesReceived = result.fileSizeBytes > 0
            ? result.fileSizeBytes
            : job.bytesReceived
        ..totalBytes = result.fileSizeBytes > 0
            ? result.fileSizeBytes
            : job.totalBytes
        ..bytesPerSecond = null
        ..estimatedRemaining = Duration.zero
        ..progress = null
        ..status = ImportStatus.indexing;
      _cancelProgressTimer();
      notifyListeners();
      _updateNotification();

      final indexer = onTrackImported;
      var indexingFailedWarning = false;
      if (indexer != null) {
        try {
          final indexClock = Stopwatch()..start();
          // `true` = newly added, `false` = already existed in the library.
          // Both are successful indexing outcomes; only exceptions are errors.
          await indexer(
            filePath: result.filePath,
            title: job.displayTitle,
            artist: job.artist,
            durationMs: job.durationMs,
            mediaStoreUri: result.mediaStoreUri,
            videoId: job.videoId,
            formatLabel: _formatLabelFor(job),
            fileSizeBytes: result.fileSizeBytes > 0
                ? result.fileSizeBytes
                : null,
            isVideo: job.selectedFormat?.mediaKind != MediaTrackKind.audio,
          );
          ImportLogger.logInfo(
            jobId: job.id,
            stage: 'indexing',
            operation: 'diagnostic_index_done',
            sourceType: job.sourceType.wireName,
            message:
                'elapsedMs=${indexClock.elapsedMilliseconds} '
                'callback=onTrackImported mediaKind=${job.selectedFormat?.mediaKind.name ?? "unknown"} '
                'storage=${job.storageLocation ?? "unknown"}',
          );
        } catch (e, st) {
          // The media was already saved and verified as readable above. If the
          // file is still readable, keep the job completed with a persistent
          // indexing warning instead of discarding a successful download.
          bool stillReadable = false;
          try {
            stillReadable = await _importer.verifyReadable(result.filePath);
          } catch (_) {
            stillReadable = false;
          }
          if (!stillReadable) {
            throw ImportException(
              ImportFailure(
                code: ImportErrorCode.indexingFailed,
                stage: 'indexing',
                userMessage: 'حُفظ الملف لكن تعذر إدراجه في مكتبة Voxa.',
                debugMessage: e.toString(),
                originalExceptionType: e.runtimeType.toString(),
                isRetryable: true,
                stackTrace: st.toString(),
              ),
            );
          }
          indexingFailedWarning = true;
          ImportLogger.logError(
            jobId: job.id,
            stage: 'indexing',
            operation: 'index_track_after_save',
            sourceType: job.sourceType.wireName,
            error: e,
            stackTrace: st,
          );
        }
      }

      job
        ..completedAt = DateTime.now()
        ..status = ImportStatus.completed
        ..progress = null
        ..failure = null
        ..error = null
        ..debugError = null
        ..libraryIndexingFailed = indexingFailedWarning
        ..libraryIndexingWarning = indexingFailedWarning
            ? ImportJob.indexingWarningMessage
            : null;
      _persist();
      notifyListeners();
    } on DownloadCancelledException {
      if (!stale() && job.status != ImportStatus.cancelled) {
        _finish(job, ImportStatus.cancelled);
      }
    } on ImportException catch (e) {
      if (!stale() && job.status != ImportStatus.cancelled) {
        ImportLogger.logFailure(
          e.failure,
          jobId: job.id,
          sourceType: job.sourceType.wireName,
          operation: 'run_job',
        );
        _finish(job, ImportStatus.failed, failure: e.failure);
      }
    } on TimeoutException catch (e, st) {
      if (!stale() && job.status != ImportStatus.cancelled) {
        final failure = ImportFailure(
          code: ImportErrorCode.connectionTimeout,
          stage: job.status.wireName,
          userMessage: 'انتهت مهلة الاتصال أثناء الاستيراد.',
          debugMessage: e.toString(),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        );
        ImportLogger.logFailure(
          failure,
          jobId: job.id,
          sourceType: job.sourceType.wireName,
        );
        _finish(job, ImportStatus.failed, failure: failure);
      }
    } catch (e, st) {
      if (!stale() && job.status != ImportStatus.cancelled) {
        final failure = ImportFailure(
          code: ImportErrorCode.unknownError,
          stage: job.status.wireName,
          userMessage: 'تعذر إكمال استيراد الملف.',
          debugMessage: e.toString(),
          originalExceptionType: e.runtimeType.toString(),
          isRetryable: true,
          stackTrace: st.toString(),
        );
        ImportLogger.logFailure(
          failure,
          jobId: job.id,
          sourceType: job.sourceType.wireName,
        );
        _finish(job, ImportStatus.failed, failure: failure);
      }
    } finally {
      if (!stale()) _cancelFlags.remove(job.id);
      _maybeStopNotification();
    }
  }

  Future<bool> _confirmNetwork(ImportJob job) async {
    final network = networkInfo;
    if (network == null || _mobileDataAllowedThisSession) return true;
    final existingDecision = _mobileDataDecision;
    if (existingDecision != null) return existingDecision;
    bool mobile = false;
    try {
      mobile = await network.isMobileData();
    } catch (e, st) {
      ImportLogger.logError(
        jobId: job.id,
        stage: 'validating',
        operation: 'check_mobile_data',
        error: e,
        stackTrace: st,
      );
      return true;
    }
    if (!mobile || _mobileDataAllowedThisSession) return true;
    // Another concurrent job may have opened the prompt while this one was
    // checking connectivity. Reuse that decision instead of prompting twice.
    final pendingDecision = _mobileDataDecision;
    if (pendingDecision != null) return pendingDecision;

    mobileDataPromptActive = true;
    mobileDataPromptJobId = job.id;
    final completer = _mobileDataCompleter = Completer<bool>();
    final decision = completer.future;
    _mobileDataDecision = decision;
    notifyListeners();
    final allowed = await decision;
    if (identical(_mobileDataCompleter, completer)) {
      _mobileDataCompleter = null;
    }
    if (identical(_mobileDataDecision, decision)) {
      _mobileDataDecision = null;
    }
    mobileDataPromptActive = false;
    mobileDataPromptJobId = null;
    notifyListeners();
    if (allowed) _mobileDataAllowedThisSession = true;
    return allowed;
  }

  void _finish(ImportJob job, ImportStatus status, {ImportFailure? failure}) {
    _cancelProgressTimer();
    job
      ..status = status
      ..failure = failure
      ..error = failure?.userMessage
      ..debugError = failure?.debugMessage
      ..bytesPerSecond = null
      ..estimatedRemaining = null
      ..completedAt = DateTime.now();
    if (status != ImportStatus.completed) {
      job
        ..progress = null
        ..libraryIndexingFailed = false
        ..libraryIndexingWarning = null;
    }
    _persist();
    notifyListeners();
    _maybeStopNotification();
  }

  void _scheduleProgressNotify() {
    if (_progressTimer != null) return;
    _progressTimer = Timer(progressInterval, () {
      _progressTimer = null;
      notifyListeners();
      _updateNotification();
    });
  }

  void _cancelProgressTimer() {
    _progressTimer?.cancel();
    _progressTimer = null;
  }

  String _formatNotificationDuration(Duration duration) {
    final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    String two(int value) => value.toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '${two(minutes)}:${two(seconds)}';
  }

  String _remainingSuffix(ImportJob job) {
    final remaining = job.estimatedRemaining;
    if (remaining == null || remaining <= Duration.zero) return '';
    return ' • متبقي ~${_formatNotificationDuration(remaining)}';
  }

  String _notificationText(ImportJob job) {
    final progress = job.progress;
    final percent = progress == null
        ? null
        : (progress * 100).clamp(0, 100).toStringAsFixed(0);
    return switch (job.status) {
      ImportStatus.validating => 'جارٍ التحقق من المصدر...',
      ImportStatus.downloading when percent != null =>
        'جارٍ التنزيل • $percent%${_remainingSuffix(job)}',
      ImportStatus.downloading => 'جارٍ التنزيل...',
      ImportStatus.muxing when percent != null =>
        'جارٍ دمج الصوت والفيديو • $percent%',
      ImportStatus.muxing => 'جارٍ دمج الصوت والفيديو...',
      ImportStatus.converting => 'جارٍ استخراج الصوت وتحويل الصيغة...',
      ImportStatus.saving when percent != null =>
        'جار الحفظ في مجلد Voxa... $percent%',
      ImportStatus.saving => 'جار الحفظ في مجلد Voxa...',
      ImportStatus.indexing => 'جار إضافة للمكتبة...',
      _ => 'جارٍ التحضير...',
    };
  }

  bool _hasMeasurableProgress(ImportStatus status) =>
      status == ImportStatus.downloading ||
      status == ImportStatus.muxing ||
      status == ImportStatus.saving;

  String _notificationLine(ImportJob job) {
    final progress = job.progress;
    final percent = progress == null
        ? null
        : (progress * 100).clamp(0, 100).toStringAsFixed(0);
    final statusLabel = switch (job.status) {
      ImportStatus.received => 'في الانتظار',
      ImportStatus.validating => 'جارٍ التحقق...',
      ImportStatus.downloading when percent != null => '$percent%',
      ImportStatus.downloading => 'جارٍ التنزيل...',
      ImportStatus.muxing when percent != null => 'دمج $percent%',
      ImportStatus.muxing => 'جارٍ الدمج...',
      ImportStatus.converting => 'جارٍ التحويل...',
      ImportStatus.saving when percent != null => 'حفظ $percent%',
      ImportStatus.saving => 'جارٍ الحفظ...',
      ImportStatus.indexing => 'إضافة للمكتبة...',
      _ => 'جارٍ التحضير...',
    };
    final title = job.displayTitle.trim();
    final shortTitle = title.length > 36 ? '${title.substring(0, 35)}…' : title;
    return '• $shortTitle — $statusLabel';
  }

  ({
    String title,
    String text,
    String expandedText,
    double? progress,
    bool indeterminate,
  })
  _notificationPayload(List<ImportJob> active) {
    if (active.length == 1) {
      final job = active.first;
      final measurable = _hasMeasurableProgress(job.status);
      final text = _notificationText(job);
      return (
        title: job.displayTitle,
        text: text,
        expandedText: text,
        progress: measurable ? job.progress : null,
        indeterminate: !measurable || job.progress == null,
      );
    }
    var sum = 0.0;
    var hasAnyProgress = false;
    Duration? remaining;
    for (final job in active) {
      if (_hasMeasurableProgress(job.status) && job.progress != null) {
        sum += job.progress!.clamp(0.0, 1.0).toDouble();
        hasAnyProgress = true;
      } else if (job.status == ImportStatus.indexing) {
        sum += 0.99;
        hasAnyProgress = true;
      }
      final eta = job.estimatedRemaining;
      if (eta != null && eta > Duration.zero) {
        if (remaining == null || eta > remaining) remaining = eta;
      }
    }
    const maxLines = 6;
    final lines = <String>[
      for (final job in active.take(maxLines)) _notificationLine(job),
    ];
    if (active.length > maxLines) {
      lines.add('• و${active.length - maxLines} ملفات أخرى...');
    }
    final expandedText = lines.join('\n');
    if (!hasAnyProgress) {
      return (
        title: 'جارٍ تنزيل ${active.length} ملفات',
        text: 'جارٍ التحضير...',
        expandedText: expandedText,
        progress: null,
        indeterminate: true,
      );
    }
    final average = (sum / active.length).clamp(0.0, 1.0).toDouble();
    final percent = (average * 100).clamp(0, 100).toStringAsFixed(0);
    final text = remaining == null
        ? 'جارٍ التنزيل • $percent%'
        : 'جارٍ التنزيل • $percent% • متبقي ~${_formatNotificationDuration(remaining)}';
    return (
      title: 'جارٍ تنزيل ${active.length} ملفات',
      text: text,
      expandedText: expandedText,
      progress: average,
      indeterminate: false,
    );
  }

  void _updateNotification({bool force = false}) {
    final active = activeJobs;
    if (active.isEmpty) {
      if (_lastNotificationSignature == null) return;
      _lastNotificationSignature = null;
      unawaited(_notifications.hide());
      return;
    }
    final payload = _notificationPayload(active);
    final signature =
        '${payload.title}|${payload.text}|${payload.expandedText}|${payload.progress}|${payload.indeterminate}';
    if (!force && signature == _lastNotificationSignature) return;
    _lastNotificationSignature = signature;
    unawaited(
      _notifications.show(
        title: payload.title,
        text: payload.text,
        expandedText: payload.expandedText,
        progress: payload.progress,
        indeterminate: payload.indeterminate,
      ),
    );
  }

  void _maybeStopNotification() {
    if (activeJobs.isEmpty) {
      _lastNotificationSignature = null;
      unawaited(_notifications.hide());
    } else {
      _updateNotification(force: true);
    }
  }

  void _persist() {
    _historyRevision++;
    final snapshot = _snapshot();
    _saveChain = _saveChain
        .then((_) => _storage.saveImportHistory(snapshot))
        .catchError((Object e, StackTrace st) {
          ImportLogger.logError(
            stage: 'persist',
            operation: 'save_import_history',
            error: e,
            stackTrace: st,
          );
        });
  }

  List<Map<String, dynamic>> _snapshot() {
    final out = <Map<String, dynamic>>[];
    var historyCount = 0;
    for (final job in jobs) {
      if (job.isActive) {
        out.add(job.toMap());
        continue;
      }
      if (historyCount >= _maxHistory) continue;
      historyCount++;
      out.add(job.toMap());
    }
    return out;
  }

  @override
  void dispose() {
    _cancelProgressTimer();
    _cancelSubscription?.cancel();
    super.dispose();
  }
}

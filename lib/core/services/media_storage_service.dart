import 'dart:io';

import 'package:disk_space_plus/disk_space_plus.dart';
import 'package:flutter/services.dart';
import 'package:media_store_plus/media_store_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'import_failure.dart';
import 'import_logger.dart';

/// Where a completed import was persisted.
enum ImportStorageLocation { shared, private }

/// Result of persisting a verified media file.
class SavedMediaFile {
  final String filePath;
  final ImportStorageLocation storageLocation;
  final String? mediaStoreUri;
  final int fileSizeBytes;

  const SavedMediaFile({
    required this.filePath,
    required this.storageLocation,
    this.mediaStoreUri,
    required this.fileSizeBytes,
  });
}

/// Abstraction for disk space checks, shared MediaStore publishing, and
/// post-save file verification.
abstract class MediaStorage {
  Future<Directory> privateImportDirectory();
  Future<int?> freeBytes({required bool shared});
  Future<SavedMediaFile> saveCompletedFile({
    required String tempFilePath,
    required String targetFileName,
    required bool saveToShared,
    bool isVideo = false,
    void Function(double progress)? onSaveProgress,
  });
  Future<bool> readContentUriToTemp({
    required String contentUri,
    required String tempFilePath,
  });
  Future<void> deleteLocation(String location);
  Future<bool> deleteAudioFile(String location);
  Future<bool> locationExists(String location);
  Future<bool> verifyReadable(String location);
}

/// Streaming copy buffer used when a rename is not possible. Android's
/// `media_store_plus` copy uses a tiny 8 KB buffer, which is noticeably slow
/// for 100+ MB media files.
const int mediaCopyBufferBytes = 1024 * 1024; // 1 MB

/// How a completed temp file reached its final location.
enum FileMoveMethod { rename, copy }

class FileMoveResult {
  final File file;
  final FileMoveMethod method;

  const FileMoveResult(this.file, this.method);
}

typedef FileRenameOperation = Future<File> Function(
  File source,
  String newPath,
);
typedef FileCopyOperation = Future<void> Function(
  File source,
  File target,
  int totalBytes,
  void Function(double progress)? onProgress,
);

/// Best-effort same-volume pre-check used before attempting an atomic rename.
///
/// On POSIX (including Android) both paths share `/`, yet `/data` and
/// `/storage/emulated` can still be different mounts, so [moveOrCopyFile]
/// always falls back to copying if the rename itself fails.
bool pathsLikelyOnSameVolume(String first, String second) {
  final a = File(first).absolute.path;
  final b = File(second).absolute.path;
  if (Platform.isWindows) {
    String? drive(String path) {
      if (path.length >= 2 && path[1] == ':') {
        return path.substring(0, 2).toLowerCase();
      }
      return null;
    }

    final da = drive(a);
    final db = drive(b);
    return da != null && db != null && da == db;
  }
  return true;
}

/// Moves [source] onto [target], preferring an atomic/instant rename when the
/// two paths are on the same volume and falling back to a 1 MB buffered copy
/// (with progress) across volumes. The source temp file is removed on success.
Future<FileMoveResult> moveOrCopyFile({
  required File source,
  required File target,
  void Function(double progress)? onSaveProgress,
  FileRenameOperation? renameFile,
  FileCopyOperation? copyFile,
}) async {
  await target.parent.create(recursive: true);
  if (await target.exists()) {
    await target.delete();
  }
  final totalBytes = await source.length();
  if (pathsLikelyOnSameVolume(source.path, target.path)) {
    try {
      final moved = await (renameFile ?? (s, p) => s.rename(p))(
        source,
        target.path,
      );
      return FileMoveResult(moved, FileMoveMethod.rename);
    } on FileSystemException {
      // Cross-device rename (EXDEV) or transient filesystem error: copy below.
    }
  }
  final copy = copyFile ?? _copyFileWithProgress;
  await copy(source, target, totalBytes, onSaveProgress);
  if (await source.exists()) {
    await source.delete();
  }
  return FileMoveResult(target, FileMoveMethod.copy);
}

Future<void> _copyFileWithProgress(
  File source,
  File target,
  int totalBytes,
  void Function(double progress)? onProgress,
) async {
  final input = await source.open(mode: FileMode.read);
  RandomAccessFile? output;
  try {
    output = await target.open(mode: FileMode.write);
    final buffer = Uint8List(mediaCopyBufferBytes);
    var copied = 0;
    while (true) {
      final read = await input.readInto(buffer);
      if (read <= 0) break;
      await output.writeFrom(buffer, 0, read);
      copied += read;
      if (totalBytes > 0) {
        onProgress?.call((copied / totalBytes).clamp(0.0, 1.0).toDouble());
      }
    }
  } finally {
    try {
      await input.close();
    } catch (_) {}
    try {
      await output?.close();
    } catch (_) {}
  }
  if (totalBytes <= 0) {
    onProgress?.call(1.0);
    return;
  }
  // Ensure the UI reaches 100% even if the last chunk callback was throttled.
  onProgress?.call(1.0);
}

String mediaMimeTypeForFileName(String fileName, {bool isVideo = false}) {
  final lower = fileName.trim().toLowerCase();
  if (lower.endsWith('.mp4')) return isVideo ? 'video/mp4' : 'audio/mp4';
  if (lower.endsWith('.m4a')) return 'audio/mp4';
  if (lower.endsWith('.mp3')) return 'audio/mpeg';
  if (lower.endsWith('.webm')) return 'audio/webm';
  if (lower.endsWith('.aac')) return 'audio/aac';
  if (lower.endsWith('.ogg') || lower.endsWith('.opus')) return 'audio/ogg';
  if (lower.endsWith('.wav')) return 'audio/wav';
  if (lower.endsWith('.flac')) return 'audio/flac';
  return 'audio/mpeg';
}

/// Production Android/local storage backed by `path_provider`, `disk_space_plus`,
/// `media_store_plus`, and `com.example.melo/media_tools`.
class AndroidMediaStorage implements MediaStorage {
  static const String folderName = 'voxa_imports';
  static const String appFolderName = 'Voxa';
  static const MethodChannel _mediaToolsChannel = MethodChannel(
    'com.example.melo/media_tools',
  );
  static int _saveTokenSequence = 0;
  static final Map<String, void Function(double)> _saveProgressHandlers = {};
  static bool _saveProgressHandlerInstalled = false;
  static final Set<String> _reservedFileNames = <String>{};

  static void _installSaveProgressHandler() {
    if (_saveProgressHandlerInstalled) return;
    _saveProgressHandlerInstalled = true;
    _mediaToolsChannel.setMethodCallHandler((call) async {
      if (call.method != 'mediaStoreSaveProgress') return;
      final args = call.arguments;
      if (args is! Map) return;
      final token = args['token']?.toString();
      final callback = token == null ? null : _saveProgressHandlers[token];
      final value = (args['progress'] as num?)?.toDouble();
      if (callback != null && value != null) {
        callback(value.clamp(0.0, 1.0).toDouble());
      }
    });
  }

  bool _mediaStoreInitialized = false;

  @override
  Future<Directory> privateImportDirectory() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}$folderName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<int?> freeBytes({required bool shared}) async {
    try {
      Directory? target;
      if (shared && Platform.isAndroid) {
        target = await getExternalStorageDirectory();
      }
      target ??= await getApplicationDocumentsDirectory();
      final freeMb = await DiskSpacePlus().getFreeDiskSpaceForPath(target.path);
      if (freeMb == null) return null;
      return (freeMb * 1024 * 1024).round();
    } catch (e, st) {
      ImportLogger.logError(
        stage: 'validating',
        operation: 'free_space_check',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  @override
  Future<SavedMediaFile> saveCompletedFile({
    required String tempFilePath,
    required String targetFileName,
    required bool saveToShared,
    bool isVideo = false,
    void Function(double progress)? onSaveProgress,
  }) async {
    final tempFile = File(tempFilePath);
    if (!await tempFile.exists()) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.corruptedMedia,
          stage: 'saving',
          userMessage: 'الملف المؤقت مفقود قبل الحفظ.',
          debugMessage: 'Missing source temp file: $tempFilePath',
          originalExceptionType: 'FileSystemException',
          isRetryable: true,
        ),
      );
    }
    final size = await tempFile.length();
    if (size <= 0) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.corruptedMedia,
          stage: 'saving',
          userMessage: 'الملف الناتج فارغ (0 بايت) ولن يتم حفظه.',
          debugMessage: 'Empty source file: $tempFilePath',
          originalExceptionType: 'FormatException',
          isRetryable: true,
        ),
      );
    }

    final dir = await privateImportDirectory();
    final existing = dir
        .listSync()
        .whereType<File>()
        .map((f) => _fileName(f.path))
        .toSet()
      ..addAll(_reservedFileNames);
    final uniqueName = _deduplicateName(targetFileName, existing);
    _reservedFileNames.add(uniqueName);
    final privatePath = '${dir.path}${Platform.pathSeparator}$uniqueName';

    try {
      String workingPath = tempFilePath;
      if (tempFilePath != privatePath) {
        // Prefer the atomic same-volume rename. If temp lives on another volume,
        // fall back to the 1 MB buffered copy (only reporting progress here when
        // this private copy is the final destination, not an intermediate step).
        final move = await moveOrCopyFile(
          source: tempFile,
          target: File(privatePath),
          onSaveProgress: saveToShared ? null : onSaveProgress,
        );
        workingPath = move.file.path;
      }

    if (saveToShared && Platform.isAndroid) {
      // Fast native MediaStore path: IS_PENDING=1 insert, optional rename,
      // 1 MB buffered copy with ~200 ms progress events, IS_PENDING=0.
      final fast = await _saveToMediaStoreFast(
        sourcePath: workingPath,
        displayName: uniqueName,
        isVideo: isVideo,
        onProgress: onSaveProgress,
      );
      if (fast != null) {
        final readable = await verifyReadable(fast.uri);
        if (readable) {
          await _deleteWorkingCopy(workingPath);
          onSaveProgress?.call(1.0);
          return SavedMediaFile(
            filePath: fast.location,
            storageLocation: ImportStorageLocation.shared,
            mediaStoreUri: fast.uri,
            fileSizeBytes: fast.size > 0 ? fast.size : size,
          );
        }
        ImportLogger.logError(
          stage: 'saving',
          operation: 'verify_mediastore_uri',
          error:
              'Fast MediaStore save returned unreadable URI; cleaning up and trying fallback',
        );
        // Best-effort cleanup of the unreadable MediaStore row before falling
        // back to the legacy media_store_plus publisher with workingPath intact.
        try {
          await deleteAudioFile(fast.uri);
        } catch (_) {}
      }

      // Fallback for API < 29 or native failures (existing media_store_plus path).
      final published = await _publishToMediaStore(
        workingPath,
        isVideo: isVideo,
      );
      if (published != null) {
        final readable = await verifyReadable(published.uri);
        if (!readable) {
          ImportLogger.logError(
            stage: 'saving',
            operation: 'verify_mediastore_uri',
            error: 'MediaStore returned URI that failed readability check',
          );
          try {
            await deleteAudioFile(published.uri);
          } catch (_) {}
          throw ImportException(
            ImportFailure(
              code: ImportErrorCode.mediaStoreFailed,
              stage: 'saving',
              userMessage: 'تعذر التحقق من صلاحية الملف بعد حفظه في مجلد Voxa.',
              debugMessage:
                  'MediaStore URI failed readability check: ${published.uri}',
              originalExceptionType: 'FileSystemException',
              isRetryable: true,
            ),
          );
        }
        // Clean up the app-private temporary copy once shared copy is verified.
        await _deleteWorkingCopy(workingPath);
        if (workingPath != tempFilePath) {
          await _deleteWorkingCopy(tempFilePath);
        }
        onSaveProgress?.call(1.0);
        return SavedMediaFile(
          filePath: published.location,
          storageLocation: ImportStorageLocation.shared,
          mediaStoreUri: published.uri,
          fileSizeBytes: size,
        );
      }
    }

    final verifiedPrivate = File(workingPath);
    if (!await verifiedPrivate.exists() ||
        await verifiedPrivate.length() <= 0) {
      throw ImportException(
        ImportFailure(
          code: ImportErrorCode.mediaStoreFailed,
          stage: 'saving',
          userMessage: 'تعذر حفظ الملف في مجلد Voxa.',
          debugMessage: 'Private file missing/empty at $workingPath',
          originalExceptionType: 'FileSystemException',
          isRetryable: true,
        ),
      );
    }

      onSaveProgress?.call(1.0);
      return SavedMediaFile(
        filePath: workingPath,
        storageLocation: ImportStorageLocation.private,
        fileSizeBytes: await verifiedPrivate.length(),
      );
    } finally {
      _reservedFileNames.remove(uniqueName);
    }
  }

  Future<void> _deleteWorkingCopy(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e, st) {
      ImportLogger.logError(
        stage: 'saving',
        operation: 'cleanup_private_after_mediastore',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<_FastMediaStoreResult?> _saveToMediaStoreFast({
    required String sourcePath,
    required String displayName,
    required bool isVideo,
    void Function(double progress)? onProgress,
  }) async {
    if (!Platform.isAndroid) return null;
    final token =
        'melo_save_${DateTime.now().microsecondsSinceEpoch}_${_saveTokenSequence++}';
    _installSaveProgressHandler();
    if (onProgress != null) {
      _saveProgressHandlers[token] = onProgress;
    }
    try {
      final raw = await _mediaToolsChannel.invokeMethod<Object?>(
        'saveCompletedAudioToMediaStore',
        {
          'sourcePath': sourcePath,
          'displayName': displayName,
          'mimeType': mediaMimeTypeForFileName(displayName, isVideo: isVideo),
          'token': token,
          'isVideo': isVideo,
        },
      );
      if (raw is! Map) return null;
      if (raw['success'] != true) {
        ImportLogger.logInfo(
          stage: 'saving',
          operation: 'fast_mediastore_save_fallback',
          message:
              'Native MediaStore save failed (${raw['errorCode']}): ${raw['errorMessage']}',
        );
        return null;
      }
      final uri = (raw['uri'] ?? '').toString().trim();
      if (uri.isEmpty) return null;
      final location = (raw['location'] ?? '').toString().trim();
      final savedSize = (raw['size'] as num?)?.toInt() ?? 0;
      return _FastMediaStoreResult(
        uri: uri,
        location: location.isEmpty ? uri : location,
        size: savedSize,
      );
    } on PlatformException catch (e, st) {
      ImportLogger.logError(
        stage: 'saving',
        operation: 'fast_mediastore_save',
        error: e,
        stackTrace: st,
      );
      return null;
    } catch (e, st) {
      ImportLogger.logError(
        stage: 'saving',
        operation: 'fast_mediastore_save',
        error: e,
        stackTrace: st,
      );
      return null;
    } finally {
      _saveProgressHandlers.remove(token);
    }
  }

  @override
  Future<bool> readContentUriToTemp({
    required String contentUri,
    required String tempFilePath,
  }) async {
    if (!Platform.isAndroid) return false;
    await _ensureMediaStore();
    return MediaStore().readFileUsingUri(
      uriString: contentUri,
      tempFilePath: tempFilePath,
    );
  }

  @override
  Future<void> deleteLocation(String location) async {
    await deleteAudioFile(location);
  }

  @override
  Future<bool> deleteAudioFile(String location) =>
      deleteTrackLocation(location);

  /// Deletes a track or imported audio file using `com.example.melo/media_tools`
  /// on Android (supporting scoped storage / MediaStore delete prompts) or
  /// direct filesystem deletion on other platforms.
  static Future<bool> deleteTrackLocation(String location) async {
    final trimmed = location.trim();
    if (trimmed.isEmpty) return false;
    try {
      if (Platform.isAndroid) {
        final deleted = await _mediaToolsChannel.invokeMethod<bool>(
          'deleteAudioFile',
          {'uri': trimmed},
        );
        return deleted ?? false;
      }
      final path = trimmed.startsWith('file://')
          ? Uri.parse(trimmed).toFilePath()
          : trimmed;
      final file = File(path);
      if (!await file.exists()) return true;
      await file.delete();
      return !await file.exists();
    } catch (e, st) {
      ImportLogger.logError(
        stage: 'cleanup',
        operation: 'delete_audio_file',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  @override
  Future<bool> locationExists(String location) async {
    if (location.startsWith('content://')) {
      if (!Platform.isAndroid) return true;
      try {
        // `media_store_plus.isFileUriExist` only recognizes SAF document URIs
        // and always reports MediaStore content URIs as missing. Probe the
        // URI through the native resolver so deleted MediaStore rows are
        // detected reliably.
        final ok = await _mediaToolsChannel.invokeMethod<bool>(
          'verifyContentUriReadable',
          {'uri': location},
        );
        return ok ?? false;
      } catch (e, st) {
        ImportLogger.logError(
          stage: 'indexing',
          operation: 'mediastore_exists',
          error: e,
          stackTrace: st,
        );
        return true;
      }
    }
    return File(location).existsSync();
  }

  @override
  Future<bool> verifyReadable(String location) async {
    if (location.startsWith('content://')) {
      if (!Platform.isAndroid) return true;
      try {
        final ok = await _mediaToolsChannel.invokeMethod<bool>(
          'verifyContentUriReadable',
          {'uri': location},
        );
        return ok ?? false;
      } catch (e, st) {
        ImportLogger.logError(
          stage: 'saving',
          operation: 'verify_content_uri',
          error: e,
          stackTrace: st,
        );
        return locationExists(location);
      }
    }
    final file = File(location);
    if (!await file.exists()) return false;
    return await file.length() > 0;
  }

  Future<({String location, String uri})?> _publishToMediaStore(
    String filePath, {
    required bool isVideo,
  }) async {
    try {
      await _ensureMediaStore();
      final sdk = await MediaStore().getPlatformSDKInt();
      // media_store_plus uses direct File copy when sdk <= 29, which requires
      // WRITE_EXTERNAL_STORAGE on Android 9/10.
      if (sdk <= 29 && await Permission.storage.isDenied) {
        final status = await Permission.storage.request();
        if (!status.isGranted) {
          ImportLogger.logInfo(
            stage: 'saving',
            operation: 'storage_permission_denied',
            message:
                'Storage permission denied on SDK $sdk; using private Voxa folder',
          );
          return null;
        }
      }
      final info = await MediaStore().saveFile(
        tempFilePath: filePath,
        dirType: isVideo ? DirType.video : DirType.audio,
        dirName: isVideo ? DirName.movies : DirName.music,
      );
      if (info == null) {
        ImportLogger.logInfo(
          stage: 'saving',
          operation: 'mediastore_save_null',
          message: 'MediaStore.saveFile returned null; falling back to private storage',
        );
        return null;
      }
      final uri = info.uri.toString();
      String? path;
      try {
        path = await MediaStore().getFilePathFromUri(uriString: uri);
      } catch (e, st) {
        ImportLogger.logError(
          stage: 'saving',
          operation: 'mediastore_resolve_path',
          error: e,
          stackTrace: st,
        );
      }
      return (location: path ?? uri, uri: uri);
    } catch (e, st) {
      ImportLogger.logError(
        stage: 'saving',
        operation: 'mediastore_publish',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  Future<void> _ensureMediaStore() async {
    if (_mediaStoreInitialized) return;
    MediaStore.appFolder = appFolderName;
    await MediaStore.ensureInitialized();
    _mediaStoreInitialized = true;
  }

  static String _fileName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final index = normalized.lastIndexOf('/');
    return index < 0 ? normalized : normalized.substring(index + 1);
  }

  static String _deduplicateName(String desired, Set<String> existing) {
    if (!existing.contains(desired)) return desired;
    final dot = desired.lastIndexOf('.');
    final base = dot > 0 ? desired.substring(0, dot) : desired;
    final ext = dot > 0 ? desired.substring(dot) : '';
    var counter = 2;
    var candidate = '$base ($counter)$ext';
    while (existing.contains(candidate)) {
      counter++;
      candidate = '$base ($counter)$ext';
    }
    return candidate;
  }
}

class _FastMediaStoreResult {
  final String uri;
  final String location;
  final int size;

  const _FastMediaStoreResult({
    required this.uri,
    required this.location,
    required this.size,
  });
}

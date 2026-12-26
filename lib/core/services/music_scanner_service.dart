import 'dart:io';

import 'package:on_audio_query/on_audio_query.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../data/models/models.dart';
import 'library_path_utils.dart';

enum PermissionState { granted, denied, permanentlyDenied, restricted }

class MusicScannerService {
  final OnAudioQuery _audioQuery = OnAudioQuery();

  Future<bool> hasPermission() async {
    if (Platform.isAndroid) {
      return (await Permission.audio.status).isGranted ||
          (await Permission.storage.status).isGranted;
    }
    return (await Permission.mediaLibrary.status).isGranted;
  }

  Future<PermissionState> ensurePermission() async {
    // Android 13+ uses READ_MEDIA_AUDIO, older uses READ_EXTERNAL_STORAGE.
    // permission_handler maps these appropriately on supported versions.
    if (Platform.isAndroid) {
      final audioStatus = await Permission.audio.status;
      if (audioStatus.isGranted) return PermissionState.granted;
      final req = await Permission.audio.request();
      if (req.isGranted) return PermissionState.granted;
      if (req.isPermanentlyDenied) return PermissionState.permanentlyDenied;
      // Fallback for older Android where Permission.audio may not apply.
      final storage = await Permission.storage.status;
      if (storage.isGranted) return PermissionState.granted;
      final req2 = await Permission.storage.request();
      if (req2.isGranted) return PermissionState.granted;
      if (req2.isPermanentlyDenied) return PermissionState.permanentlyDenied;
      return PermissionState.denied;
    }
    // iOS / others
    final status = await Permission.mediaLibrary.request();
    if (status.isGranted) return PermissionState.granted;
    if (status.isPermanentlyDenied) return PermissionState.permanentlyDenied;
    return PermissionState.denied;
  }

  Future<List<Track>> scan() async {
    final songs = await _audioQuery.querySongs(
      sortType: SongSortType.DATE_ADDED,
      orderType: OrderType.DESC_OR_GREATER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );
    final tracks = <Track>[];
    for (final s in songs) {
      final uri = s.uri;
      if (uri == null || uri.isEmpty) continue;
      // Filter out very short/non-music clips (< 10s) where duration is known
      final dur = Duration(milliseconds: s.duration ?? 0);
      if (s.duration != null && s.duration! > 0 && s.duration! < 10000) {
        continue;
      }
      final dataPath = s.data.trim();
      final rawSize = s.size;
      final fileSizeBytes = rawSize > 0 ? rawSize : null;
      final folderPath = folderPathFromLocation(
        dataPath.isNotEmpty ? dataPath : uri,
      );
      tracks.add(
        Track(
          id: s.id,
          title: (s.title).trim().isEmpty
              ? (s.displayNameWOExt)
              : s.title.trim(),
          artist: (s.artist ?? '').trim().isEmpty || s.artist == '<unknown>'
              ? 'فنان غير معروف'
              : s.artist!.trim(),
          album: (s.album ?? '').trim().isEmpty || s.album == '<unknown>'
              ? 'ألبوم غير معروف'
              : s.album!.trim(),
          albumArt:
              null, // Resolved via QueryArtworkWidget/on_audio_query by id
          uri: uri,
          duration: dur,
          genre: s.genre,
          dateAdded: s.dateAdded,
          mediaStoreUri: uri.startsWith('content://') ? uri : null,
          filePath: dataPath.isEmpty ? null : dataPath,
          folderPath: folderPath,
          fileSizeBytes: fileSizeBytes,
        ),
      );
    }
    return tracks;
  }
}

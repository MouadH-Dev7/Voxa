import '../../data/models/models.dart';

/// Normalizes a media location into a slash-separated path.
///
/// Accepts plain filesystem paths, `file://` URIs and Storage Access Framework
/// (`content://...`) tree/document URIs. For SAF URIs that identify a primary
/// external-storage location, the equivalent `/storage/emulated/0/...` path is
/// returned so it can be compared with MediaStore file paths. Unknown content
/// URIs (for example MediaStore item URIs that carry no path) return an empty
/// string because they do not reveal a real folder.
String normalizeMediaPath(String? raw) {
  var value = (raw ?? '').trim();
  if (value.isEmpty) return '';
  if (value.startsWith('content://')) {
    final resolved = _resolveDocumentUri(value);
    if (resolved == null || resolved.isEmpty) return '';
    value = resolved;
  } else if (value.startsWith('file://')) {
    try {
      value = Uri.parse(value).toFilePath();
    } catch (_) {
      return '';
    }
  } else if (value.contains('://')) {
    return '';
  }
  value = value.replaceAll('\\', '/');
  value = value.replaceAll(RegExp(r'/+'), '/');
  if (value.length > 1 && value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

String? _resolveDocumentUri(String raw) {
  try {
    final uri = Uri.parse(raw);
    final segments = uri.pathSegments;
    String? id;
    // A document URI can live under a tree URI; the document id points at the
    // actual file while the tree id only identifies the picked folder.
    for (final marker in const ['document', 'tree']) {
      for (var i = 0; i + 1 < segments.length; i++) {
        if (segments[i] == marker && segments[i + 1].trim().isNotEmpty) {
          id = segments[i + 1].trim();
          break;
        }
      }
      if (id != null) break;
    }
    id ??= segments.isNotEmpty ? segments.last.trim() : null;
    if (id == null || id.isEmpty) return null;
    if (id.startsWith('primary:')) {
      final rest = id.substring('primary:'.length).replaceAll('\\', '/');
      final relative = rest.startsWith('/') ? rest.substring(1) : rest;
      return '/storage/emulated/0/$relative';
    }
    if (id.startsWith('raw:')) {
      return id.substring('raw:'.length);
    }
    if (id.startsWith('/')) return id;
    // Removable/external storage volumes use ids such as `1A2B-3C4D:Music`.
    // Android mounts them under `/storage/<volume id>/...`.
    final volume = RegExp(r'^([A-Za-z0-9]{4}-[A-Za-z0-9]{4}):(.*)$')
        .firstMatch(id);
    if (volume != null) {
      final rest = volume
          .group(2)!
          .replaceAll('\\', '/')
          .replaceFirst(RegExp(r'^/+'), '');
      return '/storage/${volume.group(1)}/$rest';
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Returns the real folder containing a file location, or `null` when the
/// location does not reveal a folder.
String? folderPathFromLocation(String? location) {
  final normalized = normalizeMediaPath(location);
  if (normalized.isEmpty) return null;
  final slash = normalized.lastIndexOf('/');
  if (slash < 0) return null;
  if (slash == 0) return '/';
  return normalized.substring(0, slash);
}

/// Returns the real folder for [track], preferring the persisted folder path,
/// then the file path, then file-like URIs. Returns `null` when only an opaque
/// MediaStore content URI is available.
String? realFolderPathForTrack(Track track) {
  final explicit = normalizeMediaPath(track.folderPath);
  if (explicit.isNotEmpty) return explicit;
  final fromFilePath = folderPathFromLocation(track.filePath);
  if (fromFilePath != null) return fromFilePath;
  final fromUri = folderPathFromLocation(track.uri);
  if (fromUri != null) return fromUri;
  return folderPathFromLocation(track.mediaStoreUri);
}

String folderNameFromPath(String path) {
  final normalized = normalizeMediaPath(path);
  if (normalized.isEmpty) return '';
  if (normalized == '/') return '/';
  final slash = normalized.lastIndexOf('/');
  return slash < 0 ? normalized : normalized.substring(slash + 1);
}

/// True when [path] is the [folder] itself or lives in one of its subfolders.
bool isPathInsideFolder(String path, String folder) {
  final p = normalizeMediaPath(path);
  final f = normalizeMediaPath(folder);
  if (p.isEmpty || f.isEmpty) return false;
  if (f == '/') return p.startsWith('/');
  return p == f || p.startsWith('$f/');
}

import '../../../core/services/library_path_utils.dart';
import '../../../data/models/models.dart';

enum LibrarySortMode {
  newest('الأحدث إضافة'),
  oldest('الأقدم إضافة'),
  name('الاسم'),
  artist('الفنان'),
  album('الألبوم'),
  duration('المدة'),
  folder('المجلد'),
  format('الصيغة');

  final String label;
  const LibrarySortMode(this.label);
}

enum LibrarySourceFilter { all, imported, device }

enum LibraryDurationFilter { any, short, medium, long }

class LibraryFilters {
  final bool favoritesOnly;
  final LibrarySourceFilter source;
  final LibraryDurationFilter duration;

  /// Lower-case file extension key, empty for any format.
  final String format;

  const LibraryFilters({
    this.favoritesOnly = false,
    this.source = LibrarySourceFilter.all,
    this.duration = LibraryDurationFilter.any,
    this.format = '',
  });

  static const empty = LibraryFilters();

  int get activeCount =>
      (favoritesOnly ? 1 : 0) +
      (source != LibrarySourceFilter.all ? 1 : 0) +
      (duration != LibraryDurationFilter.any ? 1 : 0) +
      (format.isNotEmpty ? 1 : 0);

  bool get isActive => activeCount > 0;

  LibraryFilters copyWith({
    bool? favoritesOnly,
    LibrarySourceFilter? source,
    LibraryDurationFilter? duration,
    String? format,
  }) => LibraryFilters(
    favoritesOnly: favoritesOnly ?? this.favoritesOnly,
    source: source ?? this.source,
    duration: duration ?? this.duration,
    format: format ?? this.format,
  );
}

/// Case/Arabic-insensitive normalization used for search and sorting.
String normalizeSearchText(String input) {
  var value = input.toLowerCase().trim();
  value = value.replaceAll(RegExp(r'[\u0617-\u061A\u064B-\u0652\u0640]'), '');
  value = value
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ٱ', 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ئ', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ة', 'ه');
  value = value.replaceAll(RegExp(r'\s+'), ' ');
  return value;
}

String trackFormatKey(Track track) {
  for (final candidate in [track.filePath, track.uri]) {
    final value = (candidate ?? '').trim();
    if (value.isEmpty) continue;
    final withoutQuery = value.split('?').first.split('#').first;
    final match = RegExp(r'\.([A-Za-z0-9]{1,6})$').firstMatch(withoutQuery);
    if (match != null) {
      final ext = match.group(1)!.toLowerCase();
      if (ext.isNotEmpty) return ext;
    }
  }
  final label = (track.formatLabel ?? '').trim().toLowerCase();
  if (label.isNotEmpty) {
    final match = RegExp(r'\b(mp3|m4a|aac|flac|wav|ogg|opus|wma|mp4)\b')
        .firstMatch(label);
    if (match != null) return match.group(1)!;
  }
  return 'other';
}

bool isImportedLibraryTrack(Track track) {
  if (track.album.trim() == 'مستوردات Voxa') return true;
  if ((track.formatLabel ?? '').trim().isNotEmpty) return true;
  return (track.videoId ?? '').trim().isNotEmpty;
}

String _baseNameOfTrack(Track track) {
  final fromPath = normalizeMediaPath(track.filePath);
  if (fromPath.isNotEmpty) {
    final slash = fromPath.lastIndexOf('/');
    return slash >= 0 ? fromPath.substring(slash + 1) : fromPath;
  }
  final fromUri = normalizeMediaPath(track.uri);
  if (fromUri.isNotEmpty) {
    final slash = fromUri.lastIndexOf('/');
    return slash >= 0 ? fromUri.substring(slash + 1) : fromUri;
  }
  return '';
}

String _searchHaystack(Track track) {
  final folder = realFolderPathForTrack(track);
  final folderName = folder == null ? '' : folderNameFromPath(folder);
  final format = trackFormatKey(track);
  return normalizeSearchText(
    [
      track.title,
      track.artist,
      track.album,
      track.genre ?? '',
      folder ?? '',
      folderName,
      track.formatLabel ?? '',
      format,
      _baseNameOfTrack(track),
    ].join(' '),
  );
}

bool _matchesDuration(Track track, LibraryDurationFilter filter) {
  final seconds = track.duration.inSeconds;
  switch (filter) {
    case LibraryDurationFilter.any:
      return true;
    case LibraryDurationFilter.short:
      return seconds > 0 && seconds < 300;
    case LibraryDurationFilter.medium:
      return seconds >= 300 && seconds <= 1200;
    case LibraryDurationFilter.long:
      return seconds > 1200;
  }
}

List<Track> filterLibraryTracks(
  List<Track> tracks, {
  String query = '',
  LibraryFilters filters = LibraryFilters.empty,
  bool Function(int id)? isFavorite,
}) {
  final tokens = normalizeSearchText(query)
      .split(' ')
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
  final haystacks = tokens.isEmpty
      ? const <String>[]
      : tracks.map(_searchHaystack).toList(growable: false);
  final result = <Track>[];
  for (var i = 0; i < tracks.length; i++) {
    final track = tracks[i];
    if (tokens.isNotEmpty) {
      final haystack = haystacks[i];
      var matchesAll = true;
      for (final token in tokens) {
        if (!haystack.contains(token)) {
          matchesAll = false;
          break;
        }
      }
      if (!matchesAll) continue;
    }
    if (filters.favoritesOnly &&
        (isFavorite == null || !isFavorite(track.id))) {
      continue;
    }
    final imported = isImportedLibraryTrack(track);
    if (filters.source == LibrarySourceFilter.imported && !imported) continue;
    if (filters.source == LibrarySourceFilter.device && imported) continue;
    if (!_matchesDuration(track, filters.duration)) continue;
    if (filters.format.isNotEmpty && trackFormatKey(track) != filters.format) {
      continue;
    }
    result.add(track);
  }
  return result;
}

int _compareTracks(Track a, Track b, LibrarySortMode mode) {
  switch (mode) {
    case LibrarySortMode.newest:
    case LibrarySortMode.oldest:
      return (a.dateAdded ?? 0).compareTo(b.dateAdded ?? 0);
    case LibrarySortMode.name:
      return normalizeSearchText(a.titleOrUnknown)
          .compareTo(normalizeSearchText(b.titleOrUnknown));
    case LibrarySortMode.artist:
      return normalizeSearchText(a.artistOrUnknown)
          .compareTo(normalizeSearchText(b.artistOrUnknown));
    case LibrarySortMode.album:
      return normalizeSearchText(a.albumOrUnknown)
          .compareTo(normalizeSearchText(b.albumOrUnknown));
    case LibrarySortMode.duration:
      return a.duration.compareTo(b.duration);
    case LibrarySortMode.folder:
      final folderA = realFolderPathForTrack(a) ?? '';
      final folderB = realFolderPathForTrack(b) ?? '';
      return normalizeSearchText(folderA)
          .compareTo(normalizeSearchText(folderB));
    case LibrarySortMode.format:
      final cmp = trackFormatKey(a).compareTo(trackFormatKey(b));
      if (cmp != 0) return cmp;
      return normalizeSearchText(a.titleOrUnknown)
          .compareTo(normalizeSearchText(b.titleOrUnknown));
  }
}

List<Track> sortLibraryTracks(
  List<Track> tracks,
  LibrarySortMode mode, {
  bool ascending = true,
}) {
  final sorted = List<Track>.from(tracks);
  sorted.sort((a, b) {
    var cmp = _compareTracks(a, b, mode);
    if (!ascending) cmp = -cmp;
    if (cmp != 0) return cmp;
    return a.id.compareTo(b.id);
  });
  return sorted;
}

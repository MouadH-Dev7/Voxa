import '../models/video_item.dart';

/// Sort modes offered by the Video Library.
enum VideoSortMode {
  dateAddedDesc('recent_added', 'الأحدث إضافة'),
  dateModifiedDesc('recent_modified', 'الأحدث تعديلًا'),
  nameAsc('name', 'الاسم'),
  durationDesc('duration', 'المدة'),
  sizeDesc('size', 'الحجم'),
  seasonCountDesc('seasons', 'عدد المواسم'),
  episodeCountDesc('episodes', 'عدد الحلقات'),
  releaseYearDesc('year', 'سنة الإصدار');

  final String wireName;
  final String label;

  const VideoSortMode(this.wireName, this.label);

  static VideoSortMode fromWire(Object? raw) {
    for (final mode in values) {
      if (mode.wireName == raw || mode.name == raw) return mode;
    }
    return VideoSortMode.dateAddedDesc;
  }
}

enum VideoViewMode {
  grid('grid'),
  list('list');

  final String wireName;
  const VideoViewMode(this.wireName);

  static VideoViewMode fromWire(Object? raw) {
    return raw == VideoViewMode.list.wireName
        ? VideoViewMode.list
        : VideoViewMode.grid;
  }
}

List<VideoItem> sortVideos(List<VideoItem> items, VideoSortMode mode) {
  final sorted = [...items];
  int compareNullableDesc(int? a, int? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return b.compareTo(a);
  }

  sorted.sort((a, b) {
    final primary = switch (mode) {
      VideoSortMode.dateAddedDesc => compareNullableDesc(
        a.dateAdded,
        b.dateAdded,
      ),
      VideoSortMode.dateModifiedDesc => compareNullableDesc(
        a.dateModified,
        b.dateModified,
      ),
      VideoSortMode.nameAsc => a.effectiveTitle.toLowerCase().compareTo(
        b.effectiveTitle.toLowerCase(),
      ),
      VideoSortMode.durationDesc => compareNullableDesc(
        a.durationMs,
        b.durationMs,
      ),
      VideoSortMode.sizeDesc => compareNullableDesc(a.sizeBytes, b.sizeBytes),
      // Organization-level modes are handled by the library screens; for a
      // flat video list the stable title order is the safe fallback.
      VideoSortMode.seasonCountDesc ||
      VideoSortMode.episodeCountDesc ||
      VideoSortMode.releaseYearDesc => a.effectiveTitle.toLowerCase().compareTo(
        b.effectiveTitle.toLowerCase(),
      ),
    };
    if (primary != 0) return primary;
    final byName = a.effectiveTitle.toLowerCase().compareTo(
      b.effectiveTitle.toLowerCase(),
    );
    if (byName != 0) return byName;
    return a.id.compareTo(b.id);
  });
  return sorted;
}

String formatVideoDuration(int? durationMs) {
  if (durationMs == null || durationMs <= 0) return '--:--';
  final d = Duration(milliseconds: durationMs);
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

String formatVideoSize(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  if (bytes < 1024) return '$bytes بايت';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} ك.ب';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} م.ب';
  return '${(mb / 1024).toStringAsFixed(2)} ج.ب';
}

String formatVideoResolution(int? width, int? height) {
  if (width == null || height == null || width <= 0 || height <= 0) return '';
  return '${width}x$height';
}

/// Compact overlay label such as `1080p`, falling back to the raw width.
String formatVideoResolutionShort(int? width, int? height) {
  if (height != null && height > 0) return '${height}p';
  if (width != null && width > 0) return '${width}px';
  return '';
}

String formatVideoDate(int? epochSeconds) {
  if (epochSeconds == null || epochSeconds <= 0) return '';
  final date = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}/${two(date.month)}/${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}

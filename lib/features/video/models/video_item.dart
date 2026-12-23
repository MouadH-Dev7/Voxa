/// One local video discovered through Android MediaStore.
///
/// The MediaStore `content://` URI is the primary identity. Filesystem paths
/// are kept only as optional metadata because scoped storage may hide them.
class VideoItem {
  final String id;
  final String uri;
  final String displayName;
  final String title;
  final String fileName;
  final String? path;
  final String? relativePath;
  final String? mimeType;
  final int? durationMs;
  final int? sizeBytes;
  final int? width;
  final int? height;
  final int? dateAdded;
  final int? dateModified;
  final int? dateTaken;
  final String? folderName;
  final bool isFavorite;

  /// Reserved for a later round; persisted when present.
  final int? lastPlayedAt;

  /// Reserved for a later round; persisted when present.
  final int? playbackPositionMs;

  const VideoItem({
    required this.id,
    required this.uri,
    this.displayName = '',
    this.title = '',
    this.fileName = '',
    this.path,
    this.relativePath,
    this.mimeType,
    this.durationMs,
    this.sizeBytes,
    this.width,
    this.height,
    this.dateAdded,
    this.dateModified,
    this.dateTaken,
    this.folderName,
    this.isFavorite = false,
    this.lastPlayedAt,
    this.playbackPositionMs,
  });

  String get effectiveTitle {
    final t = title.trim();
    if (t.isNotEmpty) return t;
    final d = displayName.trim();
    if (d.isNotEmpty) return d;
    final f = fileName.trim();
    if (f.isNotEmpty) return f;
    return 'فيديو';
  }

  bool get hasResolution =>
      width != null && height != null && width! > 0 && height! > 0;

  Duration? get duration => durationMs == null || durationMs! <= 0
      ? null
      : Duration(milliseconds: durationMs!);

  VideoItem withFavorite(bool value) {
    if (isFavorite == value) return this;
    return VideoItem(
      id: id,
      uri: uri,
      displayName: displayName,
      title: title,
      fileName: fileName,
      path: path,
      relativePath: relativePath,
      mimeType: mimeType,
      durationMs: durationMs,
      sizeBytes: sizeBytes,
      width: width,
      height: height,
      dateAdded: dateAdded,
      dateModified: dateModified,
      dateTaken: dateTaken,
      folderName: folderName,
      isFavorite: value,
      lastPlayedAt: lastPlayedAt,
      playbackPositionMs: playbackPositionMs,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'uri': uri,
    'displayName': displayName,
    'title': title,
    'fileName': fileName,
    if (path != null) 'path': path,
    if (relativePath != null) 'relativePath': relativePath,
    if (mimeType != null) 'mimeType': mimeType,
    if (durationMs != null) 'durationMs': durationMs,
    if (sizeBytes != null) 'sizeBytes': sizeBytes,
    if (width != null) 'width': width,
    if (height != null) 'height': height,
    if (dateAdded != null) 'dateAdded': dateAdded,
    if (dateModified != null) 'dateModified': dateModified,
    if (dateTaken != null) 'dateTaken': dateTaken,
    if (folderName != null) 'folderName': folderName,
    'isFavorite': isFavorite,
    if (lastPlayedAt != null) 'lastPlayedAt': lastPlayedAt,
    if (playbackPositionMs != null) 'playbackPositionMs': playbackPositionMs,
  };

  factory VideoItem.fromMap(Map<String, dynamic> map) {
    final uri = _asString(map['uri']) ?? '';
    return VideoItem(
      id: _asString(map['id']) ?? uri,
      uri: uri,
      displayName: _asString(map['displayName']) ?? '',
      title: _asString(map['title']) ?? '',
      fileName: _asString(map['fileName']) ?? '',
      path: _asString(map['path']),
      relativePath: _asString(map['relativePath']),
      mimeType: _asString(map['mimeType']),
      durationMs: _positiveInt(map['durationMs']),
      sizeBytes: _positiveInt(map['sizeBytes']),
      width: _positiveInt(map['width']),
      height: _positiveInt(map['height']),
      dateAdded: _positiveInt(map['dateAdded']),
      dateModified: _positiveInt(map['dateModified']),
      dateTaken: _positiveInt(map['dateTaken']),
      folderName: _asString(map['folderName']),
      isFavorite: map['isFavorite'] == true,
      lastPlayedAt: _positiveInt(map['lastPlayedAt']),
      playbackPositionMs: _positiveInt(map['playbackPositionMs']),
    );
  }

  static String? _asString(Object? value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static int? _positiveInt(Object? value) {
    final parsed = value is int
        ? value
        : (value is num ? value.toInt() : int.tryParse('$value'));
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VideoItem &&
        other.id == id &&
        other.uri == uri &&
        other.dateModified == dateModified &&
        other.sizeBytes == sizeBytes &&
        other.isFavorite == isFavorite;
  }

  @override
  int get hashCode => Object.hash(id, uri, dateModified, sizeBytes, isFavorite);

  @override
  String toString() => 'VideoItem($id, $effectiveTitle)';
}

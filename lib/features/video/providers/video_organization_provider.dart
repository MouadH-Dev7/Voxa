import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../../core/services/storage_service.dart';
import '../models/video_classification.dart';
import '../models/video_group.dart';
import '../models/video_item.dart';
import '../models/video_organization.dart';
import '../models/video_organization_override.dart';
import '../services/video_classification_service.dart';
import '../services/video_grouping_engine.dart';
import '../services/video_organization_service.dart';
import '../services/video_player_preferences.dart';

typedef VideoOrganizerRunner = Future<VideoOrganizationResult> Function(
  List<VideoItem> videos,
  Map<String, VideoOrganizationOverride> overrides,
);

typedef VideoGroupingRunner = Future<VideoGroupingResult> Function(
  List<VideoItem> videos,
  Map<String, VideoGroupMeta> metaByVideoId,
  VideoGroupOverrides overrides,
);

/// Owns virtual organization state, smart automatic video grouping, manual
/// overrides, and watched/resume snapshots.
///
/// Automatic work is cached by a signature of the video metadata + overrides;
/// manual corrections are persisted separately from MediaStore.
class VideoOrganizationProvider extends ChangeNotifier {
  static const int storageSchemaVersion = 1;

  // Raw-keyed decode caches: constructing another provider instance with the
  // same persisted JSON reuses the decoded overrides.
  static String? _overridesDecodedRaw;
  static Map<String, VideoOrganizationOverride>? _overridesDecodedCache;
  static String? _groupOverridesDecodedRaw;
  static VideoGroupOverrides? _groupOverridesDecodedCache;

  final StorageService _storage;
  final VideoOrganizerRunner? runner;
  final VideoGroupingRunner? groupingRunner;
  final Map<String, VideoOrganizationOverride> _overrides;
  VideoGroupOverrides _groupOverrides;
  bool _autoGroupEnabled;
  final Set<String> _watchedUris;
  final Map<String, Duration> _resumePositions = {};

  VideoOrganizationResult _result = VideoOrganizationResult.empty;
  VideoGroupingResult _groupingResult = VideoGroupingResult.empty;
  String _signature = '';
  bool _organizing = false;

  /// Bumped on every override/move/rename/merge mutation so the sync
  /// signature does not have to re-encode all overrides on each call.
  int _overrideRevision = 0;
  int _progressRevision = 0;
  String? _error;
  int _runId = 0;
  bool _disposed = false;

  VideoOrganizationProvider(this._storage, {this.runner, this.groupingRunner})
    : _overrides = _decodeOverrides(_storage.getVideoOrganizationJson()),
      _groupOverrides = _decodeGroupOverrides(
        _storage.getVideoGroupOverridesJson(),
      ),
      _autoGroupEnabled = _storage.getVideoAutoGroupEnabled(),
      _watchedUris = _storage.getVideoWatchedUris();

  VideoOrganizationResult get result => _result;
  VideoGroupingResult get groupingResult => _groupingResult;
  bool get autoGroupEnabled => _autoGroupEnabled;
  VideoGroupOverrides get groupOverrides => _groupOverrides;
  Set<String> get watchedUris => Set.unmodifiable(_watchedUris);
  Map<String, Duration> get resumePositions =>
      Map.unmodifiable(_resumePositions);
  bool get organizing => _organizing;

  /// Bumps whenever watched/resume progress changes, so screens can select
  /// it instead of rebuilding on every organization notification.
  int get progressRevision => _progressRevision;
  String? get error => _error;
  Map<String, VideoOrganizationOverride> get overrides =>
      Map.unmodifiable(_overrides);

  VideoOrganizationOverride? overrideFor(String videoId) => _overrides[videoId];

  /// Recomputes organization and smart grouping when video metadata or
  /// overrides changed.
  ///
  /// [pruneStaleOverrides] must only be true after a full-access library load;
  /// temporary inaccessibility must not erase user corrections.
  Future<void> syncVideos(
    List<VideoItem> videos, {
    bool pruneStaleOverrides = false,
  }) async {
    if (pruneStaleOverrides) {
      final available = videos.map((v) => v.id).toSet();
      final stale = _overrides.keys
          .where((id) => !available.contains(id))
          .toList();
      if (stale.isNotEmpty) {
        for (final id in stale) {
          _overrides.remove(id);
        }
        _overrideRevision++;
        await _persistOverrides();
      }
      final staleMoves = _groupOverrides.videoMoves.keys
          .where((id) => !available.contains(id))
          .toList();
      if (staleMoves.isNotEmpty) {
        final nextMoves = Map<String, String>.from(_groupOverrides.videoMoves);
        for (final id in staleMoves) {
          nextMoves.remove(id);
        }
        _groupOverrides = _groupOverrides.copyWith(videoMoves: nextMoves);
        _overrideRevision++;
        await _persistGroupOverrides();
      }
    }

    final signature = _signatureFor(videos);
    if (signature == _signature || _organizing) return;
    _signature = signature;
    final runId = ++_runId;
    _organizing = true;
    _error = null;
    _notify();

    try {
      // Let the current frame finish before doing CPU work.
      await Future<void>.delayed(Duration.zero);
      final metaByVideoId = _buildMetaFromImportHistory(videos);
      final effectiveGroupOverrides = _effectiveGroupOverrides();
      final prevGrouping = _groupingResult;

      final orgResult = await _organize(videos);
      final groupResult = await _computeGrouping(
        videos,
        metaByVideoId,
        effectiveGroupOverrides,
        previous: prevGrouping,
      );
      if (runId != _runId || _disposed) return;
      _result = orgResult;
      _groupingResult = groupResult;
      if (!kReleaseMode) debugPrint(groupResult.diagnosticLine);

      // Refresh resume positions in the background without blocking grouping.
      await _loadResumePositions(videos);
    } catch (e) {
      if (runId != _runId || _disposed) return;
      _error = 'تعذر تنظيم مكتبة الفيديو.';
      debugPrint('Video organization failed: $e');
      // Allow a later attempt with the same input to retry.
      _signature = '';
    } finally {
      if (runId == _runId && !_disposed) {
        _organizing = false;
        _notify();
      }
    }
  }

  /// Refreshes per-video resume positions from [VideoResumeStore] (e.g. after
  /// returning from the video player).
  Future<void> refreshProgress([List<VideoItem>? videos]) async {
    final targets =
        videos ??
        [
          ..._groupingResult.ungrouped,
          for (final g in _groupingResult.groups) ...g.orderedVideos,
        ];
    await _loadResumePositions(targets);
    _notify();
  }

  Future<void> _loadResumePositions(List<VideoItem> videos) async {
    var changed = false;
    for (final v in videos) {
      if (v.uri.isEmpty) continue;
      final pos = await VideoResumeStore.load(v.uri);
      if (_disposed) return;
      if (pos != null && pos > Duration.zero) {
        if (_resumePositions[v.uri] != pos) {
          _resumePositions[v.uri] = pos;
          changed = true;
        }
      } else if (_resumePositions.remove(v.uri) != null) {
        changed = true;
      }
    }
    if (changed) _progressRevision++;
  }

  Future<VideoOrganizationResult> _organize(List<VideoItem> videos) {
    final runner = this.runner;
    if (runner != null) return runner(videos, Map.of(_overrides));
    final snapshot = Map.of(_overrides);
    return Isolate.run(
      () => const VideoOrganizationService().organize(videos, snapshot),
    );
  }

  Future<VideoGroupingResult> _computeGrouping(
    List<VideoItem> videos,
    Map<String, VideoGroupMeta> metaByVideoId,
    VideoGroupOverrides overrides, {
    required VideoGroupingResult previous,
  }) {
    final customRunner = groupingRunner;
    if (customRunner != null) {
      return customRunner(videos, metaByVideoId, overrides);
    }
    const engine = VideoGroupingEngine();
    if (videos.length >= VideoGroupingEngine.isolateThreshold) {
      final metaCopy = Map<String, VideoGroupMeta>.of(metaByVideoId);
      return Isolate.run(
        () =>
            engine.group(videos, metaByVideoId: metaCopy, overrides: overrides),
      );
    }
    if (previous.byVideoId.isNotEmpty && overrides.isEmpty) {
      return Future.value(
        engine.updateIncremental(
          previous: previous,
          nextVideos: videos,
          metaByVideoId: metaByVideoId,
          overrides: overrides,
        ),
      );
    }
    return Future.value(
      engine.group(videos, metaByVideoId: metaByVideoId, overrides: overrides),
    );
  }

  /// Combines explicit group overrides with seriesTitle corrections stored in
  /// the existing [VideoOrganizationOverride] map so both editors stay aligned.
  VideoGroupOverrides _effectiveGroupOverrides() {
    if (_overrides.isEmpty) return _groupOverrides;
    final moves = Map<String, String>.from(_groupOverrides.videoMoves);
    for (final entry in _overrides.entries) {
      if (moves.containsKey(entry.key)) continue;
      final ov = entry.value;
      if (ov.type == VideoClassificationType.seriesEpisode &&
          (ov.seriesTitle ?? '').trim().isNotEmpty) {
        moves[entry.key] = ov.seriesTitle!.trim();
      }
    }
    return _groupOverrides.copyWith(videoMoves: moves);
  }

  /// Reads optional channel/author/videoId tie-breaker metadata from Voxa's
  /// existing persisted import history without touching download/import code.
  Map<String, VideoGroupMeta> _buildMetaFromImportHistory(
    List<VideoItem> videos,
  ) {
    final history = _storage.getImportHistory();
    if (history.isEmpty || videos.isEmpty) return const {};

    final byUri = <String, Map<String, dynamic>>{};
    final byPath = <String, Map<String, dynamic>>{};
    for (final entry in history) {
      final uri = entry['mediaStoreUri']?.toString().trim() ?? '';
      final path = entry['filePath']?.toString().trim() ?? '';
      if (uri.isNotEmpty) byUri[uri] = entry;
      if (path.isNotEmpty) byPath[path] = entry;
    }
    if (byUri.isEmpty && byPath.isEmpty) return const {};

    final out = <String, VideoGroupMeta>{};
    for (final video in videos) {
      final match =
          byUri[video.uri] ?? (video.path != null ? byPath[video.path!] : null);
      if (match == null) continue;
      out[video.id] = VideoGroupMeta(
        author: match['artist']?.toString().trim(),
        videoId: match['videoId']?.toString().trim(),
        originalTitle: match['title']?.toString().trim(),
      );
    }
    return out;
  }

  // --- User controls & manual overrides -------------------------------------

  Future<void> setAutoGroupEnabled(bool enabled) async {
    if (_autoGroupEnabled == enabled) return;
    _autoGroupEnabled = enabled;
    await _storage.setVideoAutoGroupEnabled(enabled);
    _notify();
  }

  Future<void> markWatched(String uri, {bool watched = true}) async {
    if (uri.isEmpty) return;
    final changed = watched ? _watchedUris.add(uri) : _watchedUris.remove(uri);
    final resumeRemoved = watched && _resumePositions.remove(uri) != null;
    if (changed || resumeRemoved) _progressRevision++;
    if (!changed) return;
    await _storage.setVideoWatchedUris(_watchedUris);
    _notify();
  }

  Future<void> renameGroup(String groupId, String newName) async {
    final trimmed = newName.trim();
    if (groupId.isEmpty || trimmed.isEmpty) return;
    final renames = Map<String, String>.from(_groupOverrides.groupRenames)
      ..[groupId] = trimmed;
    _groupOverrides = _groupOverrides.copyWith(groupRenames: renames);
    _overrideRevision++;
    _signature = '';
    await _persistGroupOverrides();
    _notify();
  }

  Future<void> mergeGroups(String sourceGroupId, String targetGroupId) async {
    if (sourceGroupId.isEmpty ||
        targetGroupId.isEmpty ||
        sourceGroupId == targetGroupId) {
      return;
    }
    final merges = Map<String, String>.from(_groupOverrides.groupMerges)
      ..[sourceGroupId] = targetGroupId;
    _groupOverrides = _groupOverrides.copyWith(groupMerges: merges);
    _overrideRevision++;
    _signature = '';
    await _persistGroupOverrides();
    _notify();
  }

  Future<void> moveVideoToGroup(String videoId, String targetGroupName) async {
    final trimmed = targetGroupName.trim();
    if (videoId.isEmpty || trimmed.isEmpty) return;
    final moves = Map<String, String>.from(_groupOverrides.videoMoves)
      ..[videoId] = trimmed;
    _groupOverrides = _groupOverrides.copyWith(videoMoves: moves);
    _overrideRevision++;
    _signature = '';
    await _persistGroupOverrides();
    _notify();
  }

  Future<void> removeVideoFromGroup(String videoId) async {
    if (videoId.isEmpty) return;
    final moves = Map<String, String>.from(_groupOverrides.videoMoves)
      ..[videoId] = VideoGroupOverrides.ungroupedSentinel;
    _groupOverrides = _groupOverrides.copyWith(videoMoves: moves);
    _overrideRevision++;
    _signature = '';
    await _persistGroupOverrides();
    _notify();
  }

  Future<void> clearGroupMove(String videoId) async {
    if (!_groupOverrides.videoMoves.containsKey(videoId)) return;
    final moves = Map<String, String>.from(_groupOverrides.videoMoves)
      ..remove(videoId);
    _groupOverrides = _groupOverrides.copyWith(videoMoves: moves);
    _overrideRevision++;
    _signature = '';
    await _persistGroupOverrides();
    _notify();
  }

  Future<void> setOverride(VideoOrganizationOverride override) async {
    _overrides[override.videoId] = override;
    _overrideRevision++;
    _signature = '';
    await _persistOverrides();
    _notify();
  }

  Future<void> clearOverride(String videoId) async {
    if (_overrides.remove(videoId) == null) return;
    _overrideRevision++;
    _signature = '';
    await _persistOverrides();
    _notify();
  }

  /// Forces immediate re-grouping (used after bulk delete or override changes
  /// inside dialogs/screens that don't wait for the next frame).
  Future<void> recomputeNow(List<VideoItem> videos) async {
    _signature = '';
    await syncVideos(videos);
  }

  String _signatureFor(List<VideoItem> videos) {
    // Cheap fingerprint of everything automatic organization/grouping depends
    // on: algorithm + overrides revision + auto-group flag + the video
    // ids/dates/sizes/titles. Overrides themselves are summarized by
    // [_overrideRevision] instead of re-encoding their JSON on every sync.
    final buffer = StringBuffer()
      ..write('v${VideoClassificationService.algorithmVersion}|')
      ..write('o:$_overrideRevision|')
      ..write('ag:${_autoGroupEnabled ? 1 : 0}|')
      ..write('n:${videos.length}|');
    for (final video in videos) {
      buffer.write(
        '${video.id}:${video.dateAdded ?? 0}:${video.dateModified ?? 0}:'
        '${video.sizeBytes ?? 0}:${video.durationMs ?? 0}:'
        '${video.title}:${video.fileName}:${video.folderName};',
      );
    }
    return buffer.toString();
  }

  Future<void> _persistOverrides() async {
    final payload = jsonEncode({
      'version': storageSchemaVersion,
      'overrides': {
        for (final entry in _overrides.entries) entry.key: entry.value.toMap(),
      },
    });
    await _storage.setVideoOrganizationJson(payload);
  }

  Future<void> _persistGroupOverrides() async {
    final payload = jsonEncode({
      'version': storageSchemaVersion,
      ..._groupOverrides.toMap(),
    });
    await _storage.setVideoGroupOverridesJson(payload);
  }

  static Map<String, VideoOrganizationOverride> _decodeOverrides(String? raw) {
    if (raw == null || raw.trim().isEmpty) return {};
    final cached = _overridesDecodedCache;
    if (raw == _overridesDecodedRaw && cached != null) return Map.of(cached);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final version = decoded['version'];
      if (version is int && version > storageSchemaVersion) return {};
      final overrides = decoded['overrides'];
      if (overrides is! Map) return {};
      final out = <String, VideoOrganizationOverride>{};
      overrides.forEach((key, value) {
        if (value is! Map) return;
        final override = VideoOrganizationOverride.fromMap(
          value.cast<String, dynamic>(),
        );
        if (override.videoId.isEmpty) return;
        out[override.videoId] = override;
      });
      _overridesDecodedRaw = raw;
      _overridesDecodedCache = Map.of(out);
      return out;
    } catch (_) {
      // Corrupted or incomplete JSON must not break the library.
      return {};
    }
  }

  static VideoGroupOverrides _decodeGroupOverrides(String? raw) {
    if (raw == null || raw.trim().isEmpty) return VideoGroupOverrides.empty;
    final cached = _groupOverridesDecodedCache;
    if (raw == _groupOverridesDecodedRaw && cached != null) return cached;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return VideoGroupOverrides.empty;
      final version = decoded['version'];
      if (version is int && version > storageSchemaVersion) {
        return VideoGroupOverrides.empty;
      }
      final out = VideoGroupOverrides.fromMap(decoded.cast<String, dynamic>());
      _groupOverridesDecodedRaw = raw;
      _groupOverridesDecodedCache = out;
      return out;
    } catch (_) {
      return VideoGroupOverrides.empty;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

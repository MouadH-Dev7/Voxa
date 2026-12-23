import '../models/video_group.dart';
import '../models/video_item.dart';
import 'video_name_normalizer.dart';

/// Pure Dart, deterministic, offline smart grouping engine for videos.
///
/// Groups videos into series -> seasons -> episodes (with extras & duplicate
/// handling) and also clusters unmarked same-title / numbered videos.
///
/// Explicit constants keep thresholds auditable and testable.
class VideoGroupingEngine {
  /// Minimum number of videos required to form an automatic group.
  static const int minGroupSize = 2;

  /// Library size at or above which grouping runs on a background isolate.
  static const int isolateThreshold = 40;

  /// Minimum meaningful prefix tokens required for unmarked clustering.
  static const int minClusterPrefixTokens = 2;

  /// Minimum character length for a single-token series/group key.
  static const int minSingleTokenLength = 5;

  /// Conservative Jaccard similarity threshold for token-set fallback.
  static const double clusterJaccardThreshold = 0.75;

  /// Author/channel tie-breaker only assists when token overlap reaches this.
  static const double authorTieBreakOverlap = 0.60;

  static const Set<String> _stopWords = {
    // English
    'the', 'a', 'an', 'of', 'in', 'on', 'at', 'to', 'for', 'with', 'from',
    'and', 'or', 'by', 'is', 'are', 'how', 'what', 'why', 'when', 'where',
    'best', 'top', 'new', 'my', 'your', 'our', 'this', 'that', 'all', 'part',
    'official', 'video', 'full', 'episode', 'season', 'movie', 'film', 'clip',
    'series', 'show', 'hd', 'fhd', 'uhd', 'sd', 'hq', 'live',
    // Arabic (already normalized: alef->ا, yaa->ي, taa marbuta->ه)
    'في', 'من', 'علي', 'الي', 'عن', 'مع', 'او', 'و', 'يا', 'هذا', 'هذه',
    'كيف', 'طريقه', 'افضل', 'احسن', 'اجمل', 'اقوي', 'اسهل', 'جديد', 'شرح',
    'فيديو', 'مقطع', 'حلقه', 'الحلقه', 'مسلسل', 'فيلم', 'موسم', 'الموسم',
    'جزء', 'الجزء', 'كامل', 'كامله', 'مترجم', 'مترجمه', 'مدبلج', 'مدبلجه',
    'حصري', 'حصريا', 'رسمي', 'الرسمي', 'الرسميه', 'جوده', 'عاليه', 'ال',
  };

  static const Set<String> _noiseTokens = {
    'official', 'video', 'audio', 'lyric', 'lyrics', 'music', 'mv',
    'trailer', 'teaser', 'promo', 'preview', 'clip', 'full',
    'hd', 'fhd', 'uhd', 'sd', 'hq', '4k', '8k', '2k',
    'webdl', 'webrip', 'bluray', 'brrip', 'bdrip', 'hdrip', 'dvdrip',
    'hdtv', 'remux', 'x264', 'x265', 'h264', 'h265', 'hevc', 'avc', 'aac',
    'ac3', 'eac3', 'dts', 'opus', 'hdr', 'hdr10', 'sdr', '10bit', '8bit',
    'yts', 'yify', 'rarbg', 'subbed', 'dubbed', 'eng', 'ar', 'sub', 'subs',
    'english', 'arabic', 'multi', 'raw', 'rip',
    // Arabic noise (normalized forms)
    'كامل', 'كامله', 'مترجم', 'مترجمه', 'مدبلج', 'مدبلجه', 'حصري',
    'حصريا', 'رسمي', 'الرسمي', 'اعلان', 'تريلر', 'تشويقي', 'برومو',
    'جوده', 'عاليه', 'مجان', 'مجانا', 'اونلاين', 'مشاهده', 'تحميل',
    'عربي', 'بالعربي', 'بالعربيه', 'انجليزي',
  };

  static const Set<String> _extraTokens = {
    'trailer',
    'teaser',
    'promo',
    'preview',
    'bloopers',
    'recap',
    'opening',
    'ending',
    'ost',
    'interview',
    'making',
    'behind',
    'اعلان',
    'تريلر',
    'تشويقي',
    'برومو',
    'كواليس',
    'ملخص',
    'مقدمه',
    'نهايه',
    'مقابله',
    'دعائي',
  };

  // Arabic ordinals (1..20) in normalized form (alef->ا, yaa->ي, taa->ه).
  // Longest phrases are checked first so "الحادي عشر" matches before "العاشر".
  static const List<(String, int)> _arabicOrdinals = [
    ('الحادي عشر', 11),
    ('الحاديه عشره', 11),
    ('الحاديه عشر', 11),
    ('الثاني عشر', 12),
    ('الثانيه عشره', 12),
    ('الثانيه عشر', 12),
    ('الثالث عشر', 13),
    ('الثالثه عشره', 13),
    ('الثالثه عشر', 13),
    ('الرابع عشر', 14),
    ('الرابعه عشره', 14),
    ('الرابعه عشر', 14),
    ('الخامس عشر', 15),
    ('الخامسه عشره', 15),
    ('الخامسه عشر', 15),
    ('السادس عشر', 16),
    ('السادسه عشره', 16),
    ('السادسه عشر', 16),
    ('السابع عشر', 17),
    ('السابعه عشره', 17),
    ('السابعه عشر', 17),
    ('الثامن عشر', 18),
    ('الثامنه عشره', 18),
    ('الثامنه عشر', 18),
    ('التاسع عشر', 19),
    ('التاسعه عشره', 19),
    ('التاسعه عشر', 19),
    ('العشرون', 20),
    ('العشرين', 20),
    ('الاول', 1),
    ('الاولي', 1),
    ('الثاني', 2),
    ('الثانيه', 2),
    ('الثالث', 3),
    ('الثالثه', 3),
    ('الرابع', 4),
    ('الرابعه', 4),
    ('الخامس', 5),
    ('الخامسه', 5),
    ('السادس', 6),
    ('السادسه', 6),
    ('السابع', 7),
    ('السابعه', 7),
    ('الثامن', 8),
    ('الثامنه', 8),
    ('التاسع', 9),
    ('التاسعه', 9),
    ('العاشر', 10),
    ('العاشره', 10),
  ];

  // Arabic cardinals (1..10) when explicitly paired with موسم/حلقه/جزء.
  static const List<(String, int)> _arabicCardinals = [
    ('واحد', 1),
    ('واحده', 1),
    ('اثنان', 2),
    ('اثنين', 2),
    ('ثلاثه', 3),
    ('ثلاث', 3),
    ('اربعه', 4),
    ('اربع', 4),
    ('خمسه', 5),
    ('خمس', 5),
    ('سته', 6),
    ('ست', 6),
    ('سبعه', 7),
    ('سبع', 7),
    ('ثمانيه', 8),
    ('ثماني', 8),
    ('تسعه', 9),
    ('تسع', 9),
    ('عشره', 10),
    ('عشر', 10),
  ];

  static final RegExp _resolutionRegex = RegExp(
    r'^(?:144|240|360|480|540|576|720|1080|1440|2160|4320)p$',
  );
  static final RegExp _yearRegex = RegExp(r'^(?:19\d{2}|20[0-3]\d)$');
  static final RegExp _hashtagRegex = RegExp(r'#[\p{L}\p{N}_]+', unicode: true);
  static final RegExp _emojiRegex = RegExp(
    r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2300}-\u{23FF}\u{FE0F}\u{200D}]+',
    unicode: true,
  );
  static final RegExp _bracketedRegex = RegExp(r'[\[\(\{]([^\]\)\}]+)[\]\)\}]');
  static final RegExp _diacriticsRegex = RegExp(
    r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]',
  );
  static final RegExp _invisibleRegex = RegExp(
    r'[\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
  );
  static final RegExp _arabicCharsRegex = RegExp(r'[\u0600-\u06FF]');

  final int minimumGroupSize;

  const VideoGroupingEngine({this.minimumGroupSize = minGroupSize});

  /// Full deterministic grouping pass.
  VideoGroupingResult group(
    List<VideoItem> videos, {
    Map<String, VideoGroupMeta> metaByVideoId = const {},
    VideoGroupOverrides overrides = VideoGroupOverrides.empty,
  }) {
    final stopwatch = Stopwatch()..start();
    if (videos.isEmpty) {
      stopwatch.stop();
      return VideoGroupingResult(
        groups: const [],
        ungrouped: const [],
        byVideoId: const {},
        elapsedMs: stopwatch.elapsedMilliseconds,
      );
    }

    // Sort input deterministically by id before doing any work so shuffling
    // input order never changes grouping decisions.
    final sortedInput = [...videos]..sort((a, b) => a.id.compareTo(b.id));

    final parsedById = <String, ParsedVideoTitle>{};
    for (final video in sortedInput) {
      final meta = metaByVideoId[video.id];
      parsedById[video.id] = parseVideo(video, meta: meta);
    }

    // 1. Collect explicit-marker candidates by normalized seriesKey.
    final manualBuckets = <String, List<VideoItem>>{};
    final manualDisplayNames = <String, String>{};
    final explicitBuckets = <String, List<VideoItem>>{};
    final unmatched = <VideoItem>[];

    for (final video in sortedInput) {
      final moveTarget = overrides.videoMoves[video.id];
      if (moveTarget == VideoGroupOverrides.ungroupedSentinel) {
        // Explicitly removed from any group.
        continue;
      }
      if (moveTarget != null && moveTarget.trim().isNotEmpty) {
        final key = _normalizeKeyForMatch(moveTarget);
        if (key.isNotEmpty) {
          manualBuckets.putIfAbsent(key, () => []).add(video);
          manualDisplayNames.putIfAbsent(key, () => moveTarget.trim());
          continue;
        }
      }

      final parsed = parsedById[video.id]!;
      if ((parsed.hasEpisodeMarker || parsed.isExtra) &&
          _isValidExplicitSeriesKey(parsed.seriesKey)) {
        explicitBuckets.putIfAbsent(parsed.seriesKey, () => []).add(video);
      } else {
        unmatched.add(video);
      }
    }

    // Merge season-only extras into an existing matching series if present;
    // keep multi-item explicit buckets; demote singletons to unmatched so
    // exact-title / prefix clustering can still catch duplicates.
    final clusterBuckets = <String, List<VideoItem>>{};
    final candidatesForClustering = <VideoItem>[...unmatched];
    explicitBuckets.forEach((key, items) {
      if (items.length >= minimumGroupSize || manualBuckets.containsKey(key)) {
        clusterBuckets.putIfAbsent(key, () => []).addAll(items);
      } else {
        candidatesForClustering.addAll(items);
      }
    });

    // 2. Cluster items without explicit multi-item series matches.
    _clusterUnmarked(
      candidatesForClustering,
      parsedById,
      metaByVideoId,
      clusterBuckets,
      manualBuckets,
    );

    // 3. Apply manual moves (always win and may form a 1-item group).
    final isManualGroup = <String>{};
    manualBuckets.forEach((key, items) {
      clusterBuckets.putIfAbsent(key, () => []).addAll(items);
      isManualGroup.add(key);
    });

    // 4. Merge any group IDs specified by user overrides.
    final mergedBuckets = <String, List<VideoItem>>{};
    final mergedDisplayOverrides = <String, String>{};
    String resolveMerge(String key) {
      var current = 'group:$key';
      final visited = <String>{};
      while (overrides.groupMerges.containsKey(current) &&
          visited.add(current)) {
        current = overrides.groupMerges[current]!;
      }
      return current.startsWith('group:') ? current.substring(6) : current;
    }

    clusterBuckets.forEach((rawKey, items) {
      final targetKey = resolveMerge(rawKey);
      mergedBuckets.putIfAbsent(targetKey, () => []).addAll(items);
      if (isManualGroup.contains(rawKey)) isManualGroup.add(targetKey);
      if (manualDisplayNames.containsKey(rawKey)) {
        mergedDisplayOverrides.putIfAbsent(
          targetKey,
          () => manualDisplayNames[rawKey]!,
        );
      }
    });

    // 5. Build VideoGroup hierarchy or leave singletons ungrouped.
    final groupedIds = <String>{};
    final groups = <VideoGroup>[];

    mergedBuckets.forEach((seriesKey, items) {
      final unique = _dedupeById(items);
      final manual = isManualGroup.contains(seriesKey);
      if (!manual && unique.length < minimumGroupSize) {
        return;
      }
      final groupId = 'group:$seriesKey';
      final renamed = overrides.groupRenames[groupId]?.trim();
      final displayName = (renamed != null && renamed.isNotEmpty)
          ? renamed
          : (mergedDisplayOverrides[seriesKey] ??
                _pickBestDisplayName(unique, parsedById));

      final seasons = _buildSeasons(unique, parsedById);
      groups.add(
        VideoGroup(
          id: groupId,
          seriesKey: seriesKey,
          displayName: displayName,
          seasons: seasons,
          isManual: manual,
        ),
      );
      for (final v in unique) {
        groupedIds.add(v.id);
      }
    });

    // Deterministic group order: by display name (normalized), then stable id.
    groups.sort((a, b) {
      final cmp = _normalizeKeyForMatch(a.displayName)
          .compareTo(_normalizeKeyForMatch(b.displayName));
      if (cmp != 0) return cmp;
      return a.id.compareTo(b.id);
    });

    final ungrouped = sortedInput
        .where((v) => !groupedIds.contains(v.id))
        .toList(growable: false);

    stopwatch.stop();
    return VideoGroupingResult(
      groups: groups,
      ungrouped: ungrouped,
      byVideoId: parsedById,
      elapsedMs: stopwatch.elapsedMilliseconds,
    );
  }

  /// Incrementally updates a previous grouping result when videos are added or
  /// removed, recomputing only affected groups when safe.
  VideoGroupingResult updateIncremental({
    required VideoGroupingResult previous,
    required List<VideoItem> nextVideos,
    Map<String, VideoGroupMeta> metaByVideoId = const {},
    VideoGroupOverrides overrides = VideoGroupOverrides.empty,
  }) {
    if (previous.byVideoId.isEmpty || !overrides.isEmpty) {
      return group(
        nextVideos,
        metaByVideoId: metaByVideoId,
        overrides: overrides,
      );
    }

    final stopwatch = Stopwatch()..start();
    final prevIds = previous.byVideoId.keys.toSet();
    final nextById = {for (final v in nextVideos) v.id: v};
    final added = nextVideos.where((v) => !prevIds.contains(v.id)).toList();
    final removedIds = prevIds.where((id) => !nextById.containsKey(id)).toSet();

    if (added.isEmpty && removedIds.isEmpty) {
      stopwatch.stop();
      return previous;
    }

    // Parse newly added videos to check if they only affect known groups or
    // existing ungrouped items.
    final parsedAdded = {
      for (final v in added) v.id: parseVideo(v, meta: metaByVideoId[v.id]),
    };

    // If anything looks ambiguous or forms a cross-group cluster, fall back to
    // the full deterministic pass — it is already fast (< few ms for typical
    // phone libraries) and guarantees identical output to a fresh run.
    final affectedKeys = <String>{};
    for (final id in removedIds) {
      final p = previous.byVideoId[id];
      if (p != null && p.seriesKey.isNotEmpty) affectedKeys.add(p.seriesKey);
    }
    for (final p in parsedAdded.values) {
      if (!p.hasEpisodeMarker && !p.isExtra) {
        return group(
          nextVideos,
          metaByVideoId: metaByVideoId,
          overrides: overrides,
        );
      }
      if (p.seriesKey.isNotEmpty) affectedKeys.add(p.seriesKey);
    }

    // Check whether any affected seriesKey belongs to an existing group without
    // changing other groups.
    final untouchedGroups = <VideoGroup>[];
    final recomputeItems = <VideoItem>[...added];
    for (final g in previous.groups) {
      if (affectedKeys.contains(g.seriesKey)) {
        for (final v in g.orderedVideos) {
          if (!removedIds.contains(v.id)) recomputeItems.add(nextById[v.id]!);
        }
      } else {
        untouchedGroups.add(g);
      }
    }
    for (final v in previous.ungrouped) {
      if (removedIds.contains(v.id)) continue;
      final parsed = previous.byVideoId[v.id];
      if (parsed != null && affectedKeys.contains(parsed.seriesKey)) {
        recomputeItems.add(nextById[v.id]!);
      }
    }

    final partial = group(
      recomputeItems,
      metaByVideoId: metaByVideoId,
      overrides: overrides,
    );

    final mergedGroups = [...untouchedGroups, ...partial.groups]
      ..sort((a, b) {
        final cmp = _normalizeKeyForMatch(a.displayName)
            .compareTo(_normalizeKeyForMatch(b.displayName));
        if (cmp != 0) return cmp;
        return a.id.compareTo(b.id);
      });

    final untouchedUngrouped = previous.ungrouped
        .where((v) {
          if (removedIds.contains(v.id)) return false;
          final parsed = previous.byVideoId[v.id];
          return parsed == null || !affectedKeys.contains(parsed.seriesKey);
        })
        .map((v) => nextById[v.id]!)
        .toList();
    final mergedUngrouped = [...untouchedUngrouped, ...partial.ungrouped]
      ..sort((a, b) => a.id.compareTo(b.id));

    final mergedParsed = <String, ParsedVideoTitle>{};
    for (final entry in previous.byVideoId.entries) {
      if (!removedIds.contains(entry.key)) {
        mergedParsed[entry.key] = entry.value;
      }
    }
    mergedParsed.addAll(parsedAdded);

    stopwatch.stop();
    return VideoGroupingResult(
      groups: mergedGroups,
      ungrouped: mergedUngrouped,
      byVideoId: mergedParsed,
      elapsedMs: stopwatch.elapsedMilliseconds,
    );
  }

  /// Cleans and parses a single [VideoItem] into a structured record.
  ParsedVideoTitle parseVideo(VideoItem video, {VideoGroupMeta? meta}) {
    final raw = _bestRawTitle(video, meta);
    return parseTitle(
      raw,
      videoId: video.id,
      author: meta?.author,
      folderName: video.folderName,
    );
  }

  /// Pure title parser exposed for unit tests and inspection.
  ParsedVideoTitle parseTitle(
    String rawTitle, {
    String videoId = '',
    String? author,
    String? folderName,
  }) {
    final reasons = <String>[];
    var work = _nfkcLikeCleanup(rawTitle);
    work = VideoNameNormalizer.stripVideoExtension(work);
    work = work.replaceAll(_emojiRegex, ' ');
    work = work.replaceAll(_hashtagRegex, ' ');
    work = VideoNameNormalizer.toAsciiDigits(work);
    work = work.replaceAll(_diacriticsRegex, '');
    work = work.replaceAll('\u0640', '');
    work = _stripChannelSuffix(work, author: author, reasons: reasons);

    // Strip bracketed noise like [1080p], (Official Video), (مترجم), etc.
    work = _stripNoiseBrackets(work, reasons: reasons);

    // Build a display-preserving working copy (original Latin casing & Arabic
    // letters kept intact) and a matching copy (unified alef/yaa/taa marbuta).
    final displaySource = _replaceSeparatorsKeepCase(work);
    final matchSource = _normalizeForEpisodeRegex(displaySource);

    // Detect trailer / extra signals before stripping noise words.
    final isExtraKeyword = _hasExtraKeyword(matchSource);
    if (isExtraKeyword) {
      reasons.add('extra_keyword');
    }

    // Parse episode / season using ordered rule list (most specific first).
    final epMatch = _matchEpisodeOrSeason(matchSource, reasons);

    String extractedDisplay;
    String? episodeTitle;
    int? season = epMatch?.season;
    int? episode = epMatch?.episode;
    var isExtra = isExtraKeyword || (epMatch?.seasonOnly ?? false);
    var confidence = epMatch?.confidence ?? 0.0;

    if (epMatch != null) {
      final (beforeRaw, afterRaw) = _splitDisplayAroundMatch(
        displaySource,
        matchSource,
        epMatch.start,
        epMatch.end,
      );
      final cleanedBefore = _cleanDisplayCandidate(beforeRaw);
      final cleanedAfter = _cleanDisplayCandidate(afterRaw);

      if (_isValidExplicitSeriesKey(_normalizeKeyForMatch(cleanedBefore))) {
        extractedDisplay = cleanedBefore;
        if (cleanedAfter.isNotEmpty && !isExtra) {
          episodeTitle = cleanedAfter;
        }
      } else if (_isValidExplicitSeriesKey(
        _normalizeKeyForMatch(cleanedAfter),
      )) {
        // Handles "الحلقة 3 - اسم المسلسل" or "Ep 3 - Show Name".
        extractedDisplay = cleanedAfter;
        reasons.add('series_after_marker');
      } else if (folderName != null &&
          _isValidExplicitSeriesKey(_normalizeKeyForMatch(folderName))) {
        extractedDisplay = _cleanDisplayCandidate(folderName);
        reasons.add('series_from_folder');
      } else {
        extractedDisplay = cleanedBefore.isNotEmpty
            ? cleanedBefore
            : cleanedAfter;
      }
    } else {
      extractedDisplay = _cleanDisplayCandidate(displaySource);
      if (isExtra) {
        confidence = 0.45;
      }
    }

    final seriesKey = _normalizeKeyForMatch(extractedDisplay);
    final normalizedTitle = _normalizeKeyForMatch(displaySource);
    final displayName = extractedDisplay.isEmpty
        ? VideoNameNormalizer.stripVideoExtension(rawTitle).trim()
        : extractedDisplay;
    final tokens = seriesKey
        .split(' ')
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    return ParsedVideoTitle(
      videoId: videoId,
      rawTitle: rawTitle,
      cleanedDisplay: _cleanDisplayCandidate(displaySource),
      normalizedTitle: normalizedTitle,
      seriesKey: seriesKey,
      displayName: displayName,
      season: season,
      episode: episode,
      episodeTitle: episodeTitle,
      isExtra: isExtra,
      confidence: confidence.clamp(0.0, 1.0),
      reasons: reasons,
      tokens: tokens,
    );
  }

  // --- Clustering for unmarked videos ---------------------------------------

  void _clusterUnmarked(
    List<VideoItem> candidates,
    Map<String, ParsedVideoTitle> parsedById,
    Map<String, VideoGroupMeta> metaByVideoId,
    Map<String, List<VideoItem>> outBuckets,
    Map<String, List<VideoItem>> manualBuckets,
  ) {
    if (candidates.isEmpty) return;

    // Step 2a: If an unmarked/season-only video matches an existing explicit
    // group's seriesKey exactly (e.g. a trailer or duplicate), attach it!
    final remaining = <VideoItem>[];
    for (final video in candidates) {
      final parsed = parsedById[video.id]!;
      if (parsed.seriesKey.isNotEmpty &&
          (outBuckets.containsKey(parsed.seriesKey) ||
              manualBuckets.containsKey(parsed.seriesKey))) {
        outBuckets.putIfAbsent(parsed.seriesKey, () => []).add(video);
      } else {
        remaining.add(video);
      }
    }

    // Step 2b: Exact normalized-title match (duplicates / different qualities).
    final byExactKey = <String, List<VideoItem>>{};
    for (final video in remaining) {
      final parsed = parsedById[video.id]!;
      final key = parsed.seriesKey.isNotEmpty
          ? parsed.seriesKey
          : parsed.normalizedTitle;
      if (!_isValidSeriesKey(key)) continue;
      byExactKey.putIfAbsent(key, () => []).add(video);
    }

    final singletons = <VideoItem>[];
    byExactKey.forEach((key, items) {
      if (items.length >= minimumGroupSize) {
        outBuckets.putIfAbsent(key, () => []).addAll(items);
      } else {
        singletons.addAll(items);
      }
    });

    // Also include singletons whose exact key was invalid? No — they stay
    // ungrouped to avoid giant generic groups like "video" or "كيف".
    if (singletons.length < minimumGroupSize) return;

    // Step 2c: Conservative prefix / token-set similarity clustering.
    // Sort deterministically by normalized key, then id.
    singletons.sort((a, b) {
      final cmp = parsedById[a.id]!.seriesKey.compareTo(
        parsedById[b.id]!.seriesKey,
      );
      if (cmp != 0) return cmp;
      return a.id.compareTo(b.id);
    });

    final used = <String>{};
    for (var i = 0; i < singletons.length; i++) {
      final seed = singletons[i];
      if (used.contains(seed.id)) continue;
      final seedParsed = parsedById[seed.id]!;
      final seedMeaningful = _meaningfulTokens(seedParsed.tokens);
      if (seedMeaningful.isEmpty) continue;

      final cluster = <VideoItem>[seed];
      var sharedPrefix = [...seedParsed.tokens];

      for (var j = i + 1; j < singletons.length; j++) {
        final other = singletons[j];
        if (used.contains(other.id)) continue;
        final otherParsed = parsedById[other.id]!;
        final otherMeaningful = _meaningfulTokens(otherParsed.tokens);
        if (otherMeaningful.isEmpty) continue;

        final sameAuthor = _sameAuthor(
          metaByVideoId[seed.id]?.author,
          metaByVideoId[other.id]?.author,
        );

        final prefix = _commonPrefix(sharedPrefix, otherParsed.tokens);
        final prefixMeaningful = _meaningfulTokens(prefix);

        final matchesByPrefix =
            prefixMeaningful.length >= minClusterPrefixTokens &&
            _onlyMinorRemainder(sharedPrefix, prefix.length) &&
            _onlyMinorRemainder(otherParsed.tokens, prefix.length);

        final jaccard = _jaccard(
          seedMeaningful.toSet(),
          otherMeaningful.toSet(),
        );
        final sharedCount = seedMeaningful
            .toSet()
            .intersection(otherMeaningful.toSet())
            .length;
        final matchesByTokens =
            sharedCount >= minClusterPrefixTokens &&
            (jaccard >= clusterJaccardThreshold ||
                (sameAuthor && jaccard >= authorTieBreakOverlap));

        if (matchesByPrefix || matchesByTokens) {
          cluster.add(other);
          if (prefixMeaningful.length >= minClusterPrefixTokens) {
            sharedPrefix = prefix;
          }
        }
      }

      if (cluster.length >= minimumGroupSize) {
        final key = _trimTrailingStopWords(sharedPrefix).join(' ');
        final groupKey = _isValidSeriesKey(key) ? key : seedParsed.seriesKey;
        if (_isValidSeriesKey(groupKey)) {
          outBuckets.putIfAbsent(groupKey, () => []).addAll(cluster);
          for (final item in cluster) {
            used.add(item.id);
          }
        }
      }
    }
  }

  static bool _onlyMinorRemainder(List<String> tokens, int prefixLen) {
    if (prefixLen >= tokens.length) return true;
    final rem = tokens.sublist(prefixLen);
    if (rem.length > 2) return false;
    return rem.every((t) {
      if (RegExp(r'^\d{1,4}$').hasMatch(t)) return true;
      if (t.length <= 2) return true;
      if (_stopWords.contains(t) || _noiseTokens.contains(t)) return true;
      return false;
    });
  }

  static List<String> _commonPrefix(List<String> a, List<String> b) {
    final len = a.length < b.length ? a.length : b.length;
    final out = <String>[];
    for (var i = 0; i < len; i++) {
      if (a[i] != b[i]) break;
      out.add(a[i]);
    }
    return out;
  }

  static List<String> _meaningfulTokens(List<String> tokens) => tokens
      .where(
        (t) =>
            t.length >= 2 &&
            !_stopWords.contains(t) &&
            !_noiseTokens.contains(t) &&
            !RegExp(r'^\d+$').hasMatch(t),
      )
      .toList(growable: false);

  static double _jaccard(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final inter = a.intersection(b).length;
    final union = a.union(b).length;
    return union == 0 ? 0 : inter / union;
  }

  static bool _sameAuthor(String? a, String? b) {
    final na = _normalizeKeyForMatch(a ?? '');
    final nb = _normalizeKeyForMatch(b ?? '');
    return na.isNotEmpty && nb.isNotEmpty && na == nb;
  }

  static List<String> _trimTrailingStopWords(List<String> tokens) {
    final out = [...tokens];
    while (out.isNotEmpty && _stopWords.contains(out.last)) {
      out.removeLast();
    }
    return out;
  }

  /// Stricter check for unmarked clustering: requires >= 2 meaningful tokens
  /// or 1 token with length >= [minSingleTokenLength] (not a stop-word).
  static bool _isValidSeriesKey(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return false;
    final tokens = trimmed.split(' ').where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return false;
    final meaningful = _meaningfulTokens(tokens);
    if (meaningful.length >= 2) return true;
    if (meaningful.length == 1 &&
        meaningful.first.length >= minSingleTokenLength) {
      return true;
    }
    return false;
  }

  /// Check for explicit episode/season markers (e.g. `Dark S01E01`, `Lost E02`):
  /// allows shorter non-stop-word names (>= 2 chars) since the marker itself
  /// gives strong series evidence.
  static bool _isValidExplicitSeriesKey(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return false;
    final tokens = trimmed.split(' ').where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return false;
    final meaningful = _meaningfulTokens(tokens);
    return meaningful.isNotEmpty;
  }

  // --- Episode / season parsing ---------------------------------------------

  static _EpisodeMatch? _matchEpisodeOrSeason(
    String matchSource,
    List<String> reasons,
  ) {
    // 1. S01E02, s1e2, S01 E02, S01-E02
    var m = RegExp(r'(?:^|\s)s\s*(\d{1,2})\s*e\s*(\d{1,4})(?=\s|$)')
        .firstMatch(matchSource);
    if (m != null) {
      reasons.add('rule:sxxexx');
      return _EpisodeMatch(
        start: m.start,
        end: m.end,
        season: int.parse(m.group(1)!),
        episode: int.parse(m.group(2)!),
        confidence: 0.95,
      );
    }

    // 2. 1x02 (exclude resolutions like 1920x1080)
    m = RegExp(r'(?:^|\s)(\d{1,2})\s*x\s*(\d{1,3})(?=\s|$)')
        .firstMatch(matchSource);
    if (m != null) {
      final s = int.parse(m.group(1)!);
      final e = int.parse(m.group(2)!);
      if (s >= 0 && s <= 50 && e >= 0 && e <= 999) {
        reasons.add('rule:nxnn');
        return _EpisodeMatch(
          start: m.start,
          end: m.end,
          season: s,
          episode: e,
          confidence: 0.92,
        );
      }
    }

    // 3. Season 1 Episode 2 / Season 1 Ep 2 / Saison 1 Episode 2
    m = RegExp(
      r'(?:^|\s)(?:season|saison)\s*(\d{1,2})\s*(?:episode|ep|e)\s*(\d{1,4})(?=\s|$)',
    ).firstMatch(matchSource);
    if (m != null) {
      reasons.add('rule:season_episode_en');
      return _EpisodeMatch(
        start: m.start,
        end: m.end,
        season: int.parse(m.group(1)!),
        episode: int.parse(m.group(2)!),
        confidence: 0.90,
      );
    }

    // 4. Arabic: الموسم 1 الحلقة 2 / موسم 1 حلقة 2 / الموسم 1 ح2
    m = RegExp(
      r'(?:^|\s)(?:ال)?موسم\s*(\d{1,2})\s*(?:(?:ال)?حلق[هه]|ح)\s*(\d{1,4})(?=\s|$)',
    ).firstMatch(matchSource);
    if (m != null) {
      reasons.add('rule:season_episode_ar');
      return _EpisodeMatch(
        start: m.start,
        end: m.end,
        season: int.parse(m.group(1)!),
        episode: int.parse(m.group(2)!),
        confidence: 0.90,
      );
    }

    // 5. S1 Ep 2
    m = RegExp(r'(?:^|\s)s\s*(\d{1,2})\s*(?:ep|p)\s*(\d{1,4})(?=\s|$)')
        .firstMatch(matchSource);
    if (m != null) {
      reasons.add('rule:s_ep');
      return _EpisodeMatch(
        start: m.start,
        end: m.end,
        season: int.parse(m.group(1)!),
        episode: int.parse(m.group(2)!),
        confidence: 0.85,
      );
    }

    // 6. Episode 2 / Ep 2 / Ep.2 / E02
    m = RegExp(r'(?:^|\s)(?:episode|ep|e)\s*(\d{1,4})(?=\s|$)')
        .firstMatch(matchSource);
    if (m != null) {
      reasons.add('rule:episode_only_en');
      return _EpisodeMatch(
        start: m.start,
        end: m.end,
        season: null,
        episode: int.parse(m.group(1)!),
        confidence: 0.78,
      );
    }

    // 7. Arabic episode only: الحلقة 12 / حلقة 12 / ح12 / ح 12
    m = RegExp(r'(?:^|\s)(?:(?:ال)?حلق[هه]\s*(\d{1,4})|ح\s*(\d{1,4}))(?=\s|$)')
        .firstMatch(matchSource);
    if (m != null) {
      final numStr = m.group(1) ?? m.group(2)!;
      reasons.add('rule:episode_only_ar');
      return _EpisodeMatch(
        start: m.start,
        end: m.end,
        season: null,
        episode: int.parse(numStr),
        confidence: 0.78,
      );
    }

    // 8. Part 2 / Pt.2 / الجزء 2 / جزء 2
    m = RegExp(r'(?:^|\s)(?:part|pt|(?:ال)?جزء)\s*(\d{1,3})(?=\s|$)')
        .firstMatch(matchSource);
    if (m != null) {
      reasons.add('rule:part');
      return _EpisodeMatch(
        start: m.start,
        end: m.end,
        season: null,
        episode: int.parse(m.group(1)!),
        confidence: 0.72,
      );
    }

    // 9. Season-only titles ("Breaking Bad Season 2 Official Trailer") ->
    // NOT an episode; mark as season-level extra.
    m = RegExp(r'(?:^|\s)(?:season|saison|s|(?:ال)?موسم)\s*(\d{1,2})(?=\s|$)')
        .firstMatch(matchSource);
    if (m != null) {
      reasons.add('rule:season_only_extra');
      return _EpisodeMatch(
        start: m.start,
        end: m.end,
        season: int.parse(m.group(1)!),
        episode: null,
        seasonOnly: true,
        confidence: 0.65,
      );
    }

    // 10. Absolute numbering without a season ("Naruto 153") — only when
    // preceded by at least one meaningful non-noise word and NOT a year.
    final tokens = matchSource
        .split(' ')
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    if (tokens.length >= 2) {
      // Check the last non-noise token for a bare episode number.
      var idx = tokens.length - 1;
      while (idx > 0 && _isSkippableNoise(tokens[idx])) {
        idx--;
      }
      final candidate = tokens[idx];
      if (idx >= 1 &&
          RegExp(r'^\d{1,4}$').hasMatch(candidate) &&
          !_yearRegex.hasMatch(candidate)) {
        final number = int.parse(candidate);
        final prefix = tokens.take(idx).join(' ');
        if (number >= 1 && number <= 2000 && _isValidSeriesKey(prefix)) {
          final startPos = _wordStartOffset(matchSource, idx);
          final endPos = startPos + candidate.length;
          reasons.add('rule:absolute_number');
          return _EpisodeMatch(
            start: startPos,
            end: endPos,
            season: null,
            episode: number,
            confidence: 0.55,
          );
        }
      }
    }

    return null;
  }

  static int _wordStartOffset(String text, int wordIndex) {
    var count = 0;
    var i = 0;
    while (i < text.length) {
      while (i < text.length && text[i] == ' ') {
        i++;
      }
      if (i >= text.length) break;
      if (count == wordIndex) return i;
      while (i < text.length && text[i] != ' ') {
        i++;
      }
      count++;
    }
    return text.length;
  }

  // --- Normalization helpers ------------------------------------------------

  static String _bestRawTitle(VideoItem video, VideoGroupMeta? meta) {
    final t = video.title.trim();
    if (t.isNotEmpty && !_looksLikeGenericId(t)) return t;
    final m = meta?.originalTitle?.trim() ?? '';
    if (m.isNotEmpty) return m;
    final d = video.displayName.trim();
    if (d.isNotEmpty) return d;
    return video.fileName.trim();
  }

  static bool _looksLikeGenericId(String value) {
    return RegExp(
      r'^(VID|MOV|IMG)[_-]\d+',
      caseSensitive: false,
    ).hasMatch(value);
  }

  /// Hand-rolled NFKC-like cleanup (no new dependencies): fullwidth ASCII,
  /// smart quotes, dashes, non-breaking/fullwidth spaces, zero-width chars.
  static String _nfkcLikeCleanup(String input) {
    final sb = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0xFF01 && rune <= 0xFF5E) {
        sb.writeCharCode(rune - 0xFEE0);
      } else if (rune == 0x3000 || rune == 0x00A0) {
        sb.write(' ');
      } else if (rune == 0x2018 || rune == 0x2019) {
        sb.write("'");
      } else if (rune == 0x201C || rune == 0x201D) {
        sb.write('"');
      } else if (rune == 0x2013 || rune == 0x2014 || rune == 0x2212) {
        sb.write('-');
      } else {
        sb.writeCharCode(rune);
      }
    }
    return sb.toString().replaceAll(_invisibleRegex, '');
  }

  /// Removes trailing `| Channel Name` or `- Channel Name` suffixes when the
  /// suffix matches known author metadata or contains noise/channel words.
  static String _stripChannelSuffix(
    String input, {
    String? author,
    required List<String> reasons,
  }) {
    var text = input.trim();
    if (text.contains('|')) {
      final parts = text
          .split('|')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      if (parts.length >= 2) {
        // Keep the first meaningful part unless it is empty or pure noise.
        final first = parts.first;
        if (_meaningfulTokens(_normalizeKeyForMatch(first).split(' '))
            .isNotEmpty) {
          reasons.add('stripped_pipe_suffix');
          text = first;
        }
      }
    }

    if (author != null && author.trim().isNotEmpty) {
      final normAuthor = _normalizeKeyForMatch(author);
      final dashParts = text.split(RegExp(r'\s+-\s+'));
      if (dashParts.length >= 2) {
        final lastNorm = _normalizeKeyForMatch(dashParts.last);
        if (lastNorm.isNotEmpty &&
            (lastNorm == normAuthor || lastNorm.contains(normAuthor))) {
          reasons.add('stripped_author_suffix');
          dashParts.removeLast();
          text = dashParts.join(' - ').trim();
        }
      }
    }
    return text;
  }

  static String _stripNoiseBrackets(
    String input, {
    required List<String> reasons,
  }) {
    return input.replaceAllMapped(_bracketedRegex, (match) {
      final inner = match.group(1) ?? '';
      final normInner = _normalizeKeyForMatch(inner);
      if (normInner.isEmpty) return ' ';
      final tokens = normInner.split(' ');
      final meaningful = tokens.where((t) => !_isSkippableNoise(t)).toList();
      if (meaningful.isEmpty) {
        reasons.add('stripped_noise_bracket');
        return ' ';
      }
      // Also strip brackets like (Official Trailer), [HD 1080p], (مترجم عربي).
      if (meaningful.length < tokens.length && meaningful.length <= 1) {
        reasons.add('stripped_noise_bracket');
        return ' ';
      }
      return ' $inner ';
    });
  }

  static String _replaceSeparatorsKeepCase(String input) {
    return input
        .replaceAll(RegExp(r'[._\-–—/\\:;,!?]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _normalizeForEpisodeRegex(String displayText) {
    var text = VideoNameNormalizer.normalizeArabic(displayText);
    text = VideoNameNormalizer.normalizeLatin(text).toLowerCase();

    // Replace Arabic ordinal words paired with الموسم/الحلقه/الجزء.
    for (final (word, num) in _arabicOrdinals) {
      text = text.replaceAllMapped(
        RegExp('((?:ال)?(?:موسم|حلق[هه]|جزء))\\s+$word(?=\\s|\$)'),
        (m) => '${m.group(1)} $num',
      );
    }
    // Replace Arabic cardinal words paired with موسم/حلقه/جزء.
    for (final (word, num) in _arabicCardinals) {
      text = text.replaceAllMapped(
        RegExp('((?:ال)?(?:موسم|حلق[هه]|جزء))\\s+$word(?=\\s|\$)'),
        (m) => '${m.group(1)} $num',
      );
    }
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static bool _hasExtraKeyword(String matchSource) {
    final tokens = matchSource.split(' ');
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (_extraTokens.contains(t)) return true;
      if (t == 'behind' &&
          i + 2 < tokens.length &&
          tokens[i + 1] == 'the' &&
          tokens[i + 2] == 'scenes') {
        return true;
      }
    }
    return false;
  }

  static bool _isSkippableNoise(String token) {
    if (token.isEmpty) return true;
    if (_noiseTokens.contains(token)) return true;
    if (_resolutionRegex.hasMatch(token)) return true;
    return false;
  }

  /// Splits [displaySource] into `(before, after)` around a match span in
  /// [matchSource], remaining accurate even when multi-word Arabic ordinals
  /// (like "الحادي عشر" -> "11") shrink the word count.
  static (String before, String after) _splitDisplayAroundMatch(
    String displaySource,
    String matchSource,
    int startChar,
    int endChar,
  ) {
    final displayWords = displaySource
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    final matchTotalWords = matchSource
        .split(' ')
        .where((w) => w.isNotEmpty)
        .length;
    final beforeWords = matchSource
        .substring(0, startChar.clamp(0, matchSource.length))
        .split(' ')
        .where((w) => w.isNotEmpty)
        .length;
    final matchWords = matchSource
        .substring(
          startChar.clamp(0, matchSource.length),
          endChar.clamp(0, matchSource.length),
        )
        .split(' ')
        .where((w) => w.isNotEmpty)
        .length;
    final afterWords = matchSource
        .substring(endChar.clamp(0, matchSource.length))
        .split(' ')
        .where((w) => w.isNotEmpty)
        .length;

    final delta = displayWords.length - matchTotalWords;
    if (delta == 0) {
      final safeStart = beforeWords.clamp(0, displayWords.length);
      final safeEnd = (beforeWords + matchWords).clamp(
        safeStart,
        displayWords.length,
      );
      return (
        displayWords.sublist(0, safeStart).join(' '),
        displayWords.sublist(safeEnd).join(' '),
      );
    }

    // Align from the front and back around the collapsed ordinal phrase inside
    // the match span.
    final safeStart = beforeWords.clamp(0, displayWords.length);
    final safeEnd = (displayWords.length - afterWords).clamp(
      safeStart,
      displayWords.length,
    );
    return (
      displayWords.sublist(0, safeStart).join(' '),
      displayWords.sublist(safeEnd).join(' '),
    );
  }

  static String _cleanDisplayCandidate(String input) {
    final words = input
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    final kept = <String>[];
    for (var i = 0; i < words.length; i++) {
      final raw = words[i];
      final norm = _normalizeKeyForMatch(raw);
      if (norm.isEmpty) continue;
      if (_isSkippableNoise(norm)) continue;
      // Drop standalone Arabic letter "ح" (noise marker when not followed by a
      // digit, since "ح 12" is already parsed before cleaning).
      if (norm == 'ح') continue;
      if (norm == 'web' && i + 1 < words.length) {
        final next = _normalizeKeyForMatch(words[i + 1]);
        if (next == 'dl' || next == 'rip') {
          i++;
          continue;
        }
      }
      if (norm == 'blu' && i + 1 < words.length) {
        final next = _normalizeKeyForMatch(words[i + 1]);
        if (next == 'ray') {
          i++;
          continue;
        }
      }
      kept.add(raw);
    }
    // Trim dangling connectors or lone Arabic season/episode keywords.
    while (kept.isNotEmpty) {
      final last = _normalizeKeyForMatch(kept.last);
      if (last == 'في' ||
          last == 'من' ||
          last == 'موسم' ||
          last == 'الموسم' ||
          last == 'حلقه' ||
          last == 'الحلقه' ||
          last == 'season' ||
          last == 'episode') {
        kept.removeLast();
      } else {
        break;
      }
    }
    return kept.join(' ').trim();
  }

  /// Exposed normalized matching key helper for search & tests.
  static String normalizeForSearch(String input) =>
      _normalizeKeyForMatch(_nfkcLikeCleanup(input));

  static String _normalizeKeyForMatch(String raw) {
    var text = VideoNameNormalizer.toAsciiDigits(raw);
    text = text.replaceAll(_diacriticsRegex, '').replaceAll('\u0640', '');
    text = VideoNameNormalizer.normalizeArabic(text);
    text = VideoNameNormalizer.normalizeLatin(text).toLowerCase();
    text = text.replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF\s]+'), ' ');
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text;
  }

  // --- Hierarchy building ---------------------------------------------------

  static List<VideoGroupSeason> _buildSeasons(
    List<VideoItem> items,
    Map<String, ParsedVideoTitle> parsedById,
  ) {
    final extraItems = <VideoItem>[];
    final bySeason = <int?, List<VideoItem>>{};

    for (final v in items) {
      final p = parsedById[v.id]!;
      if (p.isExtra) {
        extraItems.add(v);
      } else {
        bySeason.putIfAbsent(p.season, () => []).add(v);
      }
    }

    final seasons = <VideoGroupSeason>[];
    final seasonKeys = bySeason.keys.toList()
      ..sort((a, b) {
        if (a == null && b != null) return 1;
        if (a != null && b == null) return -1;
        if (a != null && b != null) return a.compareTo(b);
        return 0;
      });

    for (final seasonNumber in seasonKeys) {
      final seasonVideos = bySeason[seasonNumber]!;
      final entries = _buildEntries(
        seasonVideos,
        parsedById,
        seasonNumber: seasonNumber,
        isExtra: false,
      );
      seasons.add(
        VideoGroupSeason(
          seasonNumber: seasonNumber,
          entries: entries,
          isExtras: false,
        ),
      );
    }

    if (extraItems.isNotEmpty) {
      final entries = _buildEntries(
        extraItems,
        parsedById,
        seasonNumber: null,
        isExtra: true,
      );
      seasons.add(
        VideoGroupSeason(seasonNumber: null, entries: entries, isExtras: true),
      );
    }

    return seasons;
  }

  static List<VideoGroupEntry> _buildEntries(
    List<VideoItem> items,
    Map<String, ParsedVideoTitle> parsedById, {
    required int? seasonNumber,
    required bool isExtra,
  }) {
    // Group duplicates sharing the same non-null episode number (or exact
    // normalized title when no episode number exists).
    final buckets = <String, List<VideoItem>>{};
    for (final v in items) {
      final p = parsedById[v.id]!;
      final key = (!isExtra && p.episode != null)
          ? 'ep:${p.episode}'
          : 'title:${_normalizeKeyForMatch(p.cleanedDisplay)}';
      buckets.putIfAbsent(key, () => []).add(v);
    }

    final entries = <VideoGroupEntry>[];
    buckets.forEach((_, variants) {
      final sortedVariants = [...variants]
        ..sort((a, b) {
          // Prefer higher resolution first for duplicate copies, then older
          // dateAdded, then id.
          final resCmp = ((b.width ?? 0) * (b.height ?? 0)).compareTo(
            (a.width ?? 0) * (a.height ?? 0),
          );
          if (resCmp != 0) return resCmp;
          final dateCmp = (a.dateAdded ?? 0).compareTo(b.dateAdded ?? 0);
          if (dateCmp != 0) return dateCmp;
          return a.id.compareTo(b.id);
        });
      final primaryParsed = parsedById[sortedVariants.first.id]!;
      entries.add(
        VideoGroupEntry(
          seasonNumber: seasonNumber,
          episodeNumber: isExtra ? null : primaryParsed.episode,
          episodeTitle: primaryParsed.episodeTitle,
          isExtra: isExtra,
          variants: sortedVariants,
        ),
      );
    });

    entries.sort((a, b) {
      if (a.episodeNumber == null && b.episodeNumber != null) return 1;
      if (a.episodeNumber != null && b.episodeNumber == null) return -1;
      if (a.episodeNumber != null && b.episodeNumber != null) {
        final epCmp = a.episodeNumber!.compareTo(b.episodeNumber!);
        if (epCmp != 0) return epCmp;
      }
      final dateCmp = (a.primaryVideo.dateAdded ?? 0).compareTo(
        b.primaryVideo.dateAdded ?? 0,
      );
      if (dateCmp != 0) return dateCmp;
      return a.primaryVideo.id.compareTo(b.primaryVideo.id);
    });
    return entries;
  }

  static String _pickBestDisplayName(
    List<VideoItem> items,
    Map<String, ParsedVideoTitle> parsedById,
  ) {
    final counts = <String, int>{};
    for (final item in items) {
      final name = parsedById[item.id]?.displayName.trim() ?? '';
      if (name.isEmpty) continue;
      counts[name] = (counts[name] ?? 0) + 1;
    }
    if (counts.isEmpty) {
      return items.first.effectiveTitle;
    }
    final ranked = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        // Prefer original capitalization / Arabic over all-lowercase.
        final aScore = _displayQualityScore(a.key);
        final bScore = _displayQualityScore(b.key);
        if (bScore != aScore) return bScore.compareTo(aScore);
        return a.key.compareTo(b.key);
      });
    return ranked.first.key;
  }

  static int _displayQualityScore(String name) {
    var score = 0;
    if (_arabicCharsRegex.hasMatch(name)) score += 2;
    if (name != name.toLowerCase()) score += 2;
    if (name.contains(' ')) score += 1;
    return score;
  }

  static List<VideoItem> _dedupeById(List<VideoItem> items) {
    final seen = <String>{};
    final out = <VideoItem>[];
    for (final v in items) {
      if (seen.add(v.id)) out.add(v);
    }
    return out;
  }
}

class _EpisodeMatch {
  final int start;
  final int end;
  final int? season;
  final int? episode;
  final bool seasonOnly;
  final double confidence;

  const _EpisodeMatch({
    required this.start,
    required this.end,
    required this.season,
    required this.episode,
    this.seasonOnly = false,
    required this.confidence,
  });
}

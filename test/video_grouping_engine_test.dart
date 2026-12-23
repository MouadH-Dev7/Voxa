import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:voxa/features/video/models/video_group.dart';
import 'package:voxa/features/video/models/video_item.dart';
import 'package:voxa/features/video/services/video_group_playback.dart';
import 'package:voxa/features/video/services/video_grouping_engine.dart';

VideoItem _v(
  String id,
  String title, {
  String fileName = '',
  int dateAdded = 100,
  int durationMs = 600000,
  int sizeBytes = 1000000,
  int? width,
  int? height,
  String? folderName,
}) {
  return VideoItem(
    id: id,
    uri: 'content://media/external/video/media/$id',
    title: title,
    displayName: fileName.isNotEmpty ? fileName : '$title.mp4',
    fileName: fileName.isNotEmpty ? fileName : '$title.mp4',
    dateAdded: dateAdded,
    durationMs: durationMs,
    sizeBytes: sizeBytes,
    width: width,
    height: height,
    folderName: folderName,
  );
}

void main() {
  const engine = VideoGroupingEngine();

  group('Title cleaning and parsing', () {
    test('parses English SxxExx, NxNN, Season/Episode, Ep, E, Part', () {
      final p1 = engine.parseTitle('Breaking Bad S01E03');
      expect(p1.seriesKey, 'breaking bad');
      expect(p1.displayName, 'Breaking Bad');
      expect((p1.season, p1.episode), (1, 3));
      expect(p1.isExtra, isFalse);

      final p2 = engine.parseTitle('Breaking.Bad.1x02.720p.mp4');
      expect(p2.seriesKey, 'breaking bad');
      expect((p2.season, p2.episode), (1, 2));

      final p3 = engine.parseTitle(
        'Breaking Bad Season 1 Episode 1 [1080p] (Official Video)',
      );
      expect(p3.seriesKey, 'breaking bad');
      expect((p3.season, p3.episode), (1, 1));

      final p4 = engine.parseTitle('Stranger Things Season 2 Ep 4 HD');
      expect(p4.seriesKey, 'stranger things');
      expect((p4.season, p4.episode), (2, 4));

      final p5 = engine.parseTitle('Sherlock s2e01 4K');
      expect(p5.seriesKey, 'sherlock');
      expect((p5.season, p5.episode), (2, 1));

      final p6 = engine.parseTitle('Dark E07 FHD');
      expect(p6.seriesKey, 'dark');
      expect((p6.season, p6.episode), (null, 7));

      final p7 = engine.parseTitle('Dune Part 2');
      expect(p7.seriesKey, 'dune');
      expect((p7.season, p7.episode), (null, 2));

      final p8 = engine.parseTitle('History Documentary Pt.3');
      expect(p8.seriesKey, 'history documentary');
      expect((p8.season, p8.episode), (null, 3));
    });

    test('extracts episode title from "Name - Episode 3 - Episode Title"', () {
      final parsed = engine.parseTitle(
        'Breaking Bad - Episode 3 - And the Bags in the River',
      );
      expect(parsed.seriesKey, 'breaking bad');
      expect(parsed.season, isNull);
      expect(parsed.episode, 3);
      expect(parsed.episodeTitle, 'And the Bags in the River');
    });

    test('parses Arabic season/episode ordinals, cardinals, and حN', () {
      final p1 = engine.parseTitle('بريكنج باد الموسم الأول الحلقة 1');
      expect(p1.seriesKey, 'بريكنج باد');
      expect((p1.season, p1.episode), (1, 1));

      final p2 = engine.parseTitle(
        'بـريـكـنـج بَاد الموسم الثاني الحلقة الثالثة',
      );
      expect(p2.seriesKey, 'بريكنج باد');
      expect((p2.season, p2.episode), (2, 3));

      final p3 = engine.parseTitle(
        'مسلسل النخبة الموسم الحادي عشر الحلقة الثانية',
      );
      expect(p3.seriesKey, 'مسلسل النخبه');
      expect((p3.season, p3.episode), (11, 2));

      final p4 = engine.parseTitle('النخبة الموسم العشرون الحلقة العاشرة');
      expect(p4.seriesKey, 'النخبه');
      expect((p4.season, p4.episode), (20, 10));

      final p5 = engine.parseTitle('سلسلة الرحلة موسم واحد حلقة اثنان');
      expect(p5.seriesKey, 'سلسله الرحله');
      expect((p5.season, p5.episode), (1, 2));

      final p6 = engine.parseTitle('وادي الذئاب ح12 مترجم كامل');
      expect(p6.seriesKey, 'وادي الذياب');
      expect((p6.season, p6.episode), (null, 12));

      final p7 = engine.parseTitle('الاختيار الجزء الثاني مدبلج حصري');
      expect(p7.seriesKey, 'الاختيار');
      expect((p7.season, p7.episode), (null, 2));
    });

    test('converts Arabic-Indic and Eastern Arabic-Indic digits', () {
      final p1 = engine.parseTitle('الأبطال الموسم ٢ الحلقة ١٢');
      expect(p1.seriesKey, 'الابطال');
      expect((p1.season, p1.episode), (2, 12));

      final p2 = engine.parseTitle('ناروتو الحلقة ۱۵۳ مترجم');
      expect(p2.seriesKey, 'ناروتو');
      expect((p2.season, p2.episode), (null, 153));
    });

    test('strips noise tokens, emojis, hashtags, and pipe channel suffix', () {
      final p = engine.parseTitle(
        '🔥 Breaking Bad S01E02 [1080p HD] #series | AMC Official',
      );
      expect(p.seriesKey, 'breaking bad');
      expect((p.season, p.episode), (1, 2));
      expect(p.displayName, 'Breaking Bad');
    });

    test('strips dash channel suffix when matching author metadata', () {
      final p = engine.parseTitle(
        'Crash Course Physics Ep 4 - CrashCourse',
        author: 'CrashCourse',
      );
      expect(p.seriesKey, 'crash course physics');
      expect(p.episode, 4);
    });

    test('marks season-only trailers as extras, not episodes', () {
      final p = engine.parseTitle('Breaking Bad Season 2 Official Trailer');
      expect(p.seriesKey, 'breaking bad');
      expect(p.season, 2);
      expect(p.episode, isNull);
      expect(p.isExtra, isTrue);
    });

    test('parses absolute numbering without a season', () {
      final p = engine.parseTitle('Naruto 153');
      expect(p.seriesKey, 'naruto');
      expect(p.season, isNull);
      expect(p.episode, 153);
    });

    test('does not treat a release year as an episode number', () {
      final p = engine.parseTitle('Inception 2010');
      expect(p.episode, isNull);
    });

    test('handles alef, yaa, taa marbuta, and NFKC-like fullwidth chars', () {
      final a = engine.parseTitle('قصة الإمبراطورية الحلقة ١');
      final b = engine.parseTitle('قصه الامبراطوريه الحلقه 1');
      final c = engine.parseTitle('Ｂｒｅａｋｉｎｇ　Ｂａｄ　Ｓ０１Ｅ０１');
      expect(a.seriesKey, b.seriesKey);
      expect(c.seriesKey, 'breaking bad');
      expect((c.season, c.episode), (1, 1));
    });
  });

  group('Grouping hierarchy and clustering', () {
    test('groups Breaking Bad episodes, seasons, extras, and duplicates', () {
      final videos = [
        _v('1', 'Breaking Bad Season 1 Episode 1', dateAdded: 10),
        _v(
          '2',
          'Breaking.Bad.1x02.720p.mp4',
          dateAdded: 20,
          width: 1280,
          height: 720,
        ),
        _v('3', 'Breaking Bad S01E03', dateAdded: 30),
        _v(
          '4',
          'Breaking Bad S01E02 1080p',
          dateAdded: 25,
          width: 1920,
          height: 1080,
        ),
        _v('5', 'Breaking Bad S02E01', dateAdded: 40),
        _v('6', 'Breaking Bad Season 2 Official Trailer', dateAdded: 50),
        _v('7', 'Standalone Cooking Clip', dateAdded: 60),
      ];

      final result = engine.group(videos);
      expect(result.groups, hasLength(1));
      expect(result.ungrouped.map((v) => v.id), ['7']);

      final group = result.groups.single;
      expect(group.displayName, 'Breaking Bad');
      expect(group.seasonCount, 2);
      expect(group.episodeCount, 4); // E1, E2 (deduped), E3, S2E1
      expect(group.videoCount, 6);

      final s1 = group.seasons.firstWhere((s) => s.seasonNumber == 1);
      expect(s1.entries.map((e) => e.episodeNumber), [1, 2, 3]);
      expect(s1.entries[1].hasMultipleCopies, isTrue);
      // Higher resolution variant comes first.
      expect(s1.entries[1].primaryVideo.id, '4');

      final extras = group.seasons.firstWhere((s) => s.isExtras);
      expect(extras.displayTitle, 'إضافات');
      expect(extras.entries.single.primaryVideo.id, '6');
    });

    test('groups same Arabic series with spelling/diacritic variants', () {
      final result = engine.group([
        _v('a1', 'الامبراطوريه الحلقة 1', dateAdded: 1),
        _v('a2', 'الإمبراطورية الحلقة ٢', dateAdded: 2),
        _v('a3', 'الإمـبراطورية الحَلَقةُ الثالثة', dateAdded: 3),
      ]);
      expect(result.groups, hasLength(1));
      expect(result.groups.single.episodeCount, 3);
      expect(result.groups.single.orderedPrimaryEpisodes.map((v) => v.id), [
        'a1',
        'a2',
        'a3',
      ]);
      expect(result.groups.single.seasons.single.displayTitle, 'بدون موسم');
    });

    test('groups absolute-numbered anime episodes into one group', () {
      final result = engine.group([
        _v('n2', 'Naruto 154', dateAdded: 20),
        _v('n1', 'Naruto 153', dateAdded: 10),
        _v('n3', 'Naruto 155', dateAdded: 30),
      ]);
      expect(result.groups, hasLength(1));
      final g = result.groups.single;
      expect(g.seasonCount, 0);
      expect(g.seasons.single.displayTitle, 'بدون موسم');
      expect(g.orderedPrimaryEpisodes.map((v) => v.id), ['n1', 'n2', 'n3']);
    });

    test('single video does NOT create a 1-item group', () {
      final result = engine.group([
        _v('only', 'Solo Documentary S01E01'),
        _v('other', 'Random Cat Video'),
      ]);
      expect(result.groups, isEmpty);
      expect(result.ungrouped, hasLength(2));
    });

    test('two unrelated series from the same channel do NOT merge', () {
      final videos = [
        _v('a1', 'Dark S01E01'),
        _v('a2', 'Dark S01E02'),
        _v('b1', 'Ozark S01E01'),
        _v('b2', 'Ozark S01E02'),
        _v('c1', 'Morning Routine Vlog'),
        _v('c2', 'iPhone Review Camera Test'),
      ];
      final meta = {
        for (final v in videos) v.id: const VideoGroupMeta(author: 'Netflix'),
      };
      final result = engine.group(videos, metaByVideoId: meta);
      expect(result.groups.map((g) => g.seriesKey), ['dark', 'ozark']);
      expect(result.ungrouped.map((v) => v.id).toSet(), {'c1', 'c2'});
    });

    test('groups exact normalized-title duplicates in different qualities', () {
      final result = engine.group([
        _v('d1', 'Interstellar 2014 720p', width: 1280, height: 720),
        _v(
          'd2',
          'Interstellar.2014.1080p.BluRay.mp4',
          width: 1920,
          height: 1080,
        ),
      ]);
      expect(result.groups, hasLength(1));
      expect(result.groups.single.videoCount, 2);
      expect(
        result.groups.single.seasons.single.entries.single.hasMultipleCopies,
        isTrue,
      );
    });

    test('generic first-word titles do NOT merge into one giant group', () {
      final result = engine.group([
        _v('g1', 'كيف تتعلم البرمجة بسهولة'),
        _v('g2', 'كيف تطبخ الأرز البسمتي'),
        _v('g3', 'افضل هواتف الفئة المتوسطة'),
        _v('g4', 'افضل تمارين الظهر في المنزل'),
        _v('g5', 'Official Announcement Today'),
        _v('g6', 'Official Launch Event'),
        _v('g7', 'The Batman Movie'),
        _v('g8', 'The Matrix Reloaded'),
      ]);
      expect(result.groups, isEmpty);
      expect(result.ungrouped, hasLength(8));
    });

    test('clusters unmarked videos sharing meaningful prefix + number', () {
      final result = engine.group([
        _v('p1', 'تعلم فلاتر الدرس 1'),
        _v('p2', 'تعلم فلاتر الدرس 2'),
      ]);
      expect(result.groups, hasLength(1));
      expect(result.groups.single.videoCount, 2);
    });

    test('group IDs are stable across runs and shuffling input order', () {
      final base = [
        _v('1', 'Breaking Bad S01E01', dateAdded: 1),
        _v('2', 'Breaking Bad S01E02', dateAdded: 2),
        _v('3', 'Breaking Bad S02E01', dateAdded: 3),
        _v('4', 'بريكنج باد الموسم الأول الحلقة 1', dateAdded: 4),
        _v('5', 'بريكنج باد الموسم الأول الحلقة 2', dateAdded: 5),
        _v('6', 'Naruto 153', dateAdded: 6),
        _v('7', 'Naruto 154', dateAdded: 7),
        _v('8', 'Single Clip', dateAdded: 8),
      ];

      final baseline = engine.group(base);
      final baselineKey = baseline.groups
          .map((g) => '${g.id}=[${g.orderedVideos.map((v) => v.id).join(',')}]')
          .join('|');

      final rng = Random(42);
      for (var run = 0; run < 20; run++) {
        final shuffled = [...base]..shuffle(rng);
        final next = engine.group(shuffled);
        final key = next.groups
            .map(
              (g) => '${g.id}=[${g.orderedVideos.map((v) => v.id).join(',')}]',
            )
            .join('|');
        expect(key, baselineKey, reason: 'shuffle run $run differed');
      }
    });

    test('incremental add and remove matches full recompute', () {
      final initial = [
        _v('1', 'Breaking Bad S01E01', dateAdded: 1),
        _v('2', 'Breaking Bad S01E02', dateAdded: 2),
        _v('3', 'Dark S01E01', dateAdded: 3),
        _v('4', 'Dark S01E02', dateAdded: 4),
      ];
      final prev = engine.group(initial);

      final withAdded = [
        ...initial,
        _v('5', 'Breaking Bad S01E03', dateAdded: 5),
      ];
      final incAdded = engine.updateIncremental(
        previous: prev,
        nextVideos: withAdded,
      );
      final fullAdded = engine.group(withAdded);
      expect(
        incAdded.groups.map((g) => '${g.id}:${g.videoCount}'),
        fullAdded.groups.map((g) => '${g.id}:${g.videoCount}'),
      );

      final withRemoved = withAdded.where((v) => v.id != '4').toList();
      final incRemoved = engine.updateIncremental(
        previous: incAdded,
        nextVideos: withRemoved,
      );
      final fullRemoved = engine.group(withRemoved);
      expect(
        incRemoved.groups.map((g) => '${g.id}:${g.videoCount}'),
        fullRemoved.groups.map((g) => '${g.id}:${g.videoCount}'),
      );
      expect(
        incRemoved.ungrouped.map((v) => v.id),
        fullRemoved.ungrouped.map((v) => v.id),
      );
    });

    test('manual overrides (move, remove, rename, merge) always win', () {
      final videos = [
        _v('1', 'Breaking Bad S01E01'),
        _v('2', 'Breaking Bad S01E02'),
        _v('3', 'بريكنج باد الموسم الأول الحلقة 1'),
        _v('4', 'بريكنج باد الموسم الأول الحلقة 2'),
        _v('5', 'Random Video'),
      ];
      const overrides = VideoGroupOverrides(
        videoMoves: {
          '2': VideoGroupOverrides.ungroupedSentinel,
          '5': 'Breaking Bad',
        },
        groupRenames: {'group:breaking bad': 'BB Collection'},
        groupMerges: {'group:بريكنج باد': 'group:breaking bad'},
      );
      final result = engine.group(videos, overrides: overrides);
      expect(result.groups, hasLength(1));
      final g = result.groups.single;
      expect(g.displayName, 'BB Collection');
      expect(g.orderedVideos.map((v) => v.id).toSet(), {'1', '3', '4', '5'});
      expect(result.ungrouped.map((v) => v.id), ['2']);
    });

    test('emits redacted diagnostic line without titles or IDs', () {
      final result = engine.group([
        _v('secret_id_1', 'Secret Show S01E01'),
        _v('secret_id_2', 'Secret Show S01E02'),
        _v('secret_id_3', 'Private Clip'),
      ]);
      final line = result.diagnosticLine;
      expect(line, startsWith('DIAG video_grouping ms='));
      expect(line, contains('videos=3 groups=1 ungrouped=1'));
      expect(line.contains('Secret'), isFalse);
      expect(line.contains('Private'), isFalse);
      expect(line.contains('secret_id'), isFalse);
    });
  });

  group('Continue-watching and next-episode countdown logic', () {
    final eps = [
      _v('e1', 'Show S01E01', durationMs: 600000),
      _v('e2', 'Show S01E02', durationMs: 600000),
      _v('e3', 'Show S01E03', durationMs: 600000),
    ];

    test('picks in-progress resume episode first', () {
      final pick = VideoGroupPlayback.pickContinueWatching(
        eps,
        watchedUris: {eps[0].uri},
        resumePositions: {eps[1].uri: const Duration(minutes: 4)},
      )!;
      expect(pick.video.id, 'e2');
      expect(pick.index, 1);
      expect(pick.start, const Duration(minutes: 4));
    });

    test('skips watched episodes and falls back to first when all watched', () {
      final unwatched = VideoGroupPlayback.pickContinueWatching(
        eps,
        watchedUris: {eps[0].uri},
        resumePositions: const {},
      )!;
      expect(unwatched.video.id, 'e2');

      final allDone = VideoGroupPlayback.pickContinueWatching(
        eps,
        watchedUris: {eps[0].uri, eps[1].uri, eps[2].uri},
        resumePositions: const {},
      )!;
      expect(allDone.video.id, 'e1');
      expect(allDone.start, Duration.zero);
    });

    test('next and previous indices respect bounds', () {
      expect(VideoGroupPlayback.previousIndex(eps, 0), isNull);
      expect(VideoGroupPlayback.nextIndex(eps, 0), 1);
      expect(VideoGroupPlayback.previousIndex(eps, 2), 1);
      expect(VideoGroupPlayback.nextIndex(eps, 2), isNull);
    });

    test(
      'countdown ticks to zero, respects cancel, sleepAtEnd, and setting',
      () {
        expect(
          NextEpisodeCountdown.maybeStart(
            autoPlayEnabled: false,
            hasNextEpisode: true,
            sleepAtEnd: false,
          ).active,
          isFalse,
        );
        expect(
          NextEpisodeCountdown.maybeStart(
            autoPlayEnabled: true,
            hasNextEpisode: true,
            sleepAtEnd: true,
          ).active,
          isFalse,
        );

        var state = NextEpisodeCountdown.maybeStart(
          autoPlayEnabled: true,
          hasNextEpisode: true,
          sleepAtEnd: false,
          seconds: 3,
        );
        expect(state.active, isTrue);
        var step = state.tick();
        expect(step.shouldAdvance, isFalse);
        expect(step.state.secondsRemaining, 2);
        step = step.state.tick();
        expect(step.shouldAdvance, isFalse);
        expect(step.state.secondsRemaining, 1);
        step = step.state.tick();
        expect(step.shouldAdvance, isTrue);

        final cancelled = NextEpisodeCountdown.maybeStart(
          autoPlayEnabled: true,
          hasNextEpisode: true,
          sleepAtEnd: false,
        ).cancel();
        expect(cancelled.cancelled, isTrue);
        expect(cancelled.tick().shouldAdvance, isFalse);
      },
    );
  });
}

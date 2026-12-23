import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/features/video/models/video_classification.dart';
import 'package:voxa/features/video/models/video_item.dart';
import 'package:voxa/features/video/models/video_organization_override.dart';
import 'package:voxa/features/video/providers/video_organization_provider.dart';
import 'package:voxa/features/video/services/video_classification_service.dart';
import 'package:voxa/features/video/services/video_filename_parser.dart';
import 'package:voxa/features/video/services/video_name_normalizer.dart';
import 'package:voxa/features/video/services/video_organization_service.dart';

VideoItem _video(
  String name, {
  String folder = '',
  String? relativePath,
  String? path,
}) {
  return VideoItem(
    id: 'content://video/$name',
    uri: 'content://video/$name',
    displayName: name,
    fileName: name,
    folderName: folder.isEmpty ? null : folder,
    relativePath: relativePath,
    path: path,
    durationMs: 60000,
    dateAdded: 100,
  );
}

Future<(StorageService, VideoOrganizationProvider)> _provider({
  VideoOrganizerRunner? runner,
  StorageService? existing,
}) async {
  SharedPreferences.setMockInitialValues({});
  final storage = existing ?? StorageService();
  if (existing == null) await storage.init();
  final provider = VideoOrganizationProvider(
    storage,
    runner:
        runner ??
        (videos, overrides) async =>
            const VideoOrganizationService().organize(videos, overrides),
  );
  addTearDown(provider.dispose);
  return (storage, provider);
}

void main() {
  group('VideoNameNormalizer', () {
    test('removes Arabic diacritics and tatweel', () {
      final normalized = VideoNameNormalizer.normalizeForMatch(
        'الحَـلقةُ الأولى',
      );
      expect(normalized.contains('ـ'), isFalse);
      expect(normalized, contains('الحلقه'));
    });

    test('converts Arabic-Indic and Persian digits', () {
      expect(VideoNameNormalizer.toAsciiDigits('١٢٣'), '123');
      expect(VideoNameNormalizer.toAsciiDigits('۴۵۶'), '456');
      expect(
        VideoNameNormalizer.normalizeForMatch('الموسم ٢ الحلقة ٣'),
        'الموسم 2 الحلقه 3',
      );
    });

    test('folds French accents and English capitalization', () {
      expect(
        VideoNameNormalizer.normalizeForMatch('Épisode Ça Saison'),
        'episode ca saison',
      );
    });

    test('normalizes separators consistently', () {
      expect(
        VideoNameNormalizer.normalizeForMatch('Show_Name.S01-E02 [1080p]'),
        'show name s01 e02 1080p',
      );
    });

    test('strips release tags but keeps meaningful words', () {
      expect(
        VideoNameNormalizer.cleanTitle('Inception.2010.1080p.BluRay.x264'),
        'inception 2010',
      );
      expect(
        VideoNameNormalizer.cleanTitle('Web of Lies 720p WEB-DL'),
        'web of lies',
      );
    });

    test('never strips a real video extension from a title word', () {
      expect(VideoNameNormalizer.stripVideoExtension('movie.mkv'), 'movie');
      expect(VideoNameNormalizer.stripVideoExtension('Dr. House'), 'Dr. House');
    });
  });

  group('VideoFilenameParser', () {
    const parser = VideoFilenameParser();

    test('recognizes SxxExx and lowercase variants', () {
      for (final name in [
        'Show.S01E02.mkv',
        'Show s1e2.mp4',
        'Show S01 E02.mp4',
      ]) {
        final result = parser.parse(_video(name));
        expect(result.detected, isTrue, reason: name);
        expect(result.seasonNumber, 1, reason: name);
        expect(result.episodeNumber, 2, reason: name);
      }
    });

    test('recognizes NxNN', () {
      final result = parser.parse(_video('Breaking Bad 1x03.mp4'));
      expect(result.seasonNumber, 1);
      expect(result.episodeNumber, 3);
    });

    test('recognizes English, French, and Arabic season phrases', () {
      final english = parser.parse(_video('Show Season 1 Episode 4.mkv'));
      expect((english.seasonNumber, english.episodeNumber), (1, 4));

      final french = parser.parse(_video('Série Saison 02 Épisode 05.mkv'));
      expect((french.seasonNumber, french.episodeNumber), (2, 5));

      final arabic = parser.parse(_video('مسلسل X الموسم 02 الحلقة 05.mp4'));
      expect((arabic.seasonNumber, arabic.episodeNumber), (2, 5));
    });

    test('converts Arabic-Indic digits inside patterns', () {
      final result = parser.parse(_video('مسلسل الموسم ٠٢ الحلقة ٠٥.mp4'));
      expect((result.seasonNumber, result.episodeNumber), (2, 5));
    });

    test('uses explicit tested Arabic ordinal mappings', () {
      final result = parser.parse(
        _video('مسلسل الموسم الأول الحلقة الثانية.mp4'),
      );
      expect((result.seasonNumber, result.episodeNumber), (1, 2));
    });

    test('recognizes episode-only forms without inventing a season', () {
      final english = parser.parse(_video('Show Episode 12.mp4'));
      expect(english.detected, isTrue);
      expect(english.seasonNumber, isNull);
      expect(english.episodeNumber, 12);

      final arabic = parser.parse(_video('مسلسل - حلقة 12.mp4'));
      expect(arabic.seasonNumber, isNull);
      expect(arabic.episodeNumber, 12);
    });

    test('reads season and series title from folder context', () {
      final context = parser.folderContext(
        _video('01.mp4', relativePath: 'TV Shows/Breaking Bad/Season 01/'),
      );
      expect(context.seasonNumber, 1);
      expect(context.seriesTitle, 'Breaking Bad');
      expect(context.isSeriesFolder, isTrue);
    });

    test(
      'bare numbers only become episodes with season and series context',
      () {
        final withContext = parser.parse(
          _video('01.mp4', relativePath: 'TV Shows/Breaking Bad/Season 01/'),
        );
        expect(withContext.detected, isTrue);
        expect(withContext.seasonNumber, 1);

        final withoutContext = parser.parse(_video('01.mp4'));
        expect(withoutContext.detected, isFalse);
      },
    );

    test('does not treat a plain year or resolution as an episode', () {
      expect(parser.parse(_video('Movie 2024.mp4')).detected, isFalse);
      expect(parser.parse(_video('Show 1080p.mp4')).detected, isFalse);
      expect(
        parser.parse(_video('Season 2 Compilation.mp4')).detected,
        isFalse,
      );
    });
  });

  group('VideoClassificationService', () {
    const service = VideoClassificationService();

    test('high-confidence episode from a strong pattern', () {
      final result = service.classify(
        _video('Breaking.Bad.S01E02.1080p.WEB-DL.mkv'),
      );
      expect(result.type, VideoClassificationType.seriesEpisode);
      expect(result.seriesTitle, 'Breaking Bad');
      expect(result.seasonNumber, 1);
      expect(result.episodeNumber, 2);
      expect(result.confidence, greaterThanOrEqualTo(0.75));
      expect(result.evidence.join(' '), contains('SxxExx'));
    });

    test('low-confidence episode candidate stays unclassified', () {
      final result = service.classify(
        _video('Episode 01.mp4', folder: 'Camera'),
      );
      expect(result.type, VideoClassificationType.unclassified);
      expect(result.evidence.join(' '), contains('غير كافية'));
    });

    test('folder context can raise a weak episode to a classification', () {
      final result = service.classify(
        _video(
          'Episode 01.mp4',
          relativePath: 'TV Shows/Breaking Bad/Season 01/',
        ),
      );
      expect(result.type, VideoClassificationType.seriesEpisode);
      expect(result.seriesTitle, 'Breaking Bad');
      expect(result.seasonNumber, 1);
    });

    test('movie requires movie-folder plus year evidence', () {
      final movie = service.classify(
        _video(
          'Inception.2010.1080p.mp4',
          folder: 'Movies',
          relativePath: 'Movies/',
        ),
      );
      expect(movie.type, VideoClassificationType.movie);
      expect(movie.releaseYear, 2010);

      final uncertain = service.classify(_video('Movie 2024.mp4'));
      expect(uncertain.type, VideoClassificationType.unclassified);
    });

    test('plain standalone video is never assumed to be a movie', () {
      final result = service.classify(_video('clip.mp4'));
      expect(result.type, VideoClassificationType.unclassified);
    });

    test(
      'conflicting season evidence lowers confidence but keeps filename truth',
      () {
        final result = service.classify(
          _video('Show.S02E01.mkv', relativePath: 'TV Shows/Show/Season 01/'),
        );
        expect(result.seasonNumber, 2);
        expect(result.evidence.join(' '), contains('يختلف'));
      },
    );
  });

  group('VideoOrganizationService grouping', () {
    const service = VideoOrganizationService();

    test(
      'groups series, seasons, specials, duplicates, and unrelated shows',
      () {
        final videos = [
          _video('Breaking.Bad.S01E01.mkv'),
          _video('Breaking.Bad.S01E02.mkv'),
          _video('Breaking.Bad.S02E01.mkv'),
          _video('Breaking.Bad.S00E01.mkv'),
          _video('Breaking.Bad.S01E01.720p.mkv'),
          _video('Better.Call.Saul.S01E01.mkv'),
          _video(
            'Inception.2010.mp4',
            folder: 'Movies',
            relativePath: 'Movies/',
          ),
          _video('clip.mp4'),
        ];
        final result = service.organize(videos, {});

        expect(result.seriesCount, 2);
        expect(result.movieCount, 1);
        expect(result.unclassifiedCount, 1);

        final breakingBad = result.series.firstWhere(
          (s) => s.title == 'Breaking Bad',
        );
        expect(breakingBad.seasons.map((s) => s.seasonNumber), [0, 1, 2]);
        final season1 = breakingBad.season(1)!;
        expect(season1.episodeCount, 3);
        expect(season1.duplicateEpisodeNumbers, {1});
        expect(season1.episodes.map((e) => e.episodeNumber), [1, 1, 2]);
      },
    );

    test('does not merge similarly named but distinct series', () {
      final result = service.organize([
        _video('The.Office.US.S01E01.mkv'),
        _video('The.Office.UK.S01E01.mkv'),
      ], {});
      expect(result.seriesCount, 2);
    });

    test('keeps unknown season episodes in a separate season', () {
      final unknown = _video('Show.E05.mkv', relativePath: 'TV Shows/Show/');
      final result = service.organize(
        [_video('Show.S01E01.mkv'), unknown],
        {
          unknown.id: VideoOrganizationOverride(
            videoId: unknown.id,
            type: VideoClassificationType.seriesEpisode,
            seriesTitle: 'Show',
            episodeNumber: 5,
          ),
        },
      );
      final show = result.series.single;
      expect(show.seasons.first.seasonNumber, 1);
      expect(show.seasons.last.seasonNumber, isNull);
    });

    test('resolution variants of one episode are preserved', () {
      final result = service.organize([
        _video('Show.S01E01.1080p.mkv'),
        _video('Show.S01E01.720p.mkv'),
      ], {});
      expect(result.series.single.season(1)!.episodeCount, 2);
    });

    test('movies are keyed by video, never duplicated', () {
      final result = service.organize([
        _video('Inception.2010.mp4', folder: 'Movies', relativePath: 'Movies/'),
      ], {});
      expect(result.movies.single.video.id, contains('Inception'));
    });
  });

  group('Manual overrides and provider', () {
    test('movie override wins over automatic classification', () async {
      final (storage, provider) = await _provider();
      final video = _video('clip.mp4');
      await provider.setOverride(
        VideoOrganizationOverride(
          videoId: video.id,
          type: VideoClassificationType.movie,
          title: 'فيلمي',
          releaseYear: 2021,
        ),
      );
      await provider.syncVideos([video]);
      expect(
        provider.result.movies.single.classification.displayTitle,
        'فيلمي',
      );
      expect(provider.result.movies.single.classification.releaseYear, 2021);
    });

    test('series override groups episodes and edits the series name', () async {
      final (_, provider) = await _provider();
      final video = _video('random.mp4');
      await provider.setOverride(
        VideoOrganizationOverride(
          videoId: video.id,
          type: VideoClassificationType.seriesEpisode,
          seriesTitle: 'مسلسلي',
          seasonNumber: 2,
          episodeNumber: 5,
        ),
      );
      await provider.syncVideos([video]);
      final series = provider.result.series.single;
      expect(series.title, 'مسلسلي');
      expect(series.season(2)!.episodes.single.episodeNumber, 5);

      await provider.setOverride(
        VideoOrganizationOverride(
          videoId: video.id,
          type: VideoClassificationType.seriesEpisode,
          seriesTitle: 'اسم جديد',
          seasonNumber: 2,
          episodeNumber: 5,
        ),
      );
      await provider.syncVideos([video]);
      expect(provider.result.series.single.title, 'اسم جديد');
    });

    test('moving to unclassified and resetting to automatic', () async {
      final (_, provider) = await _provider();
      final video = _video('Breaking.Bad.S01E01.mkv');
      await provider.syncVideos([video]);
      expect(provider.result.seriesCount, 1);

      await provider.setOverride(
        VideoOrganizationOverride(
          videoId: video.id,
          type: VideoClassificationType.unclassified,
        ),
      );
      await provider.syncVideos([video]);
      expect(provider.result.seriesCount, 0);
      expect(provider.result.unclassifiedCount, 1);

      await provider.clearOverride(video.id);
      await provider.syncVideos([video]);
      expect(provider.result.seriesCount, 1);
    });

    test('overrides persist across provider restarts', () async {
      final (storage, provider) = await _provider();
      final video = _video('clip.mp4');
      await provider.setOverride(
        VideoOrganizationOverride(
          videoId: video.id,
          type: VideoClassificationType.movie,
          title: 'محفوظ',
        ),
      );

      final restored = VideoOrganizationProvider(
        storage,
        runner: (videos, overrides) async =>
            const VideoOrganizationService().organize(videos, overrides),
      );
      addTearDown(restored.dispose);
      expect(restored.overrideFor(video.id)?.title, 'محفوظ');
    });

    test('stale overrides are pruned only when explicitly allowed', () async {
      final (storage, provider) = await _provider();
      await provider.setOverride(
        const VideoOrganizationOverride(
          videoId: 'gone',
          type: VideoClassificationType.movie,
        ),
      );
      await provider.syncVideos([_video('clip.mp4')]);
      expect(provider.overrideFor('gone'), isNotNull);

      await provider.syncVideos([
        _video('clip.mp4'),
      ], pruneStaleOverrides: true);
      expect(provider.overrideFor('gone'), isNull);
      final restored = VideoOrganizationProvider(storage);
      addTearDown(restored.dispose);
      expect(restored.overrideFor('gone'), isNull);
    });

    test('corrupted persisted JSON is ignored safely', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.init();
      await storage.setVideoOrganizationJson('{not valid json');
      final provider = VideoOrganizationProvider(storage);
      addTearDown(provider.dispose);
      expect(provider.overrides, isEmpty);
    });

    test('organization is cached until videos or overrides change', () async {
      var calls = 0;
      final (_, provider) = await _provider(
        runner: (videos, overrides) async {
          calls++;
          return const VideoOrganizationService().organize(videos, overrides);
        },
      );
      final videos = [_video('Breaking.Bad.S01E01.mkv')];
      await provider.syncVideos(videos);
      await provider.syncVideos(videos);
      expect(calls, 1);

      await provider.setOverride(
        VideoOrganizationOverride(
          videoId: videos.single.id,
          type: VideoClassificationType.unclassified,
        ),
      );
      await provider.syncVideos(videos);
      expect(calls, 2);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';

import 'package:voxa/features/video/models/video_track_info.dart';

void main() {
  group('VideoAudioTrackInfo.displayLabel', () {
    test('prefers a real title over the language', () {
      const track = VideoAudioTrackInfo(
        id: '1',
        title: 'Arabic',
        language: 'ar',
      );
      expect(track.displayLabel, 'Arabic');
    });

    test('falls back to the language when the title is empty', () {
      const track = VideoAudioTrackInfo(id: '1', title: '  ', language: ' ar ');
      expect(track.displayLabel, 'ar');
    });

    test('ignores placeholder title/language values', () {
      const track = VideoAudioTrackInfo(id: '1', title: 'auto', language: 'no');
      expect(track.displayLabel, 'مسار صوتي');
    });

    test('maps the special ids', () {
      expect(const VideoAudioTrackInfo(id: 'no').displayLabel, 'بدون صوت');
      expect(const VideoAudioTrackInfo(id: 'auto').displayLabel, 'تلقائي');
      expect(const VideoAudioTrackInfo(id: '5').displayLabel, 'مسار صوتي');
    });

    test('labels external audio when no title/language is known', () {
      const track = VideoAudioTrackInfo(id: 'ext', isExternal: true);
      expect(track.displayLabel, 'صوت خارجي');
    });
  });

  group('VideoAudioTrackInfo.detailLabel', () {
    test('joins trimmed language, codec, and channels', () {
      const track = VideoAudioTrackInfo(
        id: '1',
        language: ' ar ',
        codec: ' aac ',
        channels: 2,
      );
      expect(track.detailLabel, 'ar • aac • 2 قناة');
    });

    test('omits blank and non-positive values', () {
      const track = VideoAudioTrackInfo(
        id: '1',
        language: '  ',
        codec: '',
        channels: 0,
      );
      expect(track.detailLabel, '');
      expect(const VideoAudioTrackInfo(id: '1', channels: -2).detailLabel, '');
      expect(
        const VideoAudioTrackInfo(id: '1', language: 'en').detailLabel,
        'en',
      );
    });
  });

  group('VideoSubtitleTrackInfo', () {
    test('isOff is true only for the "no" id', () {
      expect(const VideoSubtitleTrackInfo(id: 'no').isOff, isTrue);
      expect(const VideoSubtitleTrackInfo(id: 'auto').isOff, isFalse);
      expect(const VideoSubtitleTrackInfo(id: '3').isOff, isFalse);
    });

    test('displayLabel prefers title, then language', () {
      expect(
        const VideoSubtitleTrackInfo(
          id: '3',
          title: 'English',
          language: 'en',
        ).displayLabel,
        'English',
      );
      expect(
        const VideoSubtitleTrackInfo(id: '3', language: ' en ').displayLabel,
        'en',
      );
    });

    test('displayLabel handles external, off, auto, and default labels', () {
      expect(
        const VideoSubtitleTrackInfo(id: 'ext', isExternal: true).displayLabel,
        'ترجمة خارجية',
      );
      expect(
        const VideoSubtitleTrackInfo(id: 'no').displayLabel,
        'إيقاف الترجمة',
      );
      expect(const VideoSubtitleTrackInfo(id: 'auto').displayLabel, 'تلقائي');
      expect(const VideoSubtitleTrackInfo(id: '4').displayLabel, 'ترجمة مدمجة');
      // Placeholder titles are skipped in favour of the generic labels.
      expect(
        const VideoSubtitleTrackInfo(id: 'no', title: 'no').displayLabel,
        'إيقاف الترجمة',
      );
      expect(
        const VideoSubtitleTrackInfo(
          id: 'auto',
          title: 'auto',
          language: 'auto',
        ).displayLabel,
        'تلقائي',
      );
    });
  });
}

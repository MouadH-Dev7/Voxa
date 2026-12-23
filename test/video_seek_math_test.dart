import 'package:flutter_test/flutter_test.dart';

import 'package:voxa/features/video/services/video_seek_math.dart';

void main() {
  group('calculateSeekSpan', () {
    test('returns 5 seconds for videos shorter than 15 seconds', () {
      expect(calculateSeekSpan(const Duration(seconds: 10)), 5.0);
      expect(calculateSeekSpan(const Duration(seconds: 0)), 5.0);
    });

    test('uses 15% of duration for longer videos', () {
      expect(calculateSeekSpan(const Duration(minutes: 3)), 27.0);
      expect(calculateSeekSpan(const Duration(minutes: 10)), 90.0);
      expect(calculateSeekSpan(const Duration(minutes: 30)), 270.0);
    });

    test('clamps the span to the 300 second maximum', () {
      expect(calculateSeekSpan(const Duration(hours: 1)), 300.0);
      expect(calculateSeekSpan(const Duration(hours: 2)), 300.0);
    });

    test('clamps the span to the 20 second minimum for medium videos', () {
      expect(calculateSeekSpan(const Duration(minutes: 2)), 20.0);
    });
  });

  group('calculateSeekTarget', () {
    test('scales displacement by the span and screen width', () {
      final duration = const Duration(minutes: 10);
      final start = Duration.zero;
      final screenWidth = 1000.0;
      final dx = 250.0; // 25% of the width
      final target = calculateSeekTarget(
        startPosition: start,
        duration: duration,
        dx: dx,
        screenWidth: screenWidth,
      );
      expect(target, const Duration(milliseconds: 22500));
    });

    test('full-width displacement moves by the full span', () {
      final duration = const Duration(minutes: 10);
      final target = calculateSeekTarget(
        startPosition: Duration.zero,
        duration: duration,
        dx: 1000.0,
        screenWidth: 1000.0,
      );
      expect(target, const Duration(seconds: 90));
    });

    test('negative displacement clamps to zero', () {
      final duration = const Duration(minutes: 10);
      final target = calculateSeekTarget(
        startPosition: Duration.zero,
        duration: duration,
        dx: -500.0,
        screenWidth: 1000.0,
      );
      expect(target, Duration.zero);
    });

    test('target is clamped to the duration at the right edge', () {
      final duration = const Duration(seconds: 60);
      final start = const Duration(seconds: 50);
      final target = calculateSeekTarget(
        startPosition: start,
        duration: duration,
        dx: 1000.0,
        screenWidth: 1000.0,
      );
      expect(target, duration);
    });

    test('start position is preserved for a zero displacement', () {
      final start = const Duration(seconds: 30);
      final target = calculateSeekTarget(
        startPosition: start,
        duration: const Duration(minutes: 10),
        dx: 0.0,
        screenWidth: 1000.0,
      );
      expect(target, start);
    });
  });
}

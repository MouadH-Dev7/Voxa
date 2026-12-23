import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:voxa/features/video/services/video_delete_service.dart';
import 'package:voxa/features/video/services/video_seek_state.dart';

void main() {
  group('SeekCoalescer', () {
    test(
      'runs one seek at a time and keeps only the latest pending target',
      () {
        final coalescer = SeekCoalescer();
        expect(
          coalescer.request(const Duration(seconds: 10)),
          const Duration(seconds: 10),
        );
        expect(coalescer.isBusy, isTrue);

        // Two requests while busy: the older pending target is dropped.
        expect(coalescer.request(const Duration(seconds: 20)), isNull);
        expect(coalescer.request(const Duration(seconds: 30)), isNull);
        expect(coalescer.pending, const Duration(seconds: 30));

        expect(coalescer.complete(), const Duration(seconds: 30));
        expect(coalescer.inFlight, const Duration(seconds: 30));
        expect(coalescer.pending, isNull);

        expect(coalescer.complete(), isNull);
        expect(coalescer.isBusy, isFalse);

        coalescer.request(const Duration(seconds: 5));
        coalescer.reset();
        expect(coalescer.isBusy, isFalse);
      },
    );
  });

  group('OptimisticSeekPosition', () {
    final t0 = DateTime(2026, 1, 1, 12);

    test('shows the target until the engine confirms it', () {
      final optimistic = OptimisticSeekPosition();
      optimistic.begin(const Duration(minutes: 2), t0);
      expect(
        optimistic.resolve(const Duration(minutes: 1), t0),
        const Duration(minutes: 2),
      );
      expect(optimistic.isPending, isTrue);
      // A tick close enough to the target ends the optimistic window.
      expect(
        optimistic.resolve(
          const Duration(minutes: 2, milliseconds: 300),
          t0.add(const Duration(milliseconds: 200)),
        ),
        const Duration(minutes: 2, milliseconds: 300),
      );
      expect(optimistic.isPending, isFalse);
    });

    test('ignores stale ticks after a backward seek', () {
      final optimistic = OptimisticSeekPosition();
      optimistic.begin(const Duration(seconds: 30), t0);
      expect(
        optimistic.resolve(const Duration(minutes: 3), t0),
        const Duration(seconds: 30),
      );
    });

    test('gives up after the timeout', () {
      final optimistic = OptimisticSeekPosition();
      optimistic.begin(const Duration(minutes: 2), t0);
      expect(
        optimistic.resolve(
          const Duration(minutes: 1),
          t0.add(OptimisticSeekPosition.defaultTimeout),
        ),
        const Duration(minutes: 1),
      );
      expect(optimistic.isPending, isFalse);
    });

    test('clear drops the pending target', () {
      final optimistic = OptimisticSeekPosition();
      optimistic.begin(const Duration(minutes: 2), t0);
      optimistic.clear();
      expect(optimistic.isPending, isFalse);
      expect(
        optimistic.resolve(const Duration(minutes: 1), t0),
        const Duration(minutes: 1),
      );
    });
  });

  group('liveSeekDue', () {
    final now = DateTime(2026, 1, 1, 12);

    test('requires no in-flight seek, the throttle and a meaningful delta', () {
      expect(
        liveSeekDue(
          now: now,
          lastAt: now.subtract(const Duration(milliseconds: 200)),
          lastTarget: const Duration(seconds: 10),
          target: const Duration(seconds: 12),
          seekInFlight: false,
        ),
        isTrue,
      );
      expect(
        liveSeekDue(
          now: now,
          lastAt: now,
          lastTarget: const Duration(seconds: 10),
          target: const Duration(seconds: 20),
          seekInFlight: false,
        ),
        isFalse,
      );
      expect(
        liveSeekDue(
          now: now,
          lastAt: now.subtract(const Duration(milliseconds: 200)),
          lastTarget: const Duration(seconds: 10),
          target: const Duration(seconds: 10, milliseconds: 300),
          seekInFlight: false,
        ),
        isFalse,
      );
      expect(
        liveSeekDue(
          now: now,
          lastAt: now.subtract(const Duration(milliseconds: 200)),
          lastTarget: const Duration(seconds: 10),
          target: const Duration(seconds: 20),
          seekInFlight: true,
        ),
        isFalse,
      );
    });
  });

  group('VideoDeleteService', () {
    test('outcome messages', () {
      expect(
        const VideoDeleteOutcome(status: VideoDeleteStatus.deleted).userMessage,
        'تم حذف الفيديو',
      );
      expect(
        const VideoDeleteOutcome(status: VideoDeleteStatus.cancelled)
            .userMessage,
        'تم إلغاء الحذف',
      );
      expect(
        const VideoDeleteOutcome(
          status: VideoDeleteStatus.failed,
          reason: 'SecurityException',
        ).userMessage,
        contains('SecurityException'),
      );
    });

    test('parses native delete results', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.example.melo/video_library');
      Map<String, Object?>? next = {
        'status': 'deleted',
        'deleted': 2,
        'failed': 0,
        'path': 'request',
      };
      List<String>? sentUris;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'deleteVideos');
            sentUris = ((call.arguments as Map)['uris'] as List).cast<String>();
            return next;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = MethodChannelVideoDeleteService();
      final deleted = await service.deleteVideos([
        'content://media/external/video/media/1',
        'content://media/external/video/media/2',
      ]);
      expect(deleted.status, VideoDeleteStatus.deleted);
      expect(deleted.deleted, 2);
      expect(deleted.path, 'request');
      expect(sentUris, hasLength(2));

      next = {'status': 'cancelled', 'path': 'request'};
      expect(
        (await service.deleteVideos(['content://media/external/video/media/1']))
            .status,
        VideoDeleteStatus.cancelled,
      );

      next = {'status': 'failed', 'reason': 'SecurityException'};
      final failed = await service.deleteVideos([
        'content://media/external/video/media/1',
      ]);
      expect(failed.status, VideoDeleteStatus.failed);
      expect(failed.userMessage, contains('SecurityException'));

      expect((await service.deleteVideos([])).status, VideoDeleteStatus.failed);
    });
  });
}

import 'dart:async';

import 'package:audio_session/audio_session.dart';

enum PlaybackInterruptionKind { pause, duck, unknown }

class PlaybackInterruption {
  final bool begin;
  final PlaybackInterruptionKind kind;

  const PlaybackInterruption(this.begin, this.kind);
}

/// Wraps the platform audio session so the player can react to headphone /
/// Bluetooth disconnects, audio focus changes and notification ducking.
abstract class PlaybackFocusService {
  Future<void> bind({
    required void Function() onBecomingNoisy,
    required void Function(PlaybackInterruption event) onInterruption,
  });

  Future<void> dispose();
}

/// Configures the session as a music app: requests audio focus and asks the
/// system to send duck events instead of pausing when another sound plays.
Future<void> configurePlaybackAudioSession() async {
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  } catch (_) {
    // Unsupported platform: playback still works without focus management.
  }
}

class SystemPlaybackFocusService implements PlaybackFocusService {
  StreamSubscription<void>? _noisySub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;

  @override
  Future<void> bind({
    required void Function() onBecomingNoisy,
    required void Function(PlaybackInterruption event) onInterruption,
  }) async {
    await _noisySub?.cancel();
    await _interruptionSub?.cancel();
    _noisySub = null;
    _interruptionSub = null;
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      _noisySub = session.becomingNoisyEventStream.listen(
        (_) => onBecomingNoisy(),
      );
      _interruptionSub = session.interruptionEventStream.listen((event) {
        onInterruption(
          PlaybackInterruption(event.begin, _mapInterruption(event.type)),
        );
      });
    } catch (_) {
      // Unsupported platform: playback continues without session events.
    }
  }

  static PlaybackInterruptionKind _mapInterruption(AudioInterruptionType type) {
    switch (type) {
      case AudioInterruptionType.pause:
        return PlaybackInterruptionKind.pause;
      case AudioInterruptionType.duck:
        return PlaybackInterruptionKind.duck;
      case AudioInterruptionType.unknown:
        return PlaybackInterruptionKind.unknown;
    }
  }

  @override
  Future<void> dispose() async {
    await _noisySub?.cancel();
    await _interruptionSub?.cancel();
    _noisySub = null;
    _interruptionSub = null;
  }
}

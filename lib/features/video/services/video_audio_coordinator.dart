/// Isolated coordination boundary between the music engine and video engine.
///
/// Video must never pause by clearing the queue or destroying the audio
/// session. Implementations only pause the existing just_audio player, keeping
/// the current track, queue, index, and position intact.
abstract class VideoAudioCoordinator {
  bool get isMusicPlaying;
  Future<void> pauseMusic();
  int get pauseCallCount;
}

/// Default implementation backed by Voxa's existing VoxaAudioHandler.
class DefaultVideoAudioCoordinator implements VideoAudioCoordinator {
  final bool Function() playing;
  final Future<void> Function() pause;
  int _pauseCallCount = 0;

  DefaultVideoAudioCoordinator({required this.playing, required this.pause});

  @override
  bool get isMusicPlaying => playing();

  @override
  Future<void> pauseMusic() async {
    _pauseCallCount++;
    await pause();
  }

  @override
  int get pauseCallCount => _pauseCallCount;
}

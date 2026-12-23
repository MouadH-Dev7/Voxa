import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// One selectable audio track exposed by an engine.
class VideoAudioTrackInfo {
  final String id;
  final String label;

  const VideoAudioTrackInfo({required this.id, required this.label});
}

/// Minimal engine surface the player UI talks to, so the underlying player
/// (`video_player`, or another engine) can be swapped without rewriting
/// the UI.
abstract class VideoPlayerEngine extends ChangeNotifier {
  Future<void> initialize(String uri, {Duration start = Duration.zero});

  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> setVolume(double volume);
  Future<void> setLooping(bool looping);

  /// The video surface widget for this engine.
  Widget buildVideo();

  bool get isInitialized;
  bool get isPlaying;
  bool get isBuffering;
  bool get isCompleted;
  Duration get position;
  Duration get duration;
  List<Duration> get bufferedEnds;
  String? get error;
  Size get videoSize;

  bool get supportsAudioTracks => false;
  List<VideoAudioTrackInfo> get audioTracks => const [];
  String? get selectedAudioTrackId => null;
  Future<void> selectAudioTrack(String id) async {}
}

/// Production engine backed by `video_player` (ExoPlayer/Media3 on Android).
class VideoPlayerEngineImpl extends VideoPlayerEngine {
  VideoPlayerController? _controller;
  String? _error;
  bool _disposed = false;

  VideoPlayerController? get controller => _controller;

  @override
  Future<void> initialize(String uri, {Duration start = Duration.zero}) async {
    if (_disposed) return;
    final previous = _controller;
    if (previous != null) {
      previous.removeListener(_onValue);
      unawaited(previous.dispose());
      _controller = null;
    }
    _error = null;
    final parsed = Uri.tryParse(uri);
    final controller = parsed != null && parsed.scheme == 'content'
        ? VideoPlayerController.contentUri(parsed)
        : VideoPlayerController.file(File(uri));
    _controller = controller;
    controller.addListener(_onValue);
    try {
      await controller.initialize();
      if (start > Duration.zero) await controller.seekTo(start);
    } catch (error) {
      _error = error.toString();
    }
    if (_disposed || !identical(_controller, controller)) {
      controller.removeListener(_onValue);
      return;
    }
    notifyListeners();
  }

  void _onValue() {
    if (!_disposed) notifyListeners();
  }

  @override
  Widget buildVideo() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return VideoPlayer(controller);
  }

  @override
  Future<void> play() async => _controller?.play();

  @override
  Future<void> pause() async => _controller?.pause();

  @override
  Future<void> seekTo(Duration position) async {
    final controller = _controller;
    if (controller == null) return;
    final duration = controller.value.duration;
    final clamped = position < Duration.zero
        ? Duration.zero
        : (duration > Duration.zero && position > duration
              ? duration
              : position);
    await controller.seekTo(clamped);
  }

  @override
  Future<void> setSpeed(double speed) async =>
      _controller?.setPlaybackSpeed(speed);

  @override
  Future<void> setVolume(double volume) async =>
      _controller?.setVolume(volume.clamp(0.0, 1.0));

  @override
  Future<void> setLooping(bool looping) async =>
      _controller?.setLooping(looping);

  @override
  bool get isInitialized => _controller?.value.isInitialized ?? false;

  @override
  bool get isPlaying => _controller?.value.isPlaying ?? false;

  @override
  bool get isBuffering => _controller?.value.isBuffering ?? false;

  @override
  bool get isCompleted => _controller?.value.isCompleted ?? false;

  @override
  Duration get position => _controller?.value.position ?? Duration.zero;

  @override
  Duration get duration => _controller?.value.duration ?? Duration.zero;

  @override
  List<Duration> get bufferedEnds =>
      _controller?.value.buffered.map((range) => range.end).toList() ??
      const [];

  @override
  String? get error => _error;

  @override
  Size get videoSize {
    final value = _controller?.value;
    if (value == null || !value.isInitialized || value.size.isEmpty) {
      return Size.zero;
    }
    return value.size;
  }

  @override
  bool get supportsAudioTracks =>
      _controller?.isAudioTrackSupportAvailable() ?? false;

  @override
  List<VideoAudioTrackInfo> get audioTracks => const [];

  @override
  Future<void> selectAudioTrack(String id) async {
    await _controller?.selectAudioTrack(id);
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final controller = _controller;
    _controller = null;
    controller?.removeListener(_onValue);
    unawaited(controller?.dispose() ?? Future.value());
    super.dispose();
  }
}

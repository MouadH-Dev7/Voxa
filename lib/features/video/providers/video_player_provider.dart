import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/video_item.dart';
import '../models/video_playback_state.dart';
import '../models/video_player_settings.dart';
import '../models/video_track_info.dart';
import '../services/video_audio_coordinator.dart';
import '../services/video_engine.dart';
import '../services/video_source_resolver.dart';
import '../services/video_subtitle_service.dart';
import 'video_player_settings_provider.dart';

/// Owns one active video session and coordinates it with the music engine.
///
/// Music is only ever paused through [VideoAudioCoordinator]; the queue,
/// current track and position are never cleared. Closing the video leaves
/// music paused (no auto-resume), as required by Voxa's audio focus policy.
class VideoPlayerProvider extends ChangeNotifier {
  final VideoEngine Function() _engineFactory;
  final VideoSourceResolver _resolver;
  final VideoAudioCoordinator _audio;
  final VideoPlayerSettingsProvider? settingsProvider;
  final VideoSubtitleService? subtitleService;

  VideoEngine? _engine;
  StreamSubscription<VideoEngineSnapshot>? _subscription;
  VideoPlaybackState _state = const VideoPlaybackState();
  Future<void> _pendingTeardown = Future.value();
  Object? _token;
  bool _disposed = false;

  VideoPlayerProvider({
    VideoEngine Function()? engineFactory,
    VideoSourceResolver? resolver,
    VideoAudioCoordinator? audio,
    this.settingsProvider,
    this.subtitleService,
  }) : _engineFactory = engineFactory ?? _unconfiguredEngine,
       _resolver = resolver ?? const VideoSourceResolver(),
       _audio = audio ?? const _NoopAudioCoordinator();

  /// The in-app player no longer uses this provider's engine (it is backed by
  /// `video_player`); the provider only pauses music for video playback.
  static VideoEngine _unconfiguredEngine() =>
      throw StateError('Video playback engine is not configured.');

  VideoPlaybackState get state => _state;
  Object? get videoController => _engine?.videoController;
  bool get isActive => _state.hasVideo;
  VideoPlayerSettings get settings =>
      settingsProvider?.settings ?? const VideoPlayerSettings();
  List<double> get supportedSpeeds => videoPlaybackSpeeds;

  Future<void> open(
    VideoItem video, {
    Duration start = Duration.zero,
    bool preserveSettings = false,
  }) async {
    if (_disposed) return;
    final token = Object();
    _token = token;
    // A screen that is closing may still have a pending async teardown.
    await _pendingTeardown;
    if (_disposed || !identical(_token, token)) return;
    await _teardown();
    if (_disposed || !identical(_token, token)) return;

    try {
      // Pause music before any video audio can start and verify it actually
      // stopped, so the two engines never play at the same time.
      if (_audio.isMusicPlaying) {
        await _audio.pauseMusic();
        if (_audio.isMusicPlaying) {
          throw const VideoPlaybackFailure(
            'تعذر إيقاف الموسيقى مؤقتًا، لم يُفتح الفيديو.',
            debugMessage: 'Music still playing after video pause request',
          );
        }
      }
      if (!identical(_token, token)) return;

      final source = _resolver.resolve(video);
      final prefs = settings;
      _state = VideoPlaybackState(
        video: video,
        status: VideoPlayerStatus.initializing,
        position: start,
        duration: video.duration ?? Duration.zero,
        width: video.width,
        height: video.height,
        speed: preserveSettings ? _state.speed : prefs.speed,
        fitMode: preserveSettings ? _state.fitMode : prefs.fitMode,
        volume: _state.volume,
        isFullscreen: true,
      );
      _notify();

      final engine = _engineFactory();
      _engine = engine;
      _subscription = engine.snapshots.listen(
        (snapshot) {
          if (identical(_engine, engine)) _onSnapshot(snapshot);
        },
        onError: (Object error) {
          if (identical(_engine, engine)) _onEngineError(error);
        },
      );
      await engine.open(source.uri, start: start);
      if (!identical(_token, token)) return;
      // Speeds/volume are snapshotted optimistically in the UI; push the
      // persisted values into the real engine once it is ready.
      if (_state.speed != 1.0) await engine.setRate(_state.speed);
      await engine.setVolume(_state.volume);
    } catch (error) {
      if (_disposed || !identical(_token, token)) return;
      final failure = error is VideoPlaybackFailure
          ? error
          : VideoPlaybackFailure('تعذر فتح الفيديو.', debugMessage: '$error');
      await _teardown();
      _state = _state.copyWith(
        status: VideoPlayerStatus.error,
        failure: failure,
      );
      _notify();
    }
  }

  void _onSnapshot(VideoEngineSnapshot snapshot) {
    if (_disposed) return;
    final message = snapshot.error?.trim() ?? '';
    if (message.isNotEmpty) {
      _state = _state.copyWith(
        status: VideoPlayerStatus.error,
        failure: VideoPlaybackFailure(
          _friendlyError(message),
          debugMessage: message,
        ),
      );
      _notify();
      return;
    }

    final status = !snapshot.ready
        ? VideoPlayerStatus.opening
        : snapshot.completed
        ? VideoPlayerStatus.completed
        : snapshot.buffering
        ? VideoPlayerStatus.buffering
        : snapshot.playing
        ? VideoPlayerStatus.playing
        : VideoPlayerStatus.paused;

    _state = _state.copyWith(
      status: status,
      position: snapshot.position,
      duration: snapshot.duration > Duration.zero
          ? snapshot.duration
          : _state.duration,
      buffered: snapshot.buffered,
      width: snapshot.width ?? _state.width,
      height: snapshot.height ?? _state.height,
      failure: null,
      audioTracks: snapshot.audioTracks,
      subtitleTracks: snapshot.subtitleTracks,
      selectedAudioTrackId:
          snapshot.selectedAudioTrackId ?? _state.selectedAudioTrackId,
      selectedSubtitleTrackId:
          snapshot.selectedSubtitleTrackId ?? _state.selectedSubtitleTrackId,
    );
    _notify();
  }

  void _onEngineError(Object error) {
    if (_disposed) return;
    _state = _state.copyWith(
      status: VideoPlayerStatus.error,
      failure: VideoPlaybackFailure(
        'حدث خطأ أثناء تشغيل الفيديو.',
        debugMessage: '$error',
      ),
    );
    _notify();
  }

  Future<void> play() async {
    if (_engine == null) return;
    await _guard(() => _engine!.play());
  }

  Future<void> pause() async {
    if (_engine == null) return;
    await _guard(() => _engine!.pause());
  }

  Future<void> togglePlay() => _state.isPlaying ? pause() : play();

  Future<void> seekTo(Duration position) async {
    if (_engine == null) return;
    var target = position < Duration.zero ? Duration.zero : position;
    final duration = _state.duration;
    if (duration > Duration.zero && target > duration) target = duration;
    _state = _state.copyWith(position: target);
    _notify();
    await _guard(() => _engine!.seek(target));
  }

  Future<void> seekBy(Duration delta) => seekTo(_state.position + delta);

  Future<void> skipBack10() =>
      seekTo(_state.position - const Duration(seconds: 10));

  Future<void> skipForward10() =>
      seekTo(_state.position + const Duration(seconds: 10));

  /// Player-local brightness overlay (0.05..1.25). Values above 1.0 add a
  /// light boost overlay. The OS backlight is never changed, so leaving the
  /// player automatically restores the original look.
  void adjustBrightness(double delta) {
    final next = (_state.brightness + delta).clamp(0.05, 1.25).toDouble();
    if (next == _state.brightness) return;
    _state = _state.copyWith(brightness: next);
    _notify();
  }

  void setBrightness(double value) =>
      adjustBrightness(value - _state.brightness);

  /// Media-player volume only (0..100). Never touches ringtone/alarm streams.
  Future<void> setVolume(double value) async {
    final next = value.clamp(0.0, 100.0).toDouble();
    _state = _state.copyWith(volume: next);
    _notify();
    if (_engine == null) return;
    await _guard(() => _engine!.setVolume(next));
  }

  Future<void> adjustVolume(double delta) =>
      setVolume(_state.volume + delta * 100);

  Future<void> setSpeed(double speed) async {
    final rate = VideoPlayerSettings.nearestSpeed(speed.clamp(0.25, 3.0));
    final previous = _state.speed;
    _state = _state.copyWith(speed: rate);
    _notify();
    unawaited(_persistSettings(speed: rate));
    if (_engine == null) return;
    try {
      await _engine!.setRate(rate);
    } catch (error) {
      _state = _state.copyWith(speed: previous);
      _notify();
      _onEngineError(error);
    }
  }

  /// Temporarily applies [speed] without persisting it.
  ///
  /// Used by the long-press 2x gesture, which must restore the user's saved
  /// speed on release.
  Future<void> setSpeedTemporary(double speed) async {
    _state = _state.copyWith(speed: speed);
    _notify();
    if (_engine == null) return;
    try {
      await _engine!.setRate(speed);
    } catch (_) {
      // Ignore temporary speed errors; the user's saved speed is restored
      // on release.
    }
  }

  /// Restores the persisted speed after a temporary speed change.
  Future<void> restoreSpeed(double previous) async {
    await setSpeed(previous);
  }

  Future<void> cycleSpeed() async {
    final current = VideoPlayerSettings.nearestSpeed(_state.speed);
    final index = videoPlaybackSpeeds.indexOf(current);
    final next = videoPlaybackSpeeds[(index + 1) % videoPlaybackSpeeds.length];
    await setSpeed(next);
  }

  void setFitMode(VideoFitMode mode) {
    if (_state.fitMode == mode) return;
    _state = _state.copyWith(fitMode: mode);
    _notify();
    unawaited(_persistSettings(fitMode: mode));
  }

  void cycleFitMode() {
    final values = VideoFitMode.values;
    setFitMode(values[(values.indexOf(_state.fitMode) + 1) % values.length]);
  }

  void setFullscreen(bool enabled) {
    if (_state.isFullscreen == enabled) return;
    _state = _state.copyWith(isFullscreen: enabled);
    _notify();
  }

  void toggleFullscreen() => setFullscreen(!_state.isFullscreen);

  void setOrientationLocked(bool locked) {
    if (_state.isOrientationLocked == locked) return;
    _state = _state.copyWith(isOrientationLocked: locked);
    _notify();
  }

  void toggleOrientationLock() =>
      setOrientationLocked(!_state.isOrientationLocked);

  Future<void> selectAudioTrack(String id) async {
    if (_engine == null) return;
    final previous = _state.selectedAudioTrackId;
    _state = _state.copyWith(selectedAudioTrackId: id);
    _notify();
    try {
      await _engine!.selectAudioTrack(id);
    } catch (error) {
      _state = _state.copyWith(selectedAudioTrackId: previous);
      _notify();
      _notice(_friendlyError('$error'));
    }
  }

  Future<void> selectSubtitleTrack(String id) async {
    if (_engine == null) return;
    final previous = _state.selectedSubtitleTrackId;
    _state = _state.copyWith(selectedSubtitleTrackId: id);
    _notify();
    try {
      await _engine!.selectSubtitleTrack(id);
    } catch (error) {
      _state = _state.copyWith(selectedSubtitleTrackId: previous);
      _notify();
      _notice(_friendlyError('$error'));
    }
  }

  Future<void> disableSubtitles() => selectSubtitleTrack('no');

  /// Imports an external subtitle through SAF and selects it immediately.
  Future<void> importExternalSubtitle() async {
    final service = subtitleService;
    final engine = _engine;
    if (service == null || engine == null) {
      _notice('التشغيل غير جاهز لاستيراد الترجمة.');
      return;
    }
    try {
      final document = await service.importDocument();
      if (document == null) return;
      final id = await engine.addExternalSubtitle(
        document.text,
        title: document.name,
      );
      if (id.isEmpty) {
        _notice('المحرك لا يدعم استيراد الترجمة الخارجية.');
        return;
      }
      _state = _state.copyWith(
        subtitleTracks: [
          ..._state.subtitleTracks.where((t) => t.id != id),
          VideoSubtitleTrackInfo(
            id: id,
            title: document.name,
            isExternal: true,
          ),
        ],
        selectedSubtitleTrackId: id,
        notice: 'تم تحميل الترجمة.',
      );
      _notify();
    } on VideoSubtitleException catch (error) {
      _notice(error.userMessage);
    } catch (error) {
      _notice('تعذر تحميل الترجمة.');
    }
  }

  void _notice(String message) {
    _state = _state.copyWith(notice: message);
    _notify();
  }

  void clearNotice() {
    if (_state.notice == null) return;
    _state = _state.copyWith(notice: null);
    _notify();
  }

  Future<void> updateSettings({
    bool? gesturesEnabled,
    bool? brightnessGestureEnabled,
    bool? volumeGestureEnabled,
    bool? seekGestureEnabled,
    double? gestureSensitivity,
    int? controlsHideTimeoutMs,
  }) async {
    await _persistSettings(
      gesturesEnabled: gesturesEnabled,
      brightnessGestureEnabled: brightnessGestureEnabled,
      volumeGestureEnabled: volumeGestureEnabled,
      seekGestureEnabled: seekGestureEnabled,
      gestureSensitivity: gestureSensitivity,
      controlsHideTimeoutMs: controlsHideTimeoutMs,
    );
  }

  Future<void> _persistSettings({
    bool? gesturesEnabled,
    bool? brightnessGestureEnabled,
    bool? volumeGestureEnabled,
    bool? seekGestureEnabled,
    double? gestureSensitivity,
    int? controlsHideTimeoutMs,
    double? speed,
    VideoFitMode? fitMode,
  }) async {
    final provider = settingsProvider;
    if (provider == null) return;
    await provider.update(
      provider.settings.copyWith(
        gesturesEnabled: gesturesEnabled,
        brightnessGestureEnabled: brightnessGestureEnabled,
        volumeGestureEnabled: volumeGestureEnabled,
        seekGestureEnabled: seekGestureEnabled,
        gestureSensitivity: gestureSensitivity,
        controlsHideTimeoutMs: controlsHideTimeoutMs,
        speed: speed,
        fitMode: fitMode,
      ),
    );
  }

  Future<void> retry() async {
    final video = _state.video;
    if (video == null) return;
    final start = _state.position;
    await open(video, start: start, preserveSettings: true);
  }

  Future<void> close() async {
    if (_disposed) return;
    _token = Object();
    final task = _closeTask();
    _pendingTeardown = task;
    await task;
  }

  /// Pauses music for another video surface (e.g. the native video_player
  /// screen) without opening this provider's engine. Never resumes it.
  Future<void> pauseMusicForVideo() async {
    if (_disposed) return;
    if (_audio.isMusicPlaying) {
      await _audio.pauseMusic();
    }
  }

  Future<void> _closeTask() async {
    await _teardown();
    _state = const VideoPlaybackState();
    _notify();
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      _onEngineError(error);
    }
  }

  Future<void> _teardown() async {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) await subscription.cancel();
    final engine = _engine;
    _engine = null;
    if (engine == null) return;
    try {
      await engine.stop();
    } catch (_) {
      // Stop failures must not block disposal.
    }
    try {
      await engine.dispose();
    } catch (_) {
      // Disposal failures must not block closing the player.
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static String _friendlyError(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('permission') || lower.contains('denied')) {
      return 'لا يوجد إذن لقراءة هذا الفيديو.';
    }
    if (lower.contains('not found') || lower.contains('no such')) {
      return 'لم يعد هذا الفيديو موجودًا على الجهاز.';
    }
    if (lower.contains('subtitle') || lower.contains('ترجمة')) {
      return 'تعذر تحميل الترجمة.';
    }
    return 'تعذر تشغيل هذا الفيديو.';
  }

  @override
  void dispose() {
    _disposed = true;
    _token = Object();
    _pendingTeardown = _teardown();
    unawaited(_pendingTeardown);
    super.dispose();
  }
}

class _NoopAudioCoordinator implements VideoAudioCoordinator {
  const _NoopAudioCoordinator();

  @override
  bool get isMusicPlaying => false;

  @override
  Future<void> pauseMusic() async {}

  @override
  int get pauseCallCount => 0;
}

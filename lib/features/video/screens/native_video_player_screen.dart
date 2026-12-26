import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../providers/import_provider.dart';
import '../models/video_item.dart';
import '../providers/video_library_provider.dart';
import '../providers/video_organization_provider.dart';
import '../providers/video_player_provider.dart';
import '../services/video_controls_bridge.dart';
import '../services/video_delete_service.dart';
import '../services/video_external_opener.dart';
import '../services/video_gesture_math.dart';
import '../services/video_group_playback.dart';
import '../services/video_player_engine.dart';
import '../services/video_player_preferences.dart';
import '../services/video_seek_state.dart';

enum _AspectMode { fit, fill, crop, widescreen, classic, original }

extension on _AspectMode {
  String get label => switch (this) {
    _AspectMode.fit => 'ملاءمة',
    _AspectMode.fill => 'تعبئة',
    _AspectMode.crop => 'قص',
    _AspectMode.widescreen => '16:9',
    _AspectMode.classic => '4:3',
    _AspectMode.original => 'الأصلية',
  };
}

_AspectMode _aspectFromKey(String? key) {
  for (final mode in _AspectMode.values) {
    if (mode.name == key) return mode;
  }
  return _AspectMode.fit;
}

/// VLC-style in-app video player backed by `video_player`.
///
/// Gestures: horizontal drag seeks anywhere on the surface, vertical drag on
/// the left controls brightness and on the right volume (swappable), two
/// fingers zoom the fit, double tap seeks/plays, long press is temporary 2x.
/// The MediaStore `content://` URI is passed unchanged. Music is paused through
/// the existing audio handler and never resumed automatically.
class NativeVideoPlayerScreen extends StatefulWidget {
  final VideoItem video;
  final Duration start;

  /// Optional ordered episode list when opened from a group screen.
  final List<VideoItem>? playlist;
  final int initialIndex;

  /// Injectable for tests; production uses the defaults.
  final VideoPlayerEngine Function()? engineFactory;
  final VideoControls? controls;
  final VideoDeleteService? deleteService;

  const NativeVideoPlayerScreen({
    super.key,
    required this.video,
    this.start = Duration.zero,
    this.playlist,
    this.initialIndex = 0,
    this.engineFactory,
    this.controls,
    this.deleteService,
  });

  @override
  State<NativeVideoPlayerScreen> createState() =>
      _NativeVideoPlayerScreenState();
}

class _NativeVideoPlayerScreenState extends State<NativeVideoPlayerScreen>
    with WidgetsBindingObserver {
  static const List<double> _speedPresets = [
    0.25,
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    2.0,
    3.0,
  ];

  late VideoPlayerEngine _engine;
  late final VideoControls _controls;
  VideoPlayerPreferences _prefs = const VideoPlayerPreferences();
  StreamSubscription<double>? _volumeSub;

  bool _disposed = false;
  bool _controlsVisible = true;
  bool _locked = false;
  bool _fill = false;
  bool _muted = false;
  bool _showRemaining = false;
  bool _ended = false;
  bool _wasCompleted = false;
  bool _resumeHintShown = false;
  _AspectMode _aspect = _AspectMode.fit;

  double _speed = 1.0;
  double? _speedChip;
  double _speedBeforeLongPress = 1.0;
  double _brightness = 0.5;
  double _volume = 0.5;

  Duration? _seekPreview;
  Duration _seekDelta = Duration.zero;
  final SeekCoalescer _seeks = SeekCoalescer();
  final OptimisticSeekPosition _optimistic = OptimisticSeekPosition();
  Duration _displayPosition = Duration.zero;
  DateTime _lastLiveSeekAt = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _lastLiveSeekTarget = Duration.zero;
  Timer? _seekTimeoutTimer;
  late final VideoDeleteService _deleteService;
  bool _deleting = false;
  bool _engineDisposed = false;
  GestureSide? _levelSide;
  double? _levelValue;
  DoubleTapZone? _doubleTapZone;
  Duration _doubleTapAccumulated = Duration.zero;

  DragMode _dragMode = DragMode.none;
  Offset _dragTotal = Offset.zero;
  Duration _dragBasePosition = Duration.zero;
  double _dragBaseLevel = 0.5;
  GestureSide _dragSide = GestureSide.brightness;

  bool _barDragging = false;
  Duration? _barPreview;
  Duration? _barSeekRequested;
  bool _hideSeekBuffering = false;
  bool _seekBufferingSeen = false;
  Timer? _seekBufferingTimer;

  DateTime? _sleepDeadline;
  bool _sleepAtEnd = false;

  Timer? _hideTimer;
  Timer? _overlayTimer;
  Timer? _doubleTapTimer;
  Timer? _sleepTimer;
  Timer? _positionSaveTimer;
  Timer? _nextCountdownTimer;
  late List<VideoItem> _playlist;
  late int _currentIndex;
  NextEpisodeCountdown _nextCountdown = const NextEpisodeCountdown();

  VideoItem get _currentVideo => _playlist[_currentIndex];
  bool get _hasPlaylist => _playlist.length > 1;
  int? get _nextIndex => VideoGroupPlayback.nextIndex(_playlist, _currentIndex);
  int? get _prevIndex =>
      VideoGroupPlayback.previousIndex(_playlist, _currentIndex);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final rawList = widget.playlist;
    if (rawList != null && rawList.isNotEmpty) {
      _playlist = rawList;
      _currentIndex = widget.initialIndex.clamp(0, _playlist.length - 1);
    } else {
      _playlist = [widget.video];
      _currentIndex = 0;
    }
    _engine = widget.engineFactory?.call() ?? VideoPlayerEngineImpl();
    _controls = widget.controls ?? MethodChannelVideoControls();
    _deleteService = widget.deleteService ?? MethodChannelVideoDeleteService();
    _engine.addListener(_onEngine);
    unawaited(_pauseMusic());
    unawaited(_bootstrap());
  }

  Future<void> _pauseMusic() async {
    try {
      await context.read<VideoPlayerProvider>().pauseMusicForVideo();
    } catch (_) {
      // Video playback must not depend on the music engine.
    }
  }

  Future<void> _bootstrap() async {
    _prefs = await VideoPlayerPreferences.load();
    if (!mounted) return;
    final brightness = await _controls.getBrightness();
    final volume = await _controls.getVolume();
    if (!mounted) return;
    setState(() {
      _aspect = _aspectFromKey(_prefs.defaultAspect);
      _brightness = brightness.clamp(0.01, 1.0);
      _volume = volume.clamp(0.0, 1.0);
    });
    _volumeSub = _controls.volumeChanges.listen((value) {
      if (mounted) setState(() => _volume = value);
    });
    await _controls.setImmersive(true);
    await _controls.setKeepScreenOn(_prefs.keepScreenOn);

    var start = widget.start;
    if (start <= Duration.zero && _prefs.rememberPosition) {
      start = await VideoResumeStore.load(_currentVideo.uri) ?? Duration.zero;
    }
    await _engine.initialize(_currentVideo.uri, start: start);
    if (!mounted) return;
    await _engine.setSpeed(_speed);
    await _engine.play();
    if (!mounted || _disposed) return;
    _maybeShowResumeHint(start);
    _scheduleHide();
    _positionSaveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_prefs.rememberPosition && !_ended) {
        unawaited(VideoResumeStore.save(_currentVideo.uri, _displayPosition));
      }
    });
  }

  void _maybeShowResumeHint(Duration start) {
    if (_resumeHintShown || start <= const Duration(seconds: 5)) return;
    _resumeHintShown = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        duration: Duration(seconds: 2),
        persist: false,
        content: Text('استئناف من ${formatVideoTime(start)}'),
        action: SnackBarAction(
          label: tr(context, 'من البداية'),
          onPressed: () {
            unawaited(_engine.seekTo(Duration.zero));
          },
        ),
      ),
    );
  }

  void _onEngine() {
    if (_disposed || _engineDisposed) return;
    // Optimistic position: keep showing the seek target until the engine
    // confirms it (or the timeout passes), so nothing jumps back.
    final effective = _optimistic.resolve(_engine.position, DateTime.now());
    if (effective != _displayPosition) _displayPosition = effective;
    if (!_optimistic.isPending && _seekPreview != null) {
      _seekTimeoutTimer?.cancel();
      _seekPreview = null;
      _seekDelta = Duration.zero;
    }
    _onSeekBufferingChanged();
    final completed = _engine.isCompleted;
    if (completed != _wasCompleted) {
      _wasCompleted = completed;
      if (completed) {
        _ended = true;
        unawaited(VideoResumeStore.clear(_currentVideo.uri));
        try {
          unawaited(
            context.read<VideoOrganizationProvider>().markWatched(
              _currentVideo.uri,
            ),
          );
        } catch (_) {}
        if (_sleepAtEnd) {
          unawaited(_engine.pause());
        } else {
          _maybeStartNextCountdown();
        }
        setState(() {});
      } else if (_ended) {
        _cancelNextCountdown();
        setState(() => _ended = false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      // Never leave the window brightness override behind.
      unawaited(_controls.resetBrightness());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _overlayTimer?.cancel();
    _doubleTapTimer?.cancel();
    _sleepTimer?.cancel();
    _positionSaveTimer?.cancel();
    _nextCountdownTimer?.cancel();
    _seekTimeoutTimer?.cancel();
    _seekBufferingTimer?.cancel();
    unawaited(_volumeSub?.cancel() ?? Future.value());
    if (_prefs.rememberPosition && !_ended) {
      unawaited(VideoResumeStore.save(_currentVideo.uri, _displayPosition));
    }
    _engine.removeListener(_onEngine);
    unawaited(_controls.resetBrightness());
    unawaited(_controls.setKeepScreenOn(false));
    unawaited(_controls.setImmersive(false));
    SystemChrome.setPreferredOrientations(DeviceOrientation.values)
        .catchError((_) {});
    _releaseEngine();
    super.dispose();
  }

  void _releaseEngine() {
    if (_engineDisposed) return;
    _engineDisposed = true;
    _engine.removeListener(_onEngine);
    _engine.dispose();
  }

  Future<void> _reopenAt(Duration position, {required bool play}) async {
    _clearSeekBufferingGuard();
    _engine = widget.engineFactory?.call() ?? VideoPlayerEngineImpl();
    _engineDisposed = false;
    _engine.addListener(_onEngine);
    _seeks.reset();
    _optimistic.clear();
    _displayPosition = position;
    await _engine.initialize(_currentVideo.uri, start: position);
    if (!mounted) return;
    await _engine.setSpeed(_speed);
    if (play) await _engine.play();
    if (mounted) setState(() {});
  }

  void _maybeStartNextCountdown() {
    _nextCountdownTimer?.cancel();
    final state = NextEpisodeCountdown.maybeStart(
      autoPlayEnabled: _prefs.autoPlayNextEpisode,
      hasNextEpisode: _nextIndex != null,
      sleepAtEnd: _sleepAtEnd,
    );
    _nextCountdown = state;
    if (!state.active) return;
    _nextCountdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _disposed) {
        timer.cancel();
        return;
      }
      final step = _nextCountdown.tick();
      _nextCountdown = step.state;
      if (step.shouldAdvance) {
        timer.cancel();
        final next = _nextIndex;
        if (next != null) unawaited(_switchToEpisode(next));
      } else {
        setState(() {});
      }
    });
  }

  void _cancelNextCountdown() {
    _nextCountdownTimer?.cancel();
    if (_nextCountdown.active) {
      _nextCountdown = _nextCountdown.cancel();
    }
  }

  Future<void> _switchToEpisode(int index) async {
    if (index < 0 || index >= _playlist.length || _disposed) return;
    _cancelNextCountdown();
    if (_prefs.rememberPosition && !_ended) {
      unawaited(VideoResumeStore.save(_currentVideo.uri, _displayPosition));
    }
    _releaseEngine();
    setState(() {
      _currentIndex = index;
      _ended = false;
      _wasCompleted = false;
      _resumeHintShown = false;
      _seekPreview = null;
      _seekDelta = Duration.zero;
      _displayPosition = Duration.zero;
    });
    final start = _prefs.rememberPosition
        ? (await VideoResumeStore.load(_currentVideo.uri) ?? Duration.zero)
        : Duration.zero;
    if (!mounted || _disposed) return;
    await _reopenAt(start, play: true);
    _scheduleHide();
  }

  Future<void> _confirmAndDelete() async {
    final confirmed = await showDeleteVideoDialog(context, widget.video);
    if (confirmed != true || !mounted) return;
    final imports = context.read<ImportProvider>();
    final videoLibrary = context.read<VideoLibraryProvider>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final resumeAt = _displayPosition;
    final wasPlaying = _engine.isPlaying;
    await _engine.pause();
    if (!mounted) return;
    setState(() => _deleting = true);
    // Release the controller before deleting: an open handle can make the
    // MediaStore delete fail.
    _releaseEngine();
    final outcome = await _deleteService.deleteVideos([widget.video.uri]);
    if (!mounted) return;
    if (outcome.isDeleted) {
      await VideoResumeStore.clear(widget.video.uri);
      try {
        imports.markLocationDeleted(widget.video.uri);
      } catch (_) {}
      try {
        await videoLibrary.invalidateDeletedVideo(widget.video.id);
      } catch (_) {}
      if (!mounted) return;
      navigator.pop();
      messenger?.showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          content: Text('تم حذف الفيديو'),
        ),
      );
      return;
    }
    setState(() => _deleting = false);
    await _reopenAt(resumeAt, play: wasPlaying);
    if (!mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        duration: Duration(seconds: 2),
        persist: false,
        content: Text(outcome.userMessage),
      ),
    );
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_controlsVisible) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && !_barDragging) setState(() => _controlsVisible = false);
    });
  }

  void _toggleControls() {
    if (_locked) return;
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  void _showOverlayBriefly() {
    _overlayTimer?.cancel();
    _overlayTimer = Timer(GestureConstants.overlayHideDelay, () {
      if (!mounted) return;
      setState(() {
        _seekPreview = null;
        _levelSide = null;
        _levelValue = null;
        _speedChip = null;
        _doubleTapZone = null;
      });
    });
  }

  Future<void> _togglePlay() async {
    if (_ended) {
      await _engine.seekTo(Duration.zero);
      await _engine.play();
      setState(() => _ended = false);
    } else if (_engine.isPlaying) {
      await _engine.pause();
    } else {
      await _engine.play();
    }
    _scheduleHide();
  }

  Future<void> _seekBy(Duration delta) async {
    final duration = _engine.duration;
    final target = _displayPosition + delta;
    final clamped = Duration(
      milliseconds: target.inMilliseconds.clamp(
        0,
        duration.inMilliseconds > 0
            ? duration.inMilliseconds
            : target.inMilliseconds,
      ),
    );
    _requestSeek(clamped);
  }

  bool get _isSeekInteractionActive =>
      _barDragging || _dragMode == DragMode.seek;

  /// ExoPlayer reports a buffering state for every seek. Keeping the spinner
  /// hidden during the seek's own buffering cycle lets the frame jump straight
  /// to the target instead of flashing a loading indicator.
  void _armSeekBufferingGuard() {
    _hideSeekBuffering = true;
    _seekBufferingSeen = _engine.isBuffering;
    _scheduleSeekGuardRelease(
      _seekBufferingSeen
          ? const Duration(seconds: 3)
          : const Duration(milliseconds: 400),
    );
  }

  void _scheduleSeekGuardRelease(Duration delay) {
    _seekBufferingTimer?.cancel();
    _seekBufferingTimer = Timer(delay, () {
      _seekBufferingTimer = null;
      if (!mounted || !_hideSeekBuffering) return;
      if (!_seekBufferingSeen && _isSeekInteractionActive) {
        _scheduleSeekGuardRelease(const Duration(milliseconds: 400));
        return;
      }
      _clearSeekBufferingGuard();
    });
  }

  void _clearSeekBufferingGuard() {
    _seekBufferingTimer?.cancel();
    _seekBufferingTimer = null;
    if (!_hideSeekBuffering && !_seekBufferingSeen) return;
    _hideSeekBuffering = false;
    _seekBufferingSeen = false;
    if (mounted) setState(() {});
  }

  void _onSeekBufferingChanged() {
    if (!_hideSeekBuffering) return;
    if (_engine.isBuffering) {
      if (!_seekBufferingSeen) {
        _seekBufferingSeen = true;
        _scheduleSeekGuardRelease(const Duration(seconds: 3));
      }
      return;
    }
    if (_seekBufferingSeen && !_isSeekInteractionActive) {
      _clearSeekBufferingGuard();
    }
  }

  /// Single-pending-seek: the latest target always wins and the optimistic
  /// position hides the engine's stale ticks until it confirms the seek.
  void _requestSeek(Duration target) {
    _optimistic.begin(target, DateTime.now());
    _displayPosition = target;
    _armSeekBufferingGuard();
    if (mounted) setState(() {});
    _seekTimeoutTimer?.cancel();
    _seekTimeoutTimer = Timer(
      OptimisticSeekPosition.defaultTimeout + const Duration(milliseconds: 100),
      () {
        _optimistic.clear();
        if (mounted && _seekPreview != null) {
          setState(() {
            _seekPreview = null;
            _seekDelta = Duration.zero;
          });
        }
      },
    );
    final immediate = _seeks.request(target);
    if (immediate != null) unawaited(_runSeek(immediate));
  }

  Future<void> _runSeek(Duration target) async {
    if (_engineDisposed) return;
    try {
      await _engine.seekTo(target);
    } finally {
      final next = _seeks.complete();
      if (next != null) unawaited(_runSeek(next));
    }
  }

  // --- Gestures -----------------------------------------------------------

  void _onTap(Offset position, Size size) {
    if (_locked) {
      _showOverlayBriefly();
      return;
    }
    _toggleControls();
  }

  void _onDoubleTap(Offset position, Size size) {
    if (_locked) return;
    final zone = doubleTapZone(position.dx, size.width);
    if (zone == DoubleTapZone.center) {
      unawaited(_togglePlay());
      setState(() => _doubleTapZone = zone);
      _showOverlayBriefly();
      return;
    }
    if (!_prefs.doubleTapSeek) return;
    final direction = doubleTapDirection(zone);
    _doubleTapTimer?.cancel();
    _doubleTapTimer = Timer(GestureConstants.doubleTapWindow, () {
      _doubleTapAccumulated = Duration.zero;
    });
    _doubleTapAccumulated += _prefs.seekStep * direction;
    final base = _displayPosition;
    final target = applyDoubleTapSeek(
      current: base,
      accumulated: _doubleTapAccumulated,
      duration: _engine.duration,
      enabled: true,
    );
    _requestSeek(target);
    setState(() {
      _doubleTapZone = zone;
      _seekDelta = target - base;
      _seekPreview = target;
    });
    _showOverlayBriefly();
  }

  void _onLongPressStart() {
    if (_locked || !_prefs.longPress2x) return;
    _speedBeforeLongPress = _speed;
    setState(() => _speedChip = GestureConstants.longPressSpeed);
    unawaited(_engine.setSpeed(GestureConstants.longPressSpeed));
  }

  void _onLongPressEnd() {
    if (_speedChip == null) return;
    setState(() => _speedChip = null);
    unawaited(_engine.setSpeed(_speedBeforeLongPress));
  }

  void _onScaleStart(ScaleStartDetails details, Size size) {
    if (_locked) {
      _dragMode = DragMode.none;
      return;
    }
    if (inDeadZone(
      details.localFocalPoint,
      size,
      padding: MediaQuery.paddingOf(context),
      immersive: true,
    )) {
      _dragMode = DragMode.none;
      return;
    }
    _dragTotal = Offset.zero;
    _dragBasePosition = _displayPosition;
    _dragSide = sideForX(
      details.localFocalPoint.dx,
      size.width,
      swapped: _prefs.swapSides,
    );
    _dragBaseLevel = _dragSide == GestureSide.brightness
        ? _brightness
        : _volume;
    _dragMode = details.pointerCount >= 2 ? DragMode.pinch : DragMode.none;
  }

  void _onScaleUpdate(ScaleUpdateDetails details, Size size) {
    if (_locked) return;
    if (_dragMode == DragMode.pinch || details.pointerCount >= 2) {
      _dragMode = DragMode.pinch;
      final fill = details.scale > 1.08
          ? true
          : (details.scale < 0.92 ? false : _fill);
      if (fill != _fill) setState(() => _fill = fill);
      return;
    }
    _dragTotal += details.focalPointDelta;
    if (_dragMode == DragMode.none) {
      _dragMode = classifyDrag(_dragTotal, pointerCount: 1);
      if (_dragMode == DragMode.none) return;
    }
    if (_dragMode == DragMode.seek) {
      final target = seekTarget(
        base: _dragBasePosition,
        dx: _dragTotal.dx,
        width: size.width,
        duration: _engine.duration,
        sensitivity: GestureConstants.sensitivityFactor(_prefs.sensitivity),
      );
      setState(() {
        _seekPreview = target;
        _seekDelta = target - _dragBasePosition;
      });
      // Throttled live seek so the frame at the target is already decoded
      // when the finger lifts. Only one seek is ever in flight.
      final now = DateTime.now();
      if (liveSeekDue(
        now: now,
        lastAt: _lastLiveSeekAt,
        lastTarget: _lastLiveSeekTarget,
        target: target,
        seekInFlight: _seeks.isBusy,
      )) {
        _lastLiveSeekAt = now;
        _lastLiveSeekTarget = target;
        _requestSeek(target);
      }
    } else if (_dragMode == DragMode.vertical) {
      final level = levelFromDrag(
        startLevel: _dragBaseLevel,
        dy: _dragTotal.dy,
        height: size.height,
        sensitivity: GestureConstants.sensitivityFactor(_prefs.sensitivity),
      );
      setState(() {
        _levelSide = _dragSide;
        _levelValue = level;
      });
      if (_dragSide == GestureSide.brightness) {
        _brightness = level;
        unawaited(_controls.setBrightness(level));
      } else {
        _volume = level;
        unawaited(_controls.setVolume(level));
      }
    }
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_dragMode == DragMode.seek && _seekPreview != null) {
      // Final seek; the overlay stays until the engine confirms the position.
      _requestSeek(_seekPreview!);
    } else {
      _showOverlayBriefly();
    }
    _dragMode = DragMode.none;
    _onSeekBufferingChanged();
  }

  // --- Seek bar -----------------------------------------------------------

  void _onBarUpdate(
    double dxFraction,
    Duration duration, {
    bool seekLive = false,
  }) {
    final ms = (duration.inMilliseconds * dxFraction.clamp(0.0, 1.0)).round();
    final target = Duration(milliseconds: ms);
    setState(() => _barPreview = target);
    if (seekLive && target != _barSeekRequested) {
      _barSeekRequested = target;
      _requestSeek(target);
    }
  }

  void _finishBarSeek() {
    _barDragging = false;
    final target = _barPreview;
    if (target != null && target != _barSeekRequested) {
      _requestSeek(target);
    }
    _barSeekRequested = null;
    setState(() => _barPreview = null);
    _onSeekBufferingChanged();
    _scheduleHide();
  }

  void _cancelBarPreview() {
    if (_barDragging) return;
    if (_barPreview == null) return;
    _barSeekRequested = null;
    setState(() => _barPreview = null);
    _scheduleHide();
  }

  // --- UI -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_deleting) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: CircularProgressIndicator(color: context.colors.primary),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: ListenableBuilder(
        listenable: _engine,
        builder: (context, _) {
          final error = _engine.error;
          if (error != null) return _buildError();
          if (!_engine.isInitialized) {
            return Center(
              child: CircularProgressIndicator(color: context.colors.primary),
            );
          }
          return LayoutBuilder(
            builder: (context, constraints) =>
                _buildPlayer(Size(constraints.maxWidth, constraints.maxHeight)),
          );
        },
      ),
    );
  }

  Widget _buildError() {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: context.colors.error,
                size: 44,
              ),
              const SizedBox(height: 12),
              const Text(
                'تعذر تشغيل هذا الفيديو داخل Voxa.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 14),
              ),
              const SizedBox(height: 6),
              const Text(
                'قد تكون الصيغة غير مدعومة على هذا الجهاز.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text('رجوع'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: () =>
                        unawaited(openVideoExternally(widget.video)),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('فتح بتطبيق آخر'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlayer(Size size) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _cachedVideoSurface(),
        _buildGestureLayer(size),
        if (_controlsVisible && !_locked) _buildTopBar(),
        if (_controlsVisible && !_locked) _buildCenterControls(),
        if (_controlsVisible && !_locked) _buildBottomControls(),
        if (_locked) _buildLockButton(),
        if (_levelSide != null && _levelValue != null) _buildLevelOverlay(),
        if (_seekPreview != null) _buildSeekOverlay(),
        if (_doubleTapZone != null) _buildDoubleTapFeedback(),
        if (_speedChip != null) _buildSpeedChip(),
        if (_engine.isBuffering && !_ended && !_hideSeekBuffering)
          _buildBufferingIndicator(),
        if (_ended) _buildEndedOverlay(),
      ],
    );
  }

  Widget? _surfaceCache;
  Object? _surfaceKey;

  /// The video surface never rebuilds on position ticks: it is rebuilt only
  /// when the aspect mode, zoom or video size changes.
  Widget _cachedVideoSurface() {
    final key = Object.hash(
      _aspect,
      _fill,
      _engine.isInitialized,
      _engine.videoSize,
    );
    if (_surfaceCache == null || _surfaceKey != key) {
      _surfaceKey = key;
      _surfaceCache = _buildVideoSurface();
    }
    return _surfaceCache!;
  }

  Widget _buildVideoSurface() {
    final videoSize = _engine.videoSize;
    final nativeRatio = videoSize.isEmpty ? 16 / 9 : videoSize.aspectRatio;
    final ratio = switch (_aspect) {
      _AspectMode.widescreen => 16 / 9,
      _AspectMode.classic => 4 / 3,
      _ => nativeRatio,
    };
    final fit = switch (_aspect) {
      _AspectMode.fill => BoxFit.fill,
      _AspectMode.crop => BoxFit.cover,
      _ => _fill ? BoxFit.cover : BoxFit.contain,
    };
    if (fit == BoxFit.contain) {
      return Center(
        child: AspectRatio(aspectRatio: ratio, child: _engine.buildVideo()),
      );
    }
    return SizedBox.expand(
      child: FittedBox(
        fit: fit,
        child: SizedBox(
          width: ratio * 1000,
          height: 1000,
          child: _engine.buildVideo(),
        ),
      ),
    );
  }

  Widget _buildGestureLayer(Size size) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => _onTap(details.localPosition, size),
      onDoubleTapDown: (details) =>
          _lastDoubleTapPosition = details.localPosition,
      onDoubleTap: () {
        final position = _lastDoubleTapPosition;
        if (position != null) _onDoubleTap(position, size);
      },
      onLongPressStart: (_) => _onLongPressStart(),
      onLongPressEnd: (_) => _onLongPressEnd(),
      onLongPressCancel: _onLongPressEnd,
      onScaleStart: (details) => _onScaleStart(details, size),
      onScaleUpdate: (details) => _onScaleUpdate(details, size),
      onScaleEnd: _onScaleEnd,
      child: const SizedBox.expand(),
    );
  }

  Offset? _lastDoubleTapPosition;

  Widget _buildTopBar() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + 6,
          left: 8,
          right: 8,
          bottom: 12,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xB3000000), Colors.transparent],
          ),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: tr(context, 'رجوع'),
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded),
              color: Colors.white,
            ),
            Expanded(
              child: AnimatedBuilder(
                animation: _engine,
                builder: (context, _) => Text(
                  _currentVideo.effectiveTitle,
                  autoDirection: true,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: tr(context, 'نسبة العرض'),
              onPressed: _cycleAspect,
              icon: const Icon(Icons.aspect_ratio_rounded),
              color: Colors.white,
            ),
            IconButton(
              tooltip: tr(context, 'السرعة'),
              onPressed: _cycleSpeed,
              icon: const Icon(Icons.speed_rounded),
              color: Colors.white,
            ),
            IconButton(
              tooltip: tr(context, 'المزيد'),
              onPressed: _showMoreSheet,
              icon: const Icon(Icons.more_vert_rounded),
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCenterControls() {
    final prevIdx = _prevIndex;
    final nextIdx = _nextIndex;
    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (_hasPlaylist) ...[
            IconButton(
              tooltip: tr(context, 'الحلقة السابقة'),
              onPressed: prevIdx == null
                  ? null
                  : () => unawaited(_switchToEpisode(prevIdx)),
              icon: const Icon(Icons.skip_previous_rounded),
              iconSize: 32,
              color: Colors.white,
              disabledColor: Colors.white38,
            ),
            const SizedBox(width: 8),
          ],
          IconButton(
            tooltip: tr(context, 'تقديم 10 ثوانٍ للخلف'),
            onPressed: () =>
                unawaited(_seekBy(Duration(seconds: -_prefs.seekStepSeconds))),
            icon: const Icon(Icons.replay_10_rounded),
            iconSize: 34,
            color: Colors.white,
          ),
          const SizedBox(width: 22),
          AnimatedBuilder(
            animation: _engine,
            builder: (context, _) => IconButton.filled(
              tooltip: tr(context, _engine.isPlaying ? 'إيقاف مؤقت' : 'تشغيل'),
              onPressed: () => unawaited(_togglePlay()),
              icon: Icon(
                _ended
                    ? Icons.replay_rounded
                    : (_engine.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded),
              ),
              iconSize: 40,
              style: IconButton.styleFrom(
                backgroundColor: context.colors.primaryContainer,
                foregroundColor: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 22),
          IconButton(
            tooltip: tr(context, 'تقديم 10 ثوانٍ'),
            onPressed: () =>
                unawaited(_seekBy(Duration(seconds: _prefs.seekStepSeconds))),
            icon: const Icon(Icons.forward_10_rounded),
            iconSize: 34,
            color: Colors.white,
          ),
          if (_hasPlaylist) ...[
            const SizedBox(width: 8),
            IconButton(
              tooltip: tr(context, 'الحلقة التالية'),
              onPressed: nextIdx == null
                  ? null
                  : () => unawaited(_switchToEpisode(nextIdx)),
              icon: const Icon(Icons.skip_next_rounded),
              iconSize: 32,
              color: Colors.white,
              disabledColor: Colors.white38,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomControls() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.only(
          left: 10,
          right: 10,
          bottom: MediaQuery.paddingOf(context).bottom + 8,
          top: 20,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Color(0xCC000000), Colors.transparent],
          ),
        ),
        child: AnimatedBuilder(
          animation: _engine,
          builder: (context, _) {
            final duration = _engine.duration;
            final position = _barPreview ?? _displayPosition;
            final remaining = duration - position;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _timeLabel(position),
                    Expanded(child: _buildSeekBar(duration)),
                    GestureDetector(
                      onTap: () =>
                          setState(() => _showRemaining = !_showRemaining),
                      child: _timeLabel(
                        _showRemaining ? remaining : duration,
                        prefix: _showRemaining ? '- ' : '',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      tooltip: tr(context, 'قفل الشاشة'),
                      onPressed: () => setState(() {
                        _locked = true;
                        _controlsVisible = false;
                      }),
                      icon: const Icon(Icons.lock_open_rounded),
                      color: Colors.white,
                    ),
                    IconButton(
                      tooltip: tr(context, 'تدوير'),
                      onPressed: _toggleOrientation,
                      icon: const Icon(Icons.screen_rotation_rounded),
                      color: Colors.white,
                    ),
                    IconButton(
                      tooltip: tr(
                        context,
                        _muted ? 'إلغاء الكتم' : 'كتم الصوت',
                      ),
                      onPressed: _toggleMute,
                      icon: Icon(
                        _muted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                      ),
                      color: Colors.white,
                    ),
                    if (_sleepDeadline != null || _sleepAtEnd)
                      ActionChip(
                        label: Text(
                          _sleepAtEnd
                              ? 'نوم: نهاية الفيديو'
                              : 'نوم: ${_sleepRemainingLabel()}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                          ),
                        ),
                        backgroundColor: context.colors.primaryContainer,
                        onPressed: _cancelSleepTimer,
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _timeLabel(Duration value, {String prefix = ''}) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        '$prefix${formatVideoTime(value)}',
        style: const TextStyle(color: Colors.white, fontSize: 12),
      ),
    );
  }

  Widget _buildSeekBar(Duration duration) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        double fraction(Duration value) {
          if (duration.inMilliseconds <= 0) return 0;
          return (value.inMilliseconds / duration.inMilliseconds).clamp(
            0.0,
            1.0,
          );
        }

        final played = fraction(_barPreview ?? _displayPosition);
        final bufferedEnds = _engine.bufferedEnds;
        final buffered = bufferedEnds.isEmpty
            ? played
            : fraction(bufferedEnds.reduce((a, b) => a > b ? a : b));
        return GestureDetector(
          key: const Key('video_seek_bar'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            _hideTimer?.cancel();
            final dx = details.localPosition.dx.clamp(0.0, width);
            _onBarUpdate(dx / width, duration, seekLive: true);
          },
          onTapUp: (_) => _finishBarSeek(),
          onTapCancel: _cancelBarPreview,
          onHorizontalDragStart: (details) {
            _barDragging = true;
            _hideTimer?.cancel();
            final dx = details.localPosition.dx.clamp(0.0, width);
            _onBarUpdate(dx / width, duration, seekLive: true);
          },
          onHorizontalDragUpdate: (details) {
            final dx = details.localPosition.dx.clamp(0.0, width);
            _onBarUpdate(dx / width, duration, seekLive: true);
          },
          onHorizontalDragEnd: (_) => _finishBarSeek(),
          onHorizontalDragCancel: _finishBarSeek,
          child: SizedBox(
            height: 44,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: buffered,
                  child: Container(height: 4, color: Colors.white54),
                ),
                FractionallySizedBox(
                  widthFactor: played,
                  child: Container(height: 4, color: context.colors.primary),
                ),
                Align(
                  alignment: Alignment(-1 + 2 * played, 0),
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: context.colors.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLockButton() {
    return Positioned(
      left: 12,
      top: MediaQuery.paddingOf(context).top + 12,
      child: GestureDetector(
        onDoubleTap: () => setState(() {
          _locked = false;
          _controlsVisible = true;
        }),
        onLongPress: () => setState(() {
          _locked = false;
          _controlsVisible = true;
        }),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_rounded, color: Colors.white, size: 18),
              SizedBox(width: 6),
              Text(
                'مقفل • انقر مطولاً للفتح',
                style: TextStyle(color: Colors.white, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLevelOverlay() {
    final side = _levelSide!;
    final value = _levelValue!;
    return Align(
      alignment: side == GestureSide.brightness
          ? Alignment.centerLeft
          : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 28),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
        width: 64,
        height: 220,
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Icon(
              side == GestureSide.brightness
                  ? Icons.brightness_6_rounded
                  : (_muted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded),
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(height: 10),
            Expanded(
              child: RotatedBox(
                quarterTurns: 3,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: LinearProgressIndicator(
                    value: value,
                    backgroundColor: Colors.white24,
                    color: context.colors.primary,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${(value * 100).round()}%',
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeekOverlay() {
    final total = _engine.duration;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.fast_forward_rounded,
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '${formatDelta(_seekDelta)}  |  '
                    '${formatVideoTime(_seekPreview!)} / '
                    '${formatVideoTime(total)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDoubleTapFeedback() {
    final zone = _doubleTapZone!;
    if (zone == DoubleTapZone.center) {
      return Center(
        child: Icon(
          _engine.isPlaying ? Icons.play_arrow_rounded : Icons.pause_rounded,
          color: Colors.white70,
          size: 72,
        ),
      );
    }
    final left = zone == DoubleTapZone.left;
    return Align(
      alignment: left ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.all(14),
        decoration: const BoxDecoration(
          color: Colors.black54,
          shape: BoxShape.circle,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              left ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded,
              color: Colors.white,
              size: 26,
            ),
            Text(
              left ? '10' : '10',
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpeedChip() {
    return Align(
      alignment: const Alignment(0, -0.35),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.fast_forward_rounded,
              color: Colors.white,
              size: 16,
            ),
            const SizedBox(width: 6),
            Text(
              '${_speedChip}x ►►',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBufferingIndicator() {
    return Center(
      child: SizedBox(
        width: 42,
        height: 42,
        child: CircularProgressIndicator(
          strokeWidth: 3,
          color: context.colors.primary,
        ),
      ),
    );
  }

  Widget _buildEndedOverlay() {
    final nextIdx = _nextIndex;
    final showCountdown = _nextCountdown.active && nextIdx != null;
    return Container(
      color: const Color(0xB3000000),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.play_circle_fill_rounded,
              color: Colors.white,
              size: 52,
            ),
            const SizedBox(height: 10),
            Text(
              showCountdown
                  ? 'الحلقة التالية خلال ${_nextCountdown.secondsRemaining} ث'
                  : 'انتهى الفيديو',
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
            if (showCountdown) ...[
              const SizedBox(height: 6),
              Text(
                _playlist[nextIdx].effectiveTitle,
                autoDirection: true,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (showCountdown)
                  OutlinedButton(
                    onPressed: () => setState(_cancelNextCountdown),
                    child: const Text('إلغاء'),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text('رجوع'),
                  ),
                FilledButton.icon(
                  onPressed: () {
                    _cancelNextCountdown();
                    unawaited(_togglePlay());
                  },
                  icon: const Icon(Icons.replay_rounded, size: 18),
                  label: const Text('إعادة التشغيل'),
                ),
                if (nextIdx != null)
                  FilledButton.tonalIcon(
                    onPressed: () => unawaited(_switchToEpisode(nextIdx)),
                    icon: const Icon(Icons.skip_next_rounded, size: 18),
                    label: const Text('تشغيل الآن'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --- Actions ------------------------------------------------------------

  void _cycleAspect() {
    final next =
        _AspectMode.values[(_AspectMode.values.indexOf(_aspect) + 1) %
            _AspectMode.values.length];
    setState(() => _aspect = next);
  }

  void _cycleSpeed() {
    final index = _speedPresets.indexOf(_speed);
    final next = _speedPresets[(index + 1) % _speedPresets.length];
    unawaited(_setSpeed(next));
  }

  Future<void> _setSpeed(double speed) async {
    _speed = speed;
    await _engine.setSpeed(speed);
    if (mounted) setState(() {});
  }

  void _toggleOrientation() {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    if (landscape) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp])
          .catchError((_) {});
    } else {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]).catchError((_) {});
    }
    unawaited(_controls.setImmersive(true));
  }

  void _toggleMute() {
    final next = !_muted;
    setState(() => _muted = next);
    unawaited(_engine.setVolume(next ? 0 : 1));
  }

  void _cancelSleepTimer() {
    _sleepTimer?.cancel();
    setState(() {
      _sleepDeadline = null;
      _sleepAtEnd = false;
    });
  }

  void _startSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    if (duration == null) {
      setState(() {
        _sleepDeadline = null;
        _sleepAtEnd = true;
      });
      return;
    }
    final deadline = DateTime.now().add(duration);
    setState(() {
      _sleepDeadline = deadline;
      _sleepAtEnd = false;
    });
    _sleepTimer = Timer(duration, () {
      if (!mounted) return;
      unawaited(_engine.pause());
      setState(() => _sleepDeadline = null);
    });
  }

  String _sleepRemainingLabel() {
    final deadline = _sleepDeadline;
    if (deadline == null) return '';
    final remaining = deadline.difference(DateTime.now());
    if (remaining.isNegative) return '00:00';
    final minutes = remaining.inMinutes.toString().padLeft(2, '0');
    final seconds = remaining.inSeconds
        .remainder(60)
        .toString()
        .padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _showMoreSheet() {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surfaceContainerHigh,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          Widget section(String title, List<Widget> children) => Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: children),
              ],
            ),
          );

          Future<void> updatePrefs(VideoPlayerPreferences next) async {
            _prefs = next;
            await next.save();
            if (mounted) setState(() {});
            setSheet(() {});
          }

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'خيارات المشغل',
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontSize: 17,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 14),
                    section('سرعة التشغيل', [
                      for (final speed in _speedPresets)
                        ChoiceChip(
                          label: Text('${speed}x'),
                          selected: _speed == speed,
                          onSelected: (_) {
                            unawaited(_setSpeed(speed));
                            setSheet(() {});
                          },
                        ),
                    ]),
                    section('نسبة العرض', [
                      for (final mode in _AspectMode.values)
                        ChoiceChip(
                          label: Text(mode.label),
                          selected: _aspect == mode,
                          onSelected: (_) {
                            setState(() => _aspect = mode);
                            setSheet(() {});
                          },
                        ),
                    ]),
                    section('مؤقت النوم', [
                      for (final minutes in const [15, 30, 45, 60])
                        ChoiceChip(
                          label: Text('$minutes د'),
                          selected: false,
                          onSelected: (_) =>
                              _startSleepTimer(Duration(minutes: minutes)),
                        ),
                      ChoiceChip(
                        label: const Text('نهاية الفيديو'),
                        selected: _sleepAtEnd,
                        onSelected: (_) => _startSleepTimer(null),
                      ),
                      if (_sleepDeadline != null || _sleepAtEnd)
                        ActionChip(
                          label: const Text('إلغاء'),
                          onPressed: _cancelSleepTimer,
                        ),
                    ]),
                    section('الإعدادات', [
                      FilterChip(
                        label: const Text('تبديل جهتي السطوع/الصوت'),
                        selected: _prefs.swapSides,
                        onSelected: (value) => unawaited(
                          updatePrefs(_prefs.copyWith(swapSides: value)),
                        ),
                      ),
                      FilterChip(
                        label: const Text('تذكّر موضع التشغيل'),
                        selected: _prefs.rememberPosition,
                        onSelected: (value) => unawaited(
                          updatePrefs(_prefs.copyWith(rememberPosition: value)),
                        ),
                      ),
                      FilterChip(
                        label: const Text('إبقاء الشاشة مضاءة'),
                        selected: _prefs.keepScreenOn,
                        onSelected: (value) => unawaited(
                          updatePrefs(_prefs.copyWith(keepScreenOn: value)),
                        ),
                      ),
                      FilterChip(
                        label: const Text('نقر مزدوج للتنقل'),
                        selected: _prefs.doubleTapSeek,
                        onSelected: (value) => unawaited(
                          updatePrefs(_prefs.copyWith(doubleTapSeek: value)),
                        ),
                      ),
                      FilterChip(
                        label: const Text('ضغط مطول 2x'),
                        selected: _prefs.longPress2x,
                        onSelected: (value) => unawaited(
                          updatePrefs(_prefs.copyWith(longPress2x: value)),
                        ),
                      ),
                      if (_hasPlaylist)
                        FilterChip(
                          label: const Text('تشغيل الحلقة التالية تلقائيًا'),
                          selected: _prefs.autoPlayNextEpisode,
                          onSelected: (value) => unawaited(
                            updatePrefs(
                              _prefs.copyWith(autoPlayNextEpisode: value),
                            ),
                          ),
                        ),
                      PopupMenuButton<int>(
                        tooltip: tr(context, 'خطوة التنقل'),
                        onSelected: (value) => unawaited(
                          updatePrefs(_prefs.copyWith(seekStepSeconds: value)),
                        ),
                        itemBuilder: (_) => [
                          for (final step in VideoPlayerPreferences.seekSteps)
                            PopupMenuItem(
                              value: step,
                              child: Text('$step ثوانٍ'),
                            ),
                        ],
                        child: Chip(
                          label: Text('خطوة: ${_prefs.seekStepSeconds} ث'),
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: tr(context, 'حساسية الإيماءات'),
                        onSelected: (value) => unawaited(
                          updatePrefs(_prefs.copyWith(sensitivity: value)),
                        ),
                        itemBuilder: (_) => [
                          for (final value
                              in VideoPlayerPreferences.sensitivities)
                            PopupMenuItem(
                              value: value,
                              child: Text(switch (value) {
                                'low' => 'حساسية منخفضة',
                                'high' => 'حساسية عالية',
                                _ => 'حساسية عادية',
                              }),
                            ),
                        ],
                        child: Chip(
                          label: Text(
                            'حساسية: ${switch (_prefs.sensitivity) {
                              'low' => 'منخفضة',
                              'high' => 'عالية',
                              _ => 'عادية',
                            }}',
                          ),
                        ),
                      ),
                      ActionChip(
                        label: const Text('استعادة الافتراضي'),
                        onPressed: () async {
                          await _prefs.reset();
                          final loaded = await VideoPlayerPreferences.load();
                          _prefs = loaded;
                          if (mounted) setState(() {});
                          setSheet(() {});
                        },
                      ),
                    ]),
                    section('أخرى', [
                      ActionChip(
                        avatar: Icon(
                          Icons.delete_forever_rounded,
                          size: 16,
                          color: context.colors.error,
                        ),
                        label: const Text('حذف نهائيًا'),
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(_confirmAndDelete());
                        },
                      ),
                      ActionChip(
                        label: const Text('فتح بتطبيق آخر'),
                        onPressed: () =>
                            unawaited(openVideoExternally(widget.video)),
                      ),
                      ActionChip(
                        label: const Text('معلومات الفيديو'),
                        onPressed: _showVideoInfo,
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      if (mounted) _scheduleHide();
    });
  }

  void _showVideoInfo() {
    final size = _engine.videoSize;
    final duration = _engine.duration;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('معلومات الفيديو'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.video.effectiveTitle, autoDirection: true),
            const SizedBox(height: 6),
            Text(
              'الدقة: ${size.isEmpty ? "غير معروفة" : "${size.width.toInt()}×${size.height.toInt()}"}',
            ),
            Text('المدة: ${formatVideoTime(duration)}'),
            Text('الحجم: ${widget.video.sizeBytes ?? 0} بايت'),
            Text('النوع: ${widget.video.mimeType ?? "غير معروف"}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }
}

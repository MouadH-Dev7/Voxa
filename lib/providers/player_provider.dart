import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/services/audio_handler.dart';
import '../core/services/audio_position_store.dart';
import '../core/services/audio_resume_store.dart';
import '../core/services/bookmark_store.dart';
import '../core/services/playback_focus_service.dart';
import '../core/services/playback_speed_store.dart';
import '../core/services/sleep_timer_store.dart';
import '../core/services/storage_service.dart';
import '../data/models/models.dart';
import 'library_provider.dart';
import 'playlists_provider.dart';

/// Formats a playback speed compactly: 1x, 0.75x, 1.25x, 2x.
String formatPlaybackSpeed(double speed) {
  if ((speed - speed.round()).abs() < 0.001) return '${speed.round()}x';
  final fixed = speed
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '${fixed}x';
}

class PlayerProvider extends ChangeNotifier with WidgetsBindingObserver {
  final VoxaAudioHandler handler;
  final StorageService storage;
  LibraryProvider? _library;
  PlaylistsProvider? _playlists;

  Track? current;
  List<Track> queue = [];
  bool playing = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  LoopMode loopMode = LoopMode.off;
  bool shuffle = false;
  ProcessingState processingState = ProcessingState.idle;

  // Sleep timer
  Timer? _sleepTimer;
  Duration? sleepRemaining;
  DateTime? _sleepEnd;
  bool sleepAtEndOfTrack = false;
  bool sleepFadeOut = true;
  String? _sleepEndTrackKey;
  int _sleepRevision = 0;
  bool _sleepExpiredBeforeRestore = false;
  bool _sleepUserSkipPending = false;
  double _sleepVolume = 1.0;
  static const Duration _sleepFadeWindow = Duration(seconds: 5);
  static const Duration _sleepTick = Duration(milliseconds: 250);

  // Listening experience: speed, A-B repeat, bookmarks and audio focus.
  static const double minSpeed = 0.5;
  static const double maxSpeed = 2.0;
  static const List<double> speedPresets = [
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
  ];
  double speed = 1.0;
  int _speedRevision = 0;
  Duration? abStart;
  Duration? abEnd;
  bool _abSeeking = false;
  bool get abRepeatActive => abStart != null && abEnd != null;
  List<Duration> bookmarks = const [];
  String? _bookmarksTrackKey;
  int _bookmarkToken = 0;
  final PlaybackFocusService _focusService;
  double _duckVolume = 1.0;
  double _appliedVolume = 1.0;
  static const double _duckLevel = 0.3;
  bool _resumeAfterInterruption = false;

  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _playerStateSub;
  StreamSubscription? _indexSub;
  StreamSubscription? _loopSub;
  StreamSubscription? _shuffleSub;
  StreamSubscription<Track?>? _trackSub;
  StreamSubscription<Object>? _errorSub;
  Object? lastPlaybackError;

  // Audio resume session (position + queue restored on next app launch).
  bool _restoringSession = false;
  bool _restoring = false;
  bool _restoreDone = false;
  bool _suppressPersist = false;
  Duration? _lastPersistedPosition;

  // Per-track resume positions (each file continues where the user left it).
  final Map<String, Duration> _livePositions = {};
  String? _preparedTrackKey;
  bool _resumingTrackPosition = false;
  int _trackToken = 0;
  bool _disposed = false;
  static const Duration _nearEndTolerance = Duration(seconds: 2);

  PlayerProvider(
    this.handler,
    this.storage, {
    PlaybackFocusService? focusService,
  }) : _focusService = focusService ?? SystemPlaybackFocusService() {
    WidgetsBinding.instance.addObserver(this);
    unawaited(AudioPositionStore.preload());
    handler.onSavePosition = (track, position) {
      _livePositions[_trackKey(track)] = position;
      _saveTrackPosition(track, position);
    };
    _bind();
    unawaited(_restoreSleepTimer());
    unawaited(_restorePlaybackSpeed());
    unawaited(_bindFocusEvents());
  }

  Future<void> _bindFocusEvents() async {
    await _focusService.bind(
      onBecomingNoisy: _handleBecomingNoisy,
      onInterruption: _handleInterruption,
    );
    if (_disposed) await _focusService.dispose();
  }

  void _handleBecomingNoisy() {
    if (_disposed) return;
    _resumeAfterInterruption = false;
    _setDuckVolume(1.0);
    unawaited(_pauseForFocusChange());
  }

  Future<void> _pauseForFocusChange() async {
    if (_disposed) return;
    try {
      await handler.pause();
    } catch (_) {
      // Pausing is best effort; the platform may already have paused audio.
    }
    if (_disposed) return;
    _persistSession(force: true);
    notifyListeners();
  }

  void _handleInterruption(PlaybackInterruption event) {
    if (_disposed) return;
    if (event.kind == PlaybackInterruptionKind.duck) {
      _setDuckVolume(event.begin ? _duckLevel : 1.0);
      return;
    }
    if (event.begin) {
      final wasPlaying = handler.player.playing || playing;
      _resumeAfterInterruption =
          wasPlaying && event.kind == PlaybackInterruptionKind.pause;
      _setDuckVolume(1.0);
      if (wasPlaying) unawaited(_pauseForFocusChange());
      return;
    }
    _setDuckVolume(1.0);
    final shouldResume = _resumeAfterInterruption;
    _resumeAfterInterruption = false;
    if (shouldResume && !_disposed && current != null) {
      unawaited(_resumeAfterInterruptionPlayback());
    }
  }

  Future<void> _resumeAfterInterruptionPlayback() async {
    if (_disposed) return;
    try {
      await handler.play();
    } catch (_) {
      // Resuming after an interruption is best effort.
    }
  }

  Future<void> _restorePlaybackSpeed() async {
    final revision = _speedRevision;
    final saved = await PlaybackSpeedStore.load();
    if (_disposed || revision != _speedRevision) return;
    final next = _clampSpeed(saved);
    if ((next - speed).abs() >= 0.001) {
      speed = next;
      notifyListeners();
    }
    await _applySpeed();
  }

  static double _clampSpeed(double value) {
    if (!value.isFinite) return 1.0;
    final rounded = (value * 20).round() / 20;
    return rounded.clamp(minSpeed, maxSpeed).toDouble();
  }

  Future<void> setSpeed(double value) async {
    final next = _clampSpeed(value);
    if ((next - speed).abs() < 0.001) return;
    _speedRevision++;
    speed = next;
    notifyListeners();
    unawaited(PlaybackSpeedStore.save(next));
    await _applySpeed();
  }

  Future<void> _applySpeed() async {
    try {
      await handler.player.setSpeed(speed);
    } catch (_) {
      // Speed is best effort on engines/platforms without support.
    }
  }

  void _reloadBookmarks(Track? track) {
    final key = track == null ? null : _trackKey(track);
    if (key == _bookmarksTrackKey) return;
    _bookmarksTrackKey = key;
    final token = ++_bookmarkToken;
    if (key == null) {
      bookmarks = const [];
      return;
    }
    unawaited(
      BookmarkStore.load(key).then((items) {
        if (_disposed || token != _bookmarkToken || _bookmarksTrackKey != key) {
          return;
        }
        bookmarks = List<Duration>.unmodifiable(items);
        notifyListeners();
      }),
    );
  }

  Future<bool> addBookmark() async {
    final track = current;
    if (track == null) return false;
    var pos = position;
    if (pos < Duration.zero) pos = Duration.zero;
    final total = duration > Duration.zero ? duration : track.duration;
    if (total > Duration.zero && pos > total) pos = total;
    if (bookmarks.any((b) => (b - pos).abs() <= const Duration(seconds: 1))) {
      return false;
    }
    final next = [...bookmarks, pos]..sort();
    final saved = List<Duration>.unmodifiable(next);
    bookmarks = saved;
    final key = _trackKey(track);
    notifyListeners();
    await BookmarkStore.save(key, saved);
    return true;
  }

  Future<void> removeBookmark(Duration position) async {
    final track = current;
    if (track == null) return;
    final next = bookmarks.where((b) => b != position).toList();
    if (next.length == bookmarks.length) return;
    final saved = List<Duration>.unmodifiable(next);
    bookmarks = saved;
    final key = _trackKey(track);
    notifyListeners();
    await BookmarkStore.save(key, saved);
  }

  Future<void> jumpToBookmark(Duration position) => seek(position);

  bool setAbStart() {
    if (current == null) return false;
    _abSeeking = false;
    abStart = position;
    if (abEnd != null && abEnd! <= abStart!) abEnd = null;
    notifyListeners();
    return true;
  }

  bool setAbEnd() {
    if (current == null) return false;
    final start = abStart;
    if (start == null) return false;
    final end = position;
    if (end <= start) return false;
    abEnd = end;
    _abSeeking = false;
    notifyListeners();
    return true;
  }

  void clearAbRepeat() {
    if (abStart == null && abEnd == null) return;
    abStart = null;
    abEnd = null;
    _abSeeking = false;
    notifyListeners();
  }

  void _maybeLoopAbRepeat(Duration p) {
    final end = abEnd;
    if (end == null || abStart == null || _abSeeking) return;
    if (p >= end) {
      _abSeeking = true;
      unawaited(_seekToAbStart());
    }
  }

  Future<void> _seekToAbStart() async {
    final start = abStart;
    if (start == null) {
      _abSeeking = false;
      return;
    }
    try {
      await handler.seek(start);
      if (_disposed) return;
      position = start;
      final t = current;
      if (t != null) _livePositions[_trackKey(t)] = start;
      _lastPersistedPosition = start;
      notifyListeners();
      _persistSession(force: true, positionOverride: start);
    } catch (_) {
      // A-B looping is best effort; normal playback continues on failure.
    } finally {
      _abSeeking = false;
    }
  }

  void bindLibrary(LibraryProvider lib) {
    if (identical(_library, lib)) {
      unawaited(_tryRestoreSession());
      return;
    }
    _library?.removeListener(_onLibraryChanged);
    _library = lib;
    lib.addListener(_onLibraryChanged);
    unawaited(_tryRestoreSession());
  }

  void _onLibraryChanged() {
    if (!_restoreDone) unawaited(_tryRestoreSession());
  }

  void bindPlaylists(PlaylistsProvider p) {
    _playlists = p;
  }

  static String _trackKey(Track t) =>
      AudioPositionStore.keyFor(id: t.id, uri: t.uri);

  static bool _sameTrack(Track? a, Track? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.id == b.id) return true;
    return a.uri.isNotEmpty && a.uri == b.uri;
  }

  static Duration _normalizeResumePosition(Track track, Duration position) {
    if (position <= Duration.zero) return Duration.zero;
    final total = track.duration;
    if (total > Duration.zero && position >= total - _nearEndTolerance) {
      return Duration.zero;
    }
    return position;
  }

  Future<Duration> _loadResumePosition(Track track) async {
    final key = _trackKey(track);
    final saved = await AudioPositionStore.load(key);
    if (saved == null || saved <= Duration.zero) return Duration.zero;
    final usable = _normalizeResumePosition(track, saved);
    if (usable == Duration.zero) {
      unawaited(AudioPositionStore.clear(key));
    }
    return usable;
  }

  void _saveTrackPosition(Track track, Duration position) {
    if (position <= Duration.zero) return;
    final key = _trackKey(track);
    final total = track.duration;
    if (total > Duration.zero && position >= total - _nearEndTolerance) {
      _livePositions.remove(key);
      unawaited(AudioPositionStore.clear(key));
      return;
    }
    unawaited(AudioPositionStore.save(key, position));
  }

  void _flushCurrentTrackPosition() {
    final t = current;
    if (t == null) return;
    final pos = handler.player.position;
    _livePositions[_trackKey(t)] = pos;
    _saveTrackPosition(t, pos);
  }

  Future<void> _resumeStoredPosition(Track track, int token) async {
    try {
      final saved = await _loadResumePosition(track);
      if (token != _trackToken || _restoringSession || _suppressPersist) {
        return;
      }
      if (!_sameTrack(current, track) ||
          !_sameTrack(handler.currentTrack, track)) {
        return;
      }
      if (saved > Duration.zero) {
        await handler.seek(saved);
        if (token != _trackToken) return;
      }
      final key = _trackKey(track);
      position = saved > Duration.zero ? saved : handler.player.position;
      _livePositions[key] = position;
      _lastPersistedPosition = null;
      notifyListeners();
      _persistSession(force: true, positionOverride: position);
    } catch (_) {
      // Per-track resume is best effort; playback continues from the start.
    } finally {
      if (token == _trackToken) _resumingTrackPosition = false;
    }
  }

  void _bind() {
    _errorSub = handler.errorStream.listen((error) {
      if (_disposed) return;
      lastPlaybackError = error;
      notifyListeners();
    });
    _trackSub = handler.currentTrackStream.listen((t) {
      final previous = current;
      final changed = !_sameTrack(previous, t);
      if (changed && sleepAtEndOfTrack) {
        final endKey = _sleepEndTrackKey;
        final prevKey = previous == null ? null : _trackKey(previous);
        var finishedArmedTrack = false;
        if (!_sleepUserSkipPending &&
            endKey != null &&
            prevKey != null &&
            endKey == prevKey) {
          final prevPos = _livePositions[prevKey] ?? position;
          final prevTotal = previous!.duration;
          finishedArmedTrack =
              prevTotal <= Duration.zero ||
              prevPos >= prevTotal - _nearEndTolerance;
        }
        if (finishedArmedTrack) {
          unawaited(_expireSleepTimer());
        } else if (t != null) {
          // A manual skip or a new explicit selection arms the end of the
          // newly playing track instead of stopping immediately.
          _sleepEndTrackKey = _trackKey(t);
        } else {
          _sleepEndTrackKey = null;
        }
      }
      String? prepared;
      var token = _trackToken;
      if (changed) {
        token = ++_trackToken;
        prepared = _preparedTrackKey;
        _preparedTrackKey = null;
        if (previous != null && !_restoringSession && !_suppressPersist) {
          final prevKey = _trackKey(previous);
          _saveTrackPosition(previous, _livePositions[prevKey] ?? position);
          _livePositions.remove(prevKey);
        }
      }
      current = t;
      if (changed) {
        abStart = null;
        abEnd = null;
        _abSeeking = false;
        _reloadBookmarks(t);
      }
      if (t == null) {
        if (!_restoringSession) {
          queue = [];
          position = Duration.zero;
          duration = Duration.zero;
          _livePositions.clear();
          _resumingTrackPosition = false;
          _clearPersistedSession();
        }
      } else if (!_restoringSession) {
        storage.pushRecent(t.id);
        duration = t.duration;
      }
      if (t != null) queue = handler.tracks;
      notifyListeners();
      if (t == null || _restoringSession) return;
      if (changed) {
        final key = _trackKey(t);
        if (prepared == key) {
          _resumingTrackPosition = false;
          position = handler.player.position;
          _livePositions[key] = position;
          _lastPersistedPosition = null;
          _persistSession(force: true);
        } else {
          _resumingTrackPosition = true;
          unawaited(_resumeStoredPosition(t, token));
        }
      } else if (!_resumingTrackPosition) {
        _persistSession(force: true);
      }
    });
    _posSub = handler.player.positionStream.listen((p) {
      final t = current;
      if (t == null || !_sameTrack(handler.currentTrack, t)) {
        if (t == null && position != Duration.zero) {
          position = Duration.zero;
          notifyListeners();
        }
        return;
      }
      position = p;
      _livePositions[_trackKey(t)] = p;
      if (sleepAtEndOfTrack) _updateEndOfTrackFade(p);
      _maybeLoopAbRepeat(p);
      notifyListeners();
      if (!_restoringSession) _persistSession();
    });
    _durSub = handler.player.durationStream.listen((d) {
      duration = d ?? current?.duration ?? Duration.zero;
      notifyListeners();
    });
    _playerStateSub = handler.player.playerStateStream.listen((s) {
      final wasPlaying = playing;
      final wasCompleted = processingState == ProcessingState.completed;
      playing = s.playing;
      processingState = s.processingState;
      notifyListeners();
      if (_restoringSession || current == null) return;
      if (s.processingState == ProcessingState.completed && !wasCompleted) {
        if (sleepAtEndOfTrack) unawaited(_expireSleepTimer());
        // Finished playback must not resume at the end on the next launch.
        final t = current;
        if (t != null) {
          final key = _trackKey(t);
          _livePositions.remove(key);
          unawaited(AudioPositionStore.clear(key));
        }
        _clearPersistedSession();
      } else if (wasPlaying != playing) {
        if (playing && sleepAtEndOfTrack) {
          _updateEndOfTrackFade(position);
        } else if (!playing) {
          _setSleepVolume(1.0);
        }
        // Keep pause/play from media controls reflected in the saved session.
        _persistSession(force: true);
      }
    });
    _indexSub = handler.player.currentIndexStream.listen((_) {
      if (current == null && handler.tracks.isEmpty) return;
      queue = handler.tracks;
      notifyListeners();
    });
    _loopSub = handler.player.loopModeStream.listen((m) {
      loopMode = m;
      notifyListeners();
    });
    _shuffleSub = handler.player.shuffleModeEnabledStream.listen((s) {
      shuffle = s;
      notifyListeners();
    });
  }

  Future<void> _tryRestoreSession() async {
    if (_restoreDone || _restoring) return;
    final lib = _library;
    if (lib == null || lib.tracks.isEmpty) return;
    if (current != null || handler.currentTrack != null) {
      _restoreDone = true;
      return;
    }
    _restoring = true;
    try {
      final session = await AudioResumeStore.load();
      if (_restoreDone) return;
      if (session == null) {
        _sleepExpiredBeforeRestore = false;
        _restoreDone = true;
        return;
      }
      if (current != null || handler.currentTrack != null) {
        _restoreDone = true;
        return;
      }
      final byId = <int, Track>{for (final t in lib.tracks) t.id: t};
      final byUri = <String, Track>{for (final t in lib.tracks) t.uri: t};
      final queueTracks = <Track>[];
      for (final id in session.queueIds) {
        final t = byId[id];
        if (t != null) queueTracks.add(t);
      }
      final target = byId[session.trackId] ?? byUri[session.uri];
      if (target == null) {
        _restoreDone = true;
        unawaited(AudioResumeStore.clear());
        return;
      }
      if (queueTracks.isEmpty) queueTracks.add(target);
      if (!queueTracks.any((t) => t.id == target.id)) {
        queueTracks.insert(0, target);
      }
      var index = queueTracks.indexWhere((t) => t.id == target.id);
      if (index < 0) index = 0;
      var positionToRestore = session.position;
      final total = target.duration;
      if (total > Duration.zero &&
          positionToRestore >= total - const Duration(seconds: 2)) {
        positionToRestore = Duration.zero;
      }
      final targetKey = _trackKey(target);
      _preparedTrackKey = targetKey;
      _trackToken++;
      _resumingTrackPosition = false;
      _restoringSession = true;
      try {
        await handler.restoreQueue(
          queueTracks,
          startIndex: index,
          initialPosition: positionToRestore,
        );
        // A manual play/stop while loading wins over the old session.
        if (_restoreDone) return;
        if (current == null && handler.currentTrack == null) {
          _restoreDone = true;
          return;
        }
        queue = handler.tracks;
        current = handler.currentTrack;
        _reloadBookmarks(current);
        abStart = null;
        abEnd = null;
        _abSeeking = false;
        position = positionToRestore;
        duration = target.duration;
        _lastPersistedPosition = positionToRestore;
        _livePositions[targetKey] = positionToRestore;
        unawaited(_applySpeed());
        if (positionToRestore > Duration.zero) {
          unawaited(AudioPositionStore.save(targetKey, positionToRestore));
        }
        if (session.wasPlaying && !_sleepExpiredBeforeRestore) {
          await handler.play();
        }
        _sleepExpiredBeforeRestore = false;
      } catch (_) {
        // Restoring is best effort; a missing file must not break startup.
        if (!_restoreDone) {
          try {
            await handler.stop();
          } catch (_) {}
          current = null;
          queue = [];
          position = Duration.zero;
          duration = Duration.zero;
          _livePositions.clear();
          _clearPersistedSession();
          _restoreDone = true;
        }
        return;
      } finally {
        if (_preparedTrackKey == targetKey) _preparedTrackKey = null;
        _restoringSession = false;
      }
      _restoreDone = true;
      if (current != null) notifyListeners();
    } finally {
      _restoring = false;
    }
  }

  void _persistSession({bool force = false, Duration? positionOverride}) {
    if (_restoringSession || _suppressPersist) return;
    if (_resumingTrackPosition && !force) return;
    final track = current;
    if (track == null) return;
    final pos = positionOverride ?? handler.player.position;
    final last = _lastPersistedPosition;
    if (!force &&
        last != null &&
        (pos - last).abs() < const Duration(seconds: 3)) {
      return;
    }
    _lastPersistedPosition = pos;
    _saveTrackPosition(track, pos);
    final tracks = handler.tracks;
    final ids = tracks.isEmpty
        ? <int>[track.id]
        : tracks.map((t) => t.id).toList(growable: false);
    var index = handler.player.currentIndex ?? 0;
    if (index < 0 || index >= ids.length) {
      index = tracks.indexWhere((t) => t.id == track.id);
      if (index < 0) index = 0;
    }
    unawaited(
      AudioResumeStore.save(
        AudioResumeSession(
          trackId: track.id,
          uri: track.uri,
          position: pos,
          queueIds: ids,
          index: index,
          wasPlaying: handler.player.playing,
        ),
      ),
    );
  }

  void _clearPersistedSession() {
    _lastPersistedPosition = null;
    unawaited(AudioResumeStore.clear());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (current != null) _persistSession(force: true);
      case AppLifecycleState.resumed:
        _syncSleepTimer();
        break;
    }
  }

  void _syncDirectStart(Track target) {
    final actual = handler.currentTrack ?? target;
    final key = _trackKey(actual);
    current = actual;
    queue = handler.tracks;
    duration = actual.duration;
    position = handler.player.position;
    _livePositions[key] = position;
    abStart = null;
    abEnd = null;
    _abSeeking = false;
    _reloadBookmarks(actual);
    unawaited(_applySpeed());
    if (_preparedTrackKey == key) _preparedTrackKey = null;
    _lastPersistedPosition = null;
    if (sleepAtEndOfTrack) {
      _sleepEndTrackKey = key;
      _sleepUserSkipPending = false;
    }
    notifyListeners();
    _persistSession(force: true, positionOverride: position);
  }

  Future<void> playTrack(Track track, {List<Track>? contextList}) async {
    _restoreDone = true;
    _resumeAfterInterruption = false;
    _sleepUserSkipPending = sleepAtEndOfTrack;
    final list = contextList ?? _library?.tracks ?? [track];
    final idx = list.indexWhere((t) => t.id == track.id);
    final safeIdx = list.isEmpty ? 0 : (idx < 0 ? 0 : idx);
    final target = list.isEmpty ? track : list[safeIdx];
    _flushCurrentTrackPosition();
    final resumePos = await _loadResumePosition(target);
    _flushCurrentTrackPosition();
    final token = ++_trackToken;
    _preparedTrackKey = _trackKey(target);
    _resumingTrackPosition = false;
    await handler.setQueueAndPlay(
      list,
      startIndex: safeIdx,
      initialPosition: resumePos,
    );
    if (token != _trackToken) return;
    _syncDirectStart(target);
  }

  Future<void> playAll(List<Track> tracks, {bool shuffleFirst = false}) async {
    if (tracks.isEmpty) return;
    _restoreDone = true;
    _resumeAfterInterruption = false;
    _sleepUserSkipPending = sleepAtEndOfTrack;
    final list = List<Track>.from(tracks);
    if (shuffleFirst) list.shuffle();
    final target = list.first;
    _flushCurrentTrackPosition();
    final resumePos = await _loadResumePosition(target);
    _flushCurrentTrackPosition();
    final token = ++_trackToken;
    _preparedTrackKey = _trackKey(target);
    _resumingTrackPosition = false;
    await handler.setQueueAndPlay(
      list,
      startIndex: 0,
      initialPosition: resumePos,
    );
    if (token != _trackToken) return;
    _syncDirectStart(target);
  }

  Future<void> togglePlay() async {
    if (current == null) return;
    _resumeAfterInterruption = false;
    if (handler.player.playing) {
      await handler.pause();
      _persistSession(force: true);
    } else {
      await handler.play();
    }
  }

  Future<void> stopAndClear() async {
    _restoreDone = true;
    final t = current;
    if (t != null) {
      final pos = handler.player.position;
      _livePositions[_trackKey(t)] = pos;
      _saveTrackPosition(t, pos);
    }
    _suppressPersist = true;
    _resumeAfterInterruption = false;
    _trackToken++;
    _preparedTrackKey = null;
    _resumingTrackPosition = false;
    _lastPersistedPosition = null;
    try {
      await handler.stop();
    } catch (_) {}
    current = null;
    queue = [];
    position = Duration.zero;
    duration = Duration.zero;
    playing = false;
    abStart = null;
    abEnd = null;
    _abSeeking = false;
    _reloadBookmarks(null);
    _livePositions.clear();
    _clearPersistedSession();
    _suppressPersist = false;
    notifyListeners();
  }

  Future<void> next() async {
    _flushCurrentTrackPosition();
    _preparedTrackKey = null;
    final before = current;
    _sleepUserSkipPending = sleepAtEndOfTrack;
    try {
      await handler.skipToNext();
    } finally {
      if (sleepAtEndOfTrack) {
        if (_sameTrack(before, current)) {
          _sleepUserSkipPending = false;
        } else {
          _sleepEndTrackKey = current == null ? null : _trackKey(current!);
          _sleepUserSkipPending = false;
        }
      } else {
        _sleepUserSkipPending = false;
      }
    }
  }

  Future<void> previous() async {
    _flushCurrentTrackPosition();
    _preparedTrackKey = null;
    final before = current;
    _sleepUserSkipPending = sleepAtEndOfTrack;
    try {
      await handler.skipToPrevious();
    } finally {
      if (sleepAtEndOfTrack) {
        if (_sameTrack(before, current)) {
          _sleepUserSkipPending = false;
        } else {
          _sleepEndTrackKey = current == null ? null : _trackKey(current!);
          _sleepUserSkipPending = false;
        }
      } else {
        _sleepUserSkipPending = false;
      }
    }
  }

  Future<void> seek(Duration d) async {
    await handler.seek(d);
    position = d;
    final t = current;
    if (t != null) {
      _livePositions[_trackKey(t)] = d;
    }
    _lastPersistedPosition = d;
    _persistSession(force: true, positionOverride: d);
    notifyListeners();
  }

  Future<void> toggleShuffle() async {
    final enabled = !handler.player.shuffleModeEnabled;
    await handler.player.setShuffleModeEnabled(enabled);
    if (enabled) await handler.player.shuffle();
  }

  Future<void> cycleLoop() async {
    final next = switch (loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    await handler.player.setLoopMode(next);
  }

  Future<void> addToQueue(Track t) => handler.addToQueue(t);
  Future<void> playNext(Track t) => handler.playNext(t);
  Future<void> removeFromQueue(int index) => handler.removeAt(index);
  Future<void> removeTrackFromQueue(Track track) async {
    final list = handler.tracks;
    for (var i = list.length - 1; i >= 0; i--) {
      final item = list[i];
      if (item.id == track.id || item.uri == track.uri) {
        await handler.removeAt(i);
      }
    }
  }

  Future<void> moveQueue(int oldIndex, int newIndex) =>
      handler.moveQueueItem(oldIndex, newIndex);
  Future<void> clearQueue() => handler.clearQueueKeepCurrent();

  void toggleFavoriteCurrent() {
    final t = current;
    if (t == null) return;
    _playlists?.toggleFavorite(t.id);
  }

  bool get isCurrentFavorite {
    final t = current;
    if (t == null) return false;
    return _playlists?.isFavorite(t.id) ?? false;
  }

  // Sleep timer
  Future<void> _restoreSleepTimer() async {
    final revision = _sleepRevision;
    final fade = await SleepTimerStore.loadFadeOut();
    if (_disposed || revision != _sleepRevision) return;
    var changed = false;
    if (fade != sleepFadeOut) {
      sleepFadeOut = fade;
      changed = true;
    }
    final snapshot = await SleepTimerStore.load();
    if (_disposed || revision != _sleepRevision) return;
    if (snapshot == null || !snapshot.isActive) {
      if (changed) notifyListeners();
      return;
    }
    if (snapshot.atEndOfTrack && snapshot.end == null) {
      sleepAtEndOfTrack = true;
      _sleepEndTrackKey = current == null ? null : _trackKey(current!);
      _sleepEnd = null;
      sleepRemaining = null;
      changed = true;
    } else if (snapshot.end != null) {
      final now = DateTime.now();
      if (snapshot.end!.isAfter(now)) {
        _sleepEnd = snapshot.end;
        sleepAtEndOfTrack = false;
        _sleepEndTrackKey = null;
        sleepRemaining = snapshot.end!.difference(now);
        _startSleepTicker();
        _applySleepFade(sleepRemaining!);
        changed = true;
      } else {
        // The deadline passed while the app was closed; restore the session
        // paused instead of starting playback only to stop it again.
        _sleepExpiredBeforeRestore = true;
        unawaited(SleepTimerStore.save(const SleepTimerSnapshot()));
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  void setSleepTimer(Duration d) {
    if (d <= Duration.zero) return;
    _sleepRevision++;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEnd = DateTime.now().add(d);
    sleepRemaining = d;
    sleepAtEndOfTrack = false;
    _sleepEndTrackKey = null;
    _setSleepVolume(1.0);
    _applySleepFade(d);
    _startSleepTicker();
    notifyListeners();
    _persistSleepTimer();
  }

  void setSleepAtEndOfTrack() {
    _sleepRevision++;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEnd = null;
    sleepRemaining = null;
    sleepAtEndOfTrack = true;
    _sleepEndTrackKey = current == null ? null : _trackKey(current!);
    _setSleepVolume(1.0);
    notifyListeners();
    _persistSleepTimer();
  }

  void setSleepFadeOut(bool enabled) {
    if (sleepFadeOut == enabled) return;
    _sleepRevision++;
    sleepFadeOut = enabled;
    final end = _sleepEnd;
    if (end != null) {
      final rem = end.difference(DateTime.now());
      if (rem <= Duration.zero) {
        unawaited(_expireSleepTimer());
        return;
      }
      _applySleepFade(rem);
    } else if (sleepAtEndOfTrack) {
      if (enabled) {
        _updateEndOfTrackFade(position);
      } else {
        _setSleepVolume(1.0);
      }
    } else {
      _setSleepVolume(1.0);
    }
    unawaited(SleepTimerStore.saveFadeOut(enabled));
    notifyListeners();
  }

  void _startSleepTicker() {
    _sleepTimer?.cancel();
    // Four ticks per second keeps the countdown lively and the fade smooth.
    _sleepTimer = Timer.periodic(_sleepTick, (_) {
      _syncSleepTimer();
    });
  }

  void _applySleepFade(Duration remaining) {
    if (!sleepFadeOut) {
      _setSleepVolume(1.0);
      return;
    }
    final remainingMs = remaining.inMilliseconds;
    final fadeMs = _sleepFadeWindow.inMilliseconds;
    if (remainingMs >= fadeMs) {
      _setSleepVolume(1.0);
      return;
    }
    _setSleepVolume(remainingMs <= 0 ? 0.0 : remainingMs / fadeMs);
  }

  void _updateEndOfTrackFade(Duration currentPosition) {
    if (!sleepAtEndOfTrack) return;
    if (!sleepFadeOut) {
      _setSleepVolume(1.0);
      return;
    }
    final total = duration;
    if (total <= Duration.zero) {
      _setSleepVolume(1.0);
      return;
    }
    final remaining = total - currentPosition;
    if (remaining <= Duration.zero) {
      _setSleepVolume(0.0);
      return;
    }
    _applySleepFade(remaining);
  }

  void _setSleepVolume(double value) {
    final next = value.clamp(0.0, 1.0).toDouble();
    if ((next - _sleepVolume).abs() < 0.01) return;
    _sleepVolume = next;
    _applyVolume();
  }

  void _setDuckVolume(double value) {
    final next = value.clamp(0.0, 1.0).toDouble();
    if ((next - _duckVolume).abs() < 0.001) return;
    _duckVolume = next;
    _applyVolume();
  }

  void _applyVolume() {
    final next = (_sleepVolume * _duckVolume).clamp(0.0, 1.0).toDouble();
    if ((next - _appliedVolume).abs() < 0.005) return;
    _appliedVolume = next;
    try {
      unawaited(
        handler.player.setVolume(next).then<void>((_) {}, onError: (_) {}),
      );
    } catch (_) {
      // Volume changes are best effort; playback must still stop on time.
    }
  }

  void _persistSleepTimer() {
    unawaited(
      SleepTimerStore.save(
        SleepTimerSnapshot(end: _sleepEnd, atEndOfTrack: sleepAtEndOfTrack),
      ),
    );
  }

  void _syncSleepTimer() {
    final end = _sleepEnd;
    if (end == null) return;
    final rem = end.difference(DateTime.now());
    if (rem <= Duration.zero) {
      unawaited(_expireSleepTimer());
      return;
    }
    sleepRemaining = rem;
    _applySleepFade(rem);
    notifyListeners();
  }

  Future<void> _expireSleepTimer() async {
    _sleepRevision++;
    _resumeAfterInterruption = false;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEnd = null;
    sleepRemaining = null;
    sleepAtEndOfTrack = false;
    _sleepEndTrackKey = null;
    _setSleepVolume(1.0);
    unawaited(SleepTimerStore.save(const SleepTimerSnapshot()));
    try {
      await handler.pause();
    } catch (_) {
      // Pausing is best effort on platforms without an active audio session.
    }
    if (!_disposed) {
      _persistSession(force: true);
      notifyListeners();
    }
  }

  void cancelSleepTimer() {
    _sleepRevision++;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEnd = null;
    sleepRemaining = null;
    sleepAtEndOfTrack = false;
    _sleepEndTrackKey = null;
    _setSleepVolume(1.0);
    unawaited(SleepTimerStore.save(const SleepTimerSnapshot()));
    notifyListeners();
  }

  String formatDuration(Duration d) {
    final total = d.inSeconds;
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String formatSpeed(double value) => formatPlaybackSpeed(value);

  @override
  void dispose() {
    _disposed = true;
    if (current != null) _persistSession(force: true);
    handler.onSavePosition = null;
    WidgetsBinding.instance.removeObserver(this);
    _library?.removeListener(_onLibraryChanged);
    _posSub?.cancel();
    _durSub?.cancel();
    _playerStateSub?.cancel();
    _indexSub?.cancel();
    _loopSub?.cancel();
    _shuffleSub?.cancel();
    _trackSub?.cancel();
    _errorSub?.cancel();
    _sleepTimer?.cancel();
    _sleepVolume = 1.0;
    _duckVolume = 1.0;
    _applyVolume();
    unawaited(_focusService.dispose());
    super.dispose();
  }
}

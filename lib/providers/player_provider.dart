import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/services/audio_handler.dart';
import '../core/services/storage_service.dart';
import '../data/models/models.dart';
import 'library_provider.dart';
import 'playlists_provider.dart';

class PlayerProvider extends ChangeNotifier {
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

  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _playerStateSub;
  StreamSubscription? _indexSub;
  StreamSubscription? _loopSub;
  StreamSubscription? _shuffleSub;
  StreamSubscription<Track?>? _trackSub;

  PlayerProvider(this.handler, this.storage) {
    _bind();
  }

  void bindLibrary(LibraryProvider lib) {
    _library = lib;
  }

  void bindPlaylists(PlaylistsProvider p) {
    _playlists = p;
  }

  void _bind() {
    _trackSub = handler.currentTrackStream.listen((t) {
      current = t;
      if (t != null) storage.pushRecent(t.id);
      notifyListeners();
    });
    _posSub = handler.player.positionStream.listen((p) {
      position = p;
      // Update sleep remaining
      if (_sleepEnd != null) {
        final rem = _sleepEnd!.difference(DateTime.now());
        sleepRemaining = rem.isNegative ? Duration.zero : rem;
      }
      notifyListeners();
    });
    _durSub = handler.player.durationStream.listen((d) {
      duration = d ?? current?.duration ?? Duration.zero;
      notifyListeners();
    });
    _playerStateSub = handler.player.playerStateStream.listen((s) {
      playing = s.playing;
      processingState = s.processingState;
      notifyListeners();
    });
    _indexSub = handler.player.currentIndexStream.listen((_) {
      current = handler.currentTrack;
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

  Future<void> playTrack(Track track, {List<Track>? contextList}) async {
    final list = contextList ?? _library?.tracks ?? [track];
    final idx = list.indexWhere((t) => t.id == track.id);
    await handler.setQueueAndPlay(list, startIndex: idx < 0 ? 0 : idx);
    queue = handler.tracks;
    current = handler.currentTrack;
    notifyListeners();
  }

  Future<void> playAll(List<Track> tracks, {bool shuffleFirst = false}) async {
    if (tracks.isEmpty) return;
    final list = List<Track>.from(tracks);
    if (shuffleFirst) list.shuffle();
    await handler.setQueueAndPlay(list, startIndex: 0);
    queue = handler.tracks;
    current = handler.currentTrack;
    notifyListeners();
  }

  Future<void> togglePlay() async {
    if (handler.player.playing) {
      await handler.pause();
    } else {
      await handler.play();
    }
  }

  Future<void> next() => handler.skipToNext();
  Future<void> previous() => handler.skipToPrevious();
  Future<void> seek(Duration d) => handler.seek(d);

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
  void setSleepTimer(Duration d) {
    _sleepTimer?.cancel();
    _sleepEnd = DateTime.now().add(d);
    sleepRemaining = d;
    _sleepTimer = Timer(d, () async {
      await handler.pause();
      _sleepTimer = null;
      _sleepEnd = null;
      sleepRemaining = null;
      notifyListeners();
    });
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEnd = null;
    sleepRemaining = null;
    notifyListeners();
  }

  String formatDuration(Duration d) {
    final total = d.inSeconds;
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _playerStateSub?.cancel();
    _indexSub?.cancel();
    _loopSub?.cancel();
    _shuffleSub?.cancel();
    _trackSub?.cancel();
    _sleepTimer?.cancel();
    super.dispose();
  }
}

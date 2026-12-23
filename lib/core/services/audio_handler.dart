import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../../data/models/models.dart';

class VoxaAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final AudioPlayer player = AudioPlayer();
  final List<Track> _tracks = [];
  final _currentTrackController = StreamController<Track?>.broadcast();
  Stream<Track?> get currentTrackStream => _currentTrackController.stream;
  Track? get currentTrack {
    final idx = player.currentIndex;
    if (idx == null || idx < 0 || idx >= _tracks.length) return null;
    return _tracks[idx];
  }

  List<Track> get tracks => List.unmodifiable(_tracks);

  VoxaAudioHandler() {
    player.playbackEventStream.listen(_broadcastState);
    player.currentIndexStream.listen((_) {
      _broadcastState(player.playbackEvent);
      _currentTrackController.add(currentTrack);
      _updateMediaItem();
    });
    player.processingStateStream.listen((_) {
      _broadcastState(player.playbackEvent);
    });
  }

  Future<void> setQueueAndPlay(List<Track> tracks, {int startIndex = 0}) async {
    _tracks
      ..clear()
      ..addAll(tracks);
    final mediaItems = tracks.map(_toMediaItem).toList();
    queue.add(mediaItems);
    final source = ConcatenatingAudioSource(
      children: tracks
          .map((t) => AudioSource.uri(Uri.parse(t.uri), tag: _toMediaItem(t)))
          .toList(),
    );
    final safeIndex = tracks.isEmpty
        ? 0
        : startIndex.clamp(0, tracks.length - 1);
    await player.setAudioSource(source, initialIndex: safeIndex);
    await player.play();
    _currentTrackController.add(currentTrack);
    _updateMediaItem();
  }

  Future<void> addToQueue(Track track) async {
    _tracks.add(track);
    queue.add([...queue.value, _toMediaItem(track)]);
    final source = player.audioSource;
    if (source is ConcatenatingAudioSource) {
      await source.add(
        AudioSource.uri(Uri.parse(track.uri), tag: _toMediaItem(track)),
      );
    } else {
      await setQueueAndPlay(_tracks, startIndex: _tracks.length - 1);
    }
  }

  Future<void> playNext(Track track) async {
    final idx = (player.currentIndex ?? -1) + 1;
    if (_tracks.isEmpty) {
      await setQueueAndPlay([track], startIndex: 0);
      return;
    }
    final insertAt = idx.clamp(0, _tracks.length);
    _tracks.insert(insertAt, track);
    final source = player.audioSource;
    if (source is ConcatenatingAudioSource) {
      await source.insert(
        insertAt.clamp(0, source.length),
        AudioSource.uri(Uri.parse(track.uri), tag: _toMediaItem(track)),
      );
      queue.add(_tracks.map(_toMediaItem).toList());
    } else {
      await setQueueAndPlay(
        _tracks,
        startIndex: insertAt.clamp(0, _tracks.length - 1),
      );
    }
  }

  Future<void> removeAt(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    final currentIdx = player.currentIndex ?? 0;
    _tracks.removeAt(index);
    final source = player.audioSource;
    if (source is ConcatenatingAudioSource) {
      await source.removeAt(index);
    }
    queue.add(_tracks.map(_toMediaItem).toList());
    if (_tracks.isEmpty) {
      await player.stop();
      _currentTrackController.add(null);
    } else if (index == currentIdx) {
      final newIndex = currentIdx.clamp(0, _tracks.length - 1);
      await player.seek(Duration.zero, index: newIndex);
      _currentTrackController.add(currentTrack);
      _updateMediaItem();
    }
  }

  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _tracks.length) return;
    if (newIndex < 0 || newIndex >= _tracks.length) return;
    final track = _tracks.removeAt(oldIndex);
    _tracks.insert(newIndex, track);
    final source = player.audioSource;
    if (source is ConcatenatingAudioSource) {
      await source.move(oldIndex, newIndex);
    }
    queue.add(_tracks.map(_toMediaItem).toList());
  }

  Future<void> clearQueueKeepCurrent() async {
    final cur = currentTrack;
    if (cur == null) return;
    await setQueueAndPlay([cur], startIndex: 0);
  }

  MediaItem _toMediaItem(Track t) => MediaItem(
    id: t.id.toString(),
    title: t.titleOrUnknown,
    artist: t.artistOrUnknown,
    album: t.albumOrUnknown,
    duration: t.duration,
    extras: {'uri': t.uri, 'trackId': t.id},
  );

  void _updateMediaItem() {
    final t = currentTrack;
    if (t != null) mediaItem.add(_toMediaItem(t));
  }

  void _broadcastState(PlaybackEvent event) {
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (player.playing) MediaControl.pause else MediaControl.play,
          MediaControl.stop,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.playPause,
        },
        // Keep Stop in the compact row so any playing item can be cancelled
        // directly from the phone notification.
        androidCompactActionIndices: const [0, 1, 2],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[player.processingState]!,
        playing: player.playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: player.currentIndex,
        shuffleMode: player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: const {
          LoopMode.off: AudioServiceRepeatMode.none,
          LoopMode.one: AudioServiceRepeatMode.one,
          LoopMode.all: AudioServiceRepeatMode.all,
        }[player.loopMode]!,
      ),
    );
  }

  @override
  Future<void> play() => player.play();
  @override
  Future<void> pause() => player.pause();
  @override
  Future<void> stop() async {
    await player.stop();
    _currentTrackController.add(null);
    mediaItem.add(null);
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);
  @override
  Future<void> skipToNext() => player.seekToNext();
  @override
  Future<void> skipToPrevious() => player.seekToPrevious();
  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    await player.seek(Duration.zero, index: index);
    await player.play();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enabled = shuffleMode != AudioServiceShuffleMode.none;
    await player.setShuffleModeEnabled(enabled);
    if (enabled) await player.shuffle();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final mode = {
      AudioServiceRepeatMode.none: LoopMode.off,
      AudioServiceRepeatMode.one: LoopMode.one,
      AudioServiceRepeatMode.all: LoopMode.all,
      AudioServiceRepeatMode.group: LoopMode.all,
    }[repeatMode]!;
    await player.setLoopMode(mode);
  }

  Future<void> disposeHandler() async {
    await _currentTrackController.close();
    await player.dispose();
  }
}

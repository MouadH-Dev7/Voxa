import 'dart:async';

import 'package:flutter/services.dart';

/// Window-scoped controls used by the video player.
///
/// Implemented natively in `VideoControlsBridge.kt`: brightness is applied to
/// this Activity's window only, volume uses STREAM_MUSIC, and hardware volume
/// changes arrive on [volumeChanges].
abstract class VideoControls {
  Future<double> getBrightness();
  Future<void> setBrightness(double value);
  Future<void> resetBrightness();

  Future<double> getVolume();
  Future<void> setVolume(double value);
  Stream<double> get volumeChanges;

  Future<void> setKeepScreenOn(bool enabled);
  Future<void> setImmersive(bool enabled);
}

/// Production [VideoControls] over the `com.example.melo/video_controls`
/// method channel and the `com.example.melo/video_volume_events` event channel.
class MethodChannelVideoControls implements VideoControls {
  static const MethodChannel _channel = MethodChannel(
    'com.example.melo/video_controls',
  );
  static const EventChannel _volumeChannel = EventChannel(
    'com.example.melo/video_volume_events',
  );

  @override
  Future<double> getBrightness() async =>
      await _channel.invokeMethod<double>('getBrightness') ?? 0.5;

  @override
  Future<void> setBrightness(double value) =>
      _channel.invokeMethod<void>('setBrightness', {'value': value});

  @override
  Future<void> resetBrightness() =>
      _channel.invokeMethod<void>('resetBrightness');

  @override
  Future<double> getVolume() async =>
      await _channel.invokeMethod<double>('getVolume') ?? 0.5;

  @override
  Future<void> setVolume(double value) =>
      _channel.invokeMethod<void>('setVolume', {'value': value});

  @override
  Stream<double> get volumeChanges =>
      _volumeChannel.receiveBroadcastStream().map((event) {
        final value = event is num ? event.toDouble() : 0.0;
        return value.clamp(0.0, 1.0);
      });

  @override
  Future<void> setKeepScreenOn(bool enabled) =>
      _channel.invokeMethod<void>('setKeepScreenOn', {'value': enabled});

  @override
  Future<void> setImmersive(bool enabled) =>
      _channel.invokeMethod<void>('setImmersive', {'value': enabled});
}

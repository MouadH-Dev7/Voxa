import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../../app/localization/app_strings.dart';
import 'import_notifications.dart';

/// Entry point for the foreground-task isolate started by
/// [ForegroundImportNotifications]. It only forwards notification buttons.
@pragma('vm:entry-point')
void meloImportTaskCallback() {
  FlutterForegroundTask.setTaskHandler(_VoxaImportTaskHandler());
}

class _VoxaImportTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'cancel') {
      FlutterForegroundTask.sendDataToMain({'action': 'cancel'});
    }
  }
}

/// Foreground-service notification for imports.
///
/// Uses its own channel and service id, separate from audio_service's playback
/// notification, so music playback keeps working while an import downloads.
class ForegroundImportNotifications implements ImportNotifications {
  static const String channelId = 'com.example.melo.imports';
  static const int serviceId = 8801;
  static const MethodChannel _progressChannel = MethodChannel(
    'com.example.melo/import_progress',
  );

  final StreamController<void> _cancelController =
      StreamController<void>.broadcast();
  bool _running = false;

  /// Replaces the plugin's text-only notification with a progress-bar version
  /// that keeps the plugin's own Cancel action. Returns false when the native
  /// side is unavailable, so the caller can fall back to a text update.
  Future<bool> _updateNativeProgress({
    required String title,
    required String text,
    required double? progress,
    required bool indeterminate,
  }) async {
    try {
      final updated = await _progressChannel.invokeMethod<bool>('update', {
        'title': title,
        'text': text,
        'progress': progress,
        'indeterminate': indeterminate,
      });
      return updated == true;
    } catch (_) {
      return false;
    }
  }

  ForegroundImportNotifications() {
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);
  }

  /// Must run once on the main isolate before any import starts.
  static void initialize() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: channelId,
        channelName: 'استيراد Voxa',
        channelDescription: 'تظهر أثناء تنزيل الصوت من يوتيوب.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        autoRunOnMyPackageReplaced: false,
        allowWakeLock: true,
        allowWifiLock: false,
        allowAutoRestart: false,
        stopWithTask: true,
      ),
    );
    FlutterForegroundTask.initCommunicationPort();
  }

  @override
  Stream<void> get cancelRequests => _cancelController.stream;

  @override
  Future<void> show({
    required String title,
    required String text,
    double? progress,
    bool indeterminate = false,
  }) async {
    title = AppStrings.current(title);
    text = AppStrings.current(text);
    if (_running) {
      final updated = await _updateNativeProgress(
        title: title,
        text: text,
        progress: progress,
        indeterminate: indeterminate,
      );
      if (!updated) {
        await FlutterForegroundTask.updateService(
          notificationTitle: title,
          notificationText: text,
        );
      }
      return;
    }
    // Android 13+ hides the progress notification without this permission;
    // the foreground service itself still runs if the user declines.
    try {
      final permission =
          await FlutterForegroundTask.checkNotificationPermission();
      if (permission != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
    } catch (_) {
      // Permission UI is best-effort; never block the download on it.
    }
    final result = await FlutterForegroundTask.startService(
      serviceId: serviceId,
      serviceTypes: const [ForegroundServiceTypes.dataSync],
      notificationTitle: title,
      notificationText: text,
      notificationButtons: [
        NotificationButton(id: 'cancel', text: AppStrings.current('إلغاء')),
      ],
      callback: meloImportTaskCallback,
    );
    _running = result is ServiceRequestSuccess;
    if (_running) {
      await _updateNativeProgress(
        title: title,
        text: text,
        progress: progress,
        indeterminate: indeterminate,
      );
    }
  }

  @override
  Future<void> hide() async {
    if (!_running) return;
    _running = false;
    try {
      await FlutterForegroundTask.stopService();
    } catch (_) {
      // The service may already be gone (e.g. task removed); nothing to do.
    }
  }

  void _onTaskData(Object data) {
    if (data is Map && data['action'] == 'cancel') {
      _cancelController.add(null);
    }
  }

  Future<void> dispose() async {
    FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    await _cancelController.close();
  }
}

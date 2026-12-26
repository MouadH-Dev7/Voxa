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
  static final StreamController<void> _openImportController =
      StreamController<void>.broadcast();
  static bool _progressHandlerInstalled = false;

  /// Emits whenever the user taps the download notification to open Imports.
  static Stream<void> get openImportRequests => _openImportController.stream;

  /// Returns true if the app was launched directly from a notification tap.
  static Future<bool> consumePendingOpenImport() async {
    _installProgressHandler();
    try {
      return await _progressChannel.invokeMethod<bool>(
            'consumePendingOpenImport',
          ) ==
          true;
    } catch (_) {
      return false;
    }
  }

  static void _installProgressHandler() {
    if (_progressHandlerInstalled) return;
    _progressHandlerInstalled = true;
    _progressChannel.setMethodCallHandler((call) async {
      if (call.method == 'openImportCenter') {
        _openImportController.add(null);
      }
    });
  }

  final StreamController<void> _cancelController =
      StreamController<void>.broadcast();
  bool _running = false;
  Timer? _retryTimer;
  int _retryCount = 0;
  static const int _maxProgressRetries = 5;
  String? _lastTitle;
  String? _lastText;
  String? _lastExpandedText;
  double? _lastProgress;
  bool _lastIndeterminate = false;

  /// Replaces the plugin's text-only notification with a progress-bar version
  /// that keeps the plugin's Cancel action and opens the Import Center on tap.
  /// Returns false when the native side is unavailable yet.
  Future<bool> _updateNativeProgress({
    required String title,
    required String text,
    String? expandedText,
    required double? progress,
    required bool indeterminate,
  }) async {
    try {
      final updated = await _progressChannel.invokeMethod<bool>('update', {
        'title': title,
        'text': text,
        'expandedText': expandedText ?? text,
        'progress': progress,
        'indeterminate': indeterminate,
      });
      return updated == true;
    } catch (_) {
      return false;
    }
  }

  void _scheduleProgressRetry() {
    if (_retryTimer != null || !_running) return;
    if (_retryCount >= _maxProgressRetries) {
      final title = _lastTitle;
      final text = _lastText;
      if (title != null && text != null) {
        unawaited(
          FlutterForegroundTask.updateService(
            notificationTitle: title,
            notificationText: text,
          ),
        );
      }
      return;
    }
    _retryCount++;
    _retryTimer = Timer(const Duration(milliseconds: 250), () async {
      _retryTimer = null;
      if (!_running) return;
      final title = _lastTitle;
      final text = _lastText;
      if (title == null || text == null) return;
      final updated = await _updateNativeProgress(
        title: title,
        text: text,
        expandedText: _lastExpandedText,
        progress: _lastProgress,
        indeterminate: _lastIndeterminate,
      );
      if (updated) {
        _retryCount = 0;
      } else {
        _scheduleProgressRetry();
      }
    });
  }

  ForegroundImportNotifications() {
    _installProgressHandler();
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);
  }

  /// Must run once on the main isolate before any import starts.
  static void initialize() {
    _installProgressHandler();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: channelId,
        channelName: 'استيراد Voxa',
        channelDescription: 'تظهر أثناء تنزيل الفيديو والصوت.',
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
        allowWifiLock: true,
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
    String? expandedText,
    double? progress,
    bool indeterminate = false,
  }) async {
    title = AppStrings.current(title);
    text = AppStrings.current(text);
    final resolvedExpanded = expandedText == null
        ? text
        : AppStrings.current(expandedText);
    _lastTitle = title;
    _lastText = text;
    _lastExpandedText = resolvedExpanded;
    _lastProgress = progress;
    _lastIndeterminate = indeterminate;

    if (_running) {
      final updated = await _updateNativeProgress(
        title: title,
        text: text,
        expandedText: resolvedExpanded,
        progress: progress,
        indeterminate: indeterminate,
      );
      if (updated) {
        _retryCount = 0;
        _retryTimer?.cancel();
        _retryTimer = null;
      } else {
        _scheduleProgressRetry();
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
      _retryCount = 0;
      final updated = await _updateNativeProgress(
        title: title,
        text: text,
        expandedText: resolvedExpanded,
        progress: progress,
        indeterminate: indeterminate,
      );
      if (!updated) {
        _scheduleProgressRetry();
      }
    }
  }

  @override
  Future<void> hide() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryCount = 0;
    _lastTitle = null;
    _lastText = null;
    _lastExpandedText = null;
    _lastProgress = null;
    _lastIndeterminate = false;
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
    _retryTimer?.cancel();
    _retryTimer = null;
    FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    await _cancelController.close();
  }
}

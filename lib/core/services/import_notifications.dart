import 'dart:async';

/// Progress notification shown while an import is downloading in the
/// background. The Cancel button in that notification must reach the provider
/// through [cancelRequests].
abstract class ImportNotifications {
  /// Emits whenever the user presses Cancel in the download notification.
  Stream<void> get cancelRequests;

  /// Starts (or updates) the ongoing notification.
  ///
  /// [progress] is a 0..1 fraction when the engine reports one; [indeterminate]
  /// is true for stages that have no measurable percentage yet.
  Future<void> show({
    required String title,
    required String text,
    double? progress,
    bool indeterminate = false,
  });

  /// Removes the notification once no import is active.
  Future<void> hide();
}

/// Default used by tests and by platforms without a foreground service.
class NoopImportNotifications implements ImportNotifications {
  @override
  Stream<void> get cancelRequests => const Stream<void>.empty();

  @override
  Future<void> show({
    required String title,
    required String text,
    double? progress,
    bool indeterminate = false,
  }) async {}

  @override
  Future<void> hide() async {}
}

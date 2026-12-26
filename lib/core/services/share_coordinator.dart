import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../features/import/screens/import_center_screen.dart';
import '../../providers/import_provider.dart';
import '../../providers/settings_provider.dart';
import 'foreground_import_notifications.dart';
import 'import_logger.dart';
import 'share_intent_service.dart';

/// Connects incoming share-sheet intents (cold start, warm start, text URLs,
/// local audio/video files, and multi-item shares) and notification taps to
/// [ImportProvider] and [ImportCenterScreen].
class ShareIntentCoordinator {
  /// Tracks whether the launch splash screen is currently visible so incoming
  /// shares or notification taps skip straight to HomeShell + ImportCenter
  /// instead of being overwritten by the splash replacement transition.
  static bool splashActive = false;
  static VoidCallback? onSkipSplash;
  static bool _pendingOpenOnSplashExit = false;

  static bool consumePendingImportOpen() {
    final value = _pendingOpenOnSplashExit;
    _pendingOpenOnSplashExit = false;
    return value;
  }

  static void markImportRouteOpen(bool open) {
    _routeOpen = open;
  }

  static bool _routeOpen = false;

  final ShareIntentService service;
  final ImportProvider imports;
  final SettingsProvider settings;
  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  StreamSubscription<List<SharedMediaInput>>? _subscription;
  StreamSubscription<void>? _notificationOpenSub;
  bool _started = false;

  ShareIntentCoordinator({
    required this.service,
    required this.imports,
    required this.settings,
    required this.navigatorKey,
    required this.messengerKey,
  });

  Future<void> start() async {
    if (_started) return;
    _started = true;

    _subscription = service.sharedItemsStream().listen(
      (items) => unawaited(_handle(items)),
      onError: (Object e, StackTrace st) {
        ImportLogger.logError(
          stage: 'received',
          operation: 'share_stream_error',
          error: e,
          stackTrace: st,
        );
      },
    );

    _notificationOpenSub = ForegroundImportNotifications.openImportRequests
        .listen((_) => openImportCenter());

    unawaited(
      ForegroundImportNotifications.consumePendingOpenImport().then((open) {
        if (open) openImportCenter();
      }),
    );

    final initial = await service.initialSharedItems();
    if (initial.isNotEmpty) {
      await _handle(initial);
    }
  }

  Future<void> _handle(List<SharedMediaInput> items) async {
    if (items.isEmpty) return;
    openImportCenter();
    final results = await imports.handleSharedInputs(
      items,
      autoStartDirect: settings.settings.importAutoStartOnShare,
    );
    if (results.length > 1) {
      final downloadable = results
          .where((r) => r.source?.isDownloadable == true)
          .length;
      _showMessage(
        'تم استلام ${results.length} عناصر ($downloadable قابلة للاستيراد).',
      );
    } else if (results.length == 1 && results.first.failure != null) {
      _showMessage(results.first.failure!.userMessage);
    }
  }

  void _showMessage(String message) {
    final messenger = messengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          behavior: SnackBarBehavior.floating,
          content: Text(message),
        ),
      );
  }

  void openImportCenter() {
    if (splashActive) {
      _pendingOpenOnSplashExit = true;
      onSkipSplash?.call();
      return;
    }
    final navigator = navigatorKey.currentState;
    if (navigator == null) {
      _pendingOpenOnSplashExit = true;
      return;
    }
    if (_routeOpen) return;
    _routeOpen = true;
    navigator
        .push(MaterialPageRoute(builder: (_) => const ImportCenterScreen()))
        .whenComplete(() => _routeOpen = false);
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    await _notificationOpenSub?.cancel();
    _notificationOpenSub = null;
  }
}

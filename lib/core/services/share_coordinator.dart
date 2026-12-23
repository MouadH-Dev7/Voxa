import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../features/import/screens/import_center_screen.dart';
import '../../providers/import_provider.dart';
import '../../providers/settings_provider.dart';
import 'import_logger.dart';
import 'share_intent_service.dart';

/// Connects incoming share-sheet intents (cold start, warm start, text URLs,
/// local audio/video files, and multi-item shares) to [ImportProvider].
class ShareIntentCoordinator {
  final ShareIntentService service;
  final ImportProvider imports;
  final SettingsProvider settings;
  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  StreamSubscription<List<SharedMediaInput>>? _subscription;
  bool _started = false;
  bool _routeOpen = false;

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

    final initial = await service.initialSharedItems();
    if (initial.isNotEmpty) {
      await _handle(initial);
    }
  }

  Future<void> _handle(List<SharedMediaInput> items) async {
    if (items.isEmpty) return;
    _openImportCenter();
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
        SnackBar(behavior: SnackBarBehavior.floating, content: Text(message)),
      );
  }

  void _openImportCenter() {
    final navigator = navigatorKey.currentState;
    if (navigator == null || _routeOpen) return;
    _routeOpen = true;
    navigator
        .push(MaterialPageRoute(builder: (_) => const ImportCenterScreen()))
        .whenComplete(() => _routeOpen = false);
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}

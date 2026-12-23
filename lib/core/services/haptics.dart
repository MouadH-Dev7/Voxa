import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter/widgets.dart';

import '../../providers/settings_provider.dart';

/// Central haptics helper. Every call is a no-op when the user disabled
/// haptics in Settings (default: enabled).
class Haptics {
  const Haptics._();

  static bool enabled(BuildContext context) {
    try {
      return context.read<SettingsProvider>().settings.hapticsEnabled;
    } catch (_) {
      return true;
    }
  }

  static void selection(BuildContext context) {
    if (enabled(context)) HapticFeedback.selectionClick();
  }

  static void light(BuildContext context) {
    if (enabled(context)) HapticFeedback.lightImpact();
  }

  static void medium(BuildContext context) {
    if (enabled(context)) HapticFeedback.mediumImpact();
  }
}

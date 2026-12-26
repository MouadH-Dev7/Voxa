import 'package:flutter/material.dart';

// Voxa brand and surface colors.
//
// The product is a local-first audio/video library that never leaves the
// device, so the world is a night listening room: warm graphite surfaces,
// three text roles and one aqua accent (the brand) used sparingly.
//
// `AppColors` is the compatibility surface used by screens. Values here must
// stay in sync with `lib/core/theme/tokens.dart`.

// BRAND PRIMARY = #17E9C4 (bright aqua). Keep it: it is the real brand color.
final Color brandPrimary = const Color(0xFF17E9C4);

// Text/icons placed directly on brandPrimary (>= 7:1 contrast).
final Color brandOnPrimary = const Color(0xFF06231E);

// Darker aqua for text/icons on light surfaces (>= 4.5:1).
final Color brandPrimaryOnLight = const Color(0xFF0F6B7E);

// Quiet tint of the brand for selected surfaces.
final Color brandPrimaryContainer = const Color(0xFF113B36);

// Text/icon color on primaryContainer.
final Color brandOnPrimaryContainer = const Color(0xFFCFFAF1);

// Secondary / tertiary: muted warm neutrals plus one lamp amber.
final Color secondary = const Color(0xFF8A8175);
final Color secondaryContainer = const Color(0xFF2A2622);
final Color onSecondary = const Color(0xFF14120F);
final Color onSecondaryContainer = const Color(0xFFE7DFD3);

final Color tertiary = const Color(0xFFC9A227);
final Color tertiaryContainer = const Color(0xFF33280F);
final Color onTertiary = const Color(0xFF241C08);
final Color onTertiaryContainer = const Color(0xFFF2DDB0);

// Neutrals: warm graphite, tinted toward the listening-room world.
final Color surface = const Color(0xFF141312);
final Color surfaceBright = const Color(0xFF3A352F);
final Color surfaceContainerLowest = const Color(0xFF0E0D0C);
final Color surfaceContainerLow = const Color(0xFF191715);
final Color surfaceContainer = const Color(0xFF1E1B18);
final Color surfaceContainerHigh = const Color(0xFF282420);
final Color surfaceContainerHighest = const Color(0xFF322E29);

// AMOLED: pure black background, near-black warm surfaces.
final Color amoledSurface = const Color(0xFF000000);
final Color amoledSurfaceLow = const Color(0xFF080706);
final Color amoledSurfaceContainer = const Color(0xFF121110);

// Light theme: warm paper, not blue-white.
final Color lightSurface = const Color(0xFFF7F4EE);
final Color lightSurfaceContainer = const Color(0xFFEFE9DF);

// Text roles.
final Color onSurface = const Color(0xFFEDE7DC);
final Color onSurfaceVariant = const Color(0xFFB3AA9C);

// Outline: muted text/icon and hairline separators.
final Color outline = const Color(0xFF8C8377);
final Color outlineVariant = const Color(0xFF3B3630);

// Background and related.
final Color background = const Color(0xFF141312);
final Color onBackground = const Color(0xFFEDE7DC);

// Inverse surface for dialogs / modals.
final Color inverseSurface = const Color(0xFFE8E2D7);
final Color onInverseSurface = const Color(0xFF1C1916);

// Disabled state.
final Color disabled = const Color(0xFF6E665C);

// Placeholder / temporary states.
final Color placeholder = const Color(0xFF8C8377);

// Indicator / active state.
final Color indicator = const Color(0xFF17E9C4);

// Error / success / warning, toned to sit inside the warm ramp.
final Color error = const Color(0xFFE5484D);
final Color errorContainer = const Color(0xFF3A1618);
final Color onErrorContainer = const Color(0xFFF5C6C7);
final Color success = const Color(0xFF4CC38A);
final Color successContainer = const Color(0xFF12261D);
final Color onSuccessContainer = const Color(0xFFB7EACB);

// Compatibility alias: screens read `AppColors.*`. All values are const so
// they keep working in const constructors.
//
// UI code should prefer `context.colors.*` (from the active [Theme]) so the
// light, dark, AMOLED and system themes apply across the whole app.
class AppColors {
  static const Color primary = Color(0xFF17E9C4);
  static const Color onPrimary = Color(0xFF06231E);
  static const Color primaryContainer = Color(0xFF113B36);
  static const Color onPrimaryContainer = Color(0xFFCFFAF1);
  static const Color primaryOnLight = Color(0xFF0F6B7E);

  static const Color secondary = Color(0xFF8A8175);
  static const Color tertiary = Color(0xFFC9A227);

  static const Color surface = Color(0xFF141312);
  static const Color surfaceBright = Color(0xFF3A352F);
  static const Color lightSurface = Color(0xFFF7F4EE);
  static const Color surfaceContainerLowest = Color(0xFF0E0D0C);
  static const Color surfaceContainerLow = Color(0xFF191715);
  static const Color surfaceContainer = Color(0xFF1E1B18);
  static const Color secondaryContainer = Color(0xFF2A2622);
  static const Color surfaceContainerHigh = Color(0xFF282420);
  static const Color surfaceContainerHighest = Color(0xFF322E29);

  static const Color onSurface = Color(0xFFEDE7DC);
  static const Color onSurfaceVariant = Color(0xFFB3AA9C);
  static const Color tertiaryContainer = Color(0xFF33280F);
  static const Color onSecondaryContainer = Color(0xFFE7DFD3);
  static const Color onTertiaryContainer = Color(0xFFF2DDB0);

  static const Color outline = Color(0xFF8C8377);
  static const Color outlineVariant = Color(0xFF3B3630);

  static const Color background = Color(0xFF141312);
  static const Color onBackground = Color(0xFFEDE7DC);

  static const Color inverseSurface = Color(0xFFE8E2D7);
  static const Color onInverseSurface = Color(0xFF1C1916);

  static const Color disabled = Color(0xFF6E665C);

  static const Color error = Color(0xFFE5484D);
  static const Color errorContainer = Color(0xFF3A1618);
  static const Color onErrorContainer = Color(0xFFF5C6C7);
  static const Color success = Color(0xFF4CC38A);
  static const Color successContainer = Color(0xFF12261D);
  static const Color onSuccessContainer = Color(0xFFB7EACB);
}

/// Theme-derived colors for tokens that Material's [ColorScheme] does not
/// expose directly (success, disabled, aliases).
extension AppSemanticColors on ColorScheme {
  bool get _isLight => brightness == Brightness.light;

  Color get success =>
      _isLight ? const Color(0xFF1B7F55) : const Color(0xFF4CC38A);
  Color get successContainer =>
      _isLight ? const Color(0xFFD7F3E4) : const Color(0xFF12261D);
  Color get onSuccessContainer =>
      _isLight ? const Color(0xFF0C3D27) : const Color(0xFFB7EACB);
  Color get disabled => onSurface.withValues(alpha: 0.38);
  Color get placeholder => onSurfaceVariant;
  Color get indicator => primary;
  Color get primaryOnLight => primary;
  Color get surfaceBright => surfaceContainerHighest;
  Color get background => surface;
  Color get onBackground => onSurface;
}

/// Shortcut to the active theme's color scheme.
extension AppColorsContext on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
}

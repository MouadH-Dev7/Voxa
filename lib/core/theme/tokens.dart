import 'package:flutter/material.dart';

/// Voxa design tokens — Round 22.
///
/// Every screen and shared component should consume these values (or the
/// theme-derived `context.palette` / `context.textStyles`) instead of
/// inventing ad-hoc spacing, radii, colors, or durations.

/// Spacing scale in logical pixels.
class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
}

/// Corner radii.
class AppRadii {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double pill = 999;

  /// Control-sized elements: buttons, inputs, chips that act as controls.
  static const double control = 10;

  /// Cards and list surfaces.
  static const double card = 14;

  /// Sheets, dialogs and large panels.
  static const double sheet = 20;

  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlAll = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));
}

/// Elevation levels (only 0 / 1 / 3 are part of the system).
class AppElevation {
  static const double none = 0;
  static const double low = 1;
  static const double high = 3;

  static const List<BoxShadow> lowShadow = [
    BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
  ];
  static const List<BoxShadow> highShadow = [
    BoxShadow(color: Color(0x4D000000), blurRadius: 16, offset: Offset(0, 6)),
  ];
}

/// Icon sizes.
class AppIconSizes {
  static const double sm = 20;
  static const double md = 24;
  static const double lg = 28;
}

/// Layout constraints.
class AppLayout {
  /// Minimum touch target (Material accessibility guidance).
  static const double minTouchTarget = 48;

  /// Standard list row bounds.
  static const double listRowMin = 56;
  static const double listRowMax = 72;

  /// Maximum readable content width on tablets / landscape.
  static const double maxContentWidth = 720;
}

/// Motion durations.
class AppDurations {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 300);
  static const Duration skeletonPulse = Duration(milliseconds: 850);
  static const Duration pageTransition = Duration(milliseconds: 220);
}

/// Motion curves.
class AppCurves {
  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Curves.easeInOutCubic;
  static const Curve entrance = Curves.easeOut;

  /// Exit curve paired with [standard] for fades and replacements.
  static const Curve exit = Curves.easeInCubic;
}

/// Opacity levels for text/icons and disabled states.
class AppOpacity {
  static const double disabled = 0.38;
  static const double secondary = 0.72;
  static const double scrim = 0.5;
  static const double subtleBorder = 0.5;
}

/// Type scale values (sp) and line heights, tuned for Arabic first.
class AppTypeScale {
  static const double display = 28;
  static const double title = 22;
  static const double section = 18;
  static const double body = 16;
  static const double secondary = 14;
  static const double caption = 13;
  static const double captionMin = 12;

  static const double displayHeight = 1.3;
  static const double titleHeight = 1.35;
  static const double sectionHeight = 1.4;
  static const double bodyHeight = 1.65;
  static const double secondaryHeight = 1.55;
  static const double captionHeight = 1.5;
}

/// Motion helper that collapses durations when the user/system requests
/// reduced animations.
class AppMotion {
  final bool reduce;

  const AppMotion({required this.reduce});

  static AppMotion of(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    return AppMotion(reduce: media?.disableAnimations ?? false);
  }

  Duration duration(Duration base) => reduce ? Duration.zero : base;
}

extension AppMotionContext on BuildContext {
  AppMotion get motion => AppMotion.of(this);
}

/// BRAND COLOR TOKENS — Round 22.
///
/// Primary aqua/turquoise: #17E9C4
/// - Used as the main accent on dark/AMOLED surfaces.
/// - Used as a FILLED surface on light theme (buttons, FAB, chips, selected pill).
/// - onPrimary: very dark teal near-black, >= 7:1 contrast on #17E9C4, used for
///   text/icons placed directly on #17E9C4 background.
/// - primaryOnLight: darker shade of the same hue, >= 4.5:1 for text and >= 3:1
///   for graphics on light surfaces.
/// - primaryContainer: tint of #17E9C4 for background/secondary fills.
/// - onPrimaryContainer: text color on primaryContainer.
class AppBrandColor {
  /// The brand primary aqua, #17E9C4.
  static const Color primary = Color(0xFF17E9C4);

  /// onPrimary: text/icons on top of #17E9C4. Very dark teal/near-black.
  /// Must have >= 7:1 contrast against #17E9C4. Use AppColors.onPrimary.
  static const Color onPrimary = Color(0xFF0F172A);

  /// primaryContainer: quiet tint of the brand for selected surfaces.
  static const Color primaryContainer = Color(0xFF113B36);

  /// onPrimaryContainer: text/icon color on primaryContainer.
  static const Color onPrimaryContainer = Color(0xFFCFFAF1);

  /// primaryOnLight: derived darker aqua for text/icons on light surfaces.
  /// >= 4.5:1 for text, >= 3:1 for graphics on light backgrounds.
  static const Color primaryOnLight = Color(0xFF0F6B7E);

  /// The old brand color (0xFFD0BCFF) used previously — kept for reference
  /// during migration but no longer the active primary.
  static const Color legacyPrimary = Color(0xFFD0BCFF);
}

/// Global semantic colors that reference the brand where appropriate.
///
/// One warm graphite ramp for every surface, three text roles and one accent.
/// The world is a night listening room, so the neutrals lean warm and the
/// amber is kept for the rare "lamp" moment.
class AppColors {
  /// Brand primary aqua — used on dark/AMOLED as accent, on light as filled surface.
  static const Color primary = AppBrandColor.primary;

  /// onPrimary: text/icons on #17E9C4. >= 7:1 contrast.
  static const Color onPrimary = Color(0xFF06231E);

  /// primaryContainer: quiet tint of brand for selected surfaces.
  static const Color primaryContainer = AppBrandColor.primaryContainer;

  /// onPrimaryContainer: text on primaryContainer.
  static const Color onPrimaryContainer = AppBrandColor.onPrimaryContainer;

  /// primaryOnLight: darker aqua for text/icons on light surfaces.
  /// >= 4.5:1 for text, >= 3:1 for graphics.
  static const Color primaryOnLight = AppBrandColor.primaryOnLight;

  /// Secondary / tertiary: muted warm neutrals plus one lamp amber.
  static const Color secondary = Color(0xFF8A8175);
  static const Color secondaryContainer = Color(0xFF2A2622);
  static const Color onSecondary = Color(0xFF14120F);
  static const Color onSecondaryContainer = Color(0xFFE7DFD3);

  static const Color tertiary = Color(0xFFC9A227);
  static const Color tertiaryContainer = Color(0xFF33280F);
  static const Color onTertiary = Color(0xFF241C08);
  static const Color onTertiaryContainer = Color(0xFFF2DDB0);

  /// Error / success / warning — toned to sit inside the warm ramp.
  static const Color error = Color(0xFFE5484D);
  static const Color errorContainer = Color(0xFF3A1618);
  static const Color onErrorContainer = Color(0xFFF5C6C7);
  static const Color success = Color(0xFF4CC38A);
  static const Color successContainer = Color(0xFF12261D);
  static const Color onSuccessContainer = Color(0xFFB7EACB);

  /// Neutrals — warm graphite, tinted toward the listening-room world.
  static const Color surface = Color(0xFF141312);
  static const Color surfaceBright = Color(0xFF3A352F);
  static const Color surfaceContainerLowest = Color(0xFF0E0D0C);
  static const Color surfaceContainerLow = Color(0xFF191715);
  static const Color surfaceContainer = Color(0xFF1E1B18);
  static const Color surfaceContainerHigh = Color(0xFF282420);
  static const Color surfaceContainerHighest = Color(0xFF322E29);

  /// AMOLED-specific: pure black background, near-black warm surfaces.
  static const Color amoledSurface = Color(0xFF000000);
  static const Color amoledSurfaceLow = Color(0xFF080706);
  static const Color amoledSurfaceContainer = Color(0xFF121110);

  /// Light theme surface — warm paper, not blue-white.
  static const Color lightSurface = Color(0xFFF7F4EE);
  static const Color lightSurfaceContainer = Color(0xFFEFE9DF);

  /// onSurface — primary text/icon color on the app's dark surfaces.
  static const Color onSurface = Color(0xFFEDE7DC);
  static const Color onSurfaceVariant = Color(0xFFB3AA9C);

  /// Outline — muted text/icon and hairline divider colors.
  static const Color outline = Color(0xFF8C8377);
  static const Color outlineVariant = Color(0xFF3B3630);

  /// Background and related.
  static const Color background = Color(0xFF141312);
  static const Color onBackground = Color(0xFFEDE7DC);

  /// Inverse surface for dialogs / modals.
  static const Color inverseSurface = Color(0xFFE8E2D7);
  static const Color onInverseSurface = Color(0xFF1C1916);

  /// Disabled state.
  static const Color disabled = Color(0xFF6E665C);

  /// Placeholder / temporary states.
  static const Color placeholder = Color(0xFF8C8377);

  /// Indicator / active state.
  static const Color indicator = AppBrandColor.primary;
}

/// System UI overlay styles per theme.
class SystemUIOverlay {
  /// Status/navigation bar icon brightness for dark theme.
  static const Brightness darkThemeStatusBar = Brightness.light;

  /// Status/navigation bar icon brightness for light theme.
  static const Brightness lightThemeStatusBar = Brightness.dark;

  /// Status/navigation bar icon brightness for AMOLED theme.
  static const Brightness amoledThemeStatusBar = Brightness.light;
}

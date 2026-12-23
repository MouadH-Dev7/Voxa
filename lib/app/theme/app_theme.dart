import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';

import '../../core/theme/tokens.dart';

// Voxa theme factory.
//
// Four visual modes are supported:
// * system (MaterialApp resolves light/dark)
// * light (warm paper)
// * dark (warm graphite, the primary design)
// * AMOLED (pure black background, very dark warm surfaces)
//
// The brand accent is #17E9C4. It marks the primary action, the selection and
// one key figure per screen; surfaces stay on one warm neutral ramp.

class AppTheme {
  static ThemeData dark() => _build(
    brightness: Brightness.dark,
    scheme: const ColorScheme.dark(
      primary: Color(0xFF17E9C4),
      onPrimary: Color(0xFF06231E),
      primaryContainer: Color(0xFF113B36),
      onPrimaryContainer: Color(0xFFCFFAF1),
      secondary: Color(0xFF8A8175),
      onSecondary: Color(0xFF14120F),
      secondaryContainer: Color(0xFF2A2622),
      onSecondaryContainer: Color(0xFFE7DFD3),
      tertiary: Color(0xFFC9A227),
      onTertiary: Color(0xFF241C08),
      tertiaryContainer: Color(0xFF33280F),
      onTertiaryContainer: Color(0xFFF2DDB0),
      error: Color(0xFFE5484D),
      onError: Color(0xFF2B0A0B),
      errorContainer: Color(0xFF3A1618),
      onErrorContainer: Color(0xFFF5C6C7),
      surface: Color(0xFF141312),
      onSurface: Color(0xFFEDE7DC),
      surfaceContainerLowest: Color(0xFF0E0D0C),
      surfaceContainerLow: Color(0xFF191715),
      surfaceContainer: Color(0xFF1E1B18),
      surfaceContainerHigh: Color(0xFF282420),
      surfaceContainerHighest: Color(0xFF322E29),
      onSurfaceVariant: Color(0xFFB3AA9C),
      outline: Color(0xFF8C8377),
      outlineVariant: Color(0xFF3B3630),
      inverseSurface: Color(0xFFE8E2D7),
      onInverseSurface: Color(0xFF1C1916),
    ),
  );

  static ThemeData light() => _build(
    brightness: Brightness.light,
    scheme: const ColorScheme.light(
      primary: Color(0xFF0F6B7E),
      onPrimary: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFFD5F3EE),
      onPrimaryContainer: Color(0xFF083B36),
      secondary: Color(0xFF5E554A),
      onSecondary: Color(0xFFFFFFFF),
      secondaryContainer: Color(0xFFEFE9DF),
      onSecondaryContainer: Color(0xFF1F1B16),
      tertiary: Color(0xFF8A6A1F),
      onTertiary: Color(0xFFFFFFFF),
      tertiaryContainer: Color(0xFFF4E5C6),
      onTertiaryContainer: Color(0xFF2C2003),
      error: Color(0xFFDC2626),
      onError: Color(0xFFFFFFFF),
      errorContainer: Color(0xFFFBE3E3),
      onErrorContainer: Color(0xFF5C1515),
      surface: Color(0xFFF7F4EE),
      onSurface: Color(0xFF1F1B16),
      surfaceContainerLowest: Color(0xFFFFFFFF),
      surfaceContainerLow: Color(0xFFFDFBF7),
      surfaceContainer: Color(0xFFFFFFFF),
      surfaceContainerHigh: Color(0xFFEFE9DF),
      surfaceContainerHighest: Color(0xFFE6DFD3),
      onSurfaceVariant: Color(0xFF5E554A),
      outline: Color(0xFF7B7266),
      outlineVariant: Color(0xFFD8D1C4),
      inverseSurface: Color(0xFF1F1B16),
      onInverseSurface: Color(0xFFF7F4EE),
    ),
  );

  /// Pure-black theme for OLED panels. Surfaces stay nearly black while text
  /// keeps the same contrast ratios as the regular dark theme.
  static ThemeData amoled() => _build(
    brightness: Brightness.dark,
    scheme: const ColorScheme.dark(
      primary: Color(0xFF17E9C4),
      onPrimary: Color(0xFF06231E),
      primaryContainer: Color(0xFF113B36),
      onPrimaryContainer: Color(0xFFCFFAF1),
      secondary: Color(0xFF8A8175),
      onSecondary: Color(0xFF14120F),
      secondaryContainer: Color(0xFF1F1D1A),
      onSecondaryContainer: Color(0xFFE7DFD3),
      tertiary: Color(0xFFC9A227),
      onTertiary: Color(0xFF241C08),
      tertiaryContainer: Color(0xFF2A2109),
      onTertiaryContainer: Color(0xFFF2DDB0),
      error: Color(0xFFE5484D),
      onError: Color(0xFF2B0A0B),
      errorContainer: Color(0xFF2A1012),
      onErrorContainer: Color(0xFFF5C6C7),
      surface: Color(0xFF000000),
      onSurface: Color(0xFFEDE7DC),
      surfaceContainerLowest: Color(0xFF000000),
      surfaceContainerLow: Color(0xFF080706),
      surfaceContainer: Color(0xFF121110),
      surfaceContainerHigh: Color(0xFF1C1A17),
      surfaceContainerHighest: Color(0xFF272420),
      onSurfaceVariant: Color(0xFFB3AA9C),
      outline: Color(0xFF8C8377),
      outlineVariant: Color(0xFF34302B),
      inverseSurface: Color(0xFFE8E2D7),
      onInverseSurface: Color(0xFF1C1916),
    ),
  );

  static ThemeData _build({
    required Brightness brightness,
    required ColorScheme scheme,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: 'IBMPlexSansArabic',
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      splashFactory: InkSparkle.splashFactory,
    );
    final textTheme = _textTheme(base.textTheme, scheme);
    final isDark = brightness == Brightness.dark;
    final radiusControl = BorderRadius.circular(AppRadii.control);
    final radiusCard = BorderRadius.circular(AppRadii.card);
    final radiusSheet = BorderRadius.circular(AppRadii.sheet);
    final hairline = BorderSide(
      color: scheme.outlineVariant.withValues(alpha: isDark ? 1 : 0.9),
      width: 1,
    );

    return base.copyWith(
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: scheme.onSurface,
        titleTextStyle: textTheme.titleLarge,
        centerTitle: false,
      ),
      cardColor: scheme.surfaceContainer,
      cardTheme: CardThemeData(
        color: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: radiusCard),
      ),
      dividerColor: scheme.outlineVariant,
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      iconTheme: IconThemeData(
        color: scheme.onSurfaceVariant,
        size: AppIconSizes.md,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        minVerticalPadding: AppSpacing.sm,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        shape: RoundedRectangleBorder(borderRadius: radiusControl),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: scheme.surfaceContainerLow,
        modalBarrierColor: Colors.black.withValues(alpha: AppOpacity.scrim),
        dragHandleColor: scheme.outlineVariant,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadii.sheet),
          ),
        ),
        showDragHandle: true,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: radiusSheet),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        textStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(borderRadius: radiusCard),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark
            ? scheme.surfaceContainerHighest
            : scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: isDark ? scheme.onSurface : scheme.onInverseSurface,
          fontSize: AppTypeScale.body,
        ),
        actionTextColor: scheme.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: radiusControl),
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.surfaceContainerHighest,
        ),
        trackOutlineColor: WidgetStateProperty.all(scheme.outlineVariant),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        selectedColor: scheme.primaryContainer,
        disabledColor: scheme.surfaceContainerHighest,
        labelStyle: textTheme.labelMedium,
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: scheme.onPrimaryContainer,
        ),
        side: hairline,
        shape: RoundedRectangleBorder(borderRadius: radiusControl),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, AppLayout.minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.md,
          ),
          shape: RoundedRectangleBorder(borderRadius: radiusControl),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, AppLayout.minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.md,
          ),
          side: hairline,
          foregroundColor: scheme.onSurface,
          shape: RoundedRectangleBorder(borderRadius: radiusControl),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          foregroundColor: scheme.primary,
          shape: RoundedRectangleBorder(borderRadius: radiusControl),
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size.square(AppLayout.minTouchTarget),
          iconSize: AppIconSizes.md,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        border: OutlineInputBorder(
          borderRadius: radiusControl,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radiusControl,
          borderSide: hairline,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radiusControl,
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radiusControl,
          borderSide: BorderSide(color: scheme.error, width: 1),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: scheme.surfaceContainerHighest,
        linearMinHeight: 4,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.onSurface,
        unselectedLabelColor: scheme.onSurfaceVariant,
        labelStyle: textTheme.labelLarge,
        unselectedLabelStyle: textTheme.labelLarge,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: scheme.primary, width: 2),
          insets: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        ),
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: Colors.transparent,
        overlayColor: WidgetStateProperty.all(
          scheme.primary.withValues(alpha: 0.08),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.surfaceContainerHigh,
        elevation: 0,
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w500 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          );
        }),
      ),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
    );
  }

  /// One Arabic-first type scale: few sizes, weights 400/500 (600 rare), and
  /// line heights that leave room for Arabic dots and vowel marks.
  static TextTheme _textTheme(TextTheme base, ColorScheme scheme) {
    TextStyle? style(
      TextStyle? source,
      double size,
      double height,
      FontWeight weight, {
      Color? color,
      double? letterSpacing = 0,
    }) {
      return source?.copyWith(
        fontSize: size,
        height: height,
        fontWeight: weight,
        color: color ?? scheme.onSurface,
        letterSpacing: letterSpacing,
        fontFamily: 'IBMPlexSansArabic',
      );
    }

    return base.copyWith(
      displayLarge: style(
        base.displayLarge,
        AppTypeScale.display,
        AppTypeScale.displayHeight,
        FontWeight.w500,
      ),
      displayMedium: style(
        base.displayMedium,
        AppTypeScale.display,
        AppTypeScale.displayHeight,
        FontWeight.w500,
      ),
      headlineLarge: style(
        base.headlineLarge,
        AppTypeScale.title,
        AppTypeScale.titleHeight,
        FontWeight.w500,
      ),
      headlineMedium: style(
        base.headlineMedium,
        AppTypeScale.title,
        AppTypeScale.titleHeight,
        FontWeight.w500,
      ),
      titleLarge: style(
        base.titleLarge,
        AppTypeScale.title,
        AppTypeScale.titleHeight,
        FontWeight.w500,
      ),
      titleMedium: style(
        base.titleMedium,
        AppTypeScale.section,
        AppTypeScale.sectionHeight,
        FontWeight.w500,
      ),
      titleSmall: style(
        base.titleSmall,
        AppTypeScale.body,
        AppTypeScale.bodyHeight,
        FontWeight.w500,
      ),
      bodyLarge: style(
        base.bodyLarge,
        AppTypeScale.body,
        AppTypeScale.bodyHeight,
        FontWeight.w400,
      ),
      bodyMedium: style(
        base.bodyMedium,
        AppTypeScale.body,
        AppTypeScale.bodyHeight,
        FontWeight.w400,
      ),
      bodySmall: style(
        base.bodySmall,
        AppTypeScale.caption,
        AppTypeScale.captionHeight,
        FontWeight.w400,
        color: scheme.onSurfaceVariant,
      ),
      labelLarge: style(
        base.labelLarge,
        AppTypeScale.body,
        AppTypeScale.secondaryHeight,
        FontWeight.w500,
      ),
      labelMedium: style(
        base.labelMedium,
        AppTypeScale.secondary,
        AppTypeScale.secondaryHeight,
        FontWeight.w500,
      ),
      labelSmall: style(
        base.labelSmall,
        AppTypeScale.caption,
        AppTypeScale.captionHeight,
        FontWeight.w500,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}

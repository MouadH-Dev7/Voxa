import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'theme/app_theme.dart';
import 'localization/app_strings.dart';
import '../providers/settings_provider.dart';
import '../features/home/screens/home_shell.dart';
import '../features/splash/screens/splash_screen.dart';

class VoxaApp extends StatelessWidget {
  /// Optional override for the root screen; used by tests. Defaults to the
  /// real [HomeShell].
  final Widget? home;

  /// Used by the share coordinator to open the Import Center from an intent.
  final GlobalKey<NavigatorState>? navigatorKey;

  /// Used to show share feedback without blocking navigation.
  final GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;

  const VoxaApp({
    super.key,
    this.home,
    this.navigatorKey,
    this.scaffoldMessengerKey,
  });

  /// Determines the ThemeData to use based on settings.
  ThemeData _themeForSettings(
    SettingsProvider sp,
    Brightness platformBrightness,
  ) {
    switch (sp.appearanceMode) {
      case 'amoled':
        return AppTheme.amoled();
      case 'light':
        return AppTheme.light();
      case 'system':
        return platformBrightness == Brightness.dark
            ? AppTheme.dark()
            : AppTheme.light();
      case 'dark':
      default:
        return AppTheme.dark();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final platformBrightness = MediaQueryData.fromView(View.of(context))
        .platformBrightness;
    final theme = _themeForSettings(settings, platformBrightness);

    return MaterialApp(
      title: 'Voxa',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: theme,
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.light, // deprecated when providing theme directly
      locale: settings.locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('fr')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        AppStrings.currentLanguage = Localizations.localeOf(context)
            .languageCode;
        Widget content = child ?? const SizedBox.shrink();
        // "Reduce animations" forces animations off for the whole app; the
        // system accessibility setting is always respected via MediaQuery.
        if (settings.settings.reduceAnimations) {
          final media = MediaQuery.maybeOf(context);
          if (media != null && !media.disableAnimations) {
            content = MediaQuery(
              data: media.copyWith(disableAnimations: true),
              child: content,
            );
          }
        }
        return content;
      },
      home: home ?? const SplashScreen(),
    );
  }
}

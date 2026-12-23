import 'package:flutter/widgets.dart' as flutter;

import 'app_strings.dart';

export 'app_strings.dart';

final RegExp _rtlStrongChar = RegExp(
  r'[\u05D0-\u05EA\u0620-\u064A\u066E-\u06D3\u06D5\u06EE\u06EF'
  r'\u06FA-\u06FC\u06FF\u0750-\u077F\u08A0-\u08FF'
  r'\uFB1D-\uFDFF\uFE70-\uFEFC]',
);
final RegExp _ltrStrongChar = RegExp(r'[A-Za-z\u00C0-\u024F\u0370-\u058F]');

/// Resolves the reading direction of user/display text from its first strong
/// directional character (Arabic/Hebrew → RTL, Latin and other LTR scripts →
/// LTR). Text with no strong character keeps the ambient [fallback].
flutter.TextDirection textDirectionForContent(
  String? value,
  flutter.TextDirection fallback,
) {
  if (value == null || value.isEmpty) return fallback;
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    if (_rtlStrongChar.hasMatch(char)) return flutter.TextDirection.rtl;
    if (_ltrStrongChar.hasMatch(char)) return flutter.TextDirection.ltr;
  }
  return fallback;
}

String tr(flutter.BuildContext context, String value) {
  // Register a dependency on Localizations so widgets rebuild when the app
  // language changes, but resolve the active language from AppStrings (synced
  // by VoxaApp from the user's settings). This keeps standalone widgets — and
  // tests that mount them in a bare MaterialApp — on the app's default
  // language instead of the host platform locale.
  flutter.Localizations.maybeLocaleOf(context);
  return AppStrings.current(value);
}

/// Displays Voxa labels in the active locale while preserving Text styling.
class Text extends flutter.Text {
  /// When true, the paragraph direction comes from the displayed content
  /// instead of the app language (e.g. Arabic titles RTL inside an English
  /// interface, Latin titles LTR inside an Arabic interface).
  final bool autoDirection;

  const Text(
    super.data, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.selectionColor,
    this.autoDirection = false,
  });

  @override
  flutter.Widget build(flutter.BuildContext context) {
    // Depend on Localizations so a language switch rebuilds this label.
    flutter.Localizations.maybeLocaleOf(context);
    final language = AppStrings.currentLanguage;
    final translated = AppStrings.translate(data ?? '', language);
    final translatedSemantics = semanticsLabel == null
        ? null
        : AppStrings.translate(semanticsLabel!, language);
    final ambientDirection =
        flutter.Directionality.maybeOf(context) ?? flutter.TextDirection.ltr;
    final needsTranslation =
        translated != data || translatedSemantics != semanticsLabel;
    if (!needsTranslation) {
      if (!autoDirection) return super.build(context);
      final resolvedDirection = textDirectionForContent(
        translated,
        ambientDirection,
      );
      if (resolvedDirection == ambientDirection) {
        return super.build(context);
      }
      // Wrap the built paragraph in a Directionality so the title follows its
      // own script without nesting a second Text widget in the tree.
      return flutter.Directionality(
        textDirection: resolvedDirection,
        child: super.build(context),
      );
    }
    final resolvedDirection = autoDirection
        ? textDirectionForContent(translated, ambientDirection)
        : textDirection;
    return flutter.Text(
      translated,
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: resolvedDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      // ignore: deprecated_member_use
      textScaleFactor: textScaleFactor,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: translatedSemantics,
      semanticsIdentifier: semanticsIdentifier,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}

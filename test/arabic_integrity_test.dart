import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxa/app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import 'package:voxa/app/app.dart';
import 'package:voxa/core/services/storage_service.dart';
import 'package:voxa/providers/settings_provider.dart';

/// Characters that only appear in Voxa's sources when UTF-8 Arabic text has
/// been mis-decoded as Windows-1252/Latin-1 (e.g. "Ø§Ù„" or "Ã...").
const _mojibakeMarkers = <String>[
  '\u00D8', // Ø
  '\u00D9', // Ù
  '\u00C3', // Ã
  '\u00C2', // Â
  '\u00F0', // ð
  '\uFFFD', // replacement character
];

List<File> _dartFiles(String root) {
  final dir = Directory(root);
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();
}

void main() {
  test('all lib sources are valid UTF-8 and contain no mojibake markers', () {
    final files = _dartFiles('lib');
    expect(files, isNotEmpty);

    final violations = <String>[];
    for (final file in files) {
      // Strict decoding throws if the file is not valid UTF-8.
      final text = utf8.decode(file.readAsBytesSync());
      for (final marker in _mojibakeMarkers) {
        if (text.contains(marker)) {
          violations.add(
            '${file.path}: contains U+${marker.codeUnitAt(0).toRadixString(16)}',
          );
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('key Arabic UI labels are present and readable', () {
    final all = _dartFiles('lib')
        .map((f) => utf8.decode(f.readAsBytesSync()))
        .join('\n');

    const labels = <String>[
      'الاستيراد',
      'المكتبة',
      'بحث',
      'الإعدادات',
      'قائمة الانتظار',
      'المفضلة',
      'مؤقت النوم',
      'معدل الصوت',
      'مكتبتك المرئية في مكان واحد',
      'إلغاء',
      'فنان غير معروف',
      'ألبوم غير معروف',
    ];
    for (final label in labels) {
      expect(
        all.contains(label),
        isTrue,
        reason: 'Missing Arabic label: $label',
      );
    }
  });

  test(
    'Arabic labels contain valid Arabic Unicode and no replacement chars',
    () {
      const sample = ['الاستيراد', 'المكتبة', 'بحث', 'الإعدادات'];
      for (final label in sample) {
        expect(label.contains('\uFFFD'), isFalse);
        expect(RegExp(r'[\u0600-\u06FF]').hasMatch(label), isTrue);
        expect(RegExp(r'[\u00C0-\u00FF]').hasMatch(label), isFalse);
      }
    },
  );

  test('theme uses the bundled IBM Plex Sans Arabic family', () {
    final dark = AppTheme.dark();
    final light = AppTheme.light();
    expect(dark.textTheme.bodyMedium?.fontFamily, 'IBMPlexSansArabic');
    expect(light.textTheme.bodyMedium?.fontFamily, 'IBMPlexSansArabic');
  });

  test('IBM Plex fonts are bundled locally and declared in pubspec', () {
    const required = <String>[
      'assets/fonts/IBMPlexSansArabic-Light.ttf',
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-SemiBold.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
      'assets/fonts/IBMPlexMono-Regular.ttf',
      'assets/fonts/IBMPlexMono-Medium.ttf',
    ];
    for (final path in required) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: 'Missing font file $path');
      expect(file.lengthSync(), greaterThan(10000));
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec.contains('IBMPlexSansArabic'), isTrue);
    expect(pubspec.contains('IBMPlexMono'), isTrue);
  });

  testWidgets('VoxaApp renders right-to-left with Arabic locale', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    await storage.init();

    TextDirection? direction;
    Locale? locale;
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => SettingsProvider(storage)..load(),
        child: VoxaApp(
          home: Builder(
            builder: (context) {
              direction = Directionality.of(context);
              locale = Localizations.localeOf(context);
              return const Scaffold(body: Text('اختبار'));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(direction, TextDirection.rtl);
    expect(locale, const Locale('ar'));
    expect(find.text('اختبار'), findsOneWidget);
  });
}

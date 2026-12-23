import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:voxa/features/home/screens/home_shell.dart';

void main() {
  test('bottom navigation has four destinations and no Search tab', () {
    expect(meloNavDestinations, hasLength(4));
    expect(meloNavDestinations.map((d) => d.label), [
      'المكتبة',
      'الاستيراد',
      'الفيديو',
      'الإعدادات',
    ]);
    expect(meloNavDestinations.any((d) => d.label == 'بحث'), isFalse);
    // The app must open on the sound library, not the import/downloads page.
    expect(meloNavDestinations.any((d) => d.label == 'الرئيسية'), isFalse);
    expect(meloNavDestinations.first.icon, Icons.library_music_rounded);
    expect(meloNavDestinations.last.icon, Icons.settings_rounded);
  });
}

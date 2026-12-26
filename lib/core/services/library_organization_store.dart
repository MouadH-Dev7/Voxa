import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class LibraryFolderRules {
  final List<String> included;
  final List<String> excluded;

  const LibraryFolderRules({
    this.included = const [],
    this.excluded = const [],
  });
}

/// Persists folder scan rules and duplicate entries the user merged away.
class LibraryOrganizationStore {
  static const String _foldersKey = 'library_folder_rules_v1';
  static const String _suppressedKey = 'library_suppressed_duplicates_v1';

  static List<String> _cleanList(dynamic value) {
    if (value is! List) return const [];
    return value
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
  }

  static Future<LibraryFolderRules> loadFolderRules() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_foldersKey);
      if (raw == null || raw.isEmpty) return const LibraryFolderRules();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const LibraryFolderRules();
      return LibraryFolderRules(
        included: _cleanList(decoded['included']),
        excluded: _cleanList(decoded['excluded']),
      );
    } catch (_) {
      return const LibraryFolderRules();
    }
  }

  static Future<void> saveFolderRules({
    required Iterable<String> included,
    required Iterable<String> excluded,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final inc = _cleanList(included.toList());
      final exc = _cleanList(excluded.toList());
      if (inc.isEmpty && exc.isEmpty) {
        await prefs.remove(_foldersKey);
        return;
      }
      await prefs.setString(
        _foldersKey,
        jsonEncode({'included': inc, 'excluded': exc}),
      );
    } catch (_) {
      // Folder rules are best effort; scanning still works without them.
    }
  }

  static Future<Set<String>> loadSuppressedDuplicates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_suppressedKey);
      if (raw == null || raw.isEmpty) return <String>{};
      final decoded = jsonDecode(raw);
      return _cleanList(decoded).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> saveSuppressedDuplicates(Iterable<String> keys) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final clean = _cleanList(keys.toList());
      if (clean.isEmpty) {
        await prefs.remove(_suppressedKey);
      } else {
        await prefs.setString(_suppressedKey, jsonEncode(clean));
      }
    } catch (_) {
      // Duplicate suppressions are best effort.
    }
  }
}

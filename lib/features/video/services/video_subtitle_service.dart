import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// A file chosen through SAF. The original document is never moved or edited.
class PickedSubtitleFile {
  final String name;
  final Uint8List bytes;

  const PickedSubtitleFile({required this.name, required this.bytes});
}

/// Decoded subtitle text ready to be handed to the engine.
class ExternalSubtitleDocument {
  final String name;
  final String text;

  const ExternalSubtitleDocument({required this.name, required this.text});
}

class VideoSubtitleException implements Exception {
  final String userMessage;
  final String? debugMessage;

  const VideoSubtitleException(this.userMessage, {this.debugMessage});

  @override
  String toString() => 'VideoSubtitleException: ${debugMessage ?? userMessage}';
}

/// Thin boundary around the platform's document picker.
abstract class ExternalSubtitlePicker {
  Future<PickedSubtitleFile?> pick();
}

/// Android SAF picker. `file_picker` uses ACTION_OPEN_DOCUMENT and copies the
/// selected document into the app cache; no broad storage permission is needed.
class SafExternalSubtitlePicker implements ExternalSubtitlePicker {
  const SafExternalSubtitlePicker();

  static const supportedExtensions = ['srt', 'ass', 'ssa', 'vtt', 'webvtt'];

  @override
  Future<PickedSubtitleFile?> pick() async {
    // `pickFile` opens the platform document picker (Android SAF
    // ACTION_OPEN_DOCUMENT). The original document is never modified.
    final file = await FilePicker.pickFile(
      dialogTitle: 'اختر ملف ترجمة',
      type: FileType.custom,
      allowedExtensions: supportedExtensions,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return PickedSubtitleFile(name: file.name, bytes: bytes);
  }
}

String _decodeUtf8(Uint8List bytes) => utf8.decode(bytes);

/// Validates and decodes external subtitle files off the UI isolate.
class VideoSubtitleService {
  final ExternalSubtitlePicker picker;
  static const maxBytes = 5 * 1024 * 1024;

  const VideoSubtitleService({required this.picker});

  Future<ExternalSubtitleDocument?> importDocument() async {
    final picked = await picker.pick();
    if (picked == null) return null;
    return decode(picked);
  }

  Future<ExternalSubtitleDocument> decode(PickedSubtitleFile file) async {
    final dot = file.name.lastIndexOf('.');
    final extension = dot < 0 ? '' : file.name.substring(dot + 1).toLowerCase();
    if (!SafExternalSubtitlePicker.supportedExtensions.contains(extension)) {
      throw VideoSubtitleException(
        'صيغة الترجمة غير مدعومة. استخدم SRT أو ASS أو SSA أو WebVTT.',
        debugMessage: 'unsupported subtitle extension: $extension',
      );
    }
    if (file.bytes.isEmpty) {
      throw const VideoSubtitleException('ملف الترجمة فارغ.');
    }
    if (file.bytes.length > maxBytes) {
      throw const VideoSubtitleException('ملف الترجمة كبير جدًا.');
    }

    final String text;
    try {
      text = await compute(_decodeUtf8, file.bytes);
    } on FormatException catch (error) {
      throw VideoSubtitleException(
        'تعذر قراءة الترجمة. تأكد أن الملف محفوظ بترميز UTF-8.',
        debugMessage: '$error',
      );
    }
    final cleaned = text.startsWith('\uFEFF') ? text.substring(1) : text;
    if (cleaned.trim().isEmpty) {
      throw const VideoSubtitleException('ملف الترجمة لا يحتوي على محتوى.');
    }
    if (_looksBinary(cleaned)) {
      throw const VideoSubtitleException('ملف الترجمة غير صالح.');
    }
    if (!_hasSubtitleMarkers(cleaned)) {
      throw const VideoSubtitleException(
        'تعذر التعرف على محتوى الترجمة.',
        debugMessage: 'no cue or script markers found',
      );
    }
    return ExternalSubtitleDocument(name: file.name, text: cleaned);
  }

  static bool _looksBinary(String text) {
    var bad = 0;
    var checked = 0;
    for (final unit in text.codeUnits) {
      if (unit == 10 || unit == 13 || unit == 9) continue;
      checked++;
      if (unit < 32 && unit != 27) bad++;
      if (unit == 65535) bad++;
    }
    return checked > 0 && bad / checked > 0.05;
  }

  static bool _hasSubtitleMarkers(String text) {
    final lower = text.toLowerCase();
    return lower.contains('-->') ||
        lower.contains('dialogue:') ||
        lower.contains('[script info]') ||
        lower.contains('webvtt');
  }
}

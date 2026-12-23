import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'import_failure.dart';

/// Structured diagnostic log entry for debug builds (with secrets redacted).
class ImportDiagnosticEntry {
  final DateTime timestamp;
  final String? jobId;
  final String stage;
  final String operation;
  final String? sourceType;
  final String? exceptionType;
  final String message;
  final int? httpStatus;
  final String? stackTrace;

  const ImportDiagnosticEntry({
    required this.timestamp,
    this.jobId,
    required this.stage,
    required this.operation,
    this.sourceType,
    this.exceptionType,
    required this.message,
    this.httpStatus,
    this.stackTrace,
  });

  String formatLines() {
    final buffer = StringBuffer()
      ..writeln('[${timestamp.toIso8601String()}] stage=$stage op=$operation')
      ..writeln(
        '  jobId=${jobId ?? "-"} sourceType=${sourceType ?? "-"} '
        'httpStatus=${httpStatus ?? "-"} type=${exceptionType ?? "-"}',
      )
      ..writeln('  message: $message');
    if (stackTrace != null && stackTrace!.trim().isNotEmpty) {
      buffer.writeln('  stackTrace:\n$stackTrace');
    }
    return buffer.toString();
  }
}

/// Debug-only diagnostic logger that strips credentials, tokens, cookies, and
/// sensitive query parameters before printing or buffering diagnostics.
class ImportLogger {
  ImportLogger._();

  static const int _maxEntries = 100;
  static final ListQueue<ImportDiagnosticEntry> _entries =
      ListQueue<ImportDiagnosticEntry>();

  static const Set<String> _sensitiveQueryKeys = {
    'token',
    'access_token',
    'refresh_token',
    'id_token',
    'auth',
    'authorization',
    'sig',
    'signature',
    'lsig',
    's',
    'n',
    'key',
    'api_key',
    'apikey',
    'secret',
    'password',
    'passwd',
    'cookie',
    'cookies',
    'session',
    'sid',
    'expires',
    'expire',
    'credential',
    'x-amz-signature',
    'x-amz-credential',
    'x-amz-security-token',
    'x-goog-signature',
    'x-goog-credential',
    'sparams',
    'policy',
    'email',
    'user',
  };

  static final RegExp _urlPattern = RegExp(
    r'https?://[^\s<>"\x27)\]}]+',
    caseSensitive: false,
  );
  static final RegExp _headerSecretPattern = RegExp(
    r'(authorization|cookie|set-cookie|x-api-key|proxy-authorization)\s*[:=]\s*[^\r\n,;]+',
    caseSensitive: false,
  );
  static final RegExp _bearerPattern = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _keyValueSecretPattern = RegExp(
    r'\b(token|access_token|refresh_token|password|passwd|secret|api_key|apikey|cookie|session_id|sid)\s*[:=]\s*[^\s,;]+',
    caseSensitive: false,
  );

  /// Returns a list of recent diagnostic entries (newest first).
  static List<ImportDiagnosticEntry> get entries =>
      _entries.toList(growable: false).reversed.toList(growable: false);

  static void clear() => _entries.clear();

  /// Redacts sensitive query parameters from a URL while keeping host and path.
  static String redactUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return redactText(rawUrl);
    }
    return _sanitizeUri(uri);
  }

  /// Redacts URLs, headers, Bearer tokens, and secret key-value pairs from text.
  static String redactText(String input) {
    if (input.isEmpty) return input;
    var out = input.replaceAllMapped(_urlPattern, (m) {
      final raw = m.group(0)!;
      final uri = Uri.tryParse(raw);
      if (uri == null || !uri.hasScheme) return raw;
      return _sanitizeUri(uri);
    });
    out = out.replaceAllMapped(
      _headerSecretPattern,
      (m) => '${m.group(1)}: [REDACTED]',
    );
    out = out.replaceAll(_bearerPattern, 'Bearer [REDACTED]');
    out = out.replaceAllMapped(
      _keyValueSecretPattern,
      (m) => '${m.group(1)}=[REDACTED]',
    );
    return out;
  }

  static String _sanitizeUri(Uri uri) {
    if (uri.queryParameters.isEmpty && uri.userInfo.isEmpty) {
      return uri.toString();
    }
    final sanitizedQuery = <String, String>{};
    uri.queryParameters.forEach((key, value) {
      final lower = key.toLowerCase();
      if (_sensitiveQueryKeys.contains(lower) ||
          lower.contains('token') ||
          lower.contains('secret') ||
          lower.contains('sig') ||
          lower.contains('auth') ||
          lower.contains('key') ||
          lower.contains('cookie')) {
        sanitizedQuery[key] = 'REDACTED';
      } else {
        sanitizedQuery[key] = value;
      }
    });
    return uri
        .replace(
          userInfo: uri.userInfo.isNotEmpty ? 'REDACTED' : null,
          queryParameters: sanitizedQuery.isEmpty ? null : sanitizedQuery,
        )
        .toString();
  }

  static void logFailure(
    ImportFailure failure, {
    String? jobId,
    String operation = 'import',
    String? sourceType,
  }) {
    final redactedMsg = redactText(failure.debugMessage);
    final redactedTrace = failure.stackTrace == null
        ? null
        : redactText(failure.stackTrace!);
    _record(
      ImportDiagnosticEntry(
        timestamp: failure.timestamp,
        jobId: jobId,
        stage: failure.stage,
        operation: operation,
        sourceType: sourceType,
        exceptionType: failure.originalExceptionType,
        message: '[${failure.code.wireName}] $redactedMsg',
        httpStatus: failure.httpStatus,
        stackTrace: redactedTrace,
      ),
    );
  }

  static void logError({
    String? jobId,
    required String stage,
    required String operation,
    String? sourceType,
    required Object error,
    StackTrace? stackTrace,
    int? httpStatus,
  }) {
    final redactedMsg = redactText(error.toString());
    final redactedTrace = stackTrace == null
        ? null
        : redactText(stackTrace.toString());
    _record(
      ImportDiagnosticEntry(
        timestamp: DateTime.now(),
        jobId: jobId,
        stage: stage,
        operation: operation,
        sourceType: sourceType,
        exceptionType: error.runtimeType.toString(),
        message: redactedMsg,
        httpStatus: httpStatus,
        stackTrace: redactedTrace,
      ),
    );
  }

  static void logInfo({
    String? jobId,
    required String stage,
    required String operation,
    String? sourceType,
    required String message,
    int? httpStatus,
  }) {
    _record(
      ImportDiagnosticEntry(
        timestamp: DateTime.now(),
        jobId: jobId,
        stage: stage,
        operation: operation,
        sourceType: sourceType,
        message: redactText(message),
        httpStatus: httpStatus,
      ),
    );
  }

  static void _record(ImportDiagnosticEntry entry) {
    if (_entries.length >= _maxEntries) {
      _entries.removeFirst();
    }
    _entries.addLast(entry);
    if (kDebugMode) {
      debugPrint('[Voxa_IMPORT] ${entry.formatLines()}');
    }
  }

  /// Builds a copyable, secret-redacted diagnostic report for Debug builds.
  static String buildRedactedReport() {
    if (_entries.isEmpty) {
      return 'لا توجد سجلات تشخيصية مسجلة حتى الآن.';
    }
    final buffer = StringBuffer()
      ..writeln('=== Voxa Import Diagnostic Report ===')
      ..writeln('Generated: ${DateTime.now().toIso8601String()}')
      ..writeln('Entries: ${_entries.length}')
      ..writeln();
    for (final entry in entries) {
      buffer.writeln(entry.formatLines());
    }
    return redactText(buffer.toString());
  }
}

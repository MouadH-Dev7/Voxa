/// Machine-readable classification of every import/download failure.
enum ImportErrorCode {
  invalidShare('invalid_share'),
  invalidUrl('invalid_url'),
  unsupportedSource('unsupported_source'),
  unsupportedFormat('unsupported_format'),
  metadataResolutionFailed('metadata_resolution_failed'),
  networkUnavailable('network_unavailable'),
  connectionTimeout('connection_timeout'),
  remoteHttpError('remote_http_error'),
  permissionDenied('permission_denied'),
  insufficientStorage('insufficient_storage'),
  downloadInterrupted('download_interrupted'),
  corruptedMedia('corrupted_media'),
  conversionFailed('conversion_failed'),
  mediaStoreFailed('media_store_failed'),
  indexingFailed('indexing_failed'),
  unknownError('unknown_error');

  final String wireName;
  const ImportErrorCode(this.wireName);

  static ImportErrorCode fromWireName(String? value) {
    for (final code in values) {
      if (code.wireName == value || code.name == value) {
        return code;
      }
    }
    return ImportErrorCode.unknownError;
  }
}

/// Structured, diagnosable failure model replacing generic catch-all strings.
class ImportFailure {
  final ImportErrorCode code;
  final String stage;
  final String userMessage;
  final String debugMessage;
  final String originalExceptionType;
  final bool isRetryable;
  final DateTime timestamp;
  final int? httpStatus;
  final String? stackTrace;

  ImportFailure({
    required this.code,
    required this.stage,
    required this.userMessage,
    required this.debugMessage,
    required this.originalExceptionType,
    required this.isRetryable,
    DateTime? timestamp,
    this.httpStatus,
    this.stackTrace,
  }) : timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toMap() => {
    'code': code.wireName,
    'stage': stage,
    'userMessage': userMessage,
    'debugMessage': debugMessage,
    'originalExceptionType': originalExceptionType,
    'isRetryable': isRetryable,
    'timestamp': timestamp.millisecondsSinceEpoch,
    if (httpStatus != null) 'httpStatus': httpStatus,
    if (stackTrace != null) 'stackTrace': stackTrace,
  };

  factory ImportFailure.fromMap(Map<String, dynamic> map) {
    return ImportFailure(
      code: ImportErrorCode.fromWireName(map['code'] as String?),
      stage: (map['stage'] ?? 'unknown').toString(),
      userMessage: (map['userMessage'] ?? 'حدث خطأ غير متوقع أثناء الاستيراد.')
          .toString(),
      debugMessage: (map['debugMessage'] ?? '').toString(),
      originalExceptionType: (map['originalExceptionType'] ?? 'Unknown')
          .toString(),
      isRetryable: (map['isRetryable'] as bool?) ?? false,
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (map['timestamp'] as num?)?.toInt() ?? 0,
      ),
      httpStatus: (map['httpStatus'] as num?)?.toInt(),
      stackTrace: map['stackTrace'] as String?,
    );
  }
}

/// Exception carrying an [ImportFailure] and optional preserved stack trace.
class ImportException implements Exception {
  final ImportFailure failure;

  const ImportException(this.failure);

  @override
  String toString() => failure.userMessage;
}

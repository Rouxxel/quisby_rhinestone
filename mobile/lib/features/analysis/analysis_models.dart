import 'dart:typed_data';

import 'package:quisby_rhinestone/core/risk_level.dart';

/// Backend analysis lifecycle states, mirrored from the API contract.
enum AnalysisStatus {
  queued,
  running,
  completed,
  failed,
  expired,
  rejected,
  unknown;

  static AnalysisStatus parse(Object? value) =>
      AnalysisStatus.values.where((status) => status.name == value).firstOrNull ?? AnalysisStatus.unknown;

  bool get isTerminal => this != queued && this != running;
}

/// Tolerant view over the analysis JSON: unknown fields are ignored, missing
/// or mistyped fields become `null`, and the raw map is kept for the local copy.
class AnalysisSnapshot {
  const new(this.json);

  final Map<String, Object?> json;

  String get analysisId => _string('analysisId') ?? '';
  AnalysisStatus get status => AnalysisStatus.parse(json['status']);
  String? get inputUrl => _string('inputUrl');
  String? get finalUrl => _string('finalUrl');
  int? get riskScore => json['riskScore'] is int ? json['riskScore']! as int : null;
  RiskLevel get riskLevel => RiskLevel.fromApi(_string('riskLevel'));
  String? get confidence => _string('confidence');
  String? get summary => _string('summary');
  String? get screenshotUrl => _string('screenshotUrl');
  String? get errorCode => _map('error')?['code'] as String?;
  String? get errorMessage => _map('error')?['message'] as String?;
  DateTime? get expiresAt => DateTime.tryParse(_string('expiresAt') ?? '');
  Map<String, Object?>? get tls => _map('tls');
  Map<String, Object?>? get page => _map('page');

  List<Map<String, Object?>> get redirects => _list('redirects');
  List<Map<String, Object?>> get indicators => _list('indicators');

  String? _string(String key) => json[key] is String ? json[key]! as String : null;

  Map<String, Object?>? _map(String key) => json[key] is Map ? (json[key]! as Map).cast<String, Object?>() : null;

  List<Map<String, Object?>> _list(String key) => json[key] is List
      ? [
          for (final item in json[key]! as List)
            if (item is Map) item.cast<String, Object?>(),
        ]
      : const [];
}

/// Accepted submission response: the analysis id to watch.
class AnalysisSubmission {
  const new({required this.analysisId, required this.status, this.expiresAt});

  final String analysisId;
  final AnalysisStatus status;
  final DateTime? expiresAt;
}

/// A validated screenshot download: bytes and content type.
class AnalysisScreenshot {
  const new(this.bytes, this.mimeType);

  final Uint8List bytes;
  final String mimeType;
}

/// Typed failure categories the UI can present distinctly.
enum AnalysisErrorKind {
  /// No connection, DNS failure, or connection reset.
  offline,

  /// The server did not answer in time.
  timeout,

  /// Too many requests; see [AnalysisApiException.retryAfter].
  rateLimited,

  /// The link was refused before analysis (invalid, blocked, unsupported).
  rejected,

  /// The analysis no longer exists on the server (expired or unknown).
  expired,

  /// The service is temporarily unavailable.
  unavailable,

  /// The answer could not be understood.
  invalidResponse,

  /// The analysis did not finish within the polling window.
  pollingTimeout,
}

/// Typed failure of the analysis API, carrying the kind, status code, and retry delay when present.
class AnalysisApiException implements Exception {
  const new(this.kind, {this.code, this.statusCode, this.retryAfter});

  final AnalysisErrorKind kind;

  /// Backend error code from the `{detail, code}` envelope, when present.
  final String? code;
  final int? statusCode;
  final Duration? retryAfter;

  @override
  String toString() => 'AnalysisApiException(${kind.name}, code: $code, status: $statusCode)';
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:quisby_rhinestone/features/analysis/analysis_models.dart';

/// REST client for the analysis API. Sends only the URL; no identifiers,
/// location, or history ever leave the device.
class AnalysisApiClient {
  new({required this.baseUrl, http.Client? client, this.timeout = const Duration(seconds: 15)})
    : _client = client ?? http.Client();

  final Uri baseUrl;
  final Duration timeout;
  final http.Client _client;

  static const int _maxScreenshotBytes = 3 * 1024 * 1024;

  Uri _uri(String path) => baseUrl.replace(path: '/api/v1/$path');

  Future<AnalysisSubmission> submit(String url) async {
    final response = await _send(
      () => _client.post(
        _uri('analyses'),
        headers: const {'content-type': 'application/json', 'accept': 'application/json'},
        body: jsonEncode({'url': url}),
      ),
    );
    final json = _json(response);
    final id = json['analysisId'];
    if (id is! String || id.isEmpty) {
      throw const AnalysisApiException(AnalysisErrorKind.invalidResponse);
    }
    return AnalysisSubmission(
      analysisId: id,
      status: AnalysisStatus.parse(json['status']),
      expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
    );
  }

  Future<AnalysisSnapshot> status(String analysisId) async {
    final response = await _send(
      () => _client.get(
        _uri('analyses/${Uri.encodeComponent(analysisId)}'),
        headers: const {'accept': 'application/json'},
      ),
    );
    final snapshot = AnalysisSnapshot(_json(response));
    if (snapshot.analysisId.isEmpty || snapshot.status == AnalysisStatus.unknown) {
      throw const AnalysisApiException(AnalysisErrorKind.invalidResponse);
    }
    return snapshot;
  }

  /// Returns the screenshot only if it is a JPEG/PNG/WebP image within the size cap.
  Future<AnalysisScreenshot?> screenshot(String analysisId) async {
    try {
      final response = await _send(() => _client.get(_uri('analyses/${Uri.encodeComponent(analysisId)}/screenshot')));
      final mime = (response.headers['content-type'] ?? '').split(';').first.trim();
      const allowed = {'image/jpeg', 'image/png', 'image/webp'};
      if (!allowed.contains(mime) || response.bodyBytes.isEmpty || response.bodyBytes.length > _maxScreenshotBytes) {
        return null;
      }
      return AnalysisScreenshot(response.bodyBytes, mime);
    } on AnalysisApiException catch (error) {
      if (error.kind == AnalysisErrorKind.expired) {
        return null;
      }
      rethrow;
    }
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      throw const AnalysisApiException(AnalysisErrorKind.timeout);
    } on SocketException {
      throw const AnalysisApiException(AnalysisErrorKind.offline);
    } on http.ClientException {
      throw const AnalysisApiException(AnalysisErrorKind.offline);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    final code = _errorCode(response);
    throw AnalysisApiException(
      switch (response.statusCode) {
        400 || 403 || 413 || 422 => AnalysisErrorKind.rejected,
        404 || 410 => AnalysisErrorKind.expired,
        429 => AnalysisErrorKind.rateLimited,
        _ => AnalysisErrorKind.unavailable,
      },
      code: code,
      statusCode: response.statusCode,
      retryAfter: _retryAfter(response),
    );
  }

  static Map<String, Object?> _json(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map) {
        return decoded.cast<String, Object?>();
      }
    } on FormatException {
      // Falls through to the typed error below
    }
    throw const AnalysisApiException(AnalysisErrorKind.invalidResponse);
  }

  static String? _errorCode(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map && decoded['code'] is String ? decoded['code'] as String : null;
    } on FormatException {
      return null;
    }
  }

  static Duration? _retryAfter(http.Response response) {
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    return seconds == null ? null : Duration(seconds: seconds.clamp(1, 3600));
  }

  void close() => _client.close();
}

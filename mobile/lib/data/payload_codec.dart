import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';
import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

/// Converts classified payloads into what the local archive stores.
///
/// Secrets that are not needed later (Wi-Fi passwords) are never written:
/// the stored classification and previews omit them entirely.
abstract final class PayloadCodec {
  static const maxPreviewLength = 500;

  static Map<String, Object?> classification(QrPayload payload) => {
    'type': payload.type.name,
    ...switch (payload) {
      UrlPayload(:final uri) => {'host': uri.host, 'scheme': uri.scheme},
      DeepLinkPayload(:final scheme) => {'scheme': scheme},
      WifiPayload(:final ssid, :final security, :final hidden, :final password) => {
        'ssid': ssid,
        'security': security.name,
        'hidden': hidden,
        'hasPassword': password != null,
      },
      PhonePayload(:final number) => {'number': number},
      SmsPayload(:final number, :final body) => {'number': number, 'body': body},
      EmailPayload(:final address, :final subject, :final body) => {
        'address': address,
        'subject': subject,
        'body': body,
      },
      ContactPayload(:final format, :final name, :final organization, :final phones, :final emails, :final urls) => {
        'format': format,
        'name': name,
        'organization': organization,
        'phones': phones,
        'emails': emails,
        'urls': urls,
      },
      GeoPayload(:final latitude, :final longitude, :final query) => {
        'latitude': latitude,
        'longitude': longitude,
        'query': query,
      },
      CalendarPayload(:final summary, :final start, :final end, :final location, :final urls) => {
        'summary': summary,
        'start': start,
        'end': end,
        'location': location,
        'urls': urls,
      },
      PaymentPayload(:final scheme, :final address, :final amount, :final label) => {
        'scheme': scheme,
        'address': address,
        'amount': amount,
        'label': label,
      },
      TextPayload(:final embeddedUrls) => {'embeddedUrls': embeddedUrls},
      UnknownPayload(:final reason) => {'reason': reason.name},
    },
  };

  static List<Map<String, Object?>> heuristics(QrPayload payload) => switch (payload) {
    UrlPayload(:final warnings) => [
      for (final warning in warnings)
        {'code': warning.code.name, 'severity': warning.severity.name, 'message': warning.message},
    ],
    _ => const [],
  };

  static String? highestSeverity(QrPayload payload) => switch (payload) {
    UrlPayload(:final warnings) => UrlHeuristics.highest(warnings)?.name,
    DeepLinkPayload() || PaymentPayload() => WarningSeverity.caution.name,
    _ => null,
  };

  /// Human-readable, redacted, length-capped preview.
  static String preview(QrPayload payload) {
    final text = switch (payload) {
      UrlPayload(:final uri) => Redaction.url(uri),
      WifiPayload(:final ssid) => 'Wi-Fi: $ssid',
      UnknownPayload(:final reason) when reason == UnknownReason.controlCharacters => payload.raw.replaceAll(
        RegExp(r'[\x00-\x1F\x7F]'),
        '�',
      ),
      _ => payload.raw.trim(),
    };
    return text.length <= maxPreviewLength ? text : '${text.substring(0, maxPreviewLength)}…';
  }

  /// Full payload worth keeping, or `null` when it carries a secret or is oversized.
  static String? full(QrPayload payload) => switch (payload) {
    WifiPayload(isSensitive: true) => null,
    UnknownPayload(reason: UnknownReason.oversized) => null,
    _ => payload.raw,
  };

  /// Stable hash for grouping repeated scans (computed over what is stored, never over secrets).
  static String hash(QrPayload payload) =>
      sha256.convert(utf8.encode('${payload.type.name}\n${full(payload) ?? preview(payload)}')).toString();
}

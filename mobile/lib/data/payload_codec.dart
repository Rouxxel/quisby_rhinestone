import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';
import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

/// Converts classified payloads into what the local archive stores.
///
/// Sensitive scans retain an inspectable preview and classification, never a
/// raw payload that could reveal the secret or launch a substituted target.
abstract final class PayloadCodec {
  static const maxPreviewLength = 500;

  static Map<String, Object?> _classification(QrPayload payload) => {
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

  static ({String preview, String? full, bool sensitive, String hash, Map<String, Object?> classification}) encode(
    QrPayload payload,
  ) {
    final oversized = payload is UnknownPayload && payload.reason == UnknownReason.oversized;
    final raw = oversized ? '' : payload.raw.trim();
    final fields = redactMetadata(_classification(payload));
    final redacted = switch (payload) {
      UrlPayload(:final uri) => Redaction.url(uri),
      WifiPayload() => raw,
      _ => Redaction.payloadText(raw),
    };
    final payloadRedacted = switch (payload) {
      UrlPayload(:final uri) => redacted != uri.toString(),
      _ => redacted != raw,
    };
    final sensitive = payload.isSensitive || payloadRedacted || fields.redacted;
    final text = switch (payload) {
      WifiPayload(:final ssid) => 'Wi-Fi: ${Redaction.payloadText(ssid)}',
      UrlPayload() => redacted,
      _ when oversized => 'Payload too large to save.',
      _ when fields.redacted && !payloadRedacted => 'Sensitive content hidden.',
      UnknownPayload(reason: UnknownReason.controlCharacters) => redacted.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '�'),
      _ => redacted,
    };
    final preview = text.length <= maxPreviewLength ? text : '${text.substring(0, maxPreviewLength)}…';
    final full = sensitive || oversized ? null : payload.raw;
    final hash = sha256.convert(utf8.encode('${payload.type.name}\n${full ?? preview}')).toString();
    return (preview: preview, full: full, sensitive: sensitive, hash: hash, classification: fields.data);
  }

  /// Redacts strings before a structured copy is written, including nested URL
  /// evidence in reports. A diagnostic code is metadata, not a credential.
  static ({Map<String, Object?> data, bool redacted}) redactMetadata(Map<String, Object?> input) {
    var redacted = false;
    String conceal() {
      redacted = true;
      return Redaction.mask;
    }

    Object? redact(Object? value) {
      if (value is String) {
        final safe = Redaction.payloadText(value);
        redacted |= safe != value;
        return safe;
      }
      if (value is List<Object?>) {
        return value.map(redact).toList();
      }
      if (value is Map<String, Object?>) {
        return {
          for (final entry in value.entries)
            entry.key:
                entry.key != 'code' && UrlHeuristics.sensitiveParameter.hasMatch(entry.key) && entry.value != null
                ? conceal()
                : redact(entry.value),
        };
      }
      return value;
    }

    final data = redact(input)! as Map<String, Object?>;
    return (data: data, redacted: redacted);
  }
}

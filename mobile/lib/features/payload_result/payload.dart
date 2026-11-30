/// Decoded QR payload types. Classification is pure and side-effect free:
/// parsing never opens, dials, joins, or launches anything.
library;

import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

enum PayloadType { url, deepLink, wifi, phone, sms, email, contact, geo, calendar, payment, text, unknown }

sealed class QrPayload {
  const new(this.raw);

  /// Exact decoded text.
  final String raw;

  PayloadType get type;

  /// Whether the payload contains secrets that must be hidden by default.
  bool get isSensitive => false;
}

class UrlPayload extends QrPayload {
  const new(super.raw, {required this.uri, required this.warnings});

  final Uri uri;
  final List<UrlWarning> warnings;

  @override
  PayloadType get type => PayloadType.url;

  @override
  bool get isSensitive => warnings.any((warning) => warning.code == UrlWarningCode.sensitiveParameters);
}

class DeepLinkPayload extends QrPayload {
  const new(super.raw, {required this.scheme});

  final String scheme;

  @override
  PayloadType get type => PayloadType.deepLink;
}

enum WifiSecurity { open, wep, wpa, unknown }

class WifiPayload extends QrPayload {
  const new(super.raw, {required this.ssid, required this.security, this.password, this.hidden = false});

  final String ssid;
  final String? password;
  final WifiSecurity security;
  final bool hidden;

  @override
  PayloadType get type => PayloadType.wifi;

  @override
  bool get isSensitive => password != null && password!.isNotEmpty;
}

class PhonePayload extends QrPayload {
  const new(super.raw, {required this.number});

  final String number;

  @override
  PayloadType get type => PayloadType.phone;
}

class SmsPayload extends QrPayload {
  const new(super.raw, {required this.number, this.body});

  final String number;
  final String? body;

  @override
  PayloadType get type => PayloadType.sms;
}

class EmailPayload extends QrPayload {
  const new(super.raw, {required this.address, this.subject, this.body});

  final String address;
  final String? subject;
  final String? body;

  @override
  PayloadType get type => PayloadType.email;
}

class ContactPayload extends QrPayload {
  const new(
    super.raw, {
    required this.format,
    this.name,
    this.organization,
    this.phones = const [],
    this.emails = const [],
    this.urls = const [],
  });

  /// `MECARD` or `vCard`.
  final String format;
  final String? name;
  final String? organization;
  final List<String> phones;
  final List<String> emails;

  /// Embedded links are flagged because they turn a contact card into a link.
  final List<String> urls;

  @override
  PayloadType get type => PayloadType.contact;
}

class GeoPayload extends QrPayload {
  const new(super.raw, {required this.latitude, required this.longitude, this.query});

  final double latitude;
  final double longitude;
  final String? query;

  @override
  PayloadType get type => PayloadType.geo;
}

class CalendarPayload extends QrPayload {
  const new(super.raw, {this.summary, this.start, this.end, this.location, this.urls = const []});

  final String? summary;
  final String? start;
  final String? end;
  final String? location;
  final List<String> urls;

  @override
  PayloadType get type => PayloadType.calendar;
}

class PaymentPayload extends QrPayload {
  const new(super.raw, {required this.scheme, required this.address, this.amount, this.label});

  /// For example `bitcoin`, `ethereum`, `upi`.
  final String scheme;
  final String address;
  final String? amount;
  final String? label;

  @override
  PayloadType get type => PayloadType.payment;
}

class TextPayload extends QrPayload {
  const new(super.raw, {this.embeddedUrls = const []});

  final List<String> embeddedUrls;

  @override
  PayloadType get type => PayloadType.text;
}

enum UnknownReason { empty, oversized, controlCharacters, malformed }

class UnknownPayload extends QrPayload {
  const new(super.raw, {required this.reason});

  final UnknownReason reason;

  @override
  PayloadType get type => PayloadType.unknown;
}

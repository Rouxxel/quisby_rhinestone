/// Decoded QR payload types. Classification is pure and side-effect free:
/// parsing never opens, dials, joins, or launches anything.
library;

import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

/// Classification of a decoded QR payload.
enum PayloadType { url, deepLink, wifi, phone, sms, email, contact, geo, calendar, payment, text, unknown }

sealed class QrPayload {
  const new(this.raw);

  /// Exact decoded text.
  final String raw;

  PayloadType get type;

  /// Whether the payload contains secrets that must be hidden by default.
  bool get isSensitive => false;
}

/// A web link, with offline heuristic warnings.
class UrlPayload extends QrPayload {
  const new(super.raw, {required this.uri, required this.warnings});

  final Uri uri;
  final List<UrlWarning> warnings;

  @override
  PayloadType get type => PayloadType.url;

  @override
  bool get isSensitive => warnings.any((warning) => warning.code == UrlWarningCode.sensitiveParameters);
}

/// A non-http(s) URI or app deep link.
class DeepLinkPayload extends QrPayload {
  const new(super.raw, {required this.scheme});

  final String scheme;

  @override
  PayloadType get type => PayloadType.deepLink;
}

/// Wi-Fi encryption type parsed from the payload.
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

/// A telephone number.
class PhonePayload extends QrPayload {
  const new(super.raw, {required this.number});

  final String number;

  @override
  PayloadType get type => PayloadType.phone;
}

/// An SMS number and draft body.
class SmsPayload extends QrPayload {
  const new(super.raw, {required this.number, this.body});

  final String number;
  final String? body;

  @override
  PayloadType get type => PayloadType.sms;
}

/// An email address with optional subject and body.
class EmailPayload extends QrPayload {
  const new(super.raw, {required this.address, this.subject, this.body});

  final String address;
  final String? subject;
  final String? body;

  @override
  PayloadType get type => PayloadType.email;
}

/// A contact card (MECARD or vCard) with its parsed fields.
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

/// Geographic coordinates with an optional label query.
class GeoPayload extends QrPayload {
  const new(super.raw, {required this.latitude, required this.longitude, this.query});

  final double latitude;
  final double longitude;
  final String? query;

  @override
  PayloadType get type => PayloadType.geo;
}

/// A calendar event with time, location, and embedded links.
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

/// A payment request (cryptocurrency, UPI); may only be copied, never opened.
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

/// Plain text, with any links embedded in it.
class TextPayload extends QrPayload {
  const new(super.raw, {this.embeddedUrls = const []});

  final List<String> embeddedUrls;

  @override
  PayloadType get type => PayloadType.text;
}

/// Why a payload could not be classified.
enum UnknownReason { empty, oversized, controlCharacters, malformed }

class UnknownPayload extends QrPayload {
  const new(super.raw, {required this.reason});

  final UnknownReason reason;

  @override
  PayloadType get type => PayloadType.unknown;
}

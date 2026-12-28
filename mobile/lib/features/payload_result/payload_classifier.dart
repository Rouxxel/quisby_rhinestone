import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

/// Classifies decoded QR text into a [QrPayload]. Pure and side-effect free.
abstract final class PayloadClassifier {
  /// Keep the app's existing decoded-text limit, in UTF-16 code units.
  static const maxLength = 4096;

  /// Bound the UTF-8 representation too, without building a byte buffer.
  /// The extra room accommodates multibyte QR text such as Kanji.
  static const maxUtf8Bytes = 8192;

  static final _controlCharacters = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
  static final _embeddedUrl = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

  /// Cheap preflight for callers that compare or retain decoded scan text.
  static bool isWithinInputLimits(String raw) {
    if (raw.length > maxLength) {
      return false;
    }
    var bytes = 0;
    for (final rune in raw.runes) {
      bytes += switch (rune) {
        <= 0x7F => 1,
        <= 0x7FF => 2,
        <= 0xFFFF => 3,
        _ => 4,
      };
      if (bytes > maxUtf8Bytes) {
        return false;
      }
    }
    return true;
  }

  static QrPayload classify(String raw) {
    if (!isWithinInputLimits(raw)) {
      return UnknownPayload(raw, reason: UnknownReason.oversized);
    }
    final text = raw.trim();
    if (text.isEmpty) {
      return UnknownPayload(raw, reason: UnknownReason.empty);
    }
    if (_controlCharacters.hasMatch(raw)) {
      return UnknownPayload(raw, reason: UnknownReason.controlCharacters);
    }
    try {
      return _classifyText(raw, text);
    } on Object catch (error) {
      // URI decoding can report malformed input as either exception type.
      if (error is FormatException || error is ArgumentError) {
        return UnknownPayload(raw, reason: UnknownReason.malformed);
      }
      rethrow;
    }
  }

  static QrPayload _classifyText(String raw, String text) {
    final upper = text.toUpperCase();
    if (upper.startsWith('WIFI:')) {
      return _wifi(raw, text);
    }
    if (upper.startsWith('MECARD:')) {
      return _mecard(raw, text);
    }
    if (upper.startsWith('BEGIN:VCARD')) {
      return _vcard(raw, text);
    }
    if (upper.startsWith('BEGIN:VEVENT') || upper.startsWith('BEGIN:VCALENDAR')) {
      return _calendar(raw, text);
    }
    if (upper.startsWith('SMSTO:') || upper.startsWith('SMS:')) {
      return _sms(raw, text);
    }
    if (upper.startsWith('MATMSG:')) {
      return _matmsg(raw, text);
    }

    final schemeMatch = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.\-]*):').firstMatch(text);
    if (schemeMatch == null) {
      return TextPayload(raw, embeddedUrls: _embeddedUrls(text));
    }
    final scheme = schemeMatch.group(1)!.toLowerCase();
    return switch (scheme) {
      'http' || 'https' => _url(raw, text),
      'tel' => _phone(raw, text),
      'mailto' => _email(raw, text),
      'geo' => _geo(raw, text),
      'bitcoin' ||
      'ethereum' ||
      'litecoin' ||
      'monero' ||
      'dogecoin' ||
      'upi' ||
      'lightning' => _payment(raw, text, scheme),
      _ when text.startsWith('$scheme://') || _knownAppSchemes.contains(scheme) => DeepLinkPayload(raw, scheme: scheme),
      _ => TextPayload(raw, embeddedUrls: _embeddedUrls(text)),
    };
  }

  static const _knownAppSchemes = {'intent', 'market', 'itms-apps', 'whatsapp', 'tg', 'fb', 'spotify', 'zoom'};

  static List<String> _embeddedUrls(String text) => _embeddedUrl.allMatches(text).map((m) => m.group(0)!).toList();

  static QrPayload _url(String raw, String text) {
    final destination = UrlHeuristics.parseWebUrl(text);
    if (destination == null) {
      return UnknownPayload(raw, reason: UnknownReason.malformed);
    }
    return UrlPayload(
      raw,
      uri: destination.uri,
      warnings: UrlHeuristics.evaluate(
        destination.uri,
        rawLength: text.length,
        unicodeSource: destination.unicodeSource,
      ),
    );
  }

  /// Splits `KEY:value;KEY:value;` respecting backslash escapes.
  static Map<String, List<String>> _fields(String body) {
    final fields = <String, List<String>>{};
    final buffer = StringBuffer();
    var escaped = false;
    void flush() {
      final part = buffer.toString();
      buffer.clear();
      final colon = part.indexOf(':');
      if (part.isEmpty) {
        return;
      }
      if (colon <= 0) {
        throw const FormatException('Malformed QR field');
      }
      fields.putIfAbsent(part.substring(0, colon).toUpperCase(), () => []).add(part.substring(colon + 1));
    }

    for (var i = 0; i < body.length; i++) {
      final code = body.codeUnitAt(i);
      if (escaped) {
        buffer.writeCharCode(code);
        escaped = false;
      } else if (code == 0x5C) {
        escaped = true;
      } else if (code == 0x3B) {
        flush();
      } else {
        buffer.writeCharCode(code);
      }
    }
    if (escaped) {
      throw const FormatException('Unfinished QR field escape');
    }
    flush();
    return fields;
  }

  static QrPayload _wifi(String raw, String text) {
    final fields = _fields(text.substring(5));
    final ssid = fields['S']?.first ?? '';
    if (ssid.isEmpty) {
      return UnknownPayload(raw, reason: UnknownReason.malformed);
    }
    final security = switch ((fields['T']?.first ?? '').toUpperCase()) {
      '' || 'NOPASS' => WifiSecurity.open,
      'WEP' => WifiSecurity.wep,
      'WPA' || 'WPA2' || 'WPA3' || 'SAE' => WifiSecurity.wpa,
      _ => WifiSecurity.unknown,
    };
    final password = fields['P']?.first;
    return WifiPayload(
      raw,
      ssid: ssid,
      security: security,
      password: password == null || password.isEmpty ? null : password,
      hidden: (fields['H']?.first ?? '').toLowerCase() == 'true',
    );
  }

  static QrPayload _mecard(String raw, String text) {
    final fields = _fields(text.substring(7));
    final urls = [...?fields['URL']];
    return ContactPayload(
      raw,
      format: 'MECARD',
      name: fields['N']?.first.replaceAll(',', ' ').trim(),
      organization: fields['ORG']?.first,
      phones: [...?fields['TEL']],
      emails: [...?fields['EMAIL']],
      urls: urls,
    );
  }

  static Map<String, List<String>> _lines(String text) {
    final fields = <String, List<String>>{};
    for (final line in text.split(RegExp(r'\r?\n'))) {
      final colon = line.indexOf(':');
      if (colon <= 0) {
        continue;
      }
      final key = line.substring(0, colon).split(';').first.toUpperCase();
      fields.putIfAbsent(key, () => []).add(line.substring(colon + 1).trim());
    }
    return fields;
  }

  static QrPayload _vcard(String raw, String text) {
    final fields = _lines(text);
    return ContactPayload(
      raw,
      format: 'vCard',
      name: fields['FN']?.first ?? fields['N']?.first.replaceAll(';', ' ').trim(),
      organization: fields['ORG']?.first,
      phones: [...?fields['TEL']],
      emails: [...?fields['EMAIL']],
      urls: [...?fields['URL'], ..._embeddedUrls(fields['NOTE']?.join(' ') ?? '')],
    );
  }

  static QrPayload _calendar(String raw, String text) {
    final fields = _lines(text);
    return CalendarPayload(
      raw,
      summary: fields['SUMMARY']?.first,
      start: fields['DTSTART']?.first,
      end: fields['DTEND']?.first,
      location: fields['LOCATION']?.first,
      urls: [...?fields['URL'], ..._embeddedUrls(fields['DESCRIPTION']?.join(' ') ?? '')],
    );
  }

  static QrPayload _sms(String raw, String text) {
    final body = text.substring(text.indexOf(':') + 1);
    final separator = body.indexOf(':');
    final questionMark = body.indexOf('?');
    if (separator >= 0) {
      return SmsPayload(raw, number: body.substring(0, separator), body: body.substring(separator + 1));
    }
    if (questionMark >= 0) {
      final query = Uri.splitQueryString(body.substring(questionMark + 1));
      return SmsPayload(raw, number: body.substring(0, questionMark), body: query['body']);
    }
    return body.isEmpty ? UnknownPayload(raw, reason: UnknownReason.malformed) : SmsPayload(raw, number: body);
  }

  static QrPayload _matmsg(String raw, String text) {
    final fields = _fields(text.substring(7));
    final address = fields['TO']?.first ?? '';
    return address.isEmpty
        ? UnknownPayload(raw, reason: UnknownReason.malformed)
        : EmailPayload(raw, address: address, subject: fields['SUB']?.first, body: fields['BODY']?.first);
  }

  static QrPayload _phone(String raw, String text) {
    final number = Uri.decodeComponent(text.substring(4)).trim();
    return RegExp(r'^\+?[0-9 ()\-.*#]{2,32}$').hasMatch(number)
        ? PhonePayload(raw, number: number)
        : UnknownPayload(raw, reason: UnknownReason.malformed);
  }

  static QrPayload _email(String raw, String text) {
    final uri = Uri.tryParse(text);
    final address = uri?.path ?? '';
    if (uri == null || !address.contains('@')) {
      return UnknownPayload(raw, reason: UnknownReason.malformed);
    }
    return EmailPayload(
      raw,
      address: Uri.decodeComponent(address),
      subject: uri.queryParameters['subject'],
      body: uri.queryParameters['body'],
    );
  }

  static QrPayload _geo(String raw, String text) {
    final match = RegExp(r'^geo:(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)', caseSensitive: false).firstMatch(text);
    final latitude = double.tryParse(match?.group(1) ?? '');
    final longitude = double.tryParse(match?.group(2) ?? '');
    if (latitude == null || longitude == null || latitude.abs() > 90 || longitude.abs() > 180) {
      return UnknownPayload(raw, reason: UnknownReason.malformed);
    }
    final queryStart = text.indexOf('?');
    final query = queryStart < 0 ? null : Uri.splitQueryString(text.substring(queryStart + 1))['q'];
    return GeoPayload(raw, latitude: latitude, longitude: longitude, query: query);
  }

  static QrPayload _payment(String raw, String text, String scheme) {
    final rest = text.substring(scheme.length + 1).replaceFirst(RegExp('^//'), '');
    final queryStart = rest.indexOf('?');
    final address = queryStart < 0 ? rest : rest.substring(0, queryStart);
    final query = queryStart < 0 ? <String, String>{} : Uri.splitQueryString(rest.substring(queryStart + 1));
    final payee = scheme == 'upi' ? query['pa'] : address;
    if (payee == null || payee.isEmpty) {
      return UnknownPayload(raw, reason: UnknownReason.malformed);
    }
    return PaymentPayload(
      raw,
      scheme: scheme,
      address: payee,
      amount: query['amount'] ?? query['am'],
      label: query['label'] ?? query['pn'],
    );
  }
}

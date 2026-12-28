import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_classifier.dart';
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';
import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

T expectType<T extends QrPayload>(String raw) {
  final payload = PayloadClassifier.classify(raw);
  expect(payload, isA<T>(), reason: 'classified "$raw" as ${payload.runtimeType}');
  return payload as T;
}

Set<UrlWarningCode> codes(String url) => expectType<UrlPayload>(url).warnings.map((w) => w.code).toSet();

void main() {
  group('URLs', () {
    test('plain https URL has no warnings', () {
      final payload = expectType<UrlPayload>('https://www.example.com/menu');
      expect(payload.uri.host, 'www.example.com');
      expect(payload.warnings, isEmpty);
      expect(payload.type, PayloadType.url);
      expect(payload.isSensitive, isFalse);
    });

    test('keeps a single canonical destination and preserves the explicitly supplied port', () {
      const original = '  HTTPS://ACCOUNT.test:443/menu?x=1#top  ';
      final payload = expectType<UrlPayload>(original);
      final destination = UrlHeuristics.parseWebUrl(original)!;
      expect(payload.raw, original);
      expect(destination.uri, payload.uri);
      expect(destination.uri.host, 'account.test');
      expect(destination.explicitPort, 443);
      expect(UrlHeuristics.parseWebUrl('https://account.test/')!.explicitPort, isNull);

      final ipv6 = UrlHeuristics.parseWebUrl('https://[2001:db8::1]:8443/')!;
      expect(ipv6.uri.host, '2001:db8::1');
      expect(ipv6.explicitPort, 8443);
    });

    test('resolves the host after userinfo and preserves the credential warning', () {
      const original = 'https://label.test@account.test:8443/menu';
      final destination = UrlHeuristics.parseWebUrl(original)!;
      final payload = expectType<UrlPayload>(original);
      expect(destination.uri, payload.uri);
      expect(destination.uri.host, 'account.test');
      expect(destination.explicitPort, 8443);
      expect(payload.warnings.map((warning) => warning.code), contains(UrlWarningCode.embeddedCredentials));
    });

    test('canonicalizes a valid internationalized host without changing the source', () {
      const original = 'https://caf\u00E9.test/menu?x=1#top';
      final payload = expectType<UrlPayload>(original);
      final ascii = expectType<UrlPayload>('https://xn--caf-dma.test/menu?x=1#top');
      expect(payload.raw, original);
      expect(payload.uri, ascii.uri);
      expect(payload.uri.host, 'xn--caf-dma.test');
      expect(payload.warnings.map((warning) => warning.code), contains(UrlWarningCode.nonAsciiHost));
    });

    test('keeps malformed or ambiguous web authorities inert', () {
      for (final original in [
        'https://account .test/',
        'https://account\t.test/',
        r'https://account.test\folder',
        'https://@account.test/',
        'https://one@two@account.test/',
        'https://account%2Etest/',
        'https://account.test:/',
        'https://account.test:0/',
        'https://account.test:65536/',
        'https://account.123/',
      ]) {
        expect(UrlHeuristics.parseWebUrl(original), isNull, reason: original);
        final payload = expectType<UnknownPayload>(original);
        expect(payload.raw, original);
        expect(payload.reason, UnknownReason.malformed);
      }
    });

    test('query and fragment are preserved', () {
      expect(expectType<UrlPayload>('https://a.test/p?x=1#top').uri.fragment, 'top');
    });

    test('scheme is case-insensitive and surrounding whitespace is ignored', () {
      expectType<UrlPayload>('  HTTPS://Example.com  ');
    });

    final cases = <String, UrlWarningCode>{
      'http://example.com': UrlWarningCode.insecureHttp,
      'https://93.184.216.34/login': UrlWarningCode.ipLiteralHost,
      'https://[2606:4700::1111]/': UrlWarningCode.ipLiteralHost,
      'https://xn--pypal-4ve.com/': UrlWarningCode.punycodeHost,
      'https://pаypal.com/': UrlWarningCode.nonAsciiHost,
      'https://example.com:8443/': UrlWarningCode.unusualPort,
      'https://paypal.com@evil.test/': UrlWarningCode.embeddedCredentials,
      'https://bit.ly/3abc': UrlWarningCode.urlShortener,
      'https://www.tinyurl.com/x': UrlWarningCode.urlShortener,
      'https://secure-login.xyz/': UrlWarningCode.suspiciousTld,
      'https://invoice.zip/': UrlWarningCode.suspiciousTld,
      'https://login.bank.example.com.attacker.test/': UrlWarningCode.deepSubdomain,
      'https://a.test/reset?token=abc123': UrlWarningCode.sensitiveParameters,
      'https://a.test/x?Access_Token=abc': UrlWarningCode.sensitiveParameters,
    };
    for (final entry in cases.entries) {
      test('${entry.value.name}: ${entry.key}', () => expect(codes(entry.key), contains(entry.value)));
    }

    test('excessive length', () {
      expect(codes('https://a.test/${'a' * 250}'), contains(UrlWarningCode.excessiveLength));
    });

    test('IP hosts are not also flagged for TLD or subdomains', () {
      expect(codes('https://10.0.0.1/'), {UrlWarningCode.ipLiteralHost});
    });

    test('token-carrying links are sensitive', () {
      expect(expectType<UrlPayload>('https://a.test/?session=1').isSensitive, isTrue);
    });

    test('highest severity', () {
      expect(UrlHeuristics.highest(const []), isNull);
      expect(UrlHeuristics.highest(expectType<UrlPayload>('http://93.184.216.34/').warnings), WarningSeverity.danger);
      expect(
        UrlHeuristics.highest(expectType<UrlPayload>('https://a.test/${'a' * 250}').warnings),
        WarningSeverity.info,
      );
    });

    for (final malformed in ['https://', 'http:///path', 'https://[::1']) {
      test('malformed URL "$malformed" is unknown', () {
        expect(expectType<UnknownPayload>(malformed).reason, UnknownReason.malformed);
      });
    }
  });

  group('deep links', () {
    for (final raw in ['intent://scan/#Intent;scheme=zxing;end', 'whatsapp://send?text=hi', 'myapp://open/item/5']) {
      test(raw, () => expect(expectType<DeepLinkPayload>(raw).scheme, raw.split(':').first));
    }
    test('market scheme without slashes', () => expectType<DeepLinkPayload>('market:details?id=com.app'));
  });

  group('Wi-Fi', () {
    test('WPA network with password', () {
      final payload = expectType<WifiPayload>('WIFI:T:WPA;S:Cafe Royal;P:s3cr3t;H:false;;');
      expect(
        (payload.ssid, payload.password, payload.security, payload.hidden),
        ('Cafe Royal', 's3cr3t', WifiSecurity.wpa, false),
      );
      expect(payload.isSensitive, isTrue);
    });

    test('escaped characters and hidden network', () {
      final payload = expectType<WifiPayload>(r'WIFI:S:My\;Net;T:WEP;P:pa\:ss\\;H:true;;');
      expect(payload.ssid, 'My;Net');
      expect(payload.password, r'pa:ss\');
      expect(payload.security, WifiSecurity.wep);
      expect(payload.hidden, isTrue);
    });

    test('open network', () {
      final payload = expectType<WifiPayload>('WIFI:S:Lobby;T:nopass;;');
      expect((payload.security, payload.password, payload.isSensitive), (WifiSecurity.open, null, false));
    });

    test(
      'unknown security type',
      () => expect(expectType<WifiPayload>('WIFI:S:x;T:EAP;;').security, WifiSecurity.unknown),
    );

    test(
      'missing SSID is malformed',
      () => expect(expectType<UnknownPayload>('WIFI:T:WPA;P:x;;').reason, UnknownReason.malformed),
    );
  });

  group('phone, SMS, email', () {
    test('tel', () => expect(expectType<PhonePayload>('tel:+44 20 7946 0958').number, '+44 20 7946 0958'));
    test('tel with letters is malformed', () => expectType<UnknownPayload>('tel:call-me-now'));
    test('SMSTO with body', () {
      final payload = expectType<SmsPayload>('SMSTO:+15551234567:Reply STOP');
      expect((payload.number, payload.body), ('+15551234567', 'Reply STOP'));
    });
    test('sms URI with body query', () {
      final payload = expectType<SmsPayload>('sms:+15551234567?body=Hello%20there');
      expect((payload.number, payload.body), ('+15551234567', 'Hello there'));
    });
    test('sms without number is malformed', () => expectType<UnknownPayload>('SMSTO:'));
    test('mailto with subject and body', () {
      final payload = expectType<EmailPayload>('mailto:help@example.com?subject=Hi&body=Text');
      expect((payload.address, payload.subject, payload.body), ('help@example.com', 'Hi', 'Text'));
    });
    test('MATMSG', () {
      final payload = expectType<EmailPayload>('MATMSG:TO:a@b.test;SUB:Order;BODY:Thanks;;');
      expect((payload.address, payload.subject), ('a@b.test', 'Order'));
    });
    test('mailto without address is malformed', () => expectType<UnknownPayload>('mailto:'));
  });

  group('contacts and events', () {
    test('MECARD', () {
      final payload = expectType<ContactPayload>(
        'MECARD:N:Russo,Sebastian;TEL:+391234;EMAIL:s@example.com;URL:https://evil.test;ORG:Quisby;;',
      );
      expect(payload.format, 'MECARD');
      expect(payload.name, 'Russo Sebastian');
      expect(payload.phones, ['+391234']);
      expect(payload.emails, ['s@example.com']);
      expect(payload.urls, ['https://evil.test']);
      expect(payload.organization, 'Quisby');
    });

    test('vCard with embedded link in note', () {
      final payload = expectType<ContactPayload>(
        'BEGIN:VCARD\nVERSION:3.0\nFN:Ada Lovelace\nTEL;TYPE=CELL:+4412345\nNOTE:see https://x.test/a\nEND:VCARD',
      );
      expect((payload.format, payload.name), ('vCard', 'Ada Lovelace'));
      expect(payload.phones, ['+4412345']);
      expect(payload.urls, ['https://x.test/a']);
    });

    test('calendar event', () {
      final payload = expectType<CalendarPayload>(
        'BEGIN:VEVENT\r\nSUMMARY:Ball\r\nDTSTART:20261201T190000\r\nLOCATION:Palace\r\nEND:VEVENT',
      );
      expect((payload.summary, payload.start, payload.location), ('Ball', '20261201T190000', 'Palace'));
    });
  });

  group('geo and payments', () {
    test('geo with query', () {
      final payload = expectType<GeoPayload>('geo:51.5014,-0.1419?q=Buckingham%20Palace');
      expect((payload.latitude, payload.longitude, payload.query), (51.5014, -0.1419, 'Buckingham Palace'));
    });
    for (final bad in ['geo:91,0', 'geo:0,181', 'geo:abc']) {
      test('invalid geo $bad', () => expectType<UnknownPayload>(bad));
    }
    test('bitcoin', () {
      final payload = expectType<PaymentPayload>('bitcoin:bc1qxyz?amount=0.5&label=Donation');
      expect(
        (payload.scheme, payload.address, payload.amount, payload.label),
        ('bitcoin', 'bc1qxyz', '0.5', 'Donation'),
      );
    });
    test('UPI', () {
      final payload = expectType<PaymentPayload>('upi://pay?pa=shop@bank&pn=Shop&am=10');
      expect((payload.address, payload.amount, payload.label), ('shop@bank', '10', 'Shop'));
    });
    test('payment without address is malformed', () => expectType<UnknownPayload>('upi://pay?pn=Shop'));
  });

  group('text and unknown', () {
    test('plain text with embedded link', () {
      final payload = expectType<TextPayload>('Scan for 10% off: https://deal.test/x and more');
      expect(payload.embeddedUrls, ['https://deal.test/x']);
    });
    test('colon text that is not a scheme stays text', () => expectType<TextPayload>('Note: bring tickets'));
    test('empty', () => expect(expectType<UnknownPayload>('   ').reason, UnknownReason.empty));
    test('oversized', () => expect(expectType<UnknownPayload>('a' * 5000).reason, UnknownReason.oversized));
    test('enforces the UTF-8 byte limit for multibyte QR text', () {
      final withinLimit = '\u3042' * ((PayloadClassifier.maxUtf8Bytes - 2) ~/ 3);
      final atLimit = '${withinLimit}AB';
      expectType<TextPayload>(atLimit);
      expect(expectType<UnknownPayload>('${atLimit}C').reason, UnknownReason.oversized);
    });

    test('rejects oversized whitespace before trying to interpret it as empty', () {
      final whitespace = ' ' * (PayloadClassifier.maxLength + 1);
      expect(PayloadClassifier.isWithinInputLimits(whitespace), isFalse);
      expect(expectType<UnknownPayload>(whitespace).reason, UnknownReason.oversized);
    });

    test('malformed escaped fields and URI values produce a malformed result', () {
      for (final value in ['WIFI:S:Example;malformed;', 'MECARD:malformed;', 'SMSTO:+15551234567?body=%', 'tel:%']) {
        expect(expectType<UnknownPayload>(value).reason, UnknownReason.malformed);
      }
    });

    test('control characters', () {
      expect(expectType<UnknownPayload>('hello\u0007world').reason, UnknownReason.controlCharacters);
    });
    test('newlines and tabs are allowed', () => expectType<TextPayload>('line one\nline\ttwo'));
  });

  group('redaction', () {
    test('masks token-like query values only', () {
      final uri = Uri.parse('https://a.test/reset?user=ada&token=abc123&code=999#frag');
      expect(Redaction.url(uri), 'https://a.test/reset?user=ada&token=${Redaction.mask}&code=${Redaction.mask}#frag');
    });
    test('URLs without query are unchanged', () {
      expect(Redaction.url(Uri.parse('https://a.test/x')), 'https://a.test/x');
    });
    test('secrets', () {
      expect(Redaction.secret('s3cr3t'), Redaction.mask);
      expect(Redaction.secret(null), '');
      expect(Redaction.secret(''), '');
    });
  });
}

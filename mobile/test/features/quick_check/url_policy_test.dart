import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/features/quick_check/url_policy.dart';

/// Parity corpus mirrored from backend/tests/test_url_policy.py. The two
/// implementations must accept, reject, and canonicalize identically.
void main() {
  group('normalization parity', () {
    final cases = {
      'https://Example.COM': 'https://example.com/',
      'HTTPS://example.com/Path?q=1#frag': 'https://example.com/Path?q=1',
      'http://example.com:80/a': 'http://example.com/a',
      'https://example.com:443/a': 'https://example.com/a',
      'https://example.com./': 'https://example.com/',
      '  https://example.com/  ': 'https://example.com/',
      'https://bücher.de/': 'https://xn--bcher-kva.de/',
      'https://xn--bcher-kva.de/': 'https://xn--bcher-kva.de/',
      'https://sub_domain.example.com/': 'https://sub_domain.example.com/',
      'https://93.184.216.34/': 'https://93.184.216.34/',
      'https://[2606:2800:220:1:248:1893:25c8:1946]/': 'https://[2606:2800:220:1:248:1893:25c8:1946]/',
    };
    for (final MapEntry(key: raw, value: expected) in cases.entries) {
      test('normalizes $raw', () {
        expect(normalizeUrl(raw).url, expected);
      });
    }
  });

  group('rejection parity', () {
    final invalid = [
      'https:example.com',
      'https:///path',
      'https://exa mple.com',
      'https://example.com/\x00',
      r'https://example.com\@evil.com',
      'https://[::1',
      'https://example.com:99999/',
      'https://example.com:abc/',
      'https://-bad-.example.com/',
      'https://exa%6dple.com/',
      'https://${'a' * 64}.com/',
    ];
    for (final raw in invalid) {
      test('rejects invalid $raw', () {
        expect(
          () => normalizeUrl(raw),
          throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.invalidUrl)),
        );
      });
    }
    final credentials = [
      'https://user:pass@example.com/',
      'https://user@example.com/',
      'https://example.com@127.0.0.1/',
    ];
    for (final raw in credentials) {
      test('rejects credentials $raw', () {
        expect(
          () => normalizeUrl(raw),
          throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.urlCredentialsNotAllowed)),
        );
      });
    }
    test('rejects overlong urls', () {
      const policy = DestinationPolicy();
      final raw = 'https://example.com/${'a' * policy.maxUrlLength}';
      expect(
        () => normalizeUrl(raw),
        throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.urlTooLong)),
      );
    });
    test('rejects unsupported schemes', () {
      expect(
        () => normalizeUrl('ftp://example.com/'),
        throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.unsupportedUrlScheme)),
      );
    });
  });

  group('blocked destination parity (offline literals)', () {
    final blocked = [
      'http://127.0.0.1/',
      'http://127.1/',
      'http://2130706433/',
      'http://0x7f000001/',
      'http://0x7f.0x0.0x0.0x1/',
      'http://0177.0.0.1/',
      'http://017700000001/',
      'http://127.0.0.1./',
      'http://[::1]/',
      'http://[0:0:0:0:0:0:0:1]/',
      'http://[::ffff:127.0.0.1]/',
      'http://[::ffff:7f00:1]/',
      'http://0/',
      'http://0.0.0.0/',
      'http://10.0.0.1/',
      'http://172.16.5.4/',
      'http://192.168.1.1/',
      'http://169.254.169.254/latest/meta-data/',
      'http://[fe80::1]/',
      'http://[fd00::1]/',
      'http://100.64.0.1/',
      'http://198.18.0.1/',
      'http://192.0.2.1/',
      'http://224.0.0.1/',
      'http://255.255.255.255/',
    ];
    for (final raw in blocked) {
      test('blocks $raw', () {
        expect(
          () => normalizeUrl(raw),
          throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.destinationPolicyBlocked)),
        );
      });
    }
    test('blocks disallowed ports', () {
      expect(
        () => normalizeUrl('https://example.com:8443/'),
        throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.destinationPolicyBlocked)),
      );
    });
    test('blocks single-label and internal hostnames', () {
      for (final raw in ['http://localhost/', 'http://router.lan/', 'http://nas.internal/']) {
        expect(
          () => normalizeUrl(raw),
          throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.destinationPolicyBlocked)),
          reason: raw,
        );
      }
    });
  });

  group('punycode', () {
    test('encodes the documented test vectors', () {
      expect(punycodeEncode('bücher'), 'bcher-kva');
      expect(idnaEncode('bücher.de'), 'xn--bcher-kva.de');
    });
  });

  group('checkDestination', () {
    test('passes through validated public addresses', () async {
      final target = normalizeUrl('https://example.com/');
      final addresses = await checkDestination(target, resolver: (host) async => [InternetAddress('93.184.216.34')]);
      expect(addresses, hasLength(1));
    });

    test('blocks when any resolved address is private', () async {
      final target = normalizeUrl('https://example.com/');
      await expectLater(
        checkDestination(
          target,
          resolver: (host) async => [InternetAddress('93.184.216.34'), InternetAddress('192.168.1.1')],
        ),
        throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.destinationPolicyBlocked)),
      );
    });

    test('blocks v4-mapped v6 resolutions', () async {
      final target = normalizeUrl('https://example.com/');
      await expectLater(
        checkDestination(target, resolver: (host) async => [InternetAddress('::ffff:127.0.0.1')]),
        throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.destinationPolicyBlocked)),
      );
    });

    test('reports unresolvable hosts', () async {
      final target = normalizeUrl('https://example.com/');
      await expectLater(
        checkDestination(target, resolver: (host) async => []),
        throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.destinationUnresolvable)),
      );
      await expectLater(
        checkDestination(target, resolver: (host) async => throw const SocketException('no host')),
        throwsA(isA<UrlPolicyException>().having((e) => e.code, 'code', UrlRejectionCode.destinationUnresolvable)),
      );
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/features/payload_result/url_facts.dart';
import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

List<String> factsFor(String url) {
  final uri = Uri.parse(url);
  return UrlFacts.evaluate(uri, isIpLiteral: UrlHeuristics.isIpLiteral(uri.host)).map((fact) => fact.message).toList();
}

void main() {
  group('UrlFacts hosting platforms', () {
    test('detects free deployment platforms on label boundaries', () {
      expect(factsFor('https://my-shop.vercel.app/').single, contains('Vercel'));
      expect(factsFor('https://x.netlify.app').single, contains('Netlify'));
      // the platform suffix explains the ending, so no redundant .io country note
      expect(factsFor('https://user.github.io/page').single, contains('GitHub Pages'));
    });

    test('does not match partial host names', () {
      expect(factsFor('https://vercel.app.evil.example/'), isEmpty);
      expect(factsFor('https://notvercel.app/'), isEmpty);
    });

    test('detects temporary tunnels', () {
      expect(factsFor('https://abc123.ngrok-free.app/').single, contains('temporary tunnel'));
    });

    test('detects AWS hosting with and without region', () {
      final regional = factsFor('http://bw-winelist-website-prod.s3-website-us-west-2.amazonaws.com/winelist-demo/');
      expect(regional.single, contains('Oregon, USA'));
      final plain = factsFor('https://bucket.amazonaws.com/');
      expect(plain.single, 'The hostname indicates Amazon AWS hosting.');
    });

    test('detects CloudFront', () {
      expect(factsFor('https://d111111abcdef8.cloudfront.net/x').single, contains('CloudFront'));
    });
  });

  group('UrlFacts institutional endings', () {
    test('gov and mil are US institutions', () {
      expect(factsFor('https://www.irs.gov/').first, contains('United States government'));
      expect(factsFor('https://www.af.mil/').first, contains('United States military'));
    });

    test('gov.xx second levels are typically government', () {
      expect(factsFor('https://www.gov.uk/').first, contains('typically used by government'));
      expect(factsFor('https://sub.gob.mx/').first, contains('typically used by government'));
    });

    test('edu and ac.xx are academic', () {
      expect(factsFor('https://www.mit.edu/').first, contains('educational institutions'));
      expect(factsFor('https://www.ox.ac.uk/').first, contains('typically used by academic'));
    });
  });

  group('UrlFacts country endings', () {
    test('names known country codes', () {
      expect(factsFor('https://www.example.de/').single, contains('Germany'));
      expect(factsFor('https://www.example.jp/').single, contains('Japan'));
      expect(factsFor('https://www.example.uk/').single, contains('the United Kingdom'));
    });

    test('does not invent countries for generic endings', () {
      expect(factsFor('https://example.com/'), isEmpty);
      expect(factsFor('https://example.org/'), isEmpty);
    });

    test('repurposed country endings carry both halves of the truth', () {
      final io = factsFor('https://example.io/').single;
      expect(io, contains('technically the country code'));
      expect(io, contains('used as a generic ending'));
      final co = factsFor('https://example.co/').single;
      expect(co, contains('technically the country code'));
    });

    test('government second level and country can both be reported', () {
      final facts = factsFor('https://www.gov.uk/');
      expect(facts.any((f) => f.contains('government')), isTrue);
      expect(facts.any((f) => f.contains('the United Kingdom')), isTrue);
    });
  });

  group('UrlFacts downloads and tracking', () {
    test('detects direct downloads', () {
      expect(factsFor('https://example.com/app.apk').single, contains('Android app package'));
      expect(factsFor('https://example.com/files/report.xlsm').single, contains('macro-enabled Excel spreadsheet'));
      expect(factsFor('https://example.com/video.mkv').single, contains('video file'));
      expect(factsFor('https://example.com/setup.deb').single, contains('Debian Linux package'));
      expect(factsFor('https://example.com/page.html'), isEmpty);
      expect(factsFor('https://example.com/files/document.pdf').single, contains('PDF document'));
      expect(factsFor('https://example.com/noextension'), isEmpty);
    });

    test('counts tracking parameters', () {
      expect(factsFor('https://example.com/?utm_source=qr&utm_medium=scan').single, contains('2 tracking parameters'));
      expect(factsFor('https://example.com/?fbclid=abc').single, contains('1 tracking parameter'));
      expect(factsFor('https://example.com/?id=42'), isEmpty);
    });
  });

  group('UrlFacts edge cases', () {
    test('IP literals and empty hosts produce nothing', () {
      expect(factsFor('http://192.168.1.1/admin'), isEmpty);
      expect(UrlFacts.evaluate(Uri.parse('file:///x'), isIpLiteral: false), isEmpty);
    });

    test('facts and warnings are complementary on a realistic link', () {
      final facts = factsFor('http://bw-winelist-website-prod.s3-website-us-west-2.amazonaws.com/winelist-demo/');
      expect(facts.single, contains('Amazon AWS'));
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';

void main() {
  group('AppEnvironment.parse', () {
    test('accepts known names', () {
      expect(AppEnvironment.parse('development'), AppEnvironment.development);
      expect(AppEnvironment.parse(' PROD '), AppEnvironment.production);
    });

    test('rejects unknown names', () {
      expect(
        () => AppEnvironment.parse('staging'),
        throwsA(isA<ConfigurationException>()),
      );
    });
  });

  group('AppConfig.parse', () {
    test('production with https', () {
      final config = AppConfig.parse(
        environment: 'production',
        apiBaseUrl: 'https://api.quisby-rhinestone.test/',
      );
      expect(config.isProduction, isTrue);
      expect(
        config.apiBaseUrl.toString(),
        'https://api.quisby-rhinestone.test',
      );
    });

    test('production rejects http', () {
      expect(
        () => AppConfig.parse(
          environment: 'production',
          apiBaseUrl: 'http://localhost:8000',
        ),
        throwsA(
          isA<ConfigurationException>().having(
            (e) => e.message,
            'message',
            contains('https'),
          ),
        ),
      );
    });

    for (final url in [
      'http://localhost:8000',
      'http://127.0.0.1:8000',
      'http://10.0.2.2:8000',
      'http://192.168.1.20:8000',
      'http://172.20.0.5',
      'http://my-laptop.local:8000',
      'http://[::1]:8000',
    ]) {
      test('development allows http for local host $url', () {
        expect(
          AppConfig.parse(
            environment: 'development',
            apiBaseUrl: url,
          ).environment,
          AppEnvironment.development,
        );
      });
    }

    for (final url in [
      'http://api.quisby-rhinestone.test',
      'http://8.8.8.8',
      'http://172.32.0.1',
    ]) {
      test('development rejects http for public host $url', () {
        expect(
          () => AppConfig.parse(environment: 'development', apiBaseUrl: url),
          throwsA(isA<ConfigurationException>()),
        );
      });
    }

    for (final url in [
      '',
      'not a url',
      '/relative',
      'ftp://api.test',
      'https://user:pass@api.test',
      'https://api.test/v1',
      'https://api.test?x=1',
      'https://api.test#frag',
    ]) {
      test('rejects malformed or non-origin URL "$url"', () {
        expect(
          () => AppConfig.parse(environment: 'development', apiBaseUrl: url),
          throwsA(isA<ConfigurationException>()),
        );
      });
    }

    test('fromEnvironment uses development defaults', () {
      final config = AppConfig.fromEnvironment();
      expect(config.environment, AppEnvironment.development);
      expect(
        config.apiBaseUrl.toString(),
        AppConfig.defaultDevelopmentApiBaseUrl,
      );
    });

    test('exception has readable text', () {
      expect(
        const ConfigurationException('x').toString(),
        'ConfigurationException: x',
      );
    });
  });
}

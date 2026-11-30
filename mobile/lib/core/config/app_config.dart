/// Build-time configuration supplied with `--dart-define`.
///
/// ```text
/// flutter run --dart-define=APP_ENV=development --dart-define=API_BASE_URL=http://10.0.2.2:8000
/// flutter build apk --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://api.example.org
/// ```
///
/// Production builds must use HTTPS. Plain HTTP is accepted only in development
/// and only for local hosts (loopback, emulator aliases, private networks).
library;

import 'dart:io';

enum AppEnvironment {
  development,
  production;

  static AppEnvironment parse(String value) =>
      switch (value.trim().toLowerCase()) {
        'development' || 'dev' => AppEnvironment.development,
        'production' || 'prod' => AppEnvironment.production,
        _ => throw ConfigurationException(
          'Unknown APP_ENV "$value". Use "development" or "production".',
        ),
      };
}

class ConfigurationException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => 'ConfigurationException: $message';
}

class AppConfig {
  const new({required this.environment, required this.apiBaseUrl});

  /// Reads `APP_ENV` and `API_BASE_URL` from `--dart-define` values.
  factory fromEnvironment() => AppConfig.parse(
    environment: const String.fromEnvironment(
      'APP_ENV',
      defaultValue: 'development',
    ),
    apiBaseUrl: const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: defaultDevelopmentApiBaseUrl,
    ),
  );

  /// Validates raw values and builds a configuration.
  ///
  /// Throws [ConfigurationException] when the URL is malformed, carries a
  /// path/query/fragment/credentials, or violates the HTTPS rule.
  factory parse({required String environment, required String apiBaseUrl}) {
    final env = AppEnvironment.parse(environment);
    final uri = Uri.tryParse(apiBaseUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw ConfigurationException(
        'API_BASE_URL "$apiBaseUrl" is not an absolute URL.',
      );
    }
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      throw const ConfigurationException(
        'API_BASE_URL must use https (or http for local development).',
      );
    }
    if (uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const ConfigurationException(
        'API_BASE_URL must be an origin such as https://api.example.org.',
      );
    }
    if (uri.scheme == 'http') {
      if (env == AppEnvironment.production) {
        throw const ConfigurationException(
          'Production builds require an https API_BASE_URL.',
        );
      }
      if (!isLocalHost(uri.host)) {
        throw const ConfigurationException(
          'Plain http is only allowed for local development hosts.',
        );
      }
    }
    return AppConfig(
      environment: env,
      apiBaseUrl: uri.replace(path: ''),
    );
  }

  /// Android emulators reach the host machine at 10.0.2.2.
  static const defaultDevelopmentApiBaseUrl = 'http://10.0.2.2:8000';

  final AppEnvironment environment;
  final Uri apiBaseUrl;

  bool get isProduction => environment == AppEnvironment.production;

  /// Whether [host] is a loopback, emulator, link-local, private, or `.local` host.
  static bool isLocalHost(String host) {
    final name = host.toLowerCase();
    if (name == 'localhost' ||
        name.endsWith('.local') ||
        name == '10.0.2.2' ||
        name == '10.0.3.2') {
      return true;
    }
    final address = InternetAddress.tryParse(
      name.replaceAll('[', '').replaceAll(']', ''),
    );
    if (address == null) {
      return false;
    }
    if (address.isLoopback || address.isLinkLocal) {
      return true;
    }
    if (address.type == InternetAddressType.IPv4) {
      final octets = address.rawAddress;
      return octets[0] == 10 ||
          (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
          (octets[0] == 192 && octets[1] == 168);
    }
    return (address.rawAddress[0] & 0xfe) == 0xfc;
  }
}

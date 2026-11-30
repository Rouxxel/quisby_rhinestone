import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';
import 'package:quisby_rhinestone/core/storage/app_directories.dart';

/// Build-time configuration. Overridden in `main.dart` (and in tests).
final appConfigProvider = Provider<AppConfig>(
  (ref) => throw UnimplementedError(
    'appConfigProvider must be overridden at startup',
  ),
);

/// Application-private directories. Overridden in `main.dart` (and in tests).
final appDirectoriesProvider = Provider<AppDirectories>(
  (ref) => throw UnimplementedError(
    'appDirectoriesProvider must be overridden at startup',
  ),
);

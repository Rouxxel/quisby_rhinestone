import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/app.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/core/storage/app_directories.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Fails fast on invalid --dart-define values (for example http in production)
  final config = AppConfig.fromEnvironment();
  final directories = await AppDirectories.resolve();
  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        appDirectoriesProvider.overrideWithValue(directories),
      ],
      child: const QuisbyRhinestoneApp(),
    ),
  );
}

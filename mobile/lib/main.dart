import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/app/app.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/core/storage/app_directories.dart';
import 'package:quisby_rhinestone/data/database/app_database.dart';
import 'package:quisby_rhinestone/data/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Fails fast on invalid --dart-define values (for example http in production)
  final config = AppConfig.fromEnvironment();
  final directories = await AppDirectories.resolve();
  final database = await AppDatabase.open(p.join(directories.database.path, AppDatabase.fileName));
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(config),
      appDirectoriesProvider.overrideWithValue(directories),
      databaseProvider.overrideWithValue(database),
    ],
  );
  // Retention, artifact cap, and orphan cleanup run in the background at every start
  unawaited(_maintain(container));
  runApp(UncontrolledProviderScope(container: container, child: const QuisbyRhinestoneApp()));
}

Future<void> _maintain(ProviderContainer container) async {
  try {
    final settings = await container.read(localSettingsProvider.future);
    await container.read(storageServiceProvider).runMaintenance(settings);
  } on Object catch (error) {
    debugPrint('Local maintenance failed: ${error.runtimeType}');
  }
}

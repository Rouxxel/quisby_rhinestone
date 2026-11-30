import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/app.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/features/history/history_screen.dart';
import 'package:quisby_rhinestone/features/scanner/scanner_screen.dart';
import 'package:quisby_rhinestone/features/settings/settings_screen.dart';
import 'package:quisby_rhinestone/features/storage_management/data_storage_screen.dart';

Widget _app(String location) => ProviderScope(
  overrides: [
    appConfigProvider.overrideWithValue(
      AppConfig.parse(environment: 'development', apiBaseUrl: 'http://localhost:8000'),
    ),
  ],
  child: QuisbyRhinestoneApp(initialLocation: location),
);

void main() {
  testWidgets('starts on the scanner', (tester) async {
    await tester.pumpWidget(_app(AppRoutes.scanner));
    // The viewfinder shimmer repeats indefinitely, so pump a fixed duration instead of settling
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ScannerScreen), findsOneWidget);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'Quisby-Rhinestone');
    expect(app.debugShowCheckedModeBanner, isFalse);
  });

  final routes = <String, Type>{
    AppRoutes.history: HistoryScreen,
    AppRoutes.settings: SettingsScreen,
    AppRoutes.dataStorage: DataStorageScreen,
  };
  for (final entry in routes.entries) {
    testWidgets('routes ${entry.key} to ${entry.value}', (tester) async {
      await tester.pumpWidget(_app(entry.key));
      await tester.pumpAndSettle();
      expect(find.byType(entry.value), findsOneWidget);
    });
  }

  test('providers must be overridden', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(() => container.read(appConfigProvider), throwsA(anything));
    expect(() => container.read(appDirectoriesProvider), throwsA(anything));
  });
}

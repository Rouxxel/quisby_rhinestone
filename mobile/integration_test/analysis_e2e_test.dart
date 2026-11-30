// End-to-end: app UI -> real backend stack (API, worker, egress proxy, Redis).
//
// 1. Start the backend:  cd backend && docker compose up -d --build
// 2. Start an Android emulator (it reaches the host at 10.0.2.2)
// 3. flutter test integration_test --dart-define=API_BASE_URL=http://10.0.2.2:8000
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/app/app.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/core/storage/app_directories.dart';
import 'package:quisby_rhinestone/data/database/app_database.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_classifier.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';
import 'package:quisby_rhinestone/features/scanner/scanner_screen.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a scanned link is analyzed by the real backend and the report copy is stored', (tester) async {
    final directories = await AppDirectories.resolve();
    final database = await AppDatabase.open(
      p.join(directories.database.path, 'e2e_${DateTime.now().millisecondsSinceEpoch}.db'),
    );
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(AppConfig.fromEnvironment()),
        appDirectoriesProvider.overrideWithValue(directories),
        databaseProvider.overrideWithValue(database),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
      await deleteDatabase(database.path);
    });
    await container.read(localSettingsProvider.notifier).reset();

    final scan = ScanResult(
      payload: PayloadClassifier.classify('https://example.com/'),
      scannedAt: DateTime.now().toUtc(),
      source: ScanSource.camera,
    );
    final entryId = await container.read(scanArchiveProvider).record(scan);
    expect(entryId, isNotNull);

    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QuisbyRhinestoneApp()));
    await tester.pump(const Duration(seconds: 1));
    final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
    unawaited(router.push(scanResultRoute, extra: scan.withEntryId(entryId)));
    await tester.pump(const Duration(seconds: 1));

    for (var i = 0; i < 50 && find.text('Web link').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Web link'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Analyze in sandbox'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Analyze in sandbox'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Only the link is sent'), findsOneWidget);
    await tester.tap(find.text('I understand, analyze'));

    // Poll the UI until the sandbox report arrives (the backend gives up after about a minute)
    for (var i = 0; i < 90 && find.byType(WaxSealBadge).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(WaxSealBadge), findsOneWidget, reason: 'no report within 90 seconds');
    expect(find.text('Final destination'), findsOneWidget);
    expect(find.textContaining('https://example.com'), findsWidgets);

    final detail = await container.read(scanRepositoryProvider).detail(entryId!);
    expect(detail!.reportCopy, isNotNull);
    expect(detail.reportCopy!.report['status'], 'completed');
    debugPrint(
      'E2E verdict: ${detail.reportCopy!.report['riskLevel']}, screenshot: ${detail.reportCopy!.screenshotPath != null}',
    );
  });
}

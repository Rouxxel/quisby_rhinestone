import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/export/export_screen.dart';
import 'package:quisby_rhinestone/features/export/share_adapter.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../helpers/test_storage.dart';

class _RecordingShareAdapter implements ShareAdapter {
  final List<String> sharedPaths = [];

  @override
  Future<bool> share(File file) async {
    sharedPaths.add(file.path);
    return true;
  }
}

void main() {
  late TestStorage t;
  late _RecordingShareAdapter share;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    t = await TestStorage.create();
    share = _RecordingShareAdapter();
  });
  tearDown(() => t.dispose());

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDirectoriesProvider.overrideWithValue(t.directories),
            databaseProvider.overrideWithValue(t.db),
            shareAdapterProvider.overrideWithValue(share),
          ],
          child: MaterialApp(theme: VictorianTheme.light(), home: const ExportScreen()),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
  }

  /// Lets real database/file work finish, then rebuilds. Polls until [done]
  /// or about five seconds pass, because export timing varies under load.
  Future<void> settle(WidgetTester tester, {bool Function()? done}) async {
    for (var i = 0; i < 25; i++) {
      if (done != null && done()) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    // One more cycle so microtasks queued right when [done] became true can finish.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('export creates a ZIP, shares it, and deletes the temporary file afterwards', (tester) async {
    await tester.runAsync(() => t.repository.saveScan(t.scan('https://example.com/')));
    await open(tester);

    await tester.tap(find.text('Export and share'));
    await settle(tester, done: () => share.sharedPaths.isNotEmpty && !File(share.sharedPaths.single).existsSync());

    expect(share.sharedPaths, hasLength(1));
    final sharedPath = share.sharedPaths.single;
    expect(sharedPath, endsWith('.zip'));
    expect(File(sharedPath).existsSync(), isFalse, reason: 'temporary export file must be deleted after sharing');
    expect(find.textContaining('Exported 1 scans'), findsOneWidget);

    final jobs = await tester.runAsync(() => t.db.query('export_jobs'));
    expect(jobs!.single['status'], 'completed');
  });

  testWidgets('choosing the complete profile requires the extra warning first', (tester) async {
    await tester.runAsync(() => t.repository.saveScan(t.scan('https://example.com/')));
    await open(tester);

    await tester.tap(find.text('Complete'));
    await tester.pump();
    await tester.tap(find.text('Export and share'));
    await tester.pump();
    expect(find.text('Export everything'), findsOneWidget);
    expect(share.sharedPaths, isEmpty, reason: 'nothing is exported before the warning is confirmed');

    await tester.tap(find.text('Export everything'));
    await settle(tester, done: () => share.sharedPaths.isNotEmpty && !File(share.sharedPaths.single).existsSync());
    expect(share.sharedPaths, hasLength(1));
    final jobs = await tester.runAsync(() => t.db.query('export_jobs'));
    expect(jobs!.single['profile'], 'complete');
  });

  testWidgets('cancelling the complete-export warning falls back to redacted and exports nothing', (tester) async {
    await open(tester);
    await tester.tap(find.text('Complete'));
    await tester.pump();
    await tester.tap(find.text('Export and share'));
    await tester.pump();
    await tester.tap(find.text('Use redacted instead'));
    await tester.pump();
    expect(share.sharedPaths, isEmpty);
    expect(find.text('Export everything'), findsNothing);
  });

  testWidgets('the provider-governance copy is visible', (tester) async {
    await open(tester);
    expect(find.textContaining('governed by the app or service you choose'), findsOneWidget);
  });
}

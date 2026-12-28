import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/data/export/export_service.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/export/export_screen.dart';
import 'package:quisby_rhinestone/features/export/share_adapter.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../data/scan_repository_test.dart' show report;
import '../../helpers/test_storage.dart';

class _RecordingShareAdapter implements ShareAdapter {
  final List<String> sharedPaths = [];
  final List<Archive> archives = [];
  bool accepted = true;

  @override
  Future<bool> share(File file) async {
    sharedPaths.add(file.path);
    archives.add(ZipDecoder().decodeBytes(file.readAsBytesSync()));
    return accepted;
  }
}

class _PendingExportService extends ExportService {
  new(TestStorage storage) : super(storage.db, storage.artifacts, storage.directories);

  final started = Completer<void>();
  final result = Completer<ExportResult>();

  @override
  Future<ExportResult> export(ExportOptions options) {
    started.complete();
    return result.future;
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

  Future<void> open(WidgetTester tester, {ExportService? exporter}) async {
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
            if (exporter != null) exportServiceProvider.overrideWithValue(exporter),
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
    final startExport = tester.widget<GiltButton>(find.widgetWithText(GiltButton, 'Export and share')).onPressed!;
    startExport();
    startExport();
    await tester.pumpAndSettle();
    expect(find.text('Continue to share'), findsOneWidget);
    expect(find.textContaining('retained raw scan text', findRichText: true), findsOneWidget);
    expect(find.textContaining('zero images', findRichText: true), findsOneWidget);
    expect(share.sharedPaths, isEmpty, reason: 'nothing is exported before the warning is confirmed');

    await tester.tap(find.text('Continue to share'));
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
    await tester.tap(find.text('Use redacted'));
    await tester.pump();
    expect(share.sharedPaths, isEmpty);
    expect(find.text('Continue to share'), findsNothing);
  });

  testWidgets('selected images require a matching warning even on the redacted profile', (tester) async {
    await tester.runAsync(() async {
      final id = await t.repository.saveScan(
        t.scan('https://example.test/', at: DateTime.now(), snapshot: await pngBytes()),
      );
      await t.repository.saveReportCopy(id, report, screenshot: await pngBytes(), screenshotMimeType: 'image/png');
    });
    await open(tester);
    await tester.tap(find.text('7 days'));
    await tester.pump();
    await tester.tap(find.text('Include QR snapshots'));
    await tester.pump();

    await tester.tap(find.text('Export and share'));
    await tester.pumpAndSettle();
    expect(find.text('Include private images?'), findsOneWidget);
    expect(find.textContaining('last 7 days'), findsOneWidget);
    expect(find.textContaining('Cropped QR snapshots and saved full-frame images'), findsOneWidget);
    expect(find.textContaining('Page screenshots and thumbnails can show private information'), findsNothing);
    expect(share.sharedPaths, isEmpty);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(share.sharedPaths, isEmpty);
    expect(await tester.runAsync(() => t.db.query('export_jobs')), isEmpty);

    await tester.tap(find.text('Export and share'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export with images'));
    await settle(tester, done: () => share.sharedPaths.isNotEmpty && !File(share.sharedPaths.single).existsSync());
    final archive = share.archives.single;
    final manifest = jsonDecode(
      utf8.decode(archive.files.singleWhere((file) => file.name == 'manifest.json').content as List<int>),
    ) as Map<String, Object?>;
    final filters = manifest['filters']! as Map<String, Object?>;
    expect(filters['sinceUtc'], isA<String>());
    expect(manifest['profile'], 'redacted');
    expect(archive.files.where((file) => file.name.startsWith('artifacts/')), hasLength(1));
  });

  testWidgets('stale options cannot authorize sharing', (tester) async {
    await open(tester);
    final oldSnapshotChange = tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).onChanged!;
    await tester.tap(find.text('Complete'));
    await tester.pump();
    await tester.tap(find.text('Export and share'));
    await tester.pumpAndSettle();

    oldSnapshotChange(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue to share'));
    await tester.pumpAndSettle();

    expect(share.sharedPaths, isEmpty);
    expect(await tester.runAsync(() => t.db.query('export_jobs')), isEmpty);
  });

  testWidgets('a disposed export screen deletes the ZIP without opening the share sheet', (tester) async {
    final exporter = _PendingExportService(t);
    final file = await tester.runAsync(
      () => File('${t.directories.temporary.path}/pending.zip').writeAsString('archive'),
    );
    await open(tester, exporter: exporter);

    await tester.tap(find.text('Export and share'));
    await tester.pump();
    expect(exporter.started.isCompleted, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    exporter.result.complete(ExportResult(file: file!, entryCount: 1, byteSize: 7, jobId: 'fixture'));
    await settle(tester, done: () => !file.existsSync());

    expect(share.sharedPaths, isEmpty);
    expect(file.existsSync(), isFalse);
  });

  testWidgets('a dismissed share does not show an export success message', (tester) async {
    share.accepted = false;
    await open(tester);
    await tester.tap(find.text('Export and share'));
    await settle(tester, done: () => share.sharedPaths.isNotEmpty && !File(share.sharedPaths.single).existsSync());

    expect(share.sharedPaths, hasLength(1));
    expect(find.textContaining('Sharing did not complete'), findsOneWidget);
    expect(find.textContaining('Exported'), findsNothing);
  });

  testWidgets('the provider-governance copy is visible', (tester) async {
    await open(tester);
    expect(find.textContaining('governed by the app or service you choose'), findsOneWidget);
  });
}

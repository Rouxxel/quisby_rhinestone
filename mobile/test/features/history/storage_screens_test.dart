import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/app.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';
import 'package:quisby_rhinestone/core/external_actions.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/data/local_settings.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/history/history_detail_screen.dart';
import 'package:quisby_rhinestone/features/history/history_screen.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../data/scan_repository_test.dart' show report;
import '../../helpers/test_storage.dart';
import '../quick_check/quick_check_screen_test.dart' show FakeQuickCheckService;

void main() {
  late TestStorage t;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    t = await TestStorage.create();
  });
  tearDown(() => t.dispose());

  Future<void> open(
    WidgetTester tester,
    String location, {
    bool captureActions = false,
    ExternalLauncher? launcher,
    QuickCheckOutcome? quickCheckOutcome,
    Size size = const Size(900, 2400),
    bool sandboxConfigured = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GoRouter? router;
    if (captureActions) {
      router = GoRouter(
        initialLocation: location,
        routes: [
          GoRoute(
            path: '/history/:id',
            builder: (context, state) => HistoryDetailScreen(entryId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: AppRoutes.quickCheck,
            builder: (context, state) => _CapturedDestination((state.extra! as QuickCheckRequest).url),
          ),
          GoRoute(
            path: AppRoutes.analysis,
            builder: (context, state) => _CapturedDestination((state.extra! as AnalysisRequest).url),
          ),
        ],
      );
      addTearDown(router.dispose);
    } else {
      router = null;
    }
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.parse(
                environment: 'development',
                apiBaseUrl: sandboxConfigured ? 'http://localhost:8000' : null,
              ),
            ),
            if (!sandboxConfigured)
              analysisTransportProvider.overrideWith(
                (ref) => throw StateError('Standalone History requested transport'),
              ),
            appDirectoriesProvider.overrideWithValue(t.directories),
            databaseProvider.overrideWithValue(t.db),
            scanRepositoryProvider.overrideWithValue(t.repository),
            storageServiceProvider.overrideWithValue(t.storage),
            if (launcher != null) externalLauncherProvider.overrideWithValue(launcher),
            if (quickCheckOutcome != null) ...[
              indicatorCatalogProvider.overrideWith((ref) async => const IndicatorCatalog({})),
              quickCheckServiceFactoryProvider.overrideWithValue(
                ({required catalog, required urlhausAuthKey}) => FakeQuickCheckService(quickCheckOutcome),
              ),
            ],
          ],
          child: router == null
              ? QuisbyRhinestoneApp(initialLocation: location)
              : MaterialApp.router(theme: VictorianTheme.light(), routerConfig: router),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
  }

  /// Lets real database work finish, then rebuilds.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('History', () {
    testWidgets('shows a failed Quick Check immediately and after reopening History', (tester) async {
      const url = 'https://failed.test/';
      const status = 'Quick Check failed';
      final id = (await tester.runAsync(() async {
        await t.repository.saveScan(t.scan('https://untested.test/'));
        return await t.repository.saveScan(t.scan(url));
      }))!;
      await open(
        tester,
        AppRoutes.history,
        quickCheckOutcome: QuickCheckFailure(QuickCheckFailureKind.offline, detail: 'fixture-diagnostic'),
        size: const Size(390, 844),
      );
      final scope = ProviderScope.containerOf(tester.element(find.byType(HistoryScreen)));
      expect(find.text(status), findsNothing);

      await tester.runAsync(() async {
        await scope.read(quickCheckControllerProvider(QuickCheckRequest(url: url, scanEntryId: id)).notifier).start();
      });
      await settle(tester);
      expect(find.text(status), findsOneWidget);
      expect(find.text('https://untested.test/'), findsOneWidget);
      expect(find.text('fixture-diagnostic'), findsNothing);

      await tester.tap(find.text('Any verdict'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No verdict yet').last);
      await settle(tester);
      expect(find.text(status), findsOneWidget);
      expect(find.text('https://untested.test/'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await open(tester, AppRoutes.history, size: const Size(390, 844));
      expect(find.text(status), findsOneWidget);
      expect(find.text('https://untested.test/'), findsOneWidget);
    });

    testWidgets('lists saved scans newest first and filters by search and type', (tester) async {
      await tester.runAsync(() async {
        await t.repository.saveScan(t.scan('https://older.test/', at: t.clock.now.subtract(const Duration(days: 1))));
        await t.repository.saveScan(t.scan('WIFI:S:Lobby;T:nopass;;'));
      });
      await open(tester, AppRoutes.history);
      expect(find.text('Wi-Fi: Lobby'), findsOneWidget);
      expect(find.text('https://older.test/'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Wi-Fi: Lobby')).dy,
        lessThan(tester.getTopLeft(find.text('https://older.test/')).dy),
      );

      await tester.enterText(find.byType(TextField), 'older');
      await settle(tester);
      expect(find.text('Wi-Fi: Lobby'), findsNothing);
      expect(find.text('https://older.test/'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await settle(tester);
      await tester.tap(find.text('All types'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(payloadTypeLabel(PayloadType.wifi)).last);
      await settle(tester);
      expect(find.text('Wi-Fi: Lobby'), findsOneWidget);
      expect(find.text('https://older.test/'), findsNothing);
    });

    testWidgets('history list masks authenticator codes and credentials in legacy previews', (tester) async {
      await tester.runAsync(() async {
        await t.repository.saveScan(t.scan('otpauth://totp/Demo?secret=fixture-otp'));
        final id = await t.repository.saveScan(t.scan('https://safe.example/'));
        await t.db.update(
          'scan_entries',
          {'payload_preview': 'https://safe.example/#/callback?token=fixture-legacy'},
          where: 'id = ?',
          whereArgs: [id],
        );
      });
      await open(tester, AppRoutes.history);
      await settle(tester);
      expect(find.text(Redaction.otpPreview), findsOneWidget);
      expect(find.text('https://safe.example/#/callback?token=${Redaction.mask}'), findsOneWidget);
      expect(find.textContaining('fixture-'), findsNothing);
    });

    testWidgets('legacy credential links remain readable and can only copy a redacted destination', (tester) async {
      const raw = 'https://safe.example/?token=fixture-history&view=ok';
      const safe = 'https://safe.example/?token=${Redaction.mask}&view=ok';
      final launcher = _ClipboardRecorder();
      final id = (await tester.runAsync(() async {
        final scan = await t.repository.saveScan(t.scan(raw, snapshot: await pngBytes()));
        await t.db.update(
          'scan_entries',
          {'payload_preview': raw, 'payload_full': raw, 'payload_sensitive': 0},
          where: 'id = ?',
          whereArgs: [scan],
        );
        return scan;
      }))!;
      await open(tester, '/history/$id', launcher: launcher);
      await settle(tester);
      expect(find.text(safe), findsOneWidget);
      expect(find.textContaining('fixture-history'), findsNothing);
      expect(
        find.byWidgetPredicate((widget) => widget is Image && widget.semanticLabel == 'Saved QR code'),
        findsNothing,
      );
      expect(find.text('Copy full link'), findsNothing);
      expect(find.text('Open in browser'), findsNothing);
      expect(find.text('Quick check'), findsNothing);
      expect(find.text('Analyze in sandbox'), findsNothing);
      await tester.tap(find.text('Copy redacted link'));
      await tester.pumpAndSettle();
      expect(launcher.copied, [safe]);
    });

    testWidgets('new redacted saved links cannot launch the preview or request analysis', (tester) async {
      const raw = 'https://safe.example/reset/fixture-history';
      const safe = 'https://safe.example/reset/${Redaction.mask}';
      final launcher = _ClipboardRecorder();
      final id = (await tester.runAsync(() async {
        final scan = await t.repository.saveScan(t.scan(raw));
        expect((await t.repository.detail(scan))!.payloadFull, isNull);
        return scan;
      }))!;
      await open(tester, '/history/$id', launcher: launcher);
      await settle(tester);
      expect(find.text(safe), findsOneWidget);
      expect(find.textContaining('fixture-history'), findsNothing);
      expect(find.text('Open in browser'), findsNothing);
      expect(find.text('Quick check'), findsNothing);
      expect(find.text('Analyze in sandbox'), findsNothing);
      await tester.tap(find.text('Copy redacted link'));
      await tester.pumpAndSettle();
      expect(launcher.copied, [safe]);
    });

    testWidgets('redacted history records cannot reveal or copy their original credentials', (tester) async {
      final launcher = _ClipboardRecorder();
      final id = (await tester.runAsync(() async {
        final scan = await t.repository.saveScan(
          t.scan('WIFI:T:WPA;S:Demo;P:fixture-wifi;;', snapshot: await pngBytes()),
        );
        expect((await t.repository.detail(scan))!.payloadFull, isNull);
        return scan;
      }))!;
      await open(tester, '/history/$id', launcher: launcher);
      await settle(tester);
      expect(find.text('Wi-Fi: Demo'), findsOneWidget);
      expect(find.textContaining('fixture-wifi'), findsNothing);
      expect(
        find.byWidgetPredicate((widget) => widget is Image && widget.semanticLabel == 'Saved QR code'),
        findsNothing,
      );
      expect(find.textContaining('Copy'), findsNothing);
      expect(find.textContaining('Reveal'), findsNothing);
      expect(launcher.copied, isEmpty);
    });

    testWidgets('a saved authenticator QR hides its account setup and snapshot', (tester) async {
      final id = (await tester.runAsync(() async {
        return await t.repository.saveScan(
          t.scan('otpauth://hotp/Demo?secret=fixture-otp', snapshot: await pngBytes()),
        );
      }))!;
      await open(tester, '/history/$id');
      await settle(tester);
      expect(find.text(Redaction.otpPreview), findsOneWidget);
      expect(find.textContaining('fixture-otp'), findsNothing);
      expect(
        find.byWidgetPredicate((widget) => widget is Image && widget.semanticLabel == 'Saved QR code'),
        findsNothing,
      );
      expect(find.textContaining('Copy'), findsNothing);
      expect(find.textContaining('Reveal'), findsNothing);
    });

    testWidgets('empty history explains itself', (tester) async {
      await open(tester, AppRoutes.history);
      expect(find.text('No saved scans yet.'), findsOneWidget);
    });

    testWidgets('a stored verdict takes priority over a later failure and can still be filtered', (tester) async {
      await tester.runAsync(() async {
        final checked = await t.repository.saveScan(t.scan('https://checked.test/'));
        await t.repository.saveReportCopy(checked, report); // verdict: high
        await t.repository.recordEvent(checked, ProcessStage.quickCheckCompleted, detail: {'outcome': 'timeout'});
        final unchecked = await t.repository.saveScan(t.scan('https://unchecked.test/'));
        await t.repository.recordEvent(unchecked, ProcessStage.quickCheckRequested);
      });
      await open(tester, AppRoutes.history);
      await settle(tester);
      expect(find.text('https://checked.test/'), findsOneWidget);
      expect(find.text('https://unchecked.test/'), findsOneWidget);

      expect(find.text('High risk'), findsOneWidget);
      expect(find.text('Quick Check failed'), findsNothing);

      // Glyph colors: checked entries use the risk palette, unchecked are dimmed outline
      final icons = tester.widgetList<Icon>(find.byIcon(Icons.qr_code_2)).toList();
      expect(icons.length, 2);
      final colors = icons.map((icon) => icon.color).toSet();
      expect(colors.length, 2, reason: 'checked and unchecked glyphs must differ');

      // Filtering by High risk keeps only the checked entry
      await tester.tap(find.text('Any verdict'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('High risk').last);
      await settle(tester);
      expect(find.text('https://checked.test/'), findsOneWidget);
      expect(find.text('https://unchecked.test/'), findsNothing);

      // No verdict yet keeps the entry with an unfinished check.
      await tester.tap(find.text('High risk').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('No verdict yet').last);
      await settle(tester);
      expect(find.text('https://checked.test/'), findsNothing);
      expect(find.text('https://unchecked.test/'), findsOneWidget);

      // Unknown verdict on an empty match explains the filters honestly
      await tester.tap(find.text('No verdict yet').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unknown').last);
      await settle(tester);
      expect(find.textContaining('No scans match these filters'), findsOneWidget);
    });

    testWidgets('detail shows gold section titles, url findings, and collapsible sections', (tester) async {
      late String id;
      await tester.runAsync(() async {
        id = await t.repository.saveScan(
          t.scan('http://bw-winelist-website-prod.s3-website-us-west-2.amazonaws.com/winelist-demo/'),
        );
      });
      await open(tester, '/history/$id');
      await settle(tester);

      // Section titles in gold
      expect(find.text('Content'), findsOneWidget);
      expect(find.text('Findings'), findsOneWidget);
      expect(find.text('Timeline'), findsOneWidget);

      // The heuristic warning and the extracted url facts are both listed
      expect(find.textContaining('not encrypted'), findsOneWidget);
      expect(find.textContaining('Amazon AWS hosting in Oregon, USA'), findsOneWidget);

      // Collapsing Content hides the findings; expanding brings them back
      await tester.tap(find.text('Content'));
      await tester.pumpAndSettle();
      expect(find.text('Findings'), findsNothing);
      expect(find.text('Content · 2 findings'), findsOneWidget);
      await tester.tap(find.text('Content · 2 findings'));
      await tester.pumpAndSettle();
      expect(find.text('Findings'), findsOneWidget);
    });

    testWidgets('detail offers quick check, analysis, open and copy when no report exists', (tester) async {
      late String id;
      await tester.runAsync(() async {
        id = await t.repository.saveScan(t.scan('https://fresh.example/'));
      });
      await open(tester, '/history/$id');
      await settle(tester);
      expect(find.text('Quick check'), findsOneWidget);
      expect(find.text('Analyze in sandbox'), findsOneWidget);
      expect(find.text('Open in browser'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      // The actions sit at the top, above the content and everything after it
      expect(tester.getRect(find.text('Copy')).bottom, lessThan(tester.getRect(find.text('Content')).top));
    });

    testWidgets('standalone detail shows sandbox availability and keeps local actions', (tester) async {
      const url = 'https://fresh.example/';
      final id = (await tester.runAsync(() async {
        await LocalSettingsStore(SharedPreferencesAsync())
            .save(const LocalSettings(quickCheckDisclosureAccepted: true));
        return await t.repository.saveScan(t.scan(url));
      }))!;
      await open(tester, '/history/$id', sandboxConfigured: false, captureActions: true, size: const Size(390, 844));
      await settle(tester);

      final unavailable = find.text('Sandbox unavailable');
      await tester.ensureVisible(unavailable);
      await tester.tap(unavailable);
      await tester.pumpAndSettle();
      expect(unavailable.hitTestable(), findsOneWidget);
      expect(find.text('Analyze in sandbox'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Open in browser'), findsOneWidget);

      final quickCheck = find.text('Quick check');
      await Scrollable.ensureVisible(tester.element(quickCheck), alignment: 0.5);
      await tester.pump();
      await tester.tap(quickCheck);
      await settle(tester);
      expect(find.text('Requested URL: $url'), findsOneWidget);
    });

    testWidgets('history preview and both analysis routes use the same canonical destination', (tester) async {
      const canonical = 'https://xn--caf-dma.example/menu?q=ok';
      late String id;
      await tester.runAsync(() async {
        await LocalSettingsStore(SharedPreferencesAsync())
            .save(const LocalSettings(quickCheckDisclosureAccepted: true, remoteDisclosureAccepted: true));
        id = await t.repository.saveScan(t.scan('https://website.example/menu'));
        await t.db.update(
          'scan_entries',
          {
            'payload_full': 'HTTPS://Café.Example:443/menu?q=ok',
            'payload_preview': 'HTTPS://Café.Example:443/menu?q=ok',
          },
          where: 'id = ?',
          whereArgs: [id],
        );
      });
      await open(tester, '/history/$id', captureActions: true);
      await settle(tester);
      expect(find.text(canonical), findsOneWidget);
      expect(find.text('Scheme'), findsOneWidget);
      expect(find.text('Hostname (ASCII)'), findsOneWidget);
      expect(find.text('xn--caf-dma.example'), findsOneWidget);
      expect(find.text('Hostname (Unicode)'), findsOneWidget);
      expect(find.text('café.example'), findsOneWidget);
      expect(find.text('Port (explicit)'), findsOneWidget);
      expect(find.text('443'), findsOneWidget);

      for (final label in ['Quick check', 'Analyze in sandbox']) {
        await tester.tap(find.text(label));
        await settle(tester);
        expect(find.text('Requested URL: $canonical'), findsOneWidget);
        await tester.tap(find.text('Back to history'));
        await settle(tester);
      }
    });

    testWidgets('history shows the destination of long URLs and escapes hidden characters', (tester) async {
      final url = 'https://website.example:8443/%E2%81%A7%E2%80%A9/${'a' * 700}';
      late String id;
      await tester.runAsync(() async {
        id = await t.repository.saveScan(t.scan(url));
      });
      await open(tester, '/history/$id');
      await settle(tester);

      expect(find.text('Hostname'), findsOneWidget);
      expect(find.text('website.example'), findsOneWidget);
      expect(find.text('Port (explicit)'), findsOneWidget);
      expect(find.text('8443'), findsOneWidget);
      expect(find.textContaining('[U+2067][U+2029]'), findsOneWidget);
      expect(find.text(url), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unsafe legacy links cannot open or analyze and do not reveal userinfo', (tester) async {
      for (final raw in [
        'https://invalid host:fixture-secret@website.example/menu',
        'https://fixture-user:fixture-secret@website.example/menu',
      ]) {
        late String id;
        await tester.runAsync(() async {
          id = await t.repository.saveScan(t.scan('https://website.example/menu'));
          await t.db.update(
            'scan_entries',
            {'payload_full': raw, 'payload_preview': raw},
            where: 'id = ?',
            whereArgs: [id],
          );
        });
        await open(tester, '/history/$id', captureActions: true);
        await settle(tester);
        for (final label in ['Open in browser', 'Quick check', 'Analyze in sandbox']) {
          expect(find.text(label), findsNothing);
        }
        expect(find.textContaining('fixture-secret'), findsNothing);
        expect(find.textContaining('fixture-user'), findsNothing);
        if (!raw.contains('invalid host')) {
          expect(find.text('Hostname'), findsOneWidget);
          expect(find.text('website.example'), findsOneWidget);
        }
      }
    });

    testWidgets('detail after a static quick check offers only the sandbox escalation', (tester) async {
      late String id;
      await tester.runAsync(() async {
        id = await t.repository.saveScan(t.scan('https://static.example/'));
        await t.repository.saveReportCopy(id, {...report, 'staticInspection': true});
      });
      await open(tester, '/history/$id');
      await settle(tester);
      expect(find.text('Quick check'), findsNothing);
      expect(find.text('Analyze in sandbox'), findsOneWidget);
      expect(find.text('Open in browser'), findsOneWidget);
    });

    testWidgets('detail after a sandbox analysis offers no re-analysis, only open and copy', (tester) async {
      late String id;
      await tester.runAsync(() async {
        id = await t.repository.saveScan(t.scan('https://sandboxed.example/'));
        await t.repository.saveReportCopy(id, report);
      });
      await open(tester, '/history/$id');
      await settle(tester);
      expect(find.text('Quick check'), findsNothing);
      expect(find.text('Analyze in sandbox'), findsNothing);
      expect(find.text('Open in browser'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
    });

    testWidgets('detail shows payload, timeline, and a clearly historical report copy; delete asks first', (
      tester,
    ) async {
      late String id;
      await tester.runAsync(() async {
        id = await t.repository.saveScan(t.scan('https://short.test/x', snapshot: await pngBytes()));
        await t.repository.saveReportCopy(id, report);
      });
      await open(tester, '/history/$id');
      await settle(tester);
      expect(find.text('https://short.test/x'), findsOneWidget);
      expect(find.byKey(const Key('historical-report-label')), findsOneWidget);
      expect(find.textContaining('not a live result'), findsOneWidget);
      expect(find.text('Strong warning signs.'), findsOneWidget);
      for (final stage in ['Code detected', 'Content classified', 'Report copy saved']) {
        expect(find.text(stage), findsOneWidget);
      }
      expect(find.text(stageLabel(ProcessStage.heuristics)), findsOneWidget);

      await tester.tap(find.byTooltip('Delete this scan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => t.repository.count()), 1);

      await tester.tap(find.byTooltip('Delete this scan'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await settle(tester);
      expect(await tester.runAsync(() => t.repository.count()), 0);
      // The delete continuation (revision bump) may still be in flight after the SQL
      // commits; let it finish before unmounting, or it uses a disposed provider.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      // Files still open on screen are removed by orphan cleanup
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(t.storage.cleanOrphans);
      expect(t.artifacts.filesOnDisk(), isEmpty);
    });
  });

  group('Data & Storage', () {
    testWidgets('shows usage and deletes everything only after confirmation', (tester) async {
      await tester.runAsync(() async {
        await t.repository.saveScan(t.scan('a', snapshot: await pngBytes(padTo: 3000)));
        await t.repository.saveScan(t.scan('b'));
      });
      await open(tester, AppRoutes.dataStorage);
      await settle(tester);
      expect(find.textContaining('(2 scans)'), findsOneWidget);
      expect(find.textContaining('Images and screenshots: 2.9 KB'), findsOneWidget);

      await tester.tap(find.text('Delete all scan data'));
      await tester.pumpAndSettle();
      expect(find.textContaining('permanently deleted'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => t.repository.count()), 2);

      await tester.tap(find.text('Delete all scan data'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete all'));
      await settle(tester);
      expect(await tester.runAsync(() => t.repository.count()), 0);
      for (var attempt = 0; attempt < 10 && find.textContaining('(0 scans)').evaluate().isEmpty; attempt++) {
        await settle(tester);
      }
      expect(find.textContaining('(0 scans)'), findsOneWidget);
    });

    testWidgets('clear images keeps scans', (tester) async {
      await tester.runAsync(() async {
        await t.repository.saveScan(t.scan('a', snapshot: await pngBytes()));
      });
      await open(tester, AppRoutes.dataStorage);
      await tester.tap(find.text('Clear images'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
      await settle(tester);
      expect(t.artifacts.filesOnDisk(), isEmpty);
      expect(await tester.runAsync(() => t.repository.count()), 1);
    });

    testWidgets('session-only toggle and retention are saved', (tester) async {
      await open(tester, AppRoutes.dataStorage);
      await settle(tester);
      await tester.tap(find.byKey(const Key('persistence-switch')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('retention-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(RetentionPeriod.days7.label).last);
      await settle(tester);
      final stored = await tester.runAsync(() => LocalSettingsStore(SharedPreferencesAsync()).load());
      expect(stored!.persistenceEnabled, isFalse);
      expect(stored.retention, RetentionPeriod.days7);
    });
  });

  testWidgets('session-only mode: history shows a notice and archive records nothing', (tester) async {
    await tester.runAsync(
      () => LocalSettingsStore(SharedPreferencesAsync()).save(const LocalSettings(persistenceEnabled: false)),
    );
    await open(tester, AppRoutes.history);
    await settle(tester);
    expect(find.byKey(const Key('session-only-notice')), findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(find.byType(HistoryScreen)));
    final id = await tester.runAsync(() => container.read(scanArchiveProvider).record(t.scan('https://a.test')));
    expect(id, isNull);
    expect(await tester.runAsync(() => t.repository.count()), 0);
  });
}

class _ClipboardRecorder implements ExternalLauncher {
  final copied = <String>[];

  @override
  Future<void> copy(String text) async => copied.add(text);

  @override
  Future<bool> open(Uri uri) async => false;
}

class _CapturedDestination extends StatelessWidget {
  const new(this.url);

  final String url;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Text('Requested URL: $url'),
        TextButton(onPressed: () => context.pop(), child: const Text('Back to history')),
      ],
    ),
  );
}

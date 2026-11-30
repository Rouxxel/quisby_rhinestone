import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/data/local_settings.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_models.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_report_screen.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_transport.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../helpers/test_storage.dart';

const url = 'https://short.test/x';

AnalysisSnapshot snap(String status, [Map<String, Object?> extra = const {}]) =>
    AnalysisSnapshot({'analysisId': 'a1', 'status': status, 'inputUrl': url, ...extra});

final AnalysisSnapshot completedReport = snap('completed', {
  'finalUrl': 'https://final.test/login',
  'riskScore': 72,
  'riskLevel': 'high',
  'confidence': 'medium',
  'summary': 'This link shows strong warning signs.',
  'redirects': [
    {'sequence': 0, 'url': url, 'statusCode': 302},
    {'sequence': 1, 'url': 'https://final.test/login', 'statusCode': 200},
  ],
  'tls': {'valid': true, 'issuer': 'Example CA', 'subject': 'final.test'},
  'indicators': [
    {
      'code': 'credential_form',
      'category': 'page_behavior',
      'severity': 'high',
      'confidence': 'medium',
      'message': 'The page asks for a password.',
    },
  ],
  'screenshotUrl': '/api/v1/analyses/a1/screenshot',
});

class FakeTransport implements AnalysisTransport {
  int submissions = 0;
  AnalysisApiException? submitError;
  late StreamController<AnalysisSnapshot> statuses;
  AnalysisScreenshot? screenshot;

  @override
  Future<AnalysisSubmission> submit(String url) async {
    submissions++;
    if (submitError != null) {
      throw submitError!;
    }
    statuses = StreamController<AnalysisSnapshot>();
    return const AnalysisSubmission(analysisId: 'a1', status: AnalysisStatus.queued);
  }

  @override
  Stream<AnalysisSnapshot> watchStatus(String analysisId) => statuses.stream;

  @override
  Future<AnalysisScreenshot?> fetchScreenshot(String analysisId) async => screenshot;
}

void main() {
  late TestStorage t;
  late FakeTransport transport;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    t = await TestStorage.create();
    transport = FakeTransport()..screenshot = AnalysisScreenshot(await pngBytes(width: 20, height: 10), 'image/png');
  });
  tearDown(() => t.dispose());

  List<Override> overrides() => [
    appConfigProvider.overrideWithValue(
      AppConfig.parse(environment: 'development', apiBaseUrl: 'http://localhost:8000'),
    ),
    appDirectoriesProvider.overrideWithValue(t.directories),
    databaseProvider.overrideWithValue(t.db),
    scanRepositoryProvider.overrideWithValue(t.repository),
    analysisTransportProvider.overrideWithValue(transport),
    indicatorCatalogProvider.overrideWith(
      (ref) async => IndicatorCatalog.fromJson(File('assets/catalog/indicator_catalog.json').readAsStringSync()),
    ),
  ];

  group('controller', () {
    test('completes, fetches the screenshot, saves the report copy, and records events', () async {
      final entryId = await t.repository.saveScan(t.scan(url));
      final container = ProviderContainer(overrides: overrides());
      addTearDown(container.dispose);
      final request = AnalysisRequest(url: url, scanEntryId: entryId);
      final run = container.read(analysisControllerProvider(request).notifier).start();
      for (
        var i = 0;
        i < 500 && container.read(analysisControllerProvider(request)).phase != AnalysisPhase.waiting;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(container.read(analysisControllerProvider(request)).phase, AnalysisPhase.waiting);
      transport.statuses
        ..add(snap('queued'))
        ..add(snap('running'))
        ..add(completedReport);
      await run;
      await transport.statuses.close();
      final state = container.read(analysisControllerProvider(request));
      expect(state.phase, AnalysisPhase.completed);
      expect(state.screenshot, isNotNull);
      final detail = (await t.repository.detail(entryId))!;
      expect(detail.entry.verdict, RiskLevel.high);
      expect(detail.reportCopy!.report['summary'], 'This link shows strong warning signs.');
      expect(detail.reportCopy!.screenshotPath, isNotNull);
      expect(
        detail.events.map((e) => e.stage),
        containsAllInOrder([ProcessStage.remoteRequested, ProcessStage.remoteCompleted, ProcessStage.reportSaved]),
      );
    });

    test('starting twice (re-opening, backgrounding) never submits twice', () async {
      final container = ProviderContainer(overrides: overrides());
      addTearDown(container.dispose);
      const request = AnalysisRequest(url: url);
      final controller = container.read(analysisControllerProvider(request).notifier);
      unawaited(controller.start());
      unawaited(controller.start());
      await pumpEventQueue();
      unawaited(controller.start());
      expect(transport.submissions, 1);
      transport.statuses.add(completedReport);
      await pumpEventQueue();
      await controller.start();
      expect(transport.submissions, 1, reason: 'a completed analysis is not resubmitted');
    });

    test('session-only analyses are shown but not stored', () async {
      final container = ProviderContainer(overrides: overrides());
      addTearDown(container.dispose);
      const request = AnalysisRequest(url: url);
      final run = container.read(analysisControllerProvider(request).notifier).start();
      await pumpEventQueue();
      transport.statuses.add(completedReport);
      await run;
      expect(container.read(analysisControllerProvider(request)).phase, AnalysisPhase.completed);
      expect(await t.db.query('analysis_report_copies'), isEmpty);
    });

    for (final status in ['failed', 'rejected', 'expired']) {
      test('terminal $status ends in the failed phase and is recorded', () async {
        final entryId = await t.repository.saveScan(t.scan(url));
        final container = ProviderContainer(overrides: overrides());
        addTearDown(container.dispose);
        final request = AnalysisRequest(url: url, scanEntryId: entryId);
        final run = container.read(analysisControllerProvider(request).notifier).start();
        await pumpEventQueue();
        transport.statuses.add(
          snap(status, {
            'error': {'code': 'navigation_timeout'},
          }),
        );
        await run;
        expect(container.read(analysisControllerProvider(request)).phase, AnalysisPhase.failed);
        expect(await t.db.query('analysis_report_copies'), isEmpty);
        final detail = (await t.repository.detail(entryId))!;
        expect(detail.events.last.stage, ProcessStage.remoteCompleted);
        expect(detail.events.last.detail?['status'], status);
      });
    }

    test('offline submission fails; manual retry submits again', () async {
      transport.submitError = const AnalysisApiException(AnalysisErrorKind.offline);
      final container = ProviderContainer(overrides: overrides());
      addTearDown(container.dispose);
      const request = AnalysisRequest(url: url);
      final controller = container.read(analysisControllerProvider(request).notifier);
      await controller.start();
      expect(container.read(analysisControllerProvider(request)).error?.kind, AnalysisErrorKind.offline);
      transport.submitError = null;
      final retry = controller.retry();
      await pumpEventQueue();
      transport.statuses.add(completedReport);
      await retry;
      expect(transport.submissions, 2);
      expect(container.read(analysisControllerProvider(request)).phase, AnalysisPhase.completed);
    });

    test('stream errors (expired while polling) end in the failed phase', () async {
      final container = ProviderContainer(overrides: overrides());
      addTearDown(container.dispose);
      const request = AnalysisRequest(url: url);
      final run = container.read(analysisControllerProvider(request).notifier).start();
      await pumpEventQueue();
      transport.statuses.addError(const AnalysisApiException(AnalysisErrorKind.expired));
      await run;
      expect(container.read(analysisControllerProvider(request)).error?.kind, AnalysisErrorKind.expired);
    });
  });

  group('screens', () {
    Future<void> showScreen(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides(),
            child: MaterialApp(
              theme: VictorianTheme.light(),
              home: MediaQuery(data: const MediaQueryData(disableAnimations: true), child: child),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    }

    testWidgets('progress, then the full report with catalog explanations and the screenshot as an image', (
      tester,
    ) async {
      await showScreen(tester, const AnalysisReportScreen(request: AnalysisRequest(url: url)));
      await tester.pump();
      expect(find.byType(GildedHourglass), findsOneWidget);
      expect(find.text('Nothing is opened on your phone.'), findsOneWidget);
      expect(transport.submissions, 1);
      await tester.runAsync(() async {
        transport.statuses.add(snap('running'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.text('Opening the link in an isolated browser…'), findsOneWidget);
      await tester.runAsync(() async {
        transport.statuses.add(completedReport);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(tester.widget<WaxSealBadge>(find.byType(WaxSealBadge)).level, RiskLevel.high);
      expect(find.text('Risk score 72/100 · Confidence: medium'), findsOneWidget);
      expect(find.text('This link shows strong warning signs.'), findsOneWidget);
      expect(find.text('https://final.test/login'), findsOneWidget);
      expect(find.textContaining('2. https://final.test/login'), findsOneWidget);
      expect(find.text('Issued by: Example CA'), findsOneWidget);
      expect(find.text('Asks for a password'), findsOneWidget);
      expect(find.textContaining('Fake sign-in pages imitate real services'), findsOneWidget);
      expect(find.bySemanticsLabel('Screenshot taken in the sandbox'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('failures explain themselves and offer a retry', (tester) async {
      transport.submitError = const AnalysisApiException(
        AnalysisErrorKind.rejected,
        code: 'destination_policy_blocked',
      );
      await showScreen(tester, const AnalysisReportScreen(request: AnalysisRequest(url: 'https://10.0.0.1/')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(find.textContaining('private or prohibited network address'), findsOneWidget);
      expect(find.text('No result does not mean the link is trustworthy.'), findsOneWidget);
      transport.submitError = null;
      await tester.tap(find.text('Try again'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(transport.submissions, 2);
    });

    testWidgets('the disclosure is shown before the first analysis and remembered', (tester) async {
      var results = <bool>[];
      await showScreen(
        tester,
        Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () async => results.add(await ensureRemoteDisclosure(context, ref)),
            child: const Text('go'),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(find.textContaining('Only the link is sent'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(results, [false]);

      await tester.tap(find.text('go'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.tap(find.text('I understand, analyze'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      expect(results, [false, true]);
      final stored = await tester.runAsync(() => LocalSettingsStore(SharedPreferencesAsync()).load());
      expect(stored!.remoteDisclosureAccepted, isTrue);

      results = [];
      await tester.tap(find.text('go'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(find.textContaining('Only the link is sent'), findsNothing);
      expect(results, [true]);
    });
  });

  test('the bundled indicator catalog is identical to the backend catalog', () {
    final mobile = File('assets/catalog/indicator_catalog.json').readAsStringSync();
    final backend = File('../backend/src/core_specs/catalog/indicator_catalog.json').readAsStringSync();
    expect(jsonDecode(mobile), jsonDecode(backend));
    expect(IndicatorCatalog.fromJson(mobile)['credential_form']?.title, 'Asks for a password');
    expect(IndicatorCatalog.fromJson(mobile)['unknown_future_code'], isNull);
  });
}

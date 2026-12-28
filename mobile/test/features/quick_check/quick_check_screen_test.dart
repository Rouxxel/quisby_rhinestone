import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_report_screen.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_service.dart';
import 'package:quisby_rhinestone/features/quick_check/static_indicators.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Canned inspections for widget tests: no network is ever touched.
class FakeQuickCheckService extends QuickCheckService {
  new(this.outcome, {this.onInspect, this.inspectOverride});

  final QuickCheckOutcome outcome;
  final VoidCallback? onInspect;
  final Future<QuickCheckOutcome> Function()? inspectOverride;

  @override
  Future<QuickCheckOutcome> inspect(String url, {IndicatorCatalog? catalog}) async {
    onInspect?.call();
    return inspectOverride == null ? outcome : await inspectOverride!();
  }
}

QuickCheckReport sampleReport() => QuickCheckReport({
  'status': 'completed',
  'tier': 'static_quick_check',
  'staticInspection': true,
  'inputUrl': 'https://example.com/',
  'finalUrl': 'https://example.com/login',
  'riskScore': 50,
  'riskLevel': 'suspicious',
  'confidence': 'medium',
  'summary': 'This link shows some warning signs: asks for a password.',
  'redirects': [
    {'sequence': 0, 'url': 'https://example.com/', 'statusCode': 302},
    {'sequence': 1, 'url': 'https://example.com/login', 'statusCode': 200},
  ],
  'tls': {'valid': true, 'subject': 'CN=example.com', 'issuer': 'CN=Test CA'},
  'indicators': [
    {'code': 'credential_form', 'severity': 'high', 'message': 'The page asks for a password.'},
  ],
});

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  });

  // The catalog is loaded from the file once and injected: re-resolving the
  // rootBundle asset in every fresh test scope hangs under flutter_test.
  late final catalog = IndicatorCatalog.fromJson(File('assets/catalog/indicator_catalog.json').readAsStringSync());

  Widget app(
    QuickCheckOutcome outcome, {
    Widget? home,
    VoidCallback? onInspect,
    Future<QuickCheckOutcome> Function()? inspectOverride,
    bool sandboxConfigured = false,
  }) => ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(
        AppConfig.parse(environment: 'production', apiBaseUrl: sandboxConfigured ? 'https://sandbox.example' : null),
      ),
      analysisTransportProvider.overrideWith((ref) => throw StateError('Quick Check requested remote transport')),
      indicatorCatalogProvider.overrideWith((ref) async => catalog),
      quickCheckServiceFactoryProvider.overrideWithValue(
        ({required catalog, required urlhausAuthKey}) =>
            FakeQuickCheckService(outcome, onInspect: onInspect, inspectOverride: inspectOverride),
      ),
    ],
    child: MaterialApp(
      theme: VictorianTheme.light(),
      home: home ?? const QuickCheckReportScreen(request: QuickCheckRequest(url: 'https://example.com/')),
    ),
  );

  /// Polls until [done] or about four seconds pass, because catalog asset
  /// loading and settings latency vary under load.
  Future<void> settle(WidgetTester tester, {bool Function()? done}) async {
    for (var i = 0; i < 40; i++) {
      if (done != null && done()) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
  }

  testWidgets('failure renders the honest message and retry', (tester) async {
    await tester.pumpWidget(app(QuickCheckFailure(QuickCheckFailureKind.offline)));
    await settle(tester, done: () => tester.any(find.byKey(const Key('quick-check-failure'))));

    expect(find.byKey(const Key('quick-check-failure')), findsOneWidget);
    expect(find.textContaining('could not be reached'), findsOneWidget);
    expect(find.text('No result does not mean the link is trustworthy.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('stalled inspection times out and its late result cannot overwrite a retry', (tester) async {
    final first = Completer<QuickCheckOutcome>();
    var attempts = 0;
    await tester.pumpWidget(
      app(sampleReport(), inspectOverride: () => ++attempts == 1 ? first.future : Future.value(sampleReport())),
    );
    await settle(tester, done: () => attempts == 1);
    expect(attempts, 1);

    await tester.pump(const Duration(seconds: 70));
    expect(find.byKey(const Key('quick-check-failure')), findsOneWidget);
    expect(find.textContaining('did not answer in time'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await settle(tester, done: () => tester.any(find.byKey(const Key('static-tier-banner'))));
    expect(attempts, 2);
    expect(find.byKey(const Key('static-tier-banner')), findsOneWidget);

    first.complete(QuickCheckFailure(QuickCheckFailureKind.offline));
    await tester.pump();
    expect(find.byKey(const Key('static-tier-banner')), findsOneWidget);
    expect(find.byKey(const Key('quick-check-failure')), findsNothing);
  });

  testWidgets('an inspection exception leaves progress and allows retry', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      app(
        sampleReport(),
        inspectOverride: () async {
          if (++attempts == 1) {
            throw StateError('fixture inspection failure');
          }
          return sampleReport();
        },
      ),
    );
    await settle(tester, done: () => tester.any(find.byKey(const Key('quick-check-failure'))));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('quick-check-failure')), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await settle(tester, done: () => tester.any(find.byKey(const Key('static-tier-banner'))));
    expect(attempts, 2);
    expect(find.byKey(const Key('static-tier-banner')), findsOneWidget);
  });

  testWidgets('rejected destinations explain the refusal', (tester) async {
    await tester.pumpWidget(
      app(QuickCheckFailure(QuickCheckFailureKind.rejected, detail: 'destination_policy_blocked')),
    );
    await settle(tester, done: () => tester.any(find.byKey(const Key('quick-check-failure'))));

    expect(find.textContaining('private or prohibited network address'), findsOneWidget);
  });

  testWidgets('completed report shows the static tier banner, verdict, and escalation offer', (tester) async {
    await tester.pumpWidget(app(sampleReport(), sandboxConfigured: true));
    await settle(tester, done: () => tester.any(find.byKey(const Key('static-tier-banner'))));

    // The honest tier labeling is always visible
    expect(find.byKey(const Key('static-tier-banner')), findsOneWidget);
    expect(find.textContaining('no JavaScript was run'), findsWidgets);
    // Verdict content
    expect(find.textContaining('Risk score 50/100'), findsOneWidget);
    expect(find.textContaining('Confidence: medium'), findsOneWidget);
    expect(find.text('https://example.com/login'), findsOneWidget);
    expect(find.text('Asks for a password'), findsOneWidget);
    // Escalation to the deeper tier is offered
    expect(find.text('Deeper analysis in the sandbox'), findsOneWidget);
    // No screenshot section exists in the static tier
    expect(find.text('What the page looked like'), findsNothing);

    final escalation = find.text('Deeper analysis in the sandbox');
    await Scrollable.ensureVisible(tester.element(escalation), alignment: 0.5);
    await tester.pump();
    await tester.tap(escalation);
    await tester.pumpAndSettle();
    expect(find.text('Analyze in a remote sandbox?'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('standalone Quick Check completes and reports that sandbox analysis is unavailable', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var inspections = 0;
    await tester.pumpWidget(app(sampleReport(), onInspect: () => inspections++));
    await settle(tester, done: () => tester.any(find.byKey(const Key('static-tier-banner'))));

    expect(inspections, 1);
    expect(find.byKey(const Key('static-tier-banner')), findsOneWidget);
    expect(find.textContaining('Risk score 50/100'), findsOneWidget);
    final unavailable = find.text('Sandbox unavailable');
    await Scrollable.ensureVisible(tester.element(unavailable), alignment: 0.5);
    await tester.pump();
    expect(unavailable.hitTestable(), findsOneWidget);
    await tester.tap(unavailable);
    await tester.pumpAndSettle();
    expect(find.text('Deeper analysis in the sandbox'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('completed reports label validated hostname forms and their redirect hop', (tester) async {
    const ascii = 'xn--e1afmkfd.example';
    const unicode = '\u043f\u0440\u0438\u043c\u0435\u0440.example';
    final report = sampleReport();
    report.report['hostnameFindings'] = [
      {'asciiDisplay': ascii, 'unicodeDisplay': unicode, 'evidence': 'internationalized', 'redirectSequence': 1},
      {'asciiDisplay': 'unknown.example', 'unicodeDisplay': 'unknown.example', 'evidence': 'futureValue'},
    ];
    await tester.pumpWidget(app(report));
    await settle(tester, done: () => tester.any(find.text('Hostname evidence')));

    expect(find.text('Redirect hop 1'), findsOneWidget);
    expect(find.text('Information: Internationalized hostname.'), findsOneWidget);
    expect(find.text('Unicode hostname'), findsOneWidget);
    expect(find.text('ASCII hostname'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) => widget is SelectableText && widget.data == unicode), findsOneWidget);
    expect(find.byWidgetPredicate((widget) => widget is SelectableText && widget.data == ascii), findsOneWidget);
    expect(find.text('unknown.example'), findsNothing);
  });

  testWidgets('failed checks keep the warning from the scanned hostname', (tester) async {
    final finding = inspectQuickCheckHostname('xn--exmple-4nf.example')!;
    await tester.pumpWidget(app(QuickCheckFailure(QuickCheckFailureKind.offline, hostnameFindings: [finding])));
    await settle(tester, done: () => tester.any(find.text('Hostname evidence')));

    expect(find.text('Scanned hostname'), findsOneWidget);
    expect(find.textContaining('Warning: This hostname mixes Latin and Cyrillic'), findsOneWidget);
    expect(find.text('ASCII hostname'), findsOneWidget);
    expect(find.text('Unicode hostname'), findsOneWidget);
  });

  testWidgets('lookalike confirmation is required before a fetch after disclosure acceptance', (tester) async {
    const url = 'https://xn--exmple-4nf.example/';
    var fetches = 0;
    await tester.pumpWidget(
      app(
        QuickCheckFailure(QuickCheckFailureKind.offline),
        onInspect: () => fetches++,
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: GiltButton(
              label: 'go',
              onPressed: () async {
                final notifier = ref.read(localSettingsProvider.notifier);
                final settings = await ref.read(localSettingsProvider.future);
                await notifier.save(settings.copyWith(quickCheckDisclosureAccepted: true));
                if (context.mounted && await ensureQuickCheckDisclosure(context, ref, url) && context.mounted) {
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => const QuickCheckReportScreen(request: QuickCheckRequest(url: url)),
                    ),
                  );
                }
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Check this lookalike hostname?'), findsOneWidget);
    expect(find.text('ASCII hostname'), findsOneWidget);
    expect(fetches, 0);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Check this lookalike hostname?'), findsNothing);
    expect(fetches, 0);

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Check this lookalike hostname?'), findsOneWidget);
    await tester.tap(find.text('Check'));
    await settle(tester, done: () => fetches == 1);
    expect(fetches, 1);
  });

  testWidgets('disclosure explains the IP exposure before the first check', (tester) async {
    Future<bool>? agreed;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: VictorianTheme.light(),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: GiltButton(
                label: 'go',
                onPressed: () => agreed = ensureQuickCheckDisclosure(context, ref, 'https://example.com/'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sees your IP address'), findsOneWidget);
    expect(find.textContaining('Static inspection can miss attacks'), findsOneWidget);
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(await agreed, isTrue);

    // A second check does not ask again
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sees your IP address'), findsNothing);
    expect(await agreed, isTrue);
  });
}

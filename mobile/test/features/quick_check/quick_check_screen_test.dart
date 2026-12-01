import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_report_screen.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_service.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Canned inspections for widget tests: no network is ever touched.
class FakeQuickCheckService extends QuickCheckService {
  new(this.outcome);

  final QuickCheckOutcome outcome;

  @override
  Future<QuickCheckOutcome> inspect(String url, {IndicatorCatalog? catalog}) async => outcome;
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

  Widget app(QuickCheckOutcome outcome) => ProviderScope(
    overrides: [
      indicatorCatalogProvider.overrideWith((ref) async => catalog),
      quickCheckServiceFactoryProvider.overrideWithValue(
        ({required catalog, urlhaus}) => FakeQuickCheckService(outcome),
      ),
    ],
    child: MaterialApp(
      theme: VictorianTheme.light(),
      home: const QuickCheckReportScreen(request: QuickCheckRequest(url: 'https://example.com/')),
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

  testWidgets('rejected destinations explain the refusal', (tester) async {
    await tester.pumpWidget(
      app(QuickCheckFailure(QuickCheckFailureKind.rejected, detail: 'destination_policy_blocked')),
    );
    await settle(tester, done: () => tester.any(find.byKey(const Key('quick-check-failure'))));

    expect(find.textContaining('private or prohibited network address'), findsOneWidget);
  });

  testWidgets('completed report shows the static tier banner, verdict, and escalation offer', (tester) async {
    await tester.pumpWidget(app(sampleReport()));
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
  });

  testWidgets('disclosure explains the IP exposure before the first check', (tester) async {
    Future<bool>? agreed;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: VictorianTheme.light(),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: GiltButton(label: 'go', onPressed: () => agreed = ensureQuickCheckDisclosure(context, ref)),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sees your IP address'), findsOneWidget);
    expect(find.textContaining('Static inspection can miss attacks'), findsOneWidget);
    await tester.tap(find.text('I understand, check'));
    await tester.pumpAndSettle();
    expect(await agreed, isTrue);

    // A second check does not ask again
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sees your IP address'), findsNothing);
    expect(await agreed, isTrue);
  });
}

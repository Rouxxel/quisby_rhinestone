import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/core/config/app_config.dart';
import 'package:quisby_rhinestone/core/external_actions.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/data/local_settings.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_models.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_report_screen.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_transport.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/history/history_detail_screen.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_classifier.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_result_screen.dart';
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_report_screen.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_service.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../helpers/test_storage.dart';

class RecordingLauncher implements ExternalLauncher {
  new({this.available = true});

  final bool available;
  final opened = <Uri>[];
  final copied = <String>[];

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return available;
  }

  @override
  Future<void> copy(String text) async => copied.add(text);
}

class _OfflineQuickCheck extends QuickCheckService {
  @override
  Future<QuickCheckOutcome> inspect(String url, {IndicatorCatalog? catalog}) async =>
      QuickCheckFailure(QuickCheckFailureKind.offline);
}

class _OfflineAnalysis implements AnalysisTransport {
  @override
  Future<AnalysisSubmission> submit(String url) async => throw const AnalysisApiException(AnalysisErrorKind.offline);

  @override
  Stream<AnalysisSnapshot> watchStatus(String analysisId) => throw StateError('No analysis was submitted');

  @override
  Future<AnalysisScreenshot?> fetchScreenshot(String analysisId) => throw StateError('No analysis was submitted');
}

ScanResult _scan(String raw, {Uint8List? snapshot}) => ScanResult(
  payload: PayloadClassifier.classify(raw),
  scannedAt: DateTime.utc(2026, 11, 30),
  source: ScanSource.camera,
  snapshot: snapshot,
);

Future<RecordingLauncher> _show(
  WidgetTester tester,
  String raw, {
  Size viewport = const Size(800, 2400),
  ValueNotifier<ScanResult>? liveScan,
  bool sandboxConfigured = true,
  bool offline = false,
  bool launcherAvailable = true,
  Uint8List? snapshot,
}) async {
  final launcher = RecordingLauncher(available: launcherAvailable);
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final result = _scan(raw, snapshot: snapshot);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => liveScan == null
            ? PayloadResultScreen(result: result)
            : ValueListenableBuilder(
                valueListenable: liveScan,
                builder: (context, value, child) => PayloadResultScreen(result: value),
              ),
      ),
      GoRoute(
        path: AppRoutes.quickCheck,
        builder: (context, state) {
          final request = state.extra! as QuickCheckRequest;
          return offline ? QuickCheckReportScreen(request: request) : _CapturedDestination(request.url);
        },
      ),
      GoRoute(
        path: AppRoutes.analysis,
        builder: (context, state) {
          final request = state.extra! as AnalysisRequest;
          return offline ? AnalysisReportScreen(request: request) : _CapturedDestination(request.url);
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig.parse(environment: 'development', apiBaseUrl: sandboxConfigured ? 'http://10.0.2.2:8000' : null),
        ),
        externalLauncherProvider.overrideWithValue(launcher),
        if (!sandboxConfigured)
          analysisTransportProvider.overrideWith((ref) => throw StateError('Standalone scan requested transport')),
        if (offline) ...[
          indicatorCatalogProvider.overrideWith((ref) async => const IndicatorCatalog({})),
          quickCheckServiceFactoryProvider.overrideWithValue(
            ({required catalog, required urlhausAuthKey}) => _OfflineQuickCheck(),
          ),
          analysisTransportProvider.overrideWithValue(_OfflineAnalysis()),
        ],
      ],
      child: MaterialApp.router(theme: VictorianTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return launcher;
}

class _CapturedDestination extends StatelessWidget {
  const new(this.url);

  final String url;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Text('Requested URL: $url'),
        TextButton(onPressed: () => context.pop(), child: const Text('Back to scan')),
      ],
    ),
  );
}

Finder _inDialog(String label) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, label));

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('web handoff and both analysis routes use the displayed canonical destination', (tester) async {
    const canonical = 'https://xn--caf-dma.example/menu?q=ok';
    await tester.runAsync(
      () =>
          LocalSettingsStore(SharedPreferencesAsync())
              .save(const LocalSettings(quickCheckDisclosureAccepted: true, remoteDisclosureAccepted: true)),
    );
    final launcher = await _show(tester, 'HTTPS://Café.Example:443/menu?q=ok');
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
      await tester.pumpAndSettle();
      expect(find.text('Requested URL: $canonical'), findsOneWidget);
      await tester.tap(find.text('Back to scan'));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, isEmpty);
    await tester.tap(_inDialog('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse(canonical)]);
  });

  testWidgets('standalone scan keeps Quick Check and browser handoff available', (tester) async {
    const url = 'https://example.com/menu';
    final launcher = await _show(tester, url, sandboxConfigured: false, viewport: const Size(390, 844));

    final unavailable = find.text('Sandbox unavailable');
    expect(unavailable.hitTestable(), findsOneWidget);
    expect(find.text('Analyze in sandbox'), findsNothing);
    await tester.tap(unavailable);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    await tester.tap(find.text('Quick check'));
    await tester.pumpAndSettle();
    expect(find.text('Check this link on this device?'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse(url)]);
  });

  testWidgets('unsafe authority and userinfo cannot be launched or analyzed', (tester) async {
    for (final raw in [
      'https://invalid host:fixture-secret@website.example/menu',
      'https://fixture-user:fixture-secret@website.example/menu',
    ]) {
      final launcher = await _show(tester, raw);
      for (final label in ['Open in browser', 'Quick check', 'Analyze in sandbox']) {
        expect(find.text(label), findsNothing);
      }
      expect(find.textContaining('fixture-secret'), findsNothing);
      expect(find.textContaining('fixture-user'), findsNothing);
      expect(launcher.opened, isEmpty);
      expect(find.text('Copy full link'), findsNothing);
      if (raw.contains('invalid host')) {
        expect(find.text('Copy redacted link'), findsNothing);
      } else {
        await tester.tap(find.text('Copy redacted link'));
        await tester.pump();
        expect(launcher.copied, ['https://website.example/menu']);
      }
    }
  });

  testWidgets('URL preview exposes hidden characters and preserves RTL host and handoff', (tester) async {
    const raw = 'https://xn--mgbh0fb.example:8443/menu/%E2%80%AE%E2%80%8B%E2%80%A8%2F';
    final launcher = await _show(tester, raw, viewport: const Size(390, 844));

    expect(find.text('Hostname (ASCII)'), findsOneWidget);
    expect(find.text('xn--mgbh0fb.example'), findsOneWidget);
    expect(find.text('Hostname (Unicode)'), findsOneWidget);
    expect(find.text('\u0645\u062B\u0627\u0644.example'), findsOneWidget);
    expect(find.text('8443'), findsOneWidget);
    expect(find.textContaining('[U+202E][U+200B][U+2028]%2F'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse(raw)]);
  });

  testWidgets('showing a result never launches anything', (tester) async {
    for (final raw in ['https://example.com', 'tel:+441234', 'geo:1,2', 'whatsapp://send', 'bitcoin:bc1q']) {
      final launcher = await _show(tester, raw);
      expect(launcher.opened, isEmpty, reason: raw);
    }
  });

  testWidgets('opening a link requires confirmation; cancel does nothing', (tester) async {
    final launcher = await _show(tester, 'https://example.com/menu');
    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(launcher.opened, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(launcher.opened, isEmpty);
  });

  testWidgets('actions come first, stacked at full width, above the details', (tester) async {
    await _show(tester, 'https://example.com/menu');
    final labels = ['Quick check', 'Analyze in sandbox', 'Open in browser', 'Copy'];
    final rects = [
      for (final label in labels)
        tester.getRect(
          find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
          ),
        ),
    ];
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].top, greaterThan(rects[i - 1].bottom));
      expect(rects[i].width, rects.first.width);
    }
    expect(rects.last.bottom, lessThan(tester.getRect(find.text('Address')).top));
  });

  testWidgets('dismissing the dialog counts as no', (tester) async {
    final launcher = await _show(tester, 'https://example.com');
    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(launcher.opened, isEmpty);
  });

  testWidgets('confirming opens exactly the scanned link', (tester) async {
    final launcher = await _show(tester, 'https://example.com/menu');
    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-warning')), findsNothing);
    expect(tester.widget<Text>(find.byKey(const Key('confirm-destination'))).data, 'https://example.com/menu');
    await tester.tap(_inDialog('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse('https://example.com/menu')]);
  });

  testWidgets('repeated confirmation taps dispatch one handoff', (tester) async {
    final launcher = await _show(tester, 'https://example.com/menu');
    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    final press = tester.widget<FilledButton>(_inDialog('Open in browser')).onPressed!;
    press();
    press();
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse('https://example.com/menu')]);
    expect(find.byType(PayloadResultScreen), findsOneWidget);
  });

  testWidgets('risky links show warnings on screen and in the confirmation', (tester) async {
    await _show(tester, 'http://93.184.216.34/login');
    expect(find.textContaining('raw IP address'), findsOneWidget);
    expect(find.textContaining('not encrypted'), findsOneWidget);
    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-warning')), findsOneWidget);
    expect(find.textContaining('strong warning signs'), findsOneWidget);
  });

  testWidgets('app links and payment codes carry an extra warning', (tester) async {
    await _show(tester, 'whatsapp://send?text=hi');
    await tester.tap(find.text('Open WhatsApp'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-warning')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    final launcher = await _show(tester, 'bitcoin:bc1qxyz?amount=1');
    expect(find.textContaining('often replaced by scammers'), findsOneWidget);
    expect(find.text('Open in browser'), findsNothing);
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(launcher.copied, ['bc1qxyz']);
    expect(launcher.opened, isEmpty);
  });

  testWidgets('Wi-Fi hides the password and snapshot, and requires consent to reveal or copy', (tester) async {
    const password = 'fixture-wifi-password';
    final launcher = await _show(tester, 'WIFI:T:WPA;S:Cafe;P:$password;;', snapshot: await tester.runAsync(pngBytes));
    expect(find.text(password), findsNothing);
    expect(
      find.byWidgetPredicate((widget) => widget is Image && widget.semanticLabel == 'Scanned QR code'),
      findsNothing,
    );
    expect(find.text(Redaction.mask), findsOneWidget);
    await tester.tap(find.text('Reveal sensitive details'));
    await tester.pumpAndSettle();
    expect(find.text(password), findsNothing);
    expect(find.text('These details will be visible on your screen.'), findsOneWidget);
    await tester.tap(_inDialog('Reveal'));
    await tester.pumpAndSettle();
    final revealed = find.text(password);
    expect(revealed, findsOneWidget);
    expect(tester.widget(revealed), isA<Text>());
    expect(launcher.copied, isEmpty);
    await tester.tap(find.text('Hide sensitive details'));
    await tester.pumpAndSettle();
    expect(find.text(password), findsNothing);

    await tester.tap(find.text('Copy password'));
    await tester.pumpAndSettle();
    expect(find.textContaining('system clipboard'), findsOneWidget);
    expect(find.text(password), findsNothing);
    expect(launcher.copied, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(launcher.copied, isEmpty);

    await tester.tap(find.text('Copy password'));
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Copy password'));
    await tester.pumpAndSettle();
    expect(launcher.copied, [password]);
    expect(launcher.opened, isEmpty);
  });

  testWidgets('copying a link defaults to redacted query, path and fragment credentials', (tester) async {
    const raw =
        'https://a.test/magic-link/fixture-path?keep=ok&%74oken=fixture-query'
        '#/callback?access_token=fixture-fragment';
    const expected =
        'https://a.test/magic-link/${Redaction.mask}?keep=ok&token=${Redaction.mask}'
        '#/callback?access_token=${Redaction.mask}';
    final launcher = await _show(tester, raw, snapshot: await tester.runAsync(pngBytes));
    expect(find.textContaining('fixture-'), findsNothing);
    expect(
      find.byWidgetPredicate((widget) => widget is Image && widget.semanticLabel == 'Scanned QR code'),
      findsNothing,
    );
    expect(find.text(expected), findsOneWidget);

    await tester.tap(find.text('Copy redacted link'));
    await tester.pumpAndSettle();
    expect(launcher.copied, [expected]);

    await tester.tap(find.text('Copy full link'));
    await tester.pumpAndSettle();
    expect(find.textContaining('system clipboard'), findsOneWidget);
    expect(find.textContaining('fixture-'), findsNothing);
    expect(launcher.copied, [expected]);
    await tester.tap(_inDialog('Copy full link'));
    await tester.pumpAndSettle();
    expect(launcher.copied, [expected, raw]);
  });

  testWidgets('URL reveal still exposes hidden formatting characters safely', (tester) async {
    await _show(tester, 'https://a.test/reset\u2029?token=fixture-query');
    expect(find.textContaining('fixture-query'), findsNothing);
    expect(find.textContaining('[U+2029]'), findsOneWidget);
    await tester.tap(find.text('Reveal sensitive details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('fixture-query'), findsNothing);
    await tester.tap(find.text('Reveal sensitive details'));
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Reveal'));
    await tester.pumpAndSettle();
    expect(find.textContaining('fixture-query'), findsOneWidget);
    expect(find.textContaining('[U+2029]'), findsOneWidget);
  });

  testWidgets('raw clipboard confirmation expires when the scan changes', (tester) async {
    final first = _scan('https://a.test/?token=fixture-first');
    final liveScan = ValueNotifier(first);
    addTearDown(liveScan.dispose);
    final launcher = await _show(tester, first.payload.raw, liveScan: liveScan);
    await tester.tap(find.text('Copy full link'));
    await tester.pumpAndSettle();
    liveScan.value = _scan('https://b.test/?token=fixture-replacement');
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Copy full link'));
    await tester.pumpAndSettle();
    expect(launcher.copied, isEmpty);
  });

  testWidgets('authenticator setup and migration payloads have no raw preview or clipboard action', (tester) async {
    final snapshot = await tester.runAsync(pngBytes);
    for (final raw in [
      'otpauth://totp/Example?secret=fixture-otp',
      'OTPAUTH-MIGRATION://offline?data=fixture-transfer',
    ]) {
      final launcher = await _show(tester, raw, snapshot: snapshot);
      expect(find.text(Redaction.otpPreview), findsWidgets);
      expect(find.textContaining('fixture-'), findsNothing);
      expect(find.textContaining('Copy'), findsNothing);
      expect(find.text('Reveal sensitive details'), findsNothing);
      expect(
        find.byWidgetPredicate((widget) => widget is Image && widget.semanticLabel == 'Scanned QR code'),
        findsNothing,
      );
      expect(launcher.copied, isEmpty);
    }
  });

  test('ordinary parameters survive while ambiguous and undecodable credential fields are hidden', () {
    final uri = Uri.parse(
      'https://a.test/reset/fixture-path?token=fixture-first;fixture-tail&keep=ok'
      '#%FF=fixture-malformed',
    );
    expect(
      Redaction.url(uri),
      'https://a.test/reset/${Redaction.mask}?${Redaction.mask}&keep=ok#%FF=${Redaction.mask}',
    );
  });

  testWidgets('copying text with a credential-bearing link masks the embedded credential', (tester) async {
    final launcher = await _show(tester, 'Invite: see https://a.test/#token=fixture-embedded');
    expect(find.textContaining('fixture-embedded'), findsNothing);
    await tester.tap(find.text('Copy redacted text'));
    await tester.pumpAndSettle();
    expect(launcher.copied, ['Invite: see https://a.test/#token=${Redaction.mask}']);
  });

  testWidgets('each supported action names its destination and opens the exact URI once', (tester) async {
    final cases = {
      'tel:+441234': ('Call', '+441234', Uri.parse('tel:+441234')),
      'SMSTO:+1555:Hi there': ('Write message', '+1555', Uri.parse('sms:+1555?body=Hi%20there')),
      'mailto:a@b.test?subject=Hello%20there': (
        'Write email',
        'a@b.test',
        Uri.parse('mailto:a@b.test?subject=Hello%20there'),
      ),
      'geo:51.5,-0.1': ('Open map', '51.5,-0.1', Uri.parse('geo:51.5,-0.1')),
      'market://details?id=example.demo': (
        'Open Play Store',
        'market://details?id=example.demo',
        Uri.parse('market://details?id=example.demo'),
      ),
      'itms-apps://apps.apple.com/app/id1': (
        'Open App Store',
        'itms-apps://apps.apple.com/app/id1',
        Uri.parse('itms-apps://apps.apple.com/app/id1'),
      ),
      'whatsapp://send?text=hello': (
        'Open WhatsApp',
        'whatsapp://send?text=hello',
        Uri.parse('whatsapp://send?text=hello'),
      ),
      'tg://resolve?domain=example': (
        'Open Telegram',
        'tg://resolve?domain=example',
        Uri.parse('tg://resolve?domain=example'),
      ),
      'fb://profile/example': ('Open Facebook', 'fb://profile/example', Uri.parse('fb://profile/example')),
      'spotify:track:example': ('Open Spotify', 'spotify:track:example', Uri.parse('spotify:track:example')),
      'zoom://join': ('Open Zoom', 'zoom://join', Uri.parse('zoom://join')),
    };
    for (final MapEntry(key: raw, value: (label, destination, uri)) in cases.entries) {
      final launcher = await _show(tester, raw);
      expect(launcher.opened, isEmpty, reason: raw);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text('$label?'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('confirm-destination'))).data, destination);
      expect(launcher.opened, isEmpty);
      await tester.tap(_inDialog(label));
      await tester.pumpAndSettle();
      expect(launcher.opened, [uri], reason: raw);
    }
  });

  testWidgets('unsupported handlers and service codes stay inert', (tester) async {
    for (final raw in [
      'unrecognized://example',
      'intent://example',
      'file:///example',
      'tel:*123%23',
      'sms:+1555,+1556',
    ]) {
      final launcher = await _show(tester, raw);
      expect(find.byType(FilledButton), findsNothing, reason: raw);
      expect(find.byType(AlertDialog), findsNothing, reason: raw);
      expect(launcher.opened, isEmpty, reason: raw);
    }
  });

  testWidgets('changing the underlying result invalidates an open confirmation', (tester) async {
    final first = _scan('https://first.example/a');
    final liveScan = ValueNotifier(first);
    addTearDown(liveScan.dispose);
    final launcher = await _show(tester, first.payload.raw, liveScan: liveScan);
    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('confirm-destination'))).data, 'https://first.example/a');

    liveScan.value = _scan('https://second.example/b');
    await tester.pumpAndSettle();
    liveScan.value = first;
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, isEmpty);

    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse('https://first.example/a')]);
  });

  testWidgets('replacing a saved scan invalidates its pending browser handoff', (tester) async {
    final storage = await tester.runAsync(TestStorage.create);
    addTearDown(storage!.dispose);
    final (first, second) = (await tester.runAsync(
      () async => (
        await storage.repository.saveScan(storage.scan('https://first.example/a')),
        await storage.repository.saveScan(storage.scan('https://second.example/b')),
      ),
    ))!;
    final entryId = ValueNotifier(first);
    addTearDown(entryId.dispose);
    final launcher = RecordingLauncher();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            externalLauncherProvider.overrideWithValue(launcher),
            artifactStoreProvider.overrideWithValue(storage.artifacts),
            scanRepositoryProvider.overrideWithValue(storage.repository),
            appConfigProvider.overrideWithValue(AppConfig.fromEnvironment()),
          ],
          child: MaterialApp(
            theme: VictorianTheme.light(),
            home: ValueListenableBuilder(
              valueListenable: entryId,
              builder: (context, value, child) => HistoryDetailScreen(entryId: value),
            ),
          ),
        ),
      );
      await storage.repository.detail(first);
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('confirm-destination'))).data, 'https://first.example/a');

    await tester.runAsync(() async {
      entryId.value = second;
      await tester.pump();
      await storage.repository.detail(second);
    });
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, isEmpty);

    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('confirm-destination'))).data, 'https://second.example/b');
    await tester.tap(_inDialog('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse('https://second.example/b')]);
  });

  testWidgets('offline Quick Check and sandbox never fall back to external launch', (tester) async {
    await tester.runAsync(
      () =>
          LocalSettingsStore(SharedPreferencesAsync())
              .save(const LocalSettings(quickCheckDisclosureAccepted: true, remoteDisclosureAccepted: true)),
    );
    final launcher = await _show(tester, 'https://example.com/menu', offline: true);
    for (final (label, failureKey) in [
      ('Quick check', const Key('quick-check-failure')),
      ('Analyze in sandbox', const Key('analysis-failure')),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.byKey(failureKey), findsOneWidget);
      expect(find.text('Open in browser'), findsNothing);
      expect(launcher.opened, isEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, isEmpty);
    await tester.tap(_inDialog('Open in browser'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse('https://example.com/menu')]);
  });

  testWidgets('an unavailable app does not trigger another handoff', (tester) async {
    final launcher = await _show(tester, 'tel:+441234', launcherAvailable: false);
    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();
    expect(launcher.opened, isEmpty);
    await tester.tap(_inDialog('Call'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse('tel:+441234')]);
    expect(find.text('No app could open this destination.'), findsOneWidget);
  });

  testWidgets('text, contacts, events, and unknown codes only offer copying', (tester) async {
    for (final raw in [
      'Just some text',
      'MECARD:N:Ada;TEL:+44;;',
      'BEGIN:VEVENT\nSUMMARY:Ball\nEND:VEVENT',
      'hello\u0007',
    ]) {
      await _show(tester, raw);
      expect(find.byType(FilledButton), findsNothing, reason: raw);
      expect(find.text('Copy'), findsOneWidget, reason: raw);
    }
  });
}

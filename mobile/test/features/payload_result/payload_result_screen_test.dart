import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/core/external_actions.dart';
import 'package:quisby_rhinestone/data/local_settings.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_classifier.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_result_screen.dart';
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class RecordingLauncher implements ExternalLauncher {
  final opened = <Uri>[];
  final copied = <String>[];

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }

  @override
  Future<void> copy(String text) async => copied.add(text);
}

Future<RecordingLauncher> _show(WidgetTester tester, String raw, {Size viewport = const Size(800, 2400)}) async {
  final launcher = RecordingLauncher();
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final result = ScanResult(
    payload: PayloadClassifier.classify(raw),
    scannedAt: DateTime.utc(2026, 11, 30),
    source: ScanSource.camera,
  );
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => PayloadResultScreen(result: result),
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
  await tester.pumpWidget(
    ProviderScope(
      overrides: [externalLauncherProvider.overrideWithValue(launcher)],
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
    await tester.tap(_inDialog('Open'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse(canonical)]);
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
      if (find.text('Copy').evaluate().isNotEmpty) {
        await tester.tap(find.text('Copy'));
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
    await tester.tap(_inDialog('Open'));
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
    await tester.tap(_inDialog('Open'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse('https://example.com/menu')]);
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
    await tester.tap(find.text('Open app'));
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

  testWidgets('Wi-Fi password is hidden until revealed and never opens anything', (tester) async {
    final launcher = await _show(tester, 'WIFI:T:WPA;S:Cafe;P:s3cr3t;;');
    expect(find.text('s3cr3t'), findsNothing);
    expect(find.text(Redaction.mask), findsOneWidget);
    await tester.tap(find.text('Reveal sensitive details'));
    await tester.pump();
    expect(find.text('s3cr3t'), findsOneWidget);
    await tester.tap(find.text('Hide sensitive details'));
    await tester.pump();
    expect(find.text('s3cr3t'), findsNothing);
    await tester.tap(find.text('Copy password'));
    await tester.pump();
    expect(launcher.copied, ['s3cr3t']);
    expect(launcher.opened, isEmpty);
  });

  testWidgets('token parameters are masked until revealed', (tester) async {
    await _show(tester, 'https://a.test/reset\u2029?token=abc123');
    expect(find.textContaining('abc123'), findsNothing);
    expect(find.textContaining('[U+2029]'), findsOneWidget);
    await tester.tap(find.text('Reveal sensitive details'));
    await tester.pump();
    expect(find.textContaining('abc123'), findsOneWidget);
    expect(find.textContaining('[U+2029]'), findsOneWidget);
  });

  testWidgets('phone, SMS, email, and map actions build the expected URIs after confirmation', (tester) async {
    final cases = {
      'tel:+441234': ('Call', 'Call', Uri(scheme: 'tel', path: '+441234')),
      'SMSTO:+1555:Hi': ('Write message', 'Write', Uri(scheme: 'sms', path: '+1555', queryParameters: {'body': 'Hi'})),
      'mailto:a@b.test?subject=Yo': (
        'Write email',
        'Write',
        Uri(scheme: 'mailto', path: 'a@b.test', queryParameters: {'subject': 'Yo'}),
      ),
      'geo:51.5,-0.1': ('Open map', 'Open', Uri.parse('geo:51.5,-0.1')),
    };
    for (final entry in cases.entries) {
      final launcher = await _show(tester, entry.key);
      await tester.tap(find.text(entry.value.$1));
      await tester.pumpAndSettle();
      expect(launcher.opened, isEmpty);
      await tester.tap(_inDialog(entry.value.$2));
      await tester.pumpAndSettle();
      expect(launcher.opened, [entry.value.$3], reason: entry.key);
    }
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

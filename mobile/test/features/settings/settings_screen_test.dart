import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/settings/settings_screen.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  testWidgets('settings screen shows branding emblem and navigation entries', (tester) async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: VictorianTheme.light(), home: const SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Data & Storage'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    // Threat-intelligence key entry is present and starts unconfigured
    expect(find.text('Threat-intelligence key'), findsOneWidget);
    expect(find.textContaining('abuse.ch'), findsOneWidget);
    // In-app branding: the emblem image and app identity are visible
    expect(find.image(const AssetImage('assets/branding/emblem_inapp.webp')), findsOneWidget);
    expect(find.text('Scan QR codes without trusting them'), findsOneWidget);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/settings/settings_screen.dart';

void main() {
  testWidgets('settings screen shows branding emblem and navigation entries', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: VictorianTheme.light(), home: const SettingsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Data & Storage'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    // In-app branding: the emblem image and app identity are visible
    expect(find.image(const AssetImage('assets/branding/emblem_inapp.webp')), findsOneWidget);
    expect(find.text('Scan QR codes without trusting them'), findsOneWidget);
  });
}

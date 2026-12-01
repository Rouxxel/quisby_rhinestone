import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/features/settings/threat_intel_key_tile.dart';

/// Privacy, retention, and app preferences.
class SettingsScreen extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: DamaskBackground(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const CartoucheHeader(title: 'Settings'),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.storage_outlined),
              title: const Text('Data & Storage'),
              subtitle: const Text('What is stored on this device, retention, and deletion'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(AppRoutes.dataStorage),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.ios_share),
              title: const Text('Export'),
              subtitle: const Text('Share your scan history as CSV files'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(AppRoutes.export),
            ),
          ),
          const ThreatIntelKeyTile(),
          const SizedBox(height: 24),
          Center(
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.asset(
                    'assets/branding/emblem_inapp.webp',
                    width: 120,
                    semanticLabel: 'Quisby-Rhinestone emblem',
                  ),
                ),
                const SizedBox(height: 8),
                Text('Quisby-Rhinestone', style: Theme.of(context).textTheme.titleMedium),
                Text('Scan QR codes without trusting them', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

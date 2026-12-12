import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';

/// Settings tile for the user's own abuse.ch URLhaus key. The key is stored
/// only on this device and is sent only to abuse.ch, exactly like the
/// backend's threat-intelligence lookups. Without a key the quick check
/// degrades honestly: lower confidence, and the report says the source was
/// not checked.
class ThreatIntelKeyTile extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(localSettingsProvider).value;
    final configured = settings != null && settings.urlhausAuthKey.isNotEmpty;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.shield_outlined),
        title: const Text('Threat-intelligence key'),
        subtitle: Text(
          configured
              ? 'URLhaus lookups are active for quick checks'
              : 'Optional: your own abuse.ch URLhaus key improves quick checks',
        ),
        trailing: const Icon(Icons.edit_outlined),
        onTap: () => _editKey(context, ref),
      ),
    );
  }

  Future<void> _editKey(BuildContext context, WidgetRef ref) async {
    final settings = await ref.read(localSettingsProvider.future);
    if (!context.mounted) {
      return;
    }
    final controller = TextEditingController(text: settings.urlhausAuthKey);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('URLhaus key'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Quick checks can compare website names against the abuse.ch URLhaus list. '
                'This needs your own free key. Only website names are ever sent — never full links.\n\n'
                'The key is stored only on this device. Leave empty to disable these lookups.',
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('urlhaus-key-field'),
                controller: controller,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Auth key', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          DialogActions(
            children: [
              EngravedButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop()),
              GiltButton(label: 'Save', onPressed: () => Navigator.of(context).pop(controller.text.trim())),
            ],
          ),
        ],
      ),
    );
    if (result == null) {
      return;
    }
    await ref.read(localSettingsProvider.notifier).save(settings.copyWith(urlhausAuthKey: result));
  }
}

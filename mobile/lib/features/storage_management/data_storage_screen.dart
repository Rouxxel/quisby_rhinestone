import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/data/local_settings.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/storage_service.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';

String formatBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Everything stored on this device, with deletion controls and retention settings.
class DataStorageScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<DataStorageScreen> createState() => _DataStorageScreenState();
}

class _DataStorageScreenState extends ConsumerState<DataStorageScreen> {
  late Future<StorageUsage> _usage = ref.read(storageServiceProvider).usage();

  void _refresh() => setState(() {
    _usage = ref.read(storageServiceProvider).usage();
  });

  Future<void> _confirmAndRun({
    required String title,
    required String explanation,
    required String confirmLabel,
    required Future<void> Function() action,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(explanation),
        actions: [
          DialogActions(
            children: [
              EngravedButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
              GiltButton(label: confirmLabel, onPressed: () => Navigator.of(context).pop(true)),
            ],
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await action();
    ref.read(historyRevisionProvider.notifier).bump();
    if (mounted) {
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Done')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final storage = ref.read(storageServiceProvider);
    final settings = ref.watch(localSettingsProvider).value ?? const LocalSettings();
    final notifier = ref.read(localSettingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Data & Storage')),
      body: DamaskBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const CartoucheHeader(title: 'Data & Storage', subtitle: 'Everything here stays on this device'),
            const SizedBox(height: 16),
            FutureBuilder<StorageUsage>(
              future: _usage,
              builder: (context, snapshot) {
                final usage = snapshot.data;
                return OrnateFrame(
                  child: usage == null
                      ? const Center(child: CircularProgressIndicator())
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Total: ${formatBytes(usage.total)}',
                              key: const Key('usage-total'),
                              style: theme.textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Text('Scan history and reports: ${formatBytes(usage.database)} (${usage.entries} scans)'),
                            Text('Images and screenshots: ${formatBytes(usage.artifacts)}'),
                            Text('Temporary files: ${formatBytes(usage.temporary)}'),
                          ],
                        ),
                );
              },
            ),
            const SizedBox(height: 8),
            const FiligreeDivider(),
            OrnateFrame(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Saving', style: theme.textTheme.titleMedium),
                  SwitchListTile(
                    key: const Key('persistence-switch'),
                    title: const Text('Save scans on this device'),
                    subtitle: const Text('Turn off for session-only mode: nothing new is saved.'),
                    value: settings.persistenceEnabled,
                    onChanged: (value) => notifier.save(settings.copyWith(persistenceEnabled: value)),
                  ),
                  SwitchListTile(
                    title: const Text('Keep the whole camera image'),
                    subtitle: const Text('Off: only the QR code itself is kept, never people or surroundings.'),
                    value: settings.fullFrameSnapshots,
                    onChanged: (value) => notifier.save(settings.copyWith(fullFrameSnapshots: value)),
                  ),
                  ListTile(
                    title: const Text('Keep scans for'),
                    trailing: DropdownButton<RetentionPeriod>(
                      key: const Key('retention-dropdown'),
                      value: settings.retention,
                      items: [
                        for (final period in RetentionPeriod.values)
                          DropdownMenuItem(value: period, child: Text(period.label)),
                      ],
                      onChanged: (value) => notifier.save(settings.copyWith(retention: value)),
                    ),
                  ),
                  ListTile(
                    title: const Text('Image storage limit'),
                    trailing: DropdownButton<int>(
                      value: settings.artifactCapMb,
                      items: [
                        for (final mb in LocalSettings.artifactCapChoices)
                          DropdownMenuItem(value: mb, child: Text('$mb MB')),
                      ],
                      onChanged: (value) => notifier.save(settings.copyWith(artifactCapMb: value)),
                    ),
                  ),
                ],
              ),
            ),
            const FiligreeDivider(),
            OrnateFrame(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Delete', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      EngravedButton(
                        label: 'Clear images',
                        onPressed: () => _confirmAndRun(
                          title: 'Clear images?',
                          explanation: 'QR snapshots and page screenshots are deleted. Scan history and reports stay.',
                          confirmLabel: 'Clear images',
                          action: storage.clearArtifacts,
                        ),
                      ),
                      EngravedButton(
                        label: 'Clear history',
                        onPressed: () => _confirmAndRun(
                          title: 'Clear scan history?',
                          explanation: 'Every saved scan, report copy, and their images are deleted from this device.',
                          confirmLabel: 'Clear history',
                          action: storage.clearHistory,
                        ),
                      ),
                      EngravedButton(
                        label: 'Clear temporary files',
                        onPressed: () => _confirmAndRun(
                          title: 'Clear temporary files?',
                          explanation: 'Only transient files are removed. Scans and settings stay.',
                          confirmLabel: 'Clear',
                          action: storage.clearTemporary,
                        ),
                      ),
                      GiltButton(
                        label: 'Delete all scan data',
                        icon: Icons.delete_forever,
                        onPressed: () => _confirmAndRun(
                          title: 'Delete all scan data?',
                          explanation:
                              'All scans, report copies, images, export records, and temporary files are permanently deleted. '
                              'Settings are kept.',
                          confirmLabel: 'Delete everything',
                          action: storage.deleteAllContent,
                        ),
                      ),
                      EngravedButton(
                        label: 'Reset settings',
                        onPressed: () => _confirmAndRun(
                          title: 'Reset settings?',
                          explanation: 'Saving, retention, and storage limits return to their defaults. Scan data is not deleted.',
                          confirmLabel: 'Reset settings',
                          action: notifier.reset,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

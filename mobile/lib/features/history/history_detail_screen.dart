import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/features/history/history_screen.dart';

String stageLabel(ProcessStage stage) => switch (stage) {
  ProcessStage.detected => 'Code detected',
  ProcessStage.decoded => 'Content decoded',
  ProcessStage.classified => 'Content classified',
  ProcessStage.heuristics => 'Offline checks run',
  ProcessStage.remoteRequested => 'Remote analysis requested',
  ProcessStage.remoteCompleted => 'Remote analysis finished',
  ProcessStage.quickCheckRequested => 'Quick check requested',
  ProcessStage.quickCheckCompleted => 'Quick check finished',
  ProcessStage.reportSaved => 'Report copy saved',
  ProcessStage.exportCreated => 'Included in an export',
};

/// One saved scan: snapshot, payload, verdict, historical report copy, timeline.
class HistoryDetailScreen extends ConsumerWidget {
  const new({required this.entryId, super.key});

  final String entryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(historyRevisionProvider);
    final theme = Theme.of(context);
    final artifacts = ref.read(artifactStoreProvider);
    final format = DateFormat.yMMMd().add_Hms();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Saved scan'),
        actions: [
          IconButton(
            tooltip: 'Delete this scan',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(context, ref),
          ),
        ],
      ),
      body: DamaskBackground(
        child: FutureBuilder<HistoryDetail?>(
          future: ref.read(scanRepositoryProvider).detail(entryId),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final detail = snapshot.data;
            if (detail == null) {
              return const Center(child: Text('This scan no longer exists.'));
            }
            final entry = detail.entry;
            final report = detail.reportCopy;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                CartoucheHeader(
                  title: payloadTypeLabel(entry.payloadType),
                  subtitle: 'Scanned ${format.format(entry.scannedAt.toLocal())}',
                ),
                const SizedBox(height: 12),
                if (entry.snapshotPath != null && artifacts.fileFor(entry.snapshotPath!).existsSync())
                  Center(
                    child: FractionallySizedBox(
                      widthFactor: 0.9,
                      child: Image.file(
                        artifacts.fileFor(entry.snapshotPath!),
                        fit: BoxFit.contain,
                        semanticLabel: 'Saved QR code',
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                OrnateFrame(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Content', style: theme.textTheme.labelMedium),
                      SelectableText(entry.preview, style: theme.textTheme.bodyLarge),
                      if (entry.sensitive)
                        Text('Secrets such as Wi-Fi passwords are never stored.', style: theme.textTheme.bodySmall),
                      for (final warning in detail.heuristics) ...[
                        const SizedBox(height: 6),
                        Text('• ${warning['message']}'),
                      ],
                    ],
                  ),
                ),
                if (report != null) ...[
                  const SizedBox(height: 12),
                  Center(child: WaxSealBadge(level: RiskLevel.fromApi(report.report['riskLevel'] as String?))),
                  const SizedBox(height: 8),
                  OrnateFrame(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Historical copy captured ${format.format(report.capturedAt.toLocal())}. '
                          'This is not a live result; the link may have changed since.',
                          key: const Key('historical-report-label'),
                          style: theme.textTheme.bodySmall,
                        ),
                        if (report.report['staticInspection'] == true) ...[
                          const SizedBox(height: 8),
                          const Text(
                            'Static inspection — no JavaScript was run. Weaker evidence than a sandbox analysis.',
                            key: Key('static-inspection-label'),
                          ),
                        ],
                        if (report.report['summary'] != null) ...[
                          const SizedBox(height: 8),
                          Text(report.report['summary']! as String),
                        ],
                        if (report.screenshotPath != null &&
                            artifacts.fileFor(report.screenshotPath!).existsSync()) ...[
                          const SizedBox(height: 8),
                          Image.file(artifacts.fileFor(report.screenshotPath!), semanticLabel: 'Page screenshot'),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const FiligreeDivider(),
                OrnateFrame(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Timeline', style: theme.textTheme.titleMedium),
                      for (final event in detail.events)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.radio_button_checked, size: 16),
                          title: Text(stageLabel(event.stage)),
                          subtitle: Text(format.format(event.occurredAt.toLocal())),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    // Capture providers before the async gap: after awaiting the dialog the
    // widget may already be unmounted, and using ref then throws.
    final repository = ref.read(scanRepositoryProvider);
    final revision = ref.read(historyRevisionProvider.notifier);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this scan?'),
        content: const Text('The scan, its report copy, and its images are removed from this device.'),
        actions: [
          EngravedButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
          GiltButton(label: 'Delete', onPressed: () => Navigator.of(context).pop(true)),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await repository.delete(entryId);
    revision.bump();
    if (context.mounted) {
      context.pop();
    }
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/history/history_screen.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/url_facts.dart';
import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

TextStyle _sectionTitleStyle(ThemeData theme) => (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
  color: theme.ornaments.gilt,
  fontWeight: FontWeight.w700,
);

/// Facts extracted offline from the stored URL, or empty when it is not a link
/// or the full payload was never kept.
List<UrlFact> urlFactsFor(HistoryDetail detail) {
  if (detail.entry.payloadType != PayloadType.url) {
    return const [];
  }
  final raw = detail.payloadFull;
  if (raw == null) {
    return const [];
  }
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) {
    return const [];
  }
  return UrlFacts.evaluate(uri, isIpLiteral: UrlHeuristics.isIpLiteral(uri.host));
}

/// A frame whose contents can be collapsed behind its gold section header.
/// Starts collapsed when the content is long, expanded otherwise; the user can
/// always toggle it either way.
class CollapsibleFrame extends StatefulWidget {
  const new({required this.title, required this.child, required this.initiallyExpanded, this.collapsedHint, super.key});

  final String title;
  final Widget child;
  final bool initiallyExpanded;

  /// Small text after the title while collapsed (for example "7 events").
  final String? collapsedHint;

  @override
  State<CollapsibleFrame> createState() => _CollapsibleFrameState();
}

class _CollapsibleFrameState extends State<CollapsibleFrame> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OrnateFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _expanded || widget.collapsedHint == null
                        ? widget.title
                        : '${widget.title} · ${widget.collapsedHint}',
                    style: _sectionTitleStyle(theme),
                  ),
                ),
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  color: theme.ornaments.gilt,
                  semanticLabel: _expanded ? 'Collapse' : 'Expand',
                ),
              ],
            ),
          ),
          if (_expanded) ...[const SizedBox(height: 8), widget.child],
        ],
      ),
    );
  }
}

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
            final facts = urlFactsFor(detail);
            final findingsCount = detail.heuristics.length + facts.length;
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
                CollapsibleFrame(
                  title: 'Content',
                  initiallyExpanded: findingsCount <= 6,
                  collapsedHint: findingsCount == 1 ? '1 finding' : '$findingsCount findings',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(entry.preview, style: theme.textTheme.bodyLarge),
                      if (entry.sensitive)
                        Text('Secrets such as Wi-Fi passwords are never stored.', style: theme.textTheme.bodySmall),
                      if (findingsCount > 0) ...[
                        const SizedBox(height: 12),
                        Text('Findings', style: _sectionTitleStyle(theme)),
                        const SizedBox(height: 4),
                        for (final warning in detail.heuristics) ...[
                          const SizedBox(height: 4),
                          Text('• ${warning['message']}'),
                        ],
                        for (final fact in facts) ...[const SizedBox(height: 4), Text('• ${fact.message}')],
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
                CollapsibleFrame(
                  title: 'Timeline',
                  initiallyExpanded: detail.events.length <= 5,
                  collapsedHint: detail.events.length == 1 ? '1 event' : '${detail.events.length} events',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final event in detail.events)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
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

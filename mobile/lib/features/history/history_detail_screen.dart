import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/core/external_actions.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/data/payload_codec.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_report_screen.dart';
import 'package:quisby_rhinestone/features/history/history_screen.dart';
import 'package:quisby_rhinestone/features/payload_result/confirm_action_dialog.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_result_screen.dart' show WebDestinationDetails;
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';
import 'package:quisby_rhinestone/features/payload_result/url_facts.dart';
import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_report_screen.dart';

TextStyle _sectionTitleStyle(ThemeData theme) => (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
  color: theme.ornaments.gilt,
  fontWeight: FontWeight.w700,
);

/// Facts extracted offline from the stored URL, or empty when it is not a link
/// or the full payload was never kept.
List<UrlFact> _urlFactsFor(Uri? uri) {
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
            final rawUrl = entry.payloadType == PayloadType.url ? detail.payloadFull : null;
            final destination = rawUrl == null ? null : UrlHeuristics.parseWebUrl(rawUrl);
            final uri = destination?.uri;
            final facts = _urlFactsFor(uri);
            final findingsCount = detail.heuristics.length + facts.length;
            final storedPreview = Redaction.payloadText(entry.preview);
            final storedFull = detail.payloadFull;
            final safeFull = storedFull == null ? null : Redaction.payloadText(storedFull);
            final redactedUrl = uri == null ? null : Redaction.url(uri);
            final maskedUrl = uri != null && redactedUrl != uri.toString();
            final sensitive =
                entry.sensitive ||
                maskedUrl ||
                safeFull != storedFull ||
                storedPreview != entry.preview ||
                storedPreview.contains(Redaction.mask);
            final sensitiveReport =
                report != null && (sensitive || PayloadCodec.redactMetadata(report.report).redacted);
            final hasSnapshot =
                !sensitive && entry.snapshotPath != null && artifacts.fileFor(entry.snapshotPath!).existsSync();
            final safePreview = redactedUrl ?? storedPreview;
            final preview = safePreview.length > PayloadCodec.maxPreviewLength
                ? '${safePreview.substring(0, PayloadCodec.maxPreviewLength)}…'
                : safePreview;
            final copyText = switch (redactedUrl) {
              final String text when maskedUrl => text,
              final String _ when !sensitive => rawUrl,
              _
                  when entry.payloadType == PayloadType.url &&
                      sensitive &&
                      (rawUrl == null || storedPreview != entry.preview || storedPreview.contains(Redaction.mask)) &&
                      !storedPreview.endsWith('…') &&
                      UrlHeuristics.parseWebUrl(storedPreview) != null =>
                storedPreview,
              _ => null,
            };
            // A redacted preview is useful for inspection, but never a network destination.
            final actionUri = sensitive ? null : UrlHeuristics.webActionUri(uri);
            final actions = copyText == null
                ? null
                : _UrlActions(
                    key: ValueKey((entry.id, actionUri)),
                    destination: actionUri,
                    copyText: copyText,
                    copyIsRedacted: sensitive,
                    entryId: entry.id,
                    report: report,
                  );
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                CartoucheHeader(
                  title: payloadTypeLabel(entry.payloadType),
                  subtitle: 'Scanned ${format.format(entry.scannedAt.toLocal())}',
                ),
                const SizedBox(height: 12),
                if (hasSnapshot)
                  // The actions hang in the picture's own frame, as its predella
                  Center(
                    child: FractionallySizedBox(
                      widthFactor: 0.9,
                      child: GildedPictureFrame(
                        footer: actions,
                        child: Image.file(
                          artifacts.fileFor(entry.snapshotPath!),
                          fit: BoxFit.contain,
                          semanticLabel: 'Saved QR code',
                        ),
                      ),
                    ),
                  )
                else if (actions != null)
                  OrnateFrame(child: actions),
                const SizedBox(height: 12),
                CollapsibleFrame(
                  title: 'Content',
                  initiallyExpanded: destination != null || findingsCount <= 6,
                  collapsedHint: findingsCount == 1 ? '1 finding' : '$findingsCount findings',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (destination != null) ...[
                        WebDestinationDetails(destination: destination),
                        const SizedBox(height: 8),
                        Text('Address', style: theme.textTheme.labelMedium),
                      ],
                      SelectableText(
                        entry.payloadType == PayloadType.url ? Redaction.webPreview(preview) : preview,
                        style: theme.textTheme.bodyLarge,
                      ),
                      if (sensitive) Text('Sensitive details are hidden in history.', style: theme.textTheme.bodySmall),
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
                  VerdictFrame(
                    level: RiskLevel.fromApi(report.report['riskLevel'] as String?),
                    paragraphs: [
                      DropCapParagraph(
                        'Historical copy captured ${format.format(report.capturedAt.toLocal())}. '
                        'This is not a live result; the link may have changed since.',
                        key: const Key('historical-report-label'),
                        style: theme.textTheme.bodySmall,
                      ),
                      if (report.report['staticInspection'] == true)
                        const DropCapParagraph(
                          'Static inspection — no JavaScript was run. Weaker evidence than a sandbox analysis.',
                          key: Key('static-inspection-label'),
                        ),
                      if (!sensitiveReport)
                        if (report.report['summary'] case final String summary) DropCapParagraph(summary),
                    ],
                    footer: [
                      if (!sensitiveReport &&
                          report.screenshotPath != null &&
                          artifacts.fileFor(report.screenshotPath!).existsSync())
                        Image.file(artifacts.fileFor(report.screenshotPath!), semanticLabel: 'Page screenshot'),
                    ],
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
          DialogActions(
            children: [
              EngravedButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
              GiltButton(label: 'Delete', onPressed: () => Navigator.of(context).pop(true)),
            ],
          ),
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

/// The same actions offered on a fresh scan result, so analysis can be
/// deferred: quick check and sandbox analysis are offered only when no
/// report of that tier exists yet (a static quick check can still be
/// escalated to the sandbox), mirroring the live-scan flow.
class _UrlActions extends ConsumerWidget {
  const new({
    required this.destination,
    required this.copyText,
    required this.copyIsRedacted,
    required this.entryId,
    required this.report,
    super.key,
  });

  final Uri? destination;
  final String copyText;
  final bool copyIsRedacted;
  final String entryId;
  final ReportCopy? report;

  bool get _staticOnly => report != null && report!.report['staticInspection'] == true;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uri = destination;
    final handoff = ExternalHandoff.forUri(uri);
    final revision = ref.read(historyRevisionProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (uri != null) ...[
          if (report == null) ...[
            GiltButton(label: 'Quick check', icon: Icons.bolt, onPressed: () => _quickCheck(context, ref, uri)),
            const SizedBox(height: 8),
          ],
          if (report == null || _staticOnly) ...[
            if (ref.watch(sandboxConfiguredProvider))
              GiltButton(
                label: 'Analyze in sandbox',
                icon: Icons.travel_explore,
                onPressed: () => _analyze(context, ref, uri),
              )
            else
              const SandboxUnavailableNotice(),
            const SizedBox(height: 8),
          ],
          if (handoff != null) ...[
            EngravedButton(
              label: handoff.label,
              icon: Icons.open_in_new,
              onPressed: () => openAfterConfirmation(
                context,
                handoff: handoff,
                launcher: ref.read(externalLauncherProvider),
                isCurrent: () => ref.read(historyRevisionProvider) == revision,
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
        EngravedButton(
          label: copyIsRedacted ? 'Copy redacted link' : 'Copy',
          icon: Icons.copy,
          onPressed: () => _copy(context, ref),
        ),
      ],
    );
  }

  Future<void> _quickCheck(BuildContext context, WidgetRef ref, Uri uri) async {
    final target = uri.toString();
    if (!await ensureQuickCheckDisclosure(context, ref, target) || !context.mounted) {
      return;
    }
    await context.push(
      AppRoutes.quickCheck,
      extra: QuickCheckRequest(url: target, scanEntryId: entryId),
    );
  }

  Future<void> _analyze(BuildContext context, WidgetRef ref, Uri uri) async {
    if (!await ensureRemoteDisclosure(context, ref) || !context.mounted) {
      return;
    }
    await context.push(
      AppRoutes.analysis,
      extra: AnalysisRequest(url: uri.toString(), scanEntryId: entryId),
    );
  }

  Future<void> _copy(BuildContext context, WidgetRef ref) async {
    await ref.read(externalLauncherProvider).copy(copyText);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied to the clipboard')));
    }
  }
}

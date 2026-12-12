import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_report_screen.dart'
    show GildedHourglass, ensureRemoteDisclosure;
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_service.dart';

/// Shows what the quick check exposes; returns `true` once the user agrees.
Future<bool> ensureQuickCheckDisclosure(BuildContext context, WidgetRef ref) async {
  final settings = await ref.read(localSettingsProvider.future);
  if (settings.quickCheckDisclosureAccepted) {
    return true;
  }
  if (!context.mounted) {
    return false;
  }
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Check this link on this device?'),
      content: const SingleChildScrollView(
        child: Text(
          'The quick check visits the link directly from your phone with a plain web client and inspects it '
          'statically. No JavaScript is run, no page is rendered, nothing is downloaded beyond the page itself.\n\n'
          'Because the connection comes from your phone, the website sees your IP address — unlike the remote '
          'sandbox, where it would see the analysis service instead.\n\n'
          'Website names may be checked against threat-intelligence lists if you configure a key.\n\n'
          'Static inspection can miss attacks that only appear when a page is executed. A clean result is '
          'weaker evidence than a sandbox report; it never guarantees that a link is trustworthy.',
        ),
      ),
      actions: [
        DialogActions(
          children: [
            EngravedButton(label: 'Not now', onPressed: () => Navigator.of(context).pop(false)),
            GiltButton(label: 'I understand, check', onPressed: () => Navigator.of(context).pop(true)),
          ],
        ),
      ],
    ),
  );
  if (accepted != true) {
    return false;
  }
  await ref.read(localSettingsProvider.notifier).save(settings.copyWith(quickCheckDisclosureAccepted: true));
  return true;
}

/// Progress and result screen for one on-device static quick-check.
class QuickCheckReportScreen extends ConsumerStatefulWidget {
  const new({required this.request, super.key});

  final QuickCheckRequest request;

  @override
  ConsumerState<QuickCheckReportScreen> createState() => _QuickCheckReportScreenState();
}

class _QuickCheckReportScreenState extends ConsumerState<QuickCheckReportScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ref.read(quickCheckControllerProvider(widget.request).notifier).start());
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(quickCheckControllerProvider(widget.request));
    return Scaffold(
      appBar: AppBar(title: const Text('Quick check')),
      body: DamaskBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: switch (state.phase) {
            QuickCheckPhase.idle || QuickCheckPhase.running => [const _QuickCheckProgress()],
            QuickCheckPhase.completed => [_QuickCheckReport(state: state, request: widget.request)],
            QuickCheckPhase.failed => [
              _QuickCheckFailure(
                state: state,
                onRetry: () => ref.read(quickCheckControllerProvider(widget.request).notifier).retry(),
              ),
            ],
          },
        ),
      ),
    );
  }
}

class _QuickCheckProgress extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const CartoucheHeader(title: 'Checking'),
      const SizedBox(height: 32),
      const Center(child: GildedHourglass()),
      const SizedBox(height: 24),
      Semantics(
        liveRegion: true,
        child: const Text('Inspecting the link without executing it…', textAlign: TextAlign.center),
      ),
      const SizedBox(height: 8),
      const Text('No JavaScript is run; nothing is rendered.', textAlign: TextAlign.center),
    ],
  );
}

/// The tier disclosure banner: always visible on every quick-check report.
class StaticTierBanner extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      key: const Key('static-tier-banner'),
      label: 'Static inspection: no JavaScript was run',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.policy_outlined, color: theme.ornaments.gilt),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Static inspection — no JavaScript was run and the page was not rendered. '
                  'Pages can hide their behavior from this kind of check, so confidence is limited.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickCheckReport extends ConsumerWidget {
  const new({required this.state, required this.request});

  final QuickCheckViewState state;
  final QuickCheckRequest request;

  /// Escalation to the remote tier goes through the same disclosure as anywhere else.
  Future<void> _escalate(BuildContext context, WidgetRef ref) async {
    if (!await ensureRemoteDisclosure(context, ref) || !context.mounted) {
      return;
    }
    await context.push(
      AppRoutes.analysis,
      extra: AnalysisRequest(url: request.url, scanEntryId: request.scanEntryId),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final report = state.report!;
    final catalog = ref.watch(indicatorCatalogProvider).value;
    final riskLevel = RiskLevel.fromApi(report['riskLevel'] as String?);
    final riskScore = report['riskScore'] as int?;
    final confidence = report['confidence'] as String?;
    final summary = report['summary'] as String?;
    final finalUrl = report['finalUrl'] as String?;
    final tls = report['tls'] is Map ? (report['tls']! as Map).cast<String, Object?>() : null;
    final redirects = report['redirects'] is List
        ? [
            for (final hop in report['redirects']! as List)
              if (hop is Map) hop.cast<String, Object?>(),
          ]
        : <Map<String, Object?>>[];
    final indicators = report['indicators'] is List
        ? [
            for (final indicator in report['indicators']! as List)
              if (indicator is Map) indicator.cast<String, Object?>(),
          ]
        : <Map<String, Object?>>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StaticTierBanner(),
        const SizedBox(height: 12),
        Center(child: WaxSealBadge(level: riskLevel)),
        const SizedBox(height: 12),
        Text(
          [
            if (riskScore != null) 'Risk score $riskScore/100',
            if (confidence != null) 'Confidence: $confidence',
          ].join(' · '),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        if (summary != null) ...[
          const SizedBox(height: 12),
          OrnateFrame(child: Text(summary, style: theme.textTheme.bodyLarge)),
        ],
        const SizedBox(height: 12),
        _Section(title: 'Final destination', children: [SelectableText(finalUrl ?? 'Not reached')]),
        if (redirects.length > 1)
          _Section(
            title: 'Redirect chain',
            children: [
              for (final hop in redirects)
                Text('${(hop['sequence'] as int? ?? 0) + 1}. ${hop['url'] ?? ''}  (${hop['statusCode'] ?? '—'})'),
            ],
          ),
        if (tls != null)
          _Section(
            title: 'Security certificate',
            children: [
              Text(tls['valid'] == true ? 'Valid' : 'Not valid'),
              if (tls['subject'] != null) Text('Issued to: ${tls['subject']}'),
              if (tls['issuer'] != null) Text('Issued by: ${tls['issuer']}'),
            ],
          ),
        _Section(
          title: 'Warning signs',
          children: indicators.isEmpty
              ? [const Text('None observed by static inspection.')]
              : [
                  for (final indicator in indicators)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.warning_amber_rounded,
                        color: switch (indicator['severity']) {
                          'high' => theme.riskPalette.high,
                          'medium' => theme.riskPalette.suspicious,
                          _ => theme.riskPalette.unknown,
                        },
                      ),
                      title: Text(
                        catalog?[indicator['code'] as String? ?? '']?.title ?? indicator['message'] as String? ?? '',
                      ),
                      subtitle: Text(
                        [
                          indicator['message'] as String? ?? '',
                          catalog?[indicator['code'] as String? ?? '']?.explanation ?? '',
                        ].where((text) => text.isNotEmpty).join('\n'),
                      ),
                    ),
                ],
        ),
        const SizedBox(height: 8),
        Center(
          child: EngravedButton(
            label: 'Deeper analysis in the sandbox',
            icon: Icons.travel_explore,
            onPressed: () => _escalate(context, ref),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'A quick check describes warning signs visible without executing the page. '
          'It cannot guarantee that a link is trustworthy.',
          style: theme.textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const new({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            ...children,
          ],
        ),
      ),
    ),
  );
}

class _QuickCheckFailure extends StatelessWidget {
  const new({required this.state, required this.onRetry});

  final QuickCheckViewState state;
  final VoidCallback onRetry;

  static String message(QuickCheckViewState state) {
    final failure = state.failure;
    if (failure == null) {
      return 'The quick check could not be completed.';
    }
    return switch ((failure.kind, failure.detail)) {
      (QuickCheckFailureKind.rejected, 'destination_policy_blocked') =>
        'The link points to a private or prohibited network address, so it was not contacted.',
      (QuickCheckFailureKind.rejected, 'unsupported_url_scheme') => 'Only web links (http and https) can be checked.',
      (QuickCheckFailureKind.rejected, 'url_credentials_not_allowed') =>
        'The link hides text before an @ sign and was refused.',
      (QuickCheckFailureKind.rejected, _) => 'The link was refused by the network policy.',
      (QuickCheckFailureKind.offline, _) =>
        'The destination could not be reached. Check your connection and try again.',
      (QuickCheckFailureKind.timeout, _) => 'The destination did not answer in time. Try again.',
      (QuickCheckFailureKind.inconclusive, _) => 'Nothing useful could be observed about this link.',
    };
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SizedBox(height: 12),
      const StaticTierBanner(),
      const SizedBox(height: 12),
      const Center(child: WaxSealBadge(level: RiskLevel.unknown)),
      const SizedBox(height: 16),
      OrnateFrame(
        child: Text(message(state), key: const Key('quick-check-failure'), textAlign: TextAlign.center),
      ),
      const SizedBox(height: 8),
      const Text('No result does not mean the link is trustworthy.', textAlign: TextAlign.center),
      const SizedBox(height: 16),
      Center(
        child: GiltButton(label: 'Try again', icon: Icons.refresh, onPressed: onRetry),
      ),
    ],
  );
}

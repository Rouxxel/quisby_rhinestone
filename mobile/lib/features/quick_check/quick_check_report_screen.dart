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
    show GildedHourglass, SandboxUnavailableNotice, ensureRemoteDisclosure;
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/hostname_spoof.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_service.dart';
import 'package:quisby_rhinestone/features/quick_check/static_indicators.dart';
import 'package:quisby_rhinestone/features/quick_check/url_policy.dart';

/// Explains the direct connection and asks for separate consent for a lookalike.
Future<bool> ensureQuickCheckDisclosure(BuildContext context, WidgetRef ref, String url) async {
  final settings = await ref.read(localSettingsProvider.future);
  if (!context.mounted) {
    return false;
  }

  final needsDisclosure = !settings.quickCheckDisclosureAccepted;
  final finding = _inspectScannedHostname(url);
  final warning = finding?.assessment.evidence == HostnameSpoofEvidence.mixedScriptLookalike ? finding : null;
  if (!needsDisclosure && warning == null) {
    return true;
  }
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(warning == null ? 'Check this link on this device?' : 'Check this lookalike hostname?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (warning != null) ...[_HostnameEvidence(finding: warning), const SizedBox(height: 12)],
            if (needsDisclosure)
              const Text(
                'The quick check visits the link directly from your phone with a plain web client and inspects it '
                'statically. No JavaScript is run, no page is rendered, nothing is downloaded beyond the page itself.\n\n'
                'Because the connection comes from your phone, the website sees your IP address — unlike the remote '
                'sandbox, where it would see the analysis service instead.\n\n'
                'Website names may be checked against threat-intelligence lists if you configure a key.\n\n'
                'Static inspection can miss attacks that only appear when a page is executed. A clean result is '
                'weaker evidence than a sandbox report; it never guarantees that a link is trustworthy.',
              )
            else
              const Text(
                'Quick Check connects directly from your phone and shares its IP address with the destination.',
              ),
          ],
        ),
      ),
      actions: [
        DialogActions(
          children: [
            EngravedButton(label: 'Not now', onPressed: () => Navigator.of(context).pop(false)),
            GiltButton(label: 'Check', onPressed: () => Navigator.of(context).pop(true)),
          ],
        ),
      ],
    ),
  );
  if (accepted != true || !context.mounted) {
    return false;
  }
  if (needsDisclosure) {
    await ref.read(localSettingsProvider.notifier).save(settings.copyWith(quickCheckDisclosureAccepted: true));
  }
  return true;
}

QuickCheckHostnameFinding? _inspectScannedHostname(String url) {
  try {
    return inspectQuickCheckHostname(normalizeUrl(url).host);
  } on UrlPolicyException {
    // The inspection service handles policy refusals.
    return null;
  }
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
    final hostnameFindings = _reportHostnameFindings(report['hostnameFindings']);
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
        VerdictFrame(
          level: riskLevel,
          paragraphs: [
            if (riskScore != null || confidence != null)
              DropCapParagraph(
                [
                  if (riskScore != null) 'Risk score $riskScore/100',
                  if (confidence != null) 'Confidence: $confidence',
                ].join(' · '),
                style: theme.textTheme.titleMedium,
              ),
            if (summary != null) DropCapParagraph(summary, style: theme.textTheme.bodyLarge),
          ],
        ),
        const SizedBox(height: 12),
        _Section(title: 'Final destination', children: [SelectableText(finalUrl ?? 'Not reached')]),
        if (hostnameFindings.isNotEmpty) _HostnameEvidenceSection(findings: hostnameFindings),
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
        if (ref.watch(sandboxConfiguredProvider))
          Center(
            child: EngravedButton(
              label: 'Deeper analysis in the sandbox',
              icon: Icons.travel_explore,
              onPressed: () => _escalate(context, ref),
            ),
          )
        else
          const SandboxUnavailableNotice(),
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

List<QuickCheckHostnameFinding> _reportHostnameFindings(Object? entries) {
  if (entries is! List) {
    return const [];
  }
  final findings = <QuickCheckHostnameFinding>[];
  for (final entry in entries) {
    if (entry case {
      'asciiDisplay': final String ascii,
      'unicodeDisplay': final String unicode,
      'evidence': final String evidenceName,
    }) {
      final evidence = HostnameSpoofEvidence.values.where((value) => value.name == evidenceName).firstOrNull;
      final sequence = entry['redirectSequence'];
      if (evidence == null ||
          evidence == HostnameSpoofEvidence.ascii ||
          (sequence != null && (sequence is! int || sequence < 1))) {
        continue;
      }
      findings.add(
        QuickCheckHostnameFinding(
          assessment: HostnameSpoofAssessment(asciiDisplay: ascii, unicodeDisplay: unicode, evidence: evidence),
          redirectSequence: sequence as int?,
        ),
      );
    }
  }
  return findings;
}

class _HostnameEvidenceSection extends StatelessWidget {
  const new({required this.findings});

  final List<QuickCheckHostnameFinding> findings;

  @override
  Widget build(BuildContext context) => _Section(
    title: 'Hostname evidence',
    children: [
      for (final finding in findings)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: _HostnameEvidence(finding: finding),
        ),
    ],
  );
}

class _HostnameEvidence extends StatelessWidget {
  const new({required this.finding});

  final QuickCheckHostnameFinding finding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final assessment = finding.assessment;
    final sequence = finding.redirectSequence;
    final description = switch (assessment.evidence) {
      HostnameSpoofEvidence.mixedScriptLookalike =>
        'Warning: This hostname mixes Latin and Cyrillic characters that look alike.',
      HostnameSpoofEvidence.wholeScriptLookalike =>
        'Information: This Cyrillic hostname may resemble a Latin-script name.',
      HostnameSpoofEvidence.ascii ||
      HostnameSpoofEvidence.internationalized => 'Information: Internationalized hostname.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(sequence == null ? 'Scanned hostname' : 'Redirect hop $sequence', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(description, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 8),
        const Text('Unicode hostname'),
        SelectableText(assessment.unicodeDisplay, textDirection: TextDirection.ltr),
        const SizedBox(height: 4),
        const Text('ASCII hostname'),
        SelectableText(assessment.asciiDisplay, textDirection: TextDirection.ltr),
      ],
    );
  }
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
      VerdictFrame(
        level: RiskLevel.unknown,
        paragraphs: [DropCapParagraph(message(state), key: const Key('quick-check-failure'))],
      ),
      const SizedBox(height: 8),
      const Text('No result does not mean the link is trustworthy.', textAlign: TextAlign.center),
      const SizedBox(height: 16),
      if (state.failure?.hostnameFindings case final findings? when findings.isNotEmpty)
        _HostnameEvidenceSection(findings: findings),
      Center(
        child: GiltButton(label: 'Try again', icon: Icons.refresh, onPressed: onRetry),
      ),
    ],
  );
}

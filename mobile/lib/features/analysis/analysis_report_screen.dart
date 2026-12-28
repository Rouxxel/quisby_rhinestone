import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_models.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';

/// Shows what remote analysis sends; returns `true` once the user agrees.
Future<bool> ensureRemoteDisclosure(BuildContext context, WidgetRef ref) async {
  if (!ref.read(sandboxConfiguredProvider)) {
    return false;
  }
  final settings = await ref.read(localSettingsProvider.future);
  if (settings.remoteDisclosureAccepted) {
    return true;
  }
  if (!context.mounted) {
    return false;
  }
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Analyze in a remote sandbox?'),
      content: const SingleChildScrollView(
        child: Text(
          'Only the link is sent to the Quisby-Rhinestone analysis service. No account, device identifier, '
          'location, or scan history is sent.\n\n'
          'The link is opened in a disposable, isolated browser that is destroyed afterwards. The report and '
          'screenshot are kept on the server only briefly and then expire.\n\n'
          'Hostnames may be checked against threat-intelligence lists. The result describes warning signs; it '
          'can never guarantee that a link is trustworthy.',
        ),
      ),
      actions: [
        DialogActions(
          children: [
            EngravedButton(label: 'Not now', onPressed: () => Navigator.of(context).pop(false)),
            GiltButton(label: 'Analyze', onPressed: () => Navigator.of(context).pop(true)),
          ],
        ),
      ],
    ),
  );
  if (accepted != true || !context.mounted) {
    return false;
  }
  await ref.read(localSettingsProvider.notifier).save(settings.copyWith(remoteDisclosureAccepted: true));
  return true;
}

/// Explains why this build cannot start a remote analysis.
class SandboxUnavailableNotice extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => const Card(
    margin: EdgeInsets.zero,
    child: ListTile(
      leading: Icon(Icons.travel_explore),
      title: Text('Sandbox unavailable'),
      subtitle: Text('This build needs a sandbox endpoint for remote analysis.'),
    ),
  );
}

/// Consent, progress, and result screen for one remote analysis.
class AnalysisReportScreen extends ConsumerStatefulWidget {
  const new({required this.request, super.key});

  final AnalysisRequest? request;

  @override
  ConsumerState<AnalysisReportScreen> createState() => _AnalysisReportScreenState();
}

class _AnalysisReportScreenState extends ConsumerState<AnalysisReportScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final request = widget.request;
      if (mounted && request != null && ref.read(sandboxConfiguredProvider)) {
        unawaited(_startIfDisclosed(request));
      }
    });
  }

  Future<void> _startIfDisclosed(AnalysisRequest request) async {
    final settings = await ref.read(localSettingsProvider.future);
    if (mounted && settings.remoteDisclosureAccepted) {
      await ref.read(analysisControllerProvider(request).notifier).start();
    }
  }

  Future<void> _requestConsentAndStart(AnalysisRequest request) async {
    if (await ensureRemoteDisclosure(context, ref) && mounted) {
      await ref.read(analysisControllerProvider(request).notifier).start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(sandboxConfiguredProvider);
    final request = widget.request;
    return Scaffold(
      appBar: AppBar(title: const Text('Sandbox analysis')),
      body: DamaskBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!configured)
              const SandboxUnavailableNotice()
            else if (request == null)
              const Text('Scan a web link or choose one from History to analyze it.')
            else
              _analysisBody(request),
          ],
        ),
      ),
    );
  }

  Widget _analysisBody(AnalysisRequest request) {
    final state = ref.watch(analysisControllerProvider(request));
    return switch (state.phase) {
      AnalysisPhase.unavailable => const SandboxUnavailableNotice(),
      AnalysisPhase.idle => GiltButton(
        label: 'Analyze in sandbox',
        icon: Icons.travel_explore,
        onPressed: () => _requestConsentAndStart(request),
      ),
      AnalysisPhase.submitting => Semantics(
        liveRegion: true,
        child: const Text('Sending the link to the sandbox…', textAlign: TextAlign.center),
      ),
      AnalysisPhase.waiting => _Progress(state: state),
      AnalysisPhase.completed => _Report(state: state),
      AnalysisPhase.failed => _Failure(
        state: state,
        onRetry: () => ref.read(analysisControllerProvider(request).notifier).retry(),
      ),
    };
  }
}

class _Progress extends StatelessWidget {
  const new({required this.state});

  final AnalysisViewState state;

  @override
  Widget build(BuildContext context) {
    final status = state.snapshot?.status;
    final message = status == AnalysisStatus.running
        ? 'Opening the link in an isolated browser…'
        : 'Waiting for a free sandbox…';
    return Column(
      children: [
        const CartoucheHeader(title: 'Analyzing'),
        const SizedBox(height: 32),
        const Center(child: GildedHourglass()),
        const SizedBox(height: 24),
        Semantics(liveRegion: true, child: Text(message, textAlign: TextAlign.center)),
        const SizedBox(height: 8),
        const Text('Nothing is opened on your phone.', textAlign: TextAlign.center),
      ],
    );
  }
}

/// Slowly turning gilded hourglass; still when reduced motion is requested.
class GildedHourglass extends StatefulWidget {
  const new({super.key});

  @override
  State<GildedHourglass> createState() => _GildedHourglassState();
}

class _GildedHourglassState extends State<GildedHourglass> with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(vsync: this, duration: const Duration(seconds: 2));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn
        ..stop()
        ..value = 0;
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ornaments = Theme.of(context).ornaments;
    return Semantics(
      label: 'Analysis in progress',
      child: OrnateFrame(
        padding: const EdgeInsets.all(24),
        child: RotationTransition(
          turns: CurvedAnimation(parent: _turn, curve: Curves.easeInOutCubic),
          child: Icon(Icons.hourglass_top_rounded, size: 72, color: ornaments.gilt),
        ),
      ),
    );
  }
}

class _Report extends ConsumerWidget {
  const new({required this.state});

  final AnalysisViewState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final snapshot = state.snapshot!;
    final catalog = ref.watch(indicatorCatalogProvider).value;
    final tls = snapshot.tls;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VerdictFrame(
          level: snapshot.riskLevel,
          paragraphs: [
            if (snapshot.riskScore != null || snapshot.confidence != null)
              DropCapParagraph(
                [
                  if (snapshot.riskScore != null) 'Risk score ${snapshot.riskScore}/100',
                  if (snapshot.confidence != null) 'Confidence: ${snapshot.confidence}',
                ].join(' · '),
                style: theme.textTheme.titleMedium,
              ),
            if (snapshot.summary != null) DropCapParagraph(snapshot.summary!, style: theme.textTheme.bodyLarge),
          ],
        ),
        const SizedBox(height: 12),
        _Section(title: 'Final destination', children: [SelectableText(snapshot.finalUrl ?? 'Not reached')]),
        if (snapshot.redirects.length > 1)
          _Section(
            title: 'Redirect chain',
            children: [
              for (final hop in snapshot.redirects)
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
          children: snapshot.indicators.isEmpty
              ? [const Text('None observed.')]
              : [
                  for (final indicator in snapshot.indicators)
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
        if (state.screenshot != null)
          _Section(
            title: 'What the page looked like',
            children: [
              // Rendered strictly as an image; no page content is ever loaded on the phone
              Image.memory(
                state.screenshot!.bytes,
                semanticLabel: 'Screenshot taken in the sandbox',
                gaplessPlayback: true,
              ),
            ],
          ),
        const SizedBox(height: 8),
        Text(
          'Report from the sandbox. It describes warning signs and cannot guarantee that a link is trustworthy.',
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

class _Failure extends StatelessWidget {
  const new({required this.state, required this.onRetry});

  final AnalysisViewState state;
  final VoidCallback onRetry;

  static String message(AnalysisViewState state) {
    final snapshot = state.snapshot;
    final error = state.error;
    if (error != null) {
      return switch (error.kind) {
        AnalysisErrorKind.offline =>
          'No connection to the analysis service. Check your internet connection and try again.',
        AnalysisErrorKind.timeout => 'The analysis service did not answer in time. Try again.',
        AnalysisErrorKind.rateLimited => 'Too many analyses in a short time. Wait a moment and try again.',
        AnalysisErrorKind.rejected => switch (error.code) {
          'destination_policy_blocked' =>
            'The link points to a private or prohibited network address, so it was not analyzed.',
          'destination_unresolvable' => 'The website in this link does not exist or cannot be found.',
          'unsupported_url_scheme' => 'Only web links (http and https) can be analyzed.',
          'url_credentials_not_allowed' => 'The link hides text before an @ sign and was refused.',
          _ => 'The link was refused by the analysis service.',
        },
        AnalysisErrorKind.expired => 'This analysis has expired on the server. Start a new one.',
        AnalysisErrorKind.unavailable => 'The analysis service is temporarily unavailable. Try again later.',
        AnalysisErrorKind.invalidResponse => 'The analysis service sent an unexpected answer. Try again.',
        AnalysisErrorKind.pollingTimeout => 'The analysis is taking longer than expected. Try again in a moment.',
      };
    }
    return switch (snapshot?.status) {
      AnalysisStatus.rejected => 'The sandbox refused to follow this link: it led to a prohibited destination.',
      AnalysisStatus.expired => 'This analysis has expired on the server. Start a new one.',
      _ => switch (snapshot?.errorCode) {
        'navigation_timeout' => 'The website did not finish loading in time.',
        'destination_unresolvable' => 'The website in this link could not be found.',
        _ => 'The analysis could not be completed.',
      },
    };
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (state.error?.kind
          case AnalysisErrorKind.offline || AnalysisErrorKind.timeout || AnalysisErrorKind.unavailable)
        const CartoucheHeader(title: 'Sandbox unavailable'),
      VerdictFrame(
        level: state.snapshot?.riskLevel ?? RiskLevel.unknown,
        paragraphs: [DropCapParagraph(message(state), key: const Key('analysis-failure'))],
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

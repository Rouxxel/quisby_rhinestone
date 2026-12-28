import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/core/external_actions.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_report_screen.dart';
import 'package:quisby_rhinestone/features/payload_result/confirm_action_dialog.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';
import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';
import 'package:quisby_rhinestone/features/quick_check/hostname_spoof.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_report_screen.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';

/// Type-specific view of a decoded QR payload. Nothing happens automatically:
/// every external action requires a confirmation, with an extra warning for
/// risky content.
class PayloadResultScreen extends ConsumerStatefulWidget {
  const new({required this.result, super.key});

  final ScanResult result;

  @override
  ConsumerState<PayloadResultScreen> createState() => _PayloadResultScreenState();
}

class _PayloadResultScreenState extends ConsumerState<PayloadResultScreen> {
  var _revealed = false;
  var _scanVersion = Object();

  @override
  void didUpdateWidget(covariant PayloadResultScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.result, widget.result)) {
      _scanVersion = Object();
      _revealed = false;
    }
  }

  QrPayload get _payload => widget.result.payload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final payload = _payload;
    final oversized = payload is UnknownPayload && payload.reason == UnknownReason.oversized;
    final raw = oversized ? '' : payload.raw.trim();
    final safeText = Redaction.payloadText(raw);
    final safeUrl = payload is UrlPayload ? Redaction.url(payload.uri) : null;
    final maskedUrl = payload is UrlPayload && safeUrl != payload.uri.toString();
    final sensitive = payload.isSensitive || maskedUrl || (payload is! WifiPayload && safeText != raw) || oversized;
    final canReveal = switch (payload) {
      WifiPayload(:final password) => password != null && password.isNotEmpty,
      UrlPayload(:final uri) => maskedUrl && uri.userInfo.isEmpty,
      _ => false,
    };
    final version = _scanVersion;
    final details = _details(safeText: safeText, safeUrl: safeUrl);
    final previewIsFormatted = payload is UrlPayload || payload is DeepLinkPayload || payload is UnknownPayload;
    final actions = _actions(raw: raw, safeText: safeText, safeUrl: safeUrl, maskedUrl: maskedUrl);
    final destination = switch (_payload) {
      final UrlPayload p => UrlHeuristics.parseWebUrl(p.raw),
      _ => null,
    };
    final actionPanel = actions.isEmpty
        ? null
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: actions);
    return Scaffold(
      appBar: AppBar(title: const Text('Scan result')),
      body: DamaskBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            CartoucheHeader(title: _title(_payload.type), subtitle: 'Nothing has been opened'),
            const SizedBox(height: 16),
            if (widget.result.snapshot != null && !sensitive)
              // The actions hang in the picture's own frame, as its predella
              Center(
                child: FractionallySizedBox(
                  widthFactor: 0.9,
                  child: GildedPictureFrame(
                    footer: actionPanel,
                    child: Image.memory(widget.result.snapshot!, fit: BoxFit.contain, semanticLabel: 'Scanned QR code'),
                  ),
                ),
              )
            else if (actionPanel != null)
              OrnateFrame(child: actionPanel),
            const SizedBox(height: 12),
            OrnateFrame(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (destination != null) ...[
                    WebDestinationDetails(destination: destination),
                    const SizedBox(height: 8),
                  ],
                  for (final (label, value) in details) ...[
                    Text(label, style: theme.textTheme.labelMedium),
                    if (_revealed)
                      Text(value, style: theme.textTheme.bodyLarge)
                    else
                      SelectableText(
                        previewIsFormatted ? value : Redaction.payloadText(value),
                        style: theme.textTheme.bodyLarge,
                      ),
                    const SizedBox(height: 8),
                  ],
                  if (canReveal)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => _toggleReveal(version),
                        icon: Icon(_revealed ? Icons.visibility_off : Icons.visibility),
                        label: Text(_revealed ? 'Hide sensitive details' : 'Reveal sensitive details'),
                      ),
                    ),
                ],
              ),
            ),
            for (final warning in _warnings()) ...[const SizedBox(height: 8), _WarningTile(warning: warning)],
          ],
        ),
      ),
    );
  }

  static String _title(PayloadType type) => switch (type) {
    PayloadType.url => 'Web link',
    PayloadType.deepLink => 'App link',
    PayloadType.wifi => 'Wi-Fi network',
    PayloadType.phone => 'Phone number',
    PayloadType.sms => 'Text message',
    PayloadType.email => 'Email',
    PayloadType.contact => 'Contact card',
    PayloadType.geo => 'Location',
    PayloadType.calendar => 'Calendar event',
    PayloadType.payment => 'Payment request',
    PayloadType.text => 'Text',
    PayloadType.unknown => 'Unrecognized code',
  };

  String _secret(String? value) => _revealed ? (value ?? '') : Redaction.secret(value);

  List<(String, String)> _details({required String safeText, required String? safeUrl}) => switch (_payload) {
    final UrlPayload p => [('Address', Redaction.webPreview(_revealed ? p.raw.trim() : safeUrl!))],
    final DeepLinkPayload p => [('App scheme', p.scheme), ('Link', Redaction.webPreview(safeText))],
    final WifiPayload p => [
      ('Network name', p.ssid),
      ('Security', p.security.name.toUpperCase()),
      if (p.password != null) ('Password', _secret(p.password)),
      if (p.hidden) ('Hidden network', 'Yes'),
    ],
    final PhonePayload p => [('Number', p.number)],
    final SmsPayload p => [('To', p.number), if (p.body != null) ('Pre-filled message', p.body!)],
    final EmailPayload p => [
      ('To', p.address),
      if (p.subject != null) ('Subject', p.subject!),
      if (p.body != null) ('Message', p.body!),
    ],
    final ContactPayload p => [
      if (p.name != null) ('Name', p.name!),
      if (p.organization != null) ('Organization', p.organization!),
      for (final phone in p.phones) ('Phone', phone),
      for (final email in p.emails) ('Email', email),
      for (final url in p.urls) ('Link', url),
    ],
    final GeoPayload p => [('Coordinates', '${p.latitude}, ${p.longitude}'), if (p.query != null) ('Place', p.query!)],
    final CalendarPayload p => [
      if (p.summary != null) ('Event', p.summary!),
      if (p.start != null) ('Starts', p.start!),
      if (p.end != null) ('Ends', p.end!),
      if (p.location != null) ('Location', p.location!),
      for (final url in p.urls) ('Link', url),
    ],
    final PaymentPayload p => [
      ('Method', p.scheme.toUpperCase()),
      ('Pays to', p.address),
      if (p.amount != null) ('Amount', p.amount!),
      if (p.label != null) ('Label', p.label!),
    ],
    final TextPayload p => [('Text', p.raw), for (final url in p.embeddedUrls) ('Contains link', url)],
    final UnknownPayload p => [
      ('Why', _unknownReason(p.reason)),
      if (safeText.isNotEmpty) ('Content', Redaction.webPreview(safeText)),
    ],
  };

  static String _unknownReason(UnknownReason reason) => switch (reason) {
    UnknownReason.empty => 'The code is empty.',
    UnknownReason.oversized => 'The code is unusually large and was not interpreted.',
    UnknownReason.controlCharacters => 'The code contains hidden control characters.',
    UnknownReason.malformed => 'The code looks like a known format but is malformed.',
  };

  List<UrlWarning> _warnings() => switch (_payload) {
    final UrlPayload p => p.warnings,
    final DeepLinkPayload p => [
      UrlWarning(
        UrlWarningCode.embeddedCredentials,
        WarningSeverity.caution,
        ExternalHandoff.forUri(Uri.tryParse(p.raw.trim())) == null
            ? 'This app link is available for inspection only.'
            : 'An app link can trigger actions inside another app.',
      ),
    ],
    PaymentPayload() => const [
      UrlWarning(
        UrlWarningCode.embeddedCredentials,
        WarningSeverity.danger,
        'Payment codes in public places are often replaced by scammers. Check the recipient carefully.',
      ),
    ],
    ContactPayload(:final urls) || CalendarPayload(:final urls) when urls.isNotEmpty => const [
      UrlWarning(UrlWarningCode.urlShortener, WarningSeverity.caution, 'This card contains a web link.'),
    ],
    _ => const [],
  };

  /// Extra warning shown in the confirmation dialog for risky content.
  String? _confirmationWarning() {
    final severity = switch (_payload) {
      final UrlPayload p => UrlHeuristics.highest(p.warnings),
      _ => null,
    };
    return switch (severity) {
      WarningSeverity.danger => 'This code shows strong warning signs. Only continue if you trust where it came from.',
      WarningSeverity.caution => 'This code shows some warning signs. Make sure you expected it.',
      _ => null,
    };
  }

  List<Widget> _actions({
    required String raw,
    required String safeText,
    required String? safeUrl,
    required bool maskedUrl,
  }) {
    final webUri = switch (_payload) {
      final UrlPayload p => UrlHeuristics.webActionUri(p.uri),
      _ => null,
    };
    final copyText = switch (_payload) {
      UrlPayload() when maskedUrl => safeUrl,
      WifiPayload() => null,
      final PaymentPayload p => Redaction.payloadText(p.address),
      _ when safeText == Redaction.otpPreview || safeText == Redaction.hiddenLink => null,
      _ => safeText,
    };
    final rawCopy = switch (_payload) {
      WifiPayload(:final password) when password != null && password.isNotEmpty => ('Copy password', password),
      UrlPayload(:final uri) when maskedUrl && uri.userInfo.isEmpty => ('Copy full link', raw),
      _ => null,
    };
    final target = switch (_payload) {
      UrlPayload() => webUri,
      final DeepLinkPayload p => Uri.tryParse(p.raw.trim()),
      final PhonePayload p => Uri(scheme: 'tel', path: p.number),
      final SmsPayload p => Uri(scheme: 'sms', path: p.number, query: _draftQuery({'body': ?p.body})),
      final EmailPayload p => Uri(
        scheme: 'mailto',
        path: p.address,
        query: _draftQuery({'subject': ?p.subject, 'body': ?p.body}),
      ),
      final GeoPayload p => Uri.parse('geo:${p.latitude},${p.longitude}'),
      _ => null,
    };
    final handoff = ExternalHandoff.forUri(target);
    final version = _scanVersion;
    final entryId = widget.result.entryId;
    final warning = _confirmationWarning();
    Future<void> open() async {
      if (handoff != null) {
        await openAfterConfirmation(
          context,
          handoff: handoff,
          launcher: ref.read(externalLauncherProvider),
          isCurrent: () => identical(_scanVersion, version),
          warning: warning,
        );
      }
    }

    return [
      if (webUri != null) ...[
        GiltButton(label: 'Quick check', icon: Icons.bolt, onPressed: () => _quickCheck(webUri, version, entryId)),
        if (ref.watch(sandboxConfiguredProvider))
          GiltButton(
            label: 'Analyze in sandbox',
            icon: Icons.travel_explore,
            onPressed: () => _analyze(webUri, version, entryId),
          )
        else
          const SandboxUnavailableNotice(),
      ],
      if (handoff != null)
        if (_payload is UrlPayload)
          EngravedButton(label: handoff.label, icon: Icons.open_in_new, onPressed: open)
        else
          GiltButton(label: handoff.label, icon: Icons.open_in_new, onPressed: open),
      if (copyText != null && copyText.isNotEmpty)
        EngravedButton(
          label: maskedUrl ? 'Copy redacted link' : (safeText != raw ? 'Copy redacted text' : 'Copy'),
          icon: Icons.copy,
          onPressed: () => _copy(copyText),
        ),
      if (rawCopy case (final label, final text))
        EngravedButton(label: label, icon: Icons.copy, onPressed: () => _copyWithWarning(label, text, version)),
    ];
  }

  Future<void> _toggleReveal(Object version) async {
    if (_revealed) {
      setState(() => _revealed = false);
    } else if (await _confirmForScan(
          version,
          title: 'Reveal sensitive details?',
          explanation: 'These details will be visible on your screen.',
          confirmLabel: 'Reveal',
          warning: 'Anyone who can see your screen may read this information.',
        ) &&
        mounted &&
        identical(_scanVersion, version)) {
      setState(() => _revealed = true);
    }
  }

  Future<void> _copyWithWarning(String label, String text, Object version) async {
    if (await _confirmForScan(
          version,
          title: '$label?',
          explanation: 'This places the unmasked value on the system clipboard.',
          confirmLabel: label,
          warning: 'Other apps or synced devices may be able to read the clipboard.',
        ) &&
        mounted &&
        identical(_scanVersion, version)) {
      await _copy(text);
    }
  }

  Future<bool> _confirmForScan(
    Object version, {
    required String title,
    required String explanation,
    required String confirmLabel,
    required String warning,
  }) async {
    final route = ModalRoute.of(context);
    if (route?.isCurrent == false || !identical(_scanVersion, version)) {
      return false;
    }
    final confirmed = await confirmExternalAction(
      context,
      title: title,
      explanation: explanation,
      confirmLabel: confirmLabel,
      warning: warning,
    );
    return confirmed && mounted && route?.isCurrent != false && identical(_scanVersion, version);
  }

  // Non-web handlers expect percent-encoded spaces in draft fields.
  static String? _draftQuery(Map<String, String> fields) => fields.isEmpty
      ? null
      : fields.entries
            .map((entry) => '${Uri.encodeComponent(entry.key)}=${Uri.encodeComponent(entry.value)}')
            .join('&');

  /// The quick check is always user-initiated and preceded by its disclosure.
  Future<void> _quickCheck(Uri uri, Object version, String? entryId) async {
    final destination = uri.toString();
    if (!await ensureQuickCheckDisclosure(context, ref, destination) || !mounted || !identical(_scanVersion, version)) {
      return;
    }
    await context.push(
      AppRoutes.quickCheck,
      extra: QuickCheckRequest(url: destination, scanEntryId: entryId),
    );
  }

  /// Remote analysis is always user-initiated and preceded by the disclosure.
  Future<void> _analyze(Uri uri, Object version, String? entryId) async {
    if (!await ensureRemoteDisclosure(context, ref) || !mounted || !identical(_scanVersion, version)) {
      return;
    }
    await context.push(
      AppRoutes.analysis,
      extra: AnalysisRequest(url: uri.toString(), scanEntryId: entryId),
    );
  }

  Future<void> _copy(String text) async {
    await ref.read(externalLauncherProvider).copy(text);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied to the clipboard')));
    }
  }
}

/// Shows validated authority fields independently of the rest of the URL.
class WebDestinationDetails extends StatelessWidget {
  const new({required this.destination, super.key});

  final ParsedWebUrl destination;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final host = destination.uri.host;
    final rooted = host.endsWith('.');
    final dnsName = rooted ? host.substring(0, host.length - 1) : host;
    final unicodeHost = dnsName.split('.').any((label) => label.startsWith('xn--'))
        ? assessHostname(dnsName)?.unicodeDisplay
        : null;
    final fields = [
      ('Scheme', destination.uri.scheme),
      (unicodeHost == null ? 'Hostname' : 'Hostname (ASCII)', host),
      if (unicodeHost != null) ('Hostname (Unicode)', Redaction.webPreview('$unicodeHost${rooted ? '.' : ''}')),
      if (destination.explicitPort case final port?) ('Port (explicit)', port.toString()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        for (final (label, value) in fields)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.labelMedium),
              SelectableText(value, textDirection: TextDirection.ltr, style: theme.textTheme.bodyLarge),
            ],
          ),
      ],
    );
  }
}

class _WarningTile extends StatelessWidget {
  const new({required this.warning});

  final UrlWarning warning;

  @override
  Widget build(BuildContext context) {
    final risk = Theme.of(context).riskPalette;
    final color = switch (warning.severity) {
      WarningSeverity.danger => risk.high,
      WarningSeverity.caution => risk.suspicious,
      WarningSeverity.info => risk.unknown,
    };
    return Semantics(
      label: 'Warning: ${warning.message}',
      excludeSemantics: true,
      child: ListTile(
        leading: Icon(Icons.warning_amber_rounded, color: color),
        title: Text(warning.message),
        shape: RoundedRectangleBorder(
          side: BorderSide(color: color),
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
  }
}

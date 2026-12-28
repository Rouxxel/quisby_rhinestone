import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/external_actions.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';

/// Displays and opens the same handoff. A changed or hidden result invalidates consent.
Future<void> openAfterConfirmation(
  BuildContext context, {
  required ExternalHandoff handoff,
  required ExternalLauncher launcher,
  bool Function()? isCurrent,
  String? warning,
}) async {
  final route = ModalRoute.of(context);
  if (route?.isCurrent == false || isCurrent?.call() == false) {
    return;
  }
  final uri = handoff.uri;
  final destination = switch (uri.scheme) {
    'tel' || 'sms' || 'mailto' || 'geo' => Uri.decodeComponent(uri.path),
    _ => Redaction.url(uri),
  };
  final confirmed = await confirmExternalAction(
    context,
    title: '${handoff.label}?',
    explanation: handoff.explanation,
    destination: Redaction.webPreview(destination),
    confirmLabel: handoff.label,
    warning: warning ?? handoff.warning,
  );
  if (!confirmed || !context.mounted || route?.isCurrent == false || isCurrent?.call() == false) {
    return;
  }
  final opened = await launcher.open(uri);
  if (!opened && context.mounted && route?.isCurrent != false && isCurrent?.call() != false) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No app could open this destination.')));
  }
}

/// Asks before anything leaves the app. Returns `true` only when the user
/// explicitly confirms; dismissing the dialog counts as "no".
Future<bool> confirmExternalAction(
  BuildContext context, {
  required String title,
  required String explanation,
  required String confirmLabel,
  String? warning,
  String? destination,
}) async {
  final theme = Theme.of(context);

  void dismiss(BuildContext dialogContext, {required bool accepted}) {
    if (ModalRoute.of(dialogContext)?.isCurrent == true) {
      Navigator.of(dialogContext).pop(accepted);
    }
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(explanation),
            if (destination != null) ...[
              const SizedBox(height: 12),
              Text('Destination', style: theme.textTheme.labelMedium),
              Text(destination, key: const Key('confirm-destination'), textDirection: TextDirection.ltr),
            ],
            if (warning != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('confirm-warning'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.riskPalette.high.withValues(alpha: 0.12),
                  border: Border.all(color: theme.riskPalette.high),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, color: theme.riskPalette.high),
                    const SizedBox(width: 8),
                    Expanded(child: Text(warning)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        DialogActions(
          children: [
            EngravedButton(label: 'Cancel', onPressed: () => dismiss(context, accepted: false)),
            GiltButton(label: confirmLabel, onPressed: () => dismiss(context, accepted: true)),
          ],
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

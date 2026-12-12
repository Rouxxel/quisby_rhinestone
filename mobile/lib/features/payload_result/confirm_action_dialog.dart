import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';

/// Asks before anything leaves the app. Returns `true` only when the user
/// explicitly confirms; dismissing the dialog counts as "no".
Future<bool> confirmExternalAction(
  BuildContext context, {
  required String title,
  required String explanation,
  required String confirmLabel,
  String? warning,
}) async {
  final theme = Theme.of(context);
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
            EngravedButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
            GiltButton(label: confirmLabel, onPressed: () => Navigator.of(context).pop(true)),
          ],
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

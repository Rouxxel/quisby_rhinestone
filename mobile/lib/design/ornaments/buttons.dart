import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';

/// Primary action: gilt plate with dark engraved lettering.
///
/// Built on [FilledButton] so focus, keyboard, semantics, disabled state, and
/// the 48 dp minimum touch target come from Material.
class GiltButton extends StatelessWidget {
  const new({required this.label, required this.onPressed, super.key, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ornaments = theme.ornaments;
    final style = FilledButton.styleFrom(
      backgroundColor: ornaments.giltHighlight,
      foregroundColor: theme.brightness == Brightness.dark ? theme.colorScheme.onPrimary : ornaments.woodDark,
      disabledBackgroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.12),
      disabledForegroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.5),
      minimumSize: const Size(64, 48),
      padding: _CompactActions.paddingOf(context),
      textStyle: theme.textTheme.labelLarge,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: ornaments.giltShadow, width: 1.4),
      ),
      elevation: 2,
    );
    final text = Text(label, textAlign: TextAlign.center);
    return icon == null
        ? FilledButton(onPressed: onPressed, style: style, child: text)
        : FilledButton.icon(onPressed: onPressed, style: style, icon: Icon(icon), label: text);
  }
}

/// Secondary action: engraved outline in gilt on the surface.
class EngravedButton extends StatelessWidget {
  const new({required this.label, required this.onPressed, super.key, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ornaments = theme.ornaments;
    final style = OutlinedButton.styleFrom(
      foregroundColor: theme.colorScheme.primary,
      minimumSize: const Size(64, 48),
      padding: _CompactActions.paddingOf(context),
      textStyle: theme.textTheme.labelLarge,
      side: BorderSide(color: ornaments.gilt, width: 1.4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );
    final text = Text(label, textAlign: TextAlign.center);
    return icon == null
        ? OutlinedButton(onPressed: onPressed, style: style, child: text)
        : OutlinedButton.icon(onPressed: onPressed, style: style, icon: Icon(icon), label: text);
  }
}

/// Dialog actions laid out side by side in equal halves.
///
/// [AlertDialog] stacks its actions vertically as soon as they do not fit on
/// one line; this row keeps them beside each other and lets long labels wrap
/// instead. Buttons inside it use compact side padding so short labels fit
/// on one line on narrow phones. Pass it as the only entry of
/// `AlertDialog.actions`.
class DialogActions extends StatelessWidget {
  const new({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return _CompactActions(
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [for (final child in children) Expanded(child: child)],
        ),
      ),
    );
  }
}

/// Marks buttons as sitting in a [DialogActions] row.
class _CompactActions extends InheritedWidget {
  const new({required super.child});

  static EdgeInsets paddingOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CompactActions>() == null
      ? const EdgeInsets.symmetric(horizontal: 22, vertical: 12)
      : const EdgeInsets.symmetric(horizontal: 8, vertical: 12);

  @override
  bool updateShouldNotify(_CompactActions oldWidget) => false;
}

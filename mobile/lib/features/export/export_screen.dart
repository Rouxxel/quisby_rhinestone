import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/data/export/export_service.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';

enum _Range { all, week, month, quarter }

/// User-initiated CSV export and sharing. Export files are written to the
/// temporary directory and deleted once the share sheet closes.
class ExportScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  ExportProfile _profile = ExportProfile.redacted;
  _Range _range = _Range.all;
  bool _snapshots = false;
  bool _artifacts = false;
  bool _busy = false;
  String? _message;

  DateTime? get _since => switch (_range) {
    _Range.all => null,
    _Range.week => DateTime.now().subtract(const Duration(days: 7)),
    _Range.month => DateTime.now().subtract(const Duration(days: 30)),
    _Range.quarter => DateTime.now().subtract(const Duration(days: 90)),
  };

  Future<void> _export() async {
    if (_profile == ExportProfile.complete) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded),
          title: const Text('Complete export contains raw scan content'),
          content: const Text(
            'A complete export includes the full text of every scanned code in the selected range, '
            'including personal details and links exactly as scanned. Anyone who opens the file can read them.\n\n'
            'The redacted export already contains types, verdicts, timestamps, and reports without raw content.',
          ),
          actions: [
            DialogActions(
              children: [
                EngravedButton(label: 'Use redacted instead', onPressed: () => Navigator.of(context).pop(false)),
                GiltButton(label: 'Export everything', onPressed: () => Navigator.of(context).pop(true)),
              ],
            ),
          ],
        ),
      );
      if (confirmed != true) {
        if (mounted && confirmed == false) {
          setState(() => _profile = ExportProfile.redacted);
        }
        return;
      }
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await ref
          .read(exportServiceProvider)
          .export(
            ExportOptions(profile: _profile, since: _since, includeSnapshots: _snapshots, includeArtifacts: _artifacts),
          );
      try {
        await ref.read(shareAdapterProvider).share(result.file);
      } finally {
        // The export is a temporary hand-off file: once the share sheet closes,
        // the chosen app has its own copy and ours is deleted.
        if (result.file.existsSync()) {
          await result.file.delete();
        }
      }
      if (mounted) {
        setState(() => _message = 'Exported ${result.entryCount} scans. The temporary file has been deleted.');
      }
    } on Object {
      if (mounted) {
        setState(() => _message = 'The export could not be created. Nothing was shared.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Export')),
      body: DamaskBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const CartoucheHeader(title: 'Export scans'),
            const SizedBox(height: 16),
            OrnateFrame(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Create a ZIP of CSV tables with your scan history and report copies, then choose where it goes '
                    'through the share sheet (Files, email, Google Drive, and other installed apps).',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Once shared, the file is governed by the app or service you choose and the security of your account there.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            OrnateFrame(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Content', style: theme.textTheme.titleMedium),
                  RadioGroup<ExportProfile>(
                    groupValue: _profile,
                    onChanged: (value) => setState(() => _profile = value ?? ExportProfile.redacted),
                    child: const Column(
                      children: [
                        RadioListTile<ExportProfile>(
                          value: ExportProfile.redacted,
                          title: Text('Redacted (recommended)'),
                          subtitle: Text('Types, verdicts, timestamps, and reports. No raw scan content.'),
                        ),
                        RadioListTile<ExportProfile>(
                          value: ExportProfile.complete,
                          title: Text('Complete'),
                          subtitle: Text('Adds the full text of scanned codes, exactly as scanned.'),
                        ),
                      ],
                    ),
                  ),
                  const FiligreeDivider(),
                  Text('Date range', style: theme.textTheme.titleMedium),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: SegmentedButton<_Range>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: _Range.all, label: _FitText('All')),
                        ButtonSegment(value: _Range.week, label: _FitText('7 days')),
                        ButtonSegment(value: _Range.month, label: _FitText('30 days')),
                        ButtonSegment(value: _Range.quarter, label: _FitText('90 days')),
                      ],
                      selected: {_range},
                      onSelectionChanged: (selection) => setState(() => _range = selection.first),
                    ),
                  ),
                  const FiligreeDivider(),
                  SwitchListTile(
                    value: _snapshots,
                    onChanged: (value) => setState(() => _snapshots = value),
                    title: const Text('Include QR snapshots'),
                    subtitle: const Text('The cropped images of scanned codes.'),
                  ),
                  SwitchListTile(
                    value: _artifacts,
                    onChanged: (value) => setState(() => _artifacts = value),
                    title: const Text('Include page screenshots'),
                    subtitle: const Text('Sandbox screenshots captured during remote analysis.'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_message!, textAlign: TextAlign.center),
              ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))),
              ),
            GiltButton(label: 'Export and share', icon: Icons.ios_share, onPressed: _busy ? null : _export),
          ],
        ),
      ),
    );
  }
}

/// Label that shrinks to fit its segment instead of wrapping onto multiple lines.
class _FitText extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1, softWrap: false));
}

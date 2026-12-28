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

  bool _canShare(ExportOptions options, _Range range) =>
      mounted &&
      ModalRoute.of(context)?.isCurrent != false &&
      _profile == options.profile &&
      _range == range &&
      _snapshots == options.includeSnapshots &&
      _artifacts == options.includeArtifacts;

  Future<bool?> _confirm(ExportOptions options, _Range range) {
    final complete = options.profile == ExportProfile.complete;
    final period = switch (range) {
      _Range.all => 'all dates',
      _Range.week => 'the last 7 days',
      _Range.month => 'the last 30 days',
      _Range.quarter => 'the last 90 days',
    };
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: Text(complete ? 'Share a complete export?' : 'Include private images?'),
        content: SingleChildScrollView(
          child: Text(
            [
              'This export covers $period.',
              if (complete)
                'It can contain retained raw scan text, report details, and older private data.'
              else
                'The archive contains redacted tables with scan and report metadata.',
              if (options.includeSnapshots)
                'Cropped QR snapshots and saved full-frame images can show readable codes and private details.',
              if (options.includeArtifacts)
                'Page screenshots and thumbnails can show private information visible during analysis.',
              if (!options.includeSnapshots && !options.includeArtifacts) 'The archive contains zero images.',
              'Anyone who receives a copy can read its contents.',
            ].join('\n\n'),
          ),
        ),
        actions: [
          DialogActions(
            children: [
              EngravedButton(
                label: complete ? 'Use redacted' : 'Cancel',
                onPressed: () => Navigator.of(context).pop(false),
              ),
              GiltButton(
                label: complete ? 'Continue to share' : 'Export with images',
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _export() async {
    if (_busy) {
      return;
    }
    final range = _range;
    final options = ExportOptions(
      profile: _profile,
      since: _since,
      includeSnapshots: _snapshots,
      includeArtifacts: _artifacts,
    );
    setState(() {
      _busy = true;
      _message = null;
    });
    var openingShareSheet = false;
    try {
      final complete = options.profile == ExportProfile.complete;
      if (complete || options.includeSnapshots || options.includeArtifacts) {
        final confirmed = await _confirm(options, range);
        if (!_canShare(options, range) || confirmed != true) {
          if (complete && confirmed == false && _canShare(options, range)) {
            setState(() {
              _profile = ExportProfile.redacted;
              _snapshots = false;
              _artifacts = false;
            });
          }
          return;
        }
      }

      final result = await ref.read(exportServiceProvider).export(options);
      final bool shared;
      try {
        if (!_canShare(options, range)) {
          return;
        }
        openingShareSheet = true;
        shared = await ref.read(shareAdapterProvider).share(result.file);
      } finally {
        if (result.file.existsSync()) {
          await result.file.delete();
        }
      }
      if (mounted) {
        setState(
          () => _message = shared
              ? 'Exported ${result.entryCount} scans. The temporary file has been deleted.'
              : 'Sharing did not complete. The temporary file has been deleted.',
        );
      }
    } on Object {
      if (mounted) {
        setState(
          () => _message = openingShareSheet
              ? 'The share or temporary file cleanup could not be completed.'
              : 'The export could not be created.',
        );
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
                    onChanged: (value) {
                      if (!_busy) {
                        setState(() => _profile = value ?? ExportProfile.redacted);
                      }
                    },
                    child: Column(
                      children: [
                        RadioListTile<ExportProfile>(
                          value: ExportProfile.redacted,
                          enabled: !_busy,
                          title: const Text('Redacted (recommended)'),
                          subtitle: const Text('Scan and report metadata with website origins.'),
                        ),
                        RadioListTile<ExportProfile>(
                          value: ExportProfile.complete,
                          enabled: !_busy,
                          title: const Text('Complete'),
                          subtitle: const Text('Adds retained full scan content and report details.'),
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
                      onSelectionChanged: _busy ? null : (selection) => setState(() => _range = selection.first),
                    ),
                  ),
                  const FiligreeDivider(),
                  SwitchListTile(
                    value: _snapshots,
                    onChanged: _busy ? null : (value) => setState(() => _snapshots = value),
                    title: const Text('Include QR snapshots'),
                    subtitle: const Text('Cropped code images and any saved full frames.'),
                  ),
                  SwitchListTile(
                    value: _artifacts,
                    onChanged: _busy ? null : (value) => setState(() => _artifacts = value),
                    title: const Text('Include page screenshots'),
                    subtitle: const Text('Screenshots and thumbnails saved during remote analysis.'),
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
            if (_busy && ModalRoute.isCurrentOf(context) != false)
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

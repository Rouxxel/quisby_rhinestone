import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/redaction.dart';

/// Date filters for the history list.
enum DateRange {
  any('Any time', null),
  day('24 hours', Duration(days: 1)),
  week('7 days', Duration(days: 7)),
  month('30 days', Duration(days: 30));

  new(this.label, this.duration);

  final String label;
  final Duration? duration;
}

String payloadTypeLabel(PayloadType type) => switch (type) {
  PayloadType.url => 'Web link',
  PayloadType.deepLink => 'App link',
  PayloadType.wifi => 'Wi-Fi',
  PayloadType.phone => 'Phone',
  PayloadType.sms => 'Text message',
  PayloadType.email => 'Email',
  PayloadType.contact => 'Contact',
  PayloadType.geo => 'Location',
  PayloadType.calendar => 'Event',
  PayloadType.payment => 'Payment',
  PayloadType.text => 'Text',
  PayloadType.unknown => 'Unrecognized',
};

/// Verdict filter choices, including entries without a stored verdict.
enum _VerdictChoice {
  any(null, 'Any verdict'),
  high(RiskLevel.high, 'High risk'),
  suspicious(RiskLevel.suspicious, 'Suspicious'),
  noMajorIndicators(RiskLevel.noMajorIndicators, 'No major warning signs'),
  unknown(RiskLevel.unknown, 'Unknown'),
  noVerdict(null, 'No verdict yet');

  new(this.level, this.label);

  final RiskLevel? level;
  final String label;
}

String verdictLabel(RiskLevel level) => switch (level) {
  RiskLevel.high => 'High risk',
  RiskLevel.suspicious => 'Suspicious',
  RiskLevel.noMajorIndicators => 'No major warning signs',
  RiskLevel.unknown => 'Unknown',
};

/// Local-only scan history with filters and search.
class HistoryScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final _search = TextEditingController();
  PayloadType? _type;
  _VerdictChoice _verdict = _VerdictChoice.any;
  DateRange _range = DateRange.any;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  HistoryFilter get _filter => HistoryFilter(
    types: {?_type},
    verdicts: switch (_verdict.level) {
      final level? => {level},
      null => const <RiskLevel>{},
    },
    includeNullVerdict: _verdict == _VerdictChoice.noVerdict,
    since: _range.duration == null ? null : DateTime.now().toUtc().subtract(_range.duration!),
    search: _search.text,
  );

  @override
  Widget build(BuildContext context) {
    ref.watch(historyRevisionProvider);
    final settings = ref.watch(localSettingsProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: DamaskBackground(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  labelText: 'Search scans',
                  border: const OutlineInputBorder(),
                  filled: true,
                  fillColor: Theme.of(context).colorScheme.surface,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OrnateFrame(
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _Dropdown<PayloadType?>(
                            label: 'Type',
                            value: _type,
                            items: {
                              null: 'All types',
                              for (final type in PayloadType.values) type: payloadTypeLabel(type),
                            },
                            onChanged: (value) => setState(() => _type = value),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _Dropdown<_VerdictChoice>(
                            label: 'Verdict',
                            value: _verdict,
                            items: {for (final choice in _VerdictChoice.values) choice: choice.label},
                            onChanged: (value) => setState(() => _verdict = value ?? _VerdictChoice.any),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _Dropdown<DateRange>(
                            label: 'Date',
                            value: _range,
                            items: {for (final range in DateRange.values) range: range.label},
                            onChanged: (value) => setState(() => _range = value ?? DateRange.any),
                          ),
                        ),
                        const Expanded(child: SizedBox()),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (settings != null && !settings.persistenceEnabled)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Session-only mode is on: new scans are not saved.', key: Key('session-only-notice')),
              ),
            Expanded(
              child: FutureBuilder<List<HistoryEntry>>(
                future: ref.read(scanRepositoryProvider).list(filter: _filter, limit: 200),
                builder: (context, snapshot) {
                  final entries = snapshot.data;
                  if (entries == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (entries.isEmpty) {
                    final filtering =
                        _type != null ||
                        _verdict != _VerdictChoice.any ||
                        _range != DateRange.any ||
                        _search.text.trim().isNotEmpty;
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          filtering
                              ? 'No scans match these filters. Entries only have a verdict after a quick check or sandbox analysis completes.'
                              : 'No saved scans yet.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) => _HistoryTile(entry: entries[index]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dropdown<T> extends StatelessWidget {
  const new({required this.label, required this.value, required this.items, required this.onChanged});

  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButton<T>(
    value: value,
    hint: Text(label),
    isExpanded: true,
    items: [
      for (final entry in items.entries)
        DropdownMenuItem(
          value: entry.key,
          child: Text(entry.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );
}

class _HistoryTile extends StatelessWidget {
  const new({required this.entry});

  final HistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verdict = entry.verdict;
    final status = verdict != null ? verdictLabel(verdict) : (entry.quickCheckFailed ? 'Quick Check failed' : null);
    // Custom layout rather than ListTile: a wide verdict chip in `trailing`
    // squeezed the text column into a vertical strip, so the verdict lives at
    // the bottom of the card where its width does not matter.
    return Card(
      child: InkWell(
        onTap: () => context.push('/history/${entry.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.qr_code_2,
                    size: 32,
                    // No verdict yet is a dormant neutral glyph; an actual verdict (even
                    // "unknown") uses the risk palette so scanned-and-checked reads differently.
                    color: verdict == null
                        ? theme.colorScheme.outline.withValues(alpha: 0.45)
                        : theme.riskPalette.forLevel(verdict),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          Redaction.payloadText(entry.preview),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                        Text(
                          '${payloadTypeLabel(entry.payloadType)} · '
                          '${DateFormat.yMMMd().add_Hm().format(entry.scannedAt.toLocal())}',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (status != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: Chip(
                    label: Text(status),
                    labelStyle: TextStyle(
                      color: verdict == null ? theme.colorScheme.onSurfaceVariant : theme.riskPalette.onRisk,
                    ),
                    backgroundColor: verdict == null
                        ? theme.colorScheme.surfaceContainerHighest
                        : theme.riskPalette.forLevel(verdict),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

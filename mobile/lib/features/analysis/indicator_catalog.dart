import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One entry of the shared indicator catalog: classification, message template,
/// and plain-language explanation. Mirrors the backend's catalog exactly — the
/// bundled asset is byte-identical to `backend/src/core_specs/catalog/indicator_catalog.json`.
class CatalogEntry {
  const new({
    required this.category,
    required this.severity,
    required this.confidence,
    required this.weight,
    required this.title,
    required this.messageTemplate,
    required this.explanation,
  });

  final String category;
  final String severity;
  final String confidence;
  final int weight;
  final String title;

  /// Message with `{placeholder}` slots filled from indicator parameters.
  final String messageTemplate;
  final String explanation;

  /// Renders the message template with the given parameter values.
  String message(Map<String, String> parameters) => messageTemplate.replaceAllMapped(RegExp(r'\{(\w+)\}'), (match) {
    final key = match.group(1)!;
    final value = parameters[key];
    if (value == null) {
      throw ArgumentError('Missing catalog message parameter: $key');
    }
    return value;
  });
}

/// Indicator metadata, bundled from the backend's shared catalog.
class IndicatorCatalog {
  const new(this.entries);

  factory fromJson(String source) {
    final indicators = ((jsonDecode(source) as Map)['indicators'] as Map).cast<String, Object?>();
    return IndicatorCatalog({
      for (final MapEntry(:key, :value) in indicators.entries)
        if (value is Map)
          key: CatalogEntry(
            category: value['category'] as String? ?? '',
            severity: value['severity'] as String? ?? 'info',
            confidence: value['confidence'] as String? ?? 'low',
            weight: value['weight'] is int ? value['weight']! as int : 0,
            title: value['title'] as String? ?? key,
            messageTemplate: value['message'] as String? ?? '',
            explanation: value['explanation'] as String? ?? '',
          ),
    });
  }

  static const assetPath = 'assets/catalog/indicator_catalog.json';

  final Map<String, CatalogEntry> entries;

  /// Unknown codes (from a newer backend) still render with their server message.
  CatalogEntry? operator [](String code) => entries[code];

  int weightOf(String code) => entries[code]?.weight ?? 0;
}

final indicatorCatalogProvider = FutureProvider<IndicatorCatalog>(
  (ref) async => IndicatorCatalog.fromJson(await rootBundle.loadString(IndicatorCatalog.assetPath)),
);

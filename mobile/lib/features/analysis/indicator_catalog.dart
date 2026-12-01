import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One entry of the shared indicator catalog: severity, title, and plain-language explanation.
class CatalogEntry {
  const new({required this.title, required this.explanation});

  final String title;
  final String explanation;
}

/// Indicator titles and explanations, bundled from the backend's shared catalog.
class IndicatorCatalog {
  const new(this.entries);

  factory fromJson(String source) {
    final indicators = ((jsonDecode(source) as Map)['indicators'] as Map).cast<String, Object?>();
    return IndicatorCatalog({
      for (final MapEntry(:key, :value) in indicators.entries)
        if (value is Map)
          key: CatalogEntry(
            title: value['title'] as String? ?? key,
            explanation: value['explanation'] as String? ?? '',
          ),
    });
  }

  static const assetPath = 'assets/catalog/indicator_catalog.json';

  final Map<String, CatalogEntry> entries;

  /// Unknown codes (from a newer backend) still render with their server message.
  CatalogEntry? operator [](String code) => entries[code];
}

final indicatorCatalogProvider = FutureProvider<IndicatorCatalog>(
  (ref) async => IndicatorCatalog.fromJson(await rootBundle.loadString(IndicatorCatalog.assetPath)),
);

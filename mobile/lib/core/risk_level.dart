/// Risk levels returned by the analysis API. There is deliberately no "safe".
enum RiskLevel {
  high('high'),
  suspicious('suspicious'),
  noMajorIndicators('no_major_indicators'),
  unknown('unknown');

  new(this.apiValue);

  /// Wire value used by the backend.
  final String apiValue;

  /// Parses an API value; unrecognized values become [unknown].
  static RiskLevel fromApi(String? value) =>
      RiskLevel.values.firstWhere((level) => level.apiValue == value, orElse: () => RiskLevel.unknown);
}

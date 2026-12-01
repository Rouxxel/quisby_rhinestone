/// RFC 4180 CSV encoding with spreadsheet formula-injection protection.
abstract final class CsvCodec {
  /// Encodes rows (including their header row) as UTF-8 CSV text.
  ///
  /// RFC 4180: fields containing `"`, `,` or line breaks are quoted, quotes are
  /// doubled, and records end with CRLF. On top of that, any value starting
  /// with `=`, `+`, `-`, `@`, a tab or a carriage return is prefixed with an
  /// apostrophe so spreadsheet applications cannot interpret it as a formula.
  static String encode(List<List<Object?>> rows) => '${rows.map((row) => row.map(field).join(',')).join('\r\n')}\r\n';

  static String field(Object? value) {
    if (value == null) {
      return '';
    }
    var text = value is String ? value : value.toString();
    if (text.isNotEmpty && _injectionChars.contains(text[0])) {
      text = "'$text";
    }
    if (text.contains('"') || text.contains(',') || text.contains('\n') || text.contains('\r')) {
      return '"${text.replaceAll('"', '""')}"';
    }
    return text;
  }

  static const _injectionChars = {'=', '+', '-', '@', '\t', '\r'};

  /// ISO 8601 UTC rendering of a Unix-millisecond timestamp.
  static String iso8601(int millisecondsUtc) =>
      DateTime.fromMillisecondsSinceEpoch(millisecondsUtc, isUtc: true).toIso8601String();
}

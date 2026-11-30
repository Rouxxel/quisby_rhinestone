/// Suppresses repeated detections of the same code while it stays in view.
///
/// A code is reported again only after it has been out of view for
/// [cooldown], so holding the camera on one sticker yields one result.
class ScanDeduplicator {
  new({this.cooldown = const Duration(seconds: 3), DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final Duration cooldown;
  final DateTime Function() _clock;
  String? _lastValue;
  DateTime? _lastSeen;

  /// Returns `true` when [value] should be handled as a new scan.
  bool accept(String value) {
    final now = _clock();
    final isRepeat = value == _lastValue && _lastSeen != null && now.difference(_lastSeen!) < cooldown;
    _lastValue = value;
    _lastSeen = now;
    return !isRepeat;
  }

  /// Forget the last code (for example after returning from the result screen).
  void reset() {
    _lastValue = null;
    _lastSeen = null;
  }
}

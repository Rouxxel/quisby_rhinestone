import 'package:shared_preferences/shared_preferences.dart';

/// How long scans are kept before automatic deletion; `manual` never deletes by age.
enum RetentionPeriod {
  days7(Duration(days: 7), '7 days'),
  days30(Duration(days: 30), '30 days'),
  days90(Duration(days: 90), '90 days'),
  manual(null, 'Until I delete it');

  new(this.duration, this.label);

  final Duration? duration;
  final String label;
}

/// Simple preferences governing local persistence (kept outside SQLite).
class LocalSettings {
  const new({
    this.persistenceEnabled = true,
    this.retention = RetentionPeriod.days30,
    this.artifactCapMb = 50,
    this.fullFrameSnapshots = false,
    this.remoteDisclosureAccepted = false,
    this.quickCheckDisclosureAccepted = false,
    this.urlhausAuthKey = '',
    this.zoomControlOnRight = true,
  });

  /// `false` means session-only mode: nothing is written to the archive.
  final bool persistenceEnabled;
  final RetentionPeriod retention;
  final int artifactCapMb;

  /// Opt-in: keep the whole camera frame instead of the cropped code.
  final bool fullFrameSnapshots;

  /// The user has read what remote analysis sends (shown before the first submission).
  final bool remoteDisclosureAccepted;

  /// The user has read what the on-device quick check exposes (shown before the first check).
  final bool quickCheckDisclosureAccepted;

  /// The user's own abuse.ch URLhaus key, stored only on this device.
  /// Empty means threat-intelligence lookups are skipped (and confidence degrades honestly).
  final String urlhausAuthKey;

  /// Which screen edge the scanner's zoom control hugs; right-handed is the default.
  final bool zoomControlOnRight;

  static const artifactCapChoices = [10, 25, 50, 100, 250];

  int get artifactCapBytes => artifactCapMb * 1024 * 1024;

  LocalSettings copyWith({
    bool? persistenceEnabled,
    RetentionPeriod? retention,
    int? artifactCapMb,
    bool? fullFrameSnapshots,
    bool? remoteDisclosureAccepted,
    bool? quickCheckDisclosureAccepted,
    String? urlhausAuthKey,
    bool? zoomControlOnRight,
  }) => LocalSettings(
    persistenceEnabled: persistenceEnabled ?? this.persistenceEnabled,
    retention: retention ?? this.retention,
    artifactCapMb: artifactCapMb ?? this.artifactCapMb,
    fullFrameSnapshots: fullFrameSnapshots ?? this.fullFrameSnapshots,
    remoteDisclosureAccepted: remoteDisclosureAccepted ?? this.remoteDisclosureAccepted,
    quickCheckDisclosureAccepted: quickCheckDisclosureAccepted ?? this.quickCheckDisclosureAccepted,
    urlhausAuthKey: urlhausAuthKey ?? this.urlhausAuthKey,
    zoomControlOnRight: zoomControlOnRight ?? this.zoomControlOnRight,
  );
}

/// Reads and writes `LocalSettings` in `shared_preferences`.
class LocalSettingsStore {
  const new(this._prefs);

  final SharedPreferencesAsync _prefs;

  static const _persistence = 'persistence_enabled';
  static const _retention = 'retention_period';
  static const _cap = 'artifact_cap_mb';
  static const _fullFrame = 'full_frame_snapshots';
  static const _disclosure = 'remote_disclosure_accepted';
  static const _qcDisclosure = 'quick_check_disclosure_accepted';
  static const _urlhausKey = 'urlhaus_auth_key';
  static const _zoomSide = 'zoom_control_on_right';
  static const Set<String> keys = {
    _persistence,
    _retention,
    _cap,
    _fullFrame,
    _disclosure,
    _qcDisclosure,
    _urlhausKey,
    _zoomSide,
  };

  Future<LocalSettings> load() async {
    const defaults = LocalSettings();
    final retention = await _prefs.getString(_retention);
    final cap = await _prefs.getInt(_cap);
    return LocalSettings(
      persistenceEnabled: await _prefs.getBool(_persistence) ?? defaults.persistenceEnabled,
      retention: RetentionPeriod.values.where((value) => value.name == retention).firstOrNull ?? defaults.retention,
      artifactCapMb: LocalSettings.artifactCapChoices.contains(cap) ? cap! : defaults.artifactCapMb,
      fullFrameSnapshots: await _prefs.getBool(_fullFrame) ?? defaults.fullFrameSnapshots,
      remoteDisclosureAccepted: await _prefs.getBool(_disclosure) ?? defaults.remoteDisclosureAccepted,
      quickCheckDisclosureAccepted: await _prefs.getBool(_qcDisclosure) ?? defaults.quickCheckDisclosureAccepted,
      urlhausAuthKey: await _prefs.getString(_urlhausKey) ?? defaults.urlhausAuthKey,
      zoomControlOnRight: await _prefs.getBool(_zoomSide) ?? defaults.zoomControlOnRight,
    );
  }

  Future<void> save(LocalSettings settings) async {
    await _prefs.setBool(_persistence, settings.persistenceEnabled);
    await _prefs.setString(_retention, settings.retention.name);
    await _prefs.setInt(_cap, settings.artifactCapMb);
    await _prefs.setBool(_fullFrame, settings.fullFrameSnapshots);
    await _prefs.setBool(_disclosure, settings.remoteDisclosureAccepted);
    await _prefs.setBool(_qcDisclosure, settings.quickCheckDisclosureAccepted);
    await _prefs.setString(_urlhausKey, settings.urlhausAuthKey);
    await _prefs.setBool(_zoomSide, settings.zoomControlOnRight);
  }

  /// Restores every preference to its default (scan data is untouched).
  Future<void> reset() => _prefs.clear(allowList: keys);
}

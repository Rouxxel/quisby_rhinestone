import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps local scan data out of operating-system backups.
///
/// * iOS: sets `NSURLIsExcludedFromBackupKey` on the given directory through a
///   platform channel implemented in `ios/Runner/AppDelegate.swift`.
/// * Android: nothing to do at runtime; `res/xml/data_extraction_rules.xml` and
///   `res/xml/backup_rules.xml` exclude the database and file domains.
class BackupExclusion {
  new({MethodChannel? channel, this._platform})
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'io.github.rouxxel.quisbyrhinestone/backup';

  final MethodChannel _channel;
  final TargetPlatform? _platform;

  TargetPlatform get _currentPlatform => _platform ?? defaultTargetPlatform;

  /// Excludes [path] (a file or directory) from backups.
  ///
  /// Returns `true` when the exclusion was applied by the platform, `false`
  /// when the platform handles it statically (Android) or the call failed.
  Future<bool> exclude(String path) async {
    if (_currentPlatform != TargetPlatform.iOS) {
      return false;
    }
    try {
      final applied = await _channel.invokeMethod<bool>('excludeFromBackup', {
        'path': path,
      });
      return applied ?? false;
    } on PlatformException catch (error) {
      debugPrint('Backup exclusion failed (${error.code})');
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

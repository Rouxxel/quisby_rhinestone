import 'dart:io';

import 'package:share_plus/share_plus.dart';

/// Opens the system share sheet for a file. Abstracted so the export flow can
/// be tested without platform channels.
abstract interface class ShareAdapter {
  /// Returns `true` when the sheet was presented/completed, `false` when it
  /// was dismissed or unavailable.
  Future<bool> share(File file);
}

/// Share adapter backed by the platform share sheet (`share_plus`).
class SystemShareAdapter implements ShareAdapter {
  const new();

  @override
  Future<bool> share(File file) async {
    final result = await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], subject: 'Quisby-Rhinestone scan export'),
    );
    return result.status == ShareResultStatus.success;
  }
}

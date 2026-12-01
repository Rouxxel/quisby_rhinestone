import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// The only gateway from the app to other apps (browser, dialer, maps, mail).
///
/// Screens call it exclusively after the user confirmed an action in
/// `confirmExternalAction`; scanning and classification never touch it.
abstract interface class ExternalLauncher {
  Future<bool> open(Uri uri);

  Future<void> copy(String text);
}

/// External launcher backed by `url_launcher`; the only implementation that touches platform channels.
class PlatformExternalLauncher implements ExternalLauncher {
  const new();

  @override
  Future<bool> open(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  Future<void> copy(String text) => Clipboard.setData(ClipboardData(text: text));
}

final externalLauncherProvider = Provider<ExternalLauncher>((ref) => const PlatformExternalLauncher());

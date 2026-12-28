import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// One allowed external action and the exact URI that will be handed off.
final class ExternalHandoff {
  const new _(this.uri, this.label, this.explanation, [this.warning]);

  new _marketplace(Uri uri, String name)
    : this._(
        uri,
        'Open $name',
        'The link will be handed to $name.',
        'Check the listing and publisher before installing anything.',
      );

  new _appLink(Uri uri, String name)
    : this._(
        uri,
        'Open $name',
        'The link will be handed to $name.',
        'The app may act on this link when it opens. Continue only if you trust the code.',
      );

  final Uri uri;
  final String label;
  final String explanation;
  final String? warning;

  static final _dialableNumber = RegExp(r'^\+?[0-9 ().-]{2,32}$');
  static final _digit = RegExp('[0-9]');
  static final _emailAddress = RegExp(r'^[^\s@,;?<>\\/]+@[^\s@,;?<>\\/]+$');

  /// Classifying a scheme as an app link does not grant permission to open it.
  static ExternalHandoff? forUri(Uri? uri) {
    if (uri == null || uri.userInfo.isNotEmpty || (uri.host.isEmpty && (uri.hasAuthority || uri.path.isEmpty))) {
      return null;
    }
    if (uri.scheme != 'http' && uri.scheme != 'https' && !_isDecodable(uri)) {
      return null;
    }
    return switch (uri.scheme) {
      'http' || 'https' when uri.host.isNotEmpty => ExternalHandoff._(
        uri,
        'Open in browser',
        'Your browser will receive this address.',
        uri.scheme == 'http' ? 'This address uses an unencrypted connection.' : null,
      ),
      'tel' when _hasNumber(uri) => ExternalHandoff._(
        uri,
        'Call',
        'Your phone app will receive this number.',
        'Check the number. Calls may incur charges.',
      ),
      'sms' when _hasNumber(uri) => ExternalHandoff._(
        uri,
        'Write message',
        'Your messaging app will receive the recipient and any draft from this code.',
        'Review the recipient and message before sending. Messaging charges may apply.',
      ),
      'mailto' when _emailAddress.hasMatch(Uri.decodeComponent(uri.path)) => ExternalHandoff._(
        uri,
        'Write email',
        'Your email app will receive the recipient and any draft from this code.',
        'Review the recipient and message before sending.',
      ),
      'geo' => ExternalHandoff._(uri, 'Open map', 'Your maps app will receive these coordinates.'),
      'market' => ExternalHandoff._marketplace(uri, 'Play Store'),
      'itms-apps' => ExternalHandoff._marketplace(uri, 'App Store'),
      'whatsapp' => ExternalHandoff._appLink(uri, 'WhatsApp'),
      'tg' => ExternalHandoff._appLink(uri, 'Telegram'),
      'fb' => ExternalHandoff._appLink(uri, 'Facebook'),
      'spotify' => ExternalHandoff._appLink(uri, 'Spotify'),
      'zoom' => ExternalHandoff._appLink(uri, 'Zoom'),
      _ => null,
    };
  }

  static bool _isDecodable(Uri uri) {
    try {
      Uri.decodeComponent(uri.toString());
      return true;
    } on FormatException {
      return false;
    }
  }

  static bool _hasNumber(Uri uri) {
    final number = Uri.decodeComponent(uri.path);
    return _dialableNumber.hasMatch(number) && _digit.hasMatch(number);
  }
}

/// The only gateway from the app to other apps (browser, dialer, maps, mail).
///
/// Screens call it exclusively after the user confirmed an action in
/// the handoff dialog; scanning and classification never touch it.
abstract interface class ExternalLauncher {
  Future<bool> open(Uri uri);

  Future<void> copy(String text);
}

/// External launcher backed by `url_launcher`; the only implementation that touches platform channels.
class PlatformExternalLauncher implements ExternalLauncher {
  const new();

  @override
  Future<bool> open(Uri uri) async {
    try {
      const mode = LaunchMode.externalApplication;
      if (!await supportsLaunchMode(mode)) {
        return false;
      }
      return await launchUrl(uri, mode: mode);
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> copy(String text) => Clipboard.setData(ClipboardData(text: text));
}

final externalLauncherProvider = Provider<ExternalLauncher>((ref) => const PlatformExternalLauncher());

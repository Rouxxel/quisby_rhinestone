import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';

var _fontsLoaded = false;

/// Loads the bundled fonts so goldens render real typography instead of Ahem.
Future<void> loadAppFonts() async {
  if (_fontsLoaded) {
    return;
  }
  const families = {
    'PlayfairDisplay': ['assets/fonts/PlayfairDisplay/PlayfairDisplay-Variable.ttf'],
    'EBGaramond': ['assets/fonts/EBGaramond/EBGaramond-Variable.ttf'],
    'CinzelDecorative': [
      'assets/fonts/CinzelDecorative/CinzelDecorative-Regular.ttf',
      'assets/fonts/CinzelDecorative/CinzelDecorative-Bold.ttf',
    ],
  };
  for (final entry in families.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      loader.addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
    }
    await loader.load();
  }
  // Material Icons ship with the Flutter SDK; without them icons render as boxes in goldens
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    final icons = File('$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
    if (icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await loader.load();
    }
  }
  _fontsLoaded = true;
}

/// Wraps [child] in the app theme, optionally dark, with text scaling and reduced motion.
Widget themed(Widget child, {bool dark = false, double textScale = 1, bool disableAnimations = false}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: dark ? VictorianTheme.dark() : VictorianTheme.light(),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: disableAnimations),
      child: Scaffold(
        body: Center(
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    ),
  ),
);

import 'package:material_ui/material_ui.dart';

/// Base theme. The Victorian royal design system (palette, typography,
/// ornaments) replaces these seeds; see `mobile/docs/DESIGN_SYSTEM.md`.
abstract final class AppTheme {
  static const _royalPurple = Color(0xFF4B1E5A);

  static ThemeData light() => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: _royalPurple),
  );

  static ThemeData dark() => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: _royalPurple,
      brightness: Brightness.dark,
    ),
  );
}

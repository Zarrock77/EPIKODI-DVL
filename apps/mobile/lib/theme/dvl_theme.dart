import 'package:flutter/material.dart';

/// The colour roles of a theme (ui-spec 2.1). Widgets read them, never a hex code.
@immutable
class DvlColors {
  const DvlColors({
    required this.background,
    required this.menuBackground,
    required this.surface,
    required this.surface2,
    required this.text,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
    required this.focus,
    required this.border,
    required this.success,
    required this.warning,
    required this.error,
  });

  final Color background;
  final Color menuBackground;
  final Color surface;
  final Color surface2;
  final Color text;
  final Color textSecondary;
  final Color accent;
  final Color onAccent;
  final Color focus;
  final Color border;
  final Color success;
  final Color warning;
  final Color error;
}

/// Veillée, the default theme (`docs/design/design-tokens.json`, `themes.veillee.color`).
const veillee = DvlColors(
  background: Color(0xFF12141C),
  menuBackground: Color(0xFF0C0E14),
  surface: Color(0xFF1C2030),
  surface2: Color(0xFF2A3045),
  text: Color(0xFFF4F1EA),
  textSecondary: Color(0xFFB8B4AA),
  accent: Color(0xFFF2B544),
  onAccent: Color(0xFF12141C),
  focus: Color(0xFFF4F1EA),
  border: Color(0xFF666B80),
  success: Color(0xFF7BD88F),
  warning: Color(0xFFFFB38A),
  error: Color(0xFFFF9A93),
);

/// Phone sizes of the tokens (`size.mobile`, `radius`, `space`), in dp.
abstract final class DvlSizes {
  static const sideMargin = 20.0;
  static const touchTarget = 48.0;

  /// Minimum space between two touch targets (ui-spec 10).
  static const targetGap = 8.0;
  static const tabBarHeight = 104.0;

  /// The remote (ui-spec 9): the direction pad and the button grid.
  static const padDiameter = 250.0;
  static const padArrow = 36.0;
  static const okDiameter = 92.0;
  static const gridGap = 12.0;
  static const gridWidth = 108.0;
  static const gridHeight = 64.0;
  static const playWidth = 126.0;
  static const smallGridWidth = 80.0;
  static const buttonRadius = 14.0;
  static const alertRadius = 18.0;
}

/// The phone text styles (`typography.mobile`), coloured with `text`.
@immutable
class DvlTextStyles {
  DvlTextStyles(Color color)
    : screenTitle = _title(26, color),
      largeTitle = _title(32, color),
      cardTitle = _text(FontWeight.w700, 18, 1.25, color),
      body = _text(FontWeight.w400, 16, 1.4, color),
      bodySmall = _text(FontWeight.w400, 15, 1.4, color),
      label = _text(FontWeight.w700, 15, 1.2, color),
      buttonLarge = _text(FontWeight.w700, 24, 1.2, color);

  final TextStyle screenTitle;
  final TextStyle largeTitle;
  final TextStyle cardTitle;
  final TextStyle body;
  final TextStyle bodySmall;
  final TextStyle label;
  final TextStyle buttonLarge;

  // Fraunces is a variable font: the weight is an axis, set explicitly.
  static TextStyle _title(double size, Color color) => TextStyle(
    fontFamily: 'Fraunces',
    fontWeight: FontWeight.w600,
    fontVariations: const [FontVariation.weight(600)],
    fontSize: size,
    height: 1.2,
    color: color,
  );

  static TextStyle _text(
    FontWeight weight,
    double size,
    double height,
    Color color,
  ) => TextStyle(
    fontFamily: 'AtkinsonHyperlegibleNext',
    fontWeight: weight,
    fontSize: size,
    height: height,
    color: color,
  );
}

/// The DVL values of the current theme: `DvlTheme.of(context).color.accent`.
class DvlTheme extends ThemeExtension<DvlTheme> {
  DvlTheme(this.color) : text = DvlTextStyles(color.text);

  final DvlColors color;
  final DvlTextStyles text;

  static DvlTheme of(BuildContext context) =>
      Theme.of(context).extension<DvlTheme>()!;

  @override
  DvlTheme copyWith({DvlColors? color}) => DvlTheme(color ?? this.color);

  // Themes switch at once (ui-spec 11: no animation needed for a theme change).
  @override
  DvlTheme lerp(DvlTheme? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

/// The Material theme of the app for [colors], mapped as in ui-spec 2.3.
ThemeData dvlTheme([DvlColors colors = veillee]) {
  final dvl = DvlTheme(colors);
  final text = dvl.text;
  return ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: colors.background,
    fontFamily: 'AtkinsonHyperlegibleNext',
    colorScheme: ColorScheme.dark(
      primary: colors.accent,
      onPrimary: colors.onAccent,
      secondary: colors.accent,
      onSecondary: colors.onAccent,
      secondaryContainer: colors.surface2,
      onSecondaryContainer: colors.text,
      surface: colors.surface,
      onSurface: colors.text,
      onSurfaceVariant: colors.textSecondary,
      surfaceContainerHighest: colors.surface2,
      error: colors.error,
      onError: colors.onAccent,
      outline: colors.border,
      outlineVariant: colors.surface2,
    ),
    textTheme: TextTheme(
      headlineLarge: text.largeTitle,
      headlineMedium: text.screenTitle,
      headlineSmall: text.screenTitle,
      titleLarge: text.cardTitle,
      titleMedium: text.cardTitle,
      titleSmall: text.label,
      bodyLarge: text.body,
      bodyMedium: text.body,
      bodySmall: text.bodySmall.copyWith(color: colors.textSecondary),
      labelLarge: text.label,
      labelMedium: text.label,
      labelSmall: text.label,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.background,
      foregroundColor: colors.text,
      titleTextStyle: text.screenTitle,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      titleTextStyle: text.screenTitle,
      contentTextStyle: text.body,
    ),
    listTileTheme: ListTileThemeData(
      minTileHeight: DvlSizes.touchTarget,
      titleTextStyle: text.body,
      subtitleTextStyle: text.bodySmall.copyWith(color: colors.textSecondary),
    ),
    inputDecorationTheme: InputDecorationTheme(
      labelStyle: text.body.copyWith(color: colors.textSecondary),
      helperStyle: text.bodySmall.copyWith(color: colors.textSecondary),
      errorStyle: text.bodySmall.copyWith(color: colors.error),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: DvlSizes.tabBarHeight,
      backgroundColor: colors.menuBackground,
      indicatorColor: colors.accent,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? colors.onAccent
              : colors.textSecondary,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? text.label
            : text.label.copyWith(
                fontWeight: FontWeight.w400,
                color: colors.textSecondary,
              ),
      ),
    ),
    extensions: [dvl],
  );
}

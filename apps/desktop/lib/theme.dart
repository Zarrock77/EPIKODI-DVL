import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The colour roles of a theme (`docs/design/ui-spec.md`, 2.1). Widgets use a role, never a hex code.
enum ColorRole {
  background,
  menuBackground,
  surface,
  surface2,
  text,
  textSecondary,
  accent,
  onAccent,
  focus,
  border,
  success,
  warning,
  error,
  scrim,
  playerText,
  playerControl,
  playerTrack,
  qrModule,
  qrBackground,
}

/// The rows of the home screen (`docs/desktop/home-screen.md`), that a theme orders and shows or hides.
enum HomeRow { resume, recent, movies, series, music, podcasts, extensions }

/// The font families a theme may use (ui-spec 2.3).
// shortcut: the font files are not bundled yet (#174); until they are, Flutter draws the platform font.
const knownFonts = {'Fraunces', 'Atkinson Hyperlegible Next'};

/// The colour pairs the interface draws one on the other, and the WCAG contrast each must reach
/// (ui-spec 10, `docs/design/style-guide.md#2-colours`): 4.5:1 for text, 3:1 for the focus ring and the
/// edges of controls. A theme that misses one is refused.
final contrastPairs = <(ColorRole, ColorRole, double)>[
  for (final fill in [
    ColorRole.background,
    ColorRole.surface,
    ColorRole.surface2,
    ColorRole.menuBackground,
  ]) ...[
    (ColorRole.text, fill, 4.5), // text and icons
    (ColorRole.textSecondary, fill, 4.5),
    (ColorRole.accent, fill, 4.5), // eyebrow titles, setting values
    (ColorRole.focus, fill, 3),
  ],
  (ColorRole.onAccent, ColorRole.accent, 4.5),
  for (final status in [ColorRole.error, ColorRole.success, ColorRole.warning])
    for (final fill in [
      ColorRole.background,
      ColorRole.surface,
      ColorRole.surface2,
    ])
      (status, fill, 4.5),
  for (final fill in [
    ColorRole.background,
    ColorRole.surface,
    ColorRole.menuBackground,
  ])
    (ColorRole.border, fill, 3),
];

/// The WCAG 2.2 contrast ratio of two opaque colours, from 1 to 21.
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

/// A theme of the app, loaded from a theme file (`docs/design/theme-format.md`): colour roles, fonts
/// and the layout of the home screen. Widgets read it with [DvlTheme.of].
class DvlTheme extends ThemeExtension<DvlTheme> {
  DvlTheme({
    required this.id,
    required this.name,
    required this.colors,
    required this.titleFont,
    required this.titleWeight,
    required this.textFont,
    required this.hero,
    required this.homeRows,
  });

  /// The version of the theme format this code reads.
  static const format = 1;

  /// Its file name without `.json`, and the value saved in the profile settings.
  final String id;

  /// Shown in the theme list of the settings.
  final String name;
  final Map<ColorRole, Color> colors;
  final String titleFont;
  final FontWeight titleWeight;
  final String textFont;

  /// Whether the home screen shows the hero (ui-spec 6.10).
  // shortcut: the hero is not built yet; it reads this value when it is.
  final bool hero;

  /// The rows of the home screen, from top to bottom; a row not listed is hidden.
  final List<HomeRow> homeRows;

  Color color(ColorRole role) => colors[role]!;

  /// The theme of [context], or the default one above a tree without a theme (a test of one widget).
  static DvlTheme of(BuildContext context) =>
      Theme.of(context).extension<DvlTheme>() ??
      ThemeCatalog.shipped.defaultTheme;

  /// Reads a decoded theme file. Throws a [FormatException] that says what is wrong.
  factory DvlTheme.fromJson(Object? json) {
    final root = _map(json, 'the theme');
    final version = _get<int>(root, 'format');
    if (version != format) {
      throw FormatException('format $version, this app reads format $format');
    }
    final color = _get<Map<String, Object?>>(root, 'color');
    final font = _get<Map<String, Object?>>(root, 'font');
    final title = _get<Map<String, Object?>>(font, 'title');
    final weight = _get<int>(title, 'weight');
    if (weight < 100 || weight > 900 || weight % 100 != 0) {
      throw FormatException('font.title.weight $weight is not 100 to 900');
    }
    final home = _get<Map<String, Object?>>(root, 'home');
    final rows = [
      for (final row in _get<List<Object?>>(home, 'rows'))
        HomeRow.values.asNameMap()[row] ??
            (throw FormatException('unknown home row $row')),
    ];
    if (rows.toSet().length != rows.length) {
      throw const FormatException('a home row is listed twice');
    }
    final theme = DvlTheme(
      id: _get<String>(root, 'id'),
      name: _get<String>(root, 'name'),
      colors: {
        for (final role in ColorRole.values)
          role: _color(_get<String>(color, role.name), role.name),
      },
      titleFont: _font(title),
      titleWeight: FontWeight.values[weight ~/ 100 - 1],
      textFont: _font(_get<Map<String, Object?>>(font, 'text')),
      hero: _get<bool>(home, 'hero'),
      homeRows: rows,
    );
    for (final (fore, back, minimum) in contrastPairs) {
      // The luminance ignores alpha: a translucent colour would pass and be drawn fainter.
      for (final role in [fore, back]) {
        if (theme.color(role).a < 1) {
          throw FormatException('colour ${role.name} must be opaque (#RRGGBB)');
        }
      }
      final ratio = contrast(theme.color(fore), theme.color(back));
      if (ratio < minimum) {
        throw FormatException(
          '${fore.name} on ${back.name} has a contrast of '
          '${ratio.toStringAsFixed(2)}:1, below $minimum:1',
        );
      }
    }
    return theme;
  }

  /// The Material theme: the roles mapped as ui-spec 2.3 says, and this extension.
  late final ThemeData data = _data();

  ThemeData _data() {
    final colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: color(ColorRole.accent),
      onPrimary: color(ColorRole.onAccent),
      secondary: color(ColorRole.accent),
      onSecondary: color(ColorRole.onAccent),
      error: color(ColorRole.error),
      onError: color(ColorRole.background),
      surface: color(ColorRole.surface),
      onSurface: color(ColorRole.text),
      onSurfaceVariant: color(ColorRole.textSecondary),
      surfaceContainer: color(ColorRole.surface),
      surfaceContainerHigh: color(ColorRole.surface2),
      surfaceContainerHighest: color(ColorRole.surface2),
      outline: color(ColorRole.border),
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: color(ColorRole.background),
      fontFamily: textFont,
      extensions: [this],
    );
    TextStyle? title(TextStyle? style) =>
        style?.copyWith(fontFamily: titleFont, fontWeight: titleWeight);
    final text = base.textTheme;
    return base.copyWith(
      textTheme: text.copyWith(
        displayLarge: title(text.displayLarge),
        displayMedium: title(text.displayMedium),
        displaySmall: title(text.displaySmall),
        headlineLarge: title(text.headlineLarge),
        headlineMedium: title(text.headlineMedium),
        headlineSmall: title(text.headlineSmall),
      ),
    );
  }

  // Nothing overrides a theme: a theme is a whole file.
  @override
  DvlTheme copyWith() => this;

  // The switch is instant (MaterialApp.themeAnimationDuration is zero), so there is nothing between.
  @override
  DvlTheme lerp(DvlTheme? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

Map<String, Object?> _map(Object? value, String what) =>
    value is Map<String, Object?>
    ? value
    : throw FormatException('$what is not a JSON object');

T _get<T>(Map<String, Object?> json, String key) {
  final value = json[key];
  return value is T
      ? value
      : throw FormatException('"$key" is missing or is not a $T');
}

final _hexColor = RegExp(r'^#([0-9A-F]{6})([0-9A-F]{2})?$');

/// `#RRGGBB` or `#RRGGBBAA`, upper case, as in `design-tokens.json`.
Color _color(String value, String role) {
  final match =
      _hexColor.firstMatch(value) ??
      (throw FormatException(
        'colour $role "$value" is not #RRGGBB or #RRGGBBAA',
      ));
  return Color(int.parse('${match[2] ?? 'FF'}${match[1]}', radix: 16));
}

String _font(Map<String, Object?> font) {
  final family = _get<String>(font, 'family');
  return knownFonts.contains(family)
      ? family
      : throw FormatException('unknown font $family');
}

/// The themes the app can show, by id. A theme file that cannot be read is left out, with its reason
/// in the log; the default theme must be there.
class ThemeCatalog {
  ThemeCatalog(this.themes)
    : assert(themes.containsKey(defaultId), 'no default theme');

  static const defaultId = 'veillee';
  static const folder = 'assets/themes/';

  /// The themes shipped with the app, loaded once by `main` before the first frame (and by
  /// `test/flutter_test_config.dart` for the tests).
  static late ThemeCatalog shipped;

  final Map<String, DvlTheme> themes;

  DvlTheme get defaultTheme => themes[defaultId]!;

  /// The theme [id], or the default one when there is no such theme (a theme removed since).
  DvlTheme operator [](String? id) => themes[id] ?? defaultTheme;

  /// Reads theme files given as path and content. The id of a theme must be its file name.
  factory ThemeCatalog.parse(Map<String, String> files) {
    final themes = <String, DvlTheme>{};
    for (final MapEntry(key: path, value: text) in files.entries) {
      try {
        final theme = DvlTheme.fromJson(jsonDecode(text));
        if (!path.endsWith('/${theme.id}.json')) {
          throw FormatException('id ${theme.id} is not the file name');
        }
        themes[theme.id] = theme;
      } on FormatException catch (e) {
        debugPrint('Theme $path refused: ${e.message}');
      }
    }
    if (!themes.containsKey(defaultId)) {
      throw StateError(
        'the default theme $folder$defaultId.json is missing or invalid',
      );
    }
    // The default theme first: it heads the list of the settings.
    return ThemeCatalog({defaultId: themes[defaultId]!, ...themes});
  }

  /// Reads every `.json` file of [folder] in the assets of the app.
  static Future<ThemeCatalog> load(AssetBundle bundle) async {
    final manifest = await AssetManifest.loadFromAssetBundle(bundle);
    return ThemeCatalog.parse({
      for (final path in manifest.listAssets())
        if (path.startsWith(folder) && path.endsWith('.json'))
          path: await bundle.loadString(path),
    });
  }
}

/// The theme the app shows now; [select] switches the whole app at once.
class ThemeSelection extends ValueNotifier<DvlTheme> {
  ThemeSelection(this.catalog) : super(catalog.defaultTheme);

  final ThemeCatalog catalog;

  /// How many times [select] ran: an answer read before a later choice must not undo it.
  int get switches => _switches;
  var _switches = 0;

  /// Shows the theme [id], or the default one when it does not exist.
  void select(String? id) {
    _switches++;
    value = catalog[id];
  }
}

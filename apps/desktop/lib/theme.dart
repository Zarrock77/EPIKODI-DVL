import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'focus_style.dart';
import 'poster_grid.dart' show PosterMeasures;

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

/// The font families a theme may use: the ones bundled as assets in `pubspec.yaml` (ui-spec 2.3).
const knownFonts = {'Fraunces', 'Atkinson Hyperlegible Next'};

/// The TV text styles (ui-spec 4, `typography.tv` of `design-tokens.json`), in canvas pixels: the
/// `TvCanvas` (`canvas.dart`) scales them with the rest of the interface. Each one has the colour the
/// spec gives it, `text` unless said otherwise; a screen may change the colour, never the size.
/// Nothing is smaller than 24.
@immutable
class DvlTextStyles {
  DvlTextStyles(DvlTheme theme)
    : display = _title(theme, 96),
      screenTitle = _title(theme, 64),
      playerTitle = _title(theme, 44, onPicture: true),
      dialogTitle = _title(theme, 36),
      sectionTitle = _title(theme, 36),
      posterTitle = _title(theme, 24, weight: FontWeight.w700, onPicture: true),
      eyebrow = _text(
        theme,
        FontWeight.w700,
        24,
        1.2,
      ).copyWith(letterSpacing: 3, color: theme.color(ColorRole.accent)),
      lead = _text(theme, FontWeight.w400, 28, 1.35),
      body = _text(theme, FontWeight.w400, 26, 1.35),
      bodySmall = _text(theme, FontWeight.w400, 24, 1.4),
      label = _text(theme, FontWeight.w700, 26, 1.2),
      labelSmall = _text(theme, FontWeight.w700, 24, 1.2),
      clock = _text(theme, FontWeight.w700, 30, 1.2),
      subtitle = _text(
        theme,
        FontWeight.w700,
        40,
        1.3,
      ).copyWith(color: theme.color(ColorRole.playerText));

  /// A title in the title font: the weight of the theme, or [weight] (poster titles are 700 in every
  /// theme). [onPicture]: over the dark veil of a picture (player, posters), so in `playerText`.
  static TextStyle _title(
    DvlTheme theme,
    double size, {
    FontWeight? weight,
    bool onPicture = false,
  }) {
    final w = weight ?? theme.titleWeight;
    return TextStyle(
      fontFamily: theme.titleFont,
      fontWeight: w,
      // Fraunces is a variable font: the weight is an axis, set as well as fontWeight.
      fontVariations: [FontVariation.weight(w.value.toDouble())],
      fontSize: size,
      height: 1.2,
      color: theme.color(onPicture ? ColorRole.playerText : ColorRole.text),
    );
  }

  static TextStyle _text(
    DvlTheme theme,
    FontWeight weight,
    double size,
    double height,
  ) => TextStyle(
    fontFamily: theme.textFont,
    fontWeight: weight,
    fontSize: size,
    height: height,
    color: theme.color(ColorRole.text),
  );

  /// Featured title of the home hero.
  final TextStyle display;

  /// The title of a screen (« Films », « Réglages »), and of a detail page.
  final TextStyle screenTitle;

  /// The title in the player overlay, over the player veil.
  final TextStyle playerTitle;
  final TextStyle dialogTitle;

  /// The title of a row or of a part of a screen (« Derniers ajouts »).
  final TextStyle sectionTitle;

  /// The title on a poster, over its veil.
  final TextStyle posterTitle;

  /// A short section title in [accent]; write its text in upper case.
  final TextStyle eyebrow;

  /// A synopsis.
  final TextStyle lead;

  /// Metadata lines, menu entries, sentences.
  final TextStyle body;

  /// Descriptions, counters, key hint actions, chip labels.
  final TextStyle bodySmall;

  /// Buttons, setting names, the active menu entry, setting values.
  final TextStyle label;

  /// Badges, key caps, dialog buttons, list items.
  final TextStyle labelSmall;
  final TextStyle clock;

  /// Subtitles in the player.
  final TextStyle subtitle;
}

/// The colour pairs the interface draws one on the other, and the WCAG contrast each must reach
/// (ui-spec 10, `docs/design/style-guide.md#2-colours`): 4.5:1 for text, 3:1 for the focus ring and the
/// edges of controls, 7:1 for the QR code a phone reads. A theme that misses one is refused.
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
  (ColorRole.qrModule, ColorRole.qrBackground, 7),
];

/// The WCAG 2.2 contrast ratio of two opaque colours, from 1 to 21.
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

/// The colours drawn over a picture or in place of one (`gradient` in `design-tokens.json`, ui-spec
/// 6.6 and 6.12): black veils under white text, the same in every theme, since a theme file has no
/// gradient. The veils of the detail pages are made of the `background` role instead.
abstract final class PictureShades {
  /// The top veil of the player overlay, from this colour to transparent (black 80 %).
  static const playerVeilTop = Color(0xCC000000);

  /// The bottom veil of the player overlay, from transparent to this colour (black 92 %).
  static const playerVeilBottom = Color(0xEB000000);

  /// The veil of the lower part of a poster, under its title (black 82 %).
  static const posterVeil = Color(0xD1000000);

  /// Under the progress bar of a poster (white 20 %).
  static const posterTrack = Color(0x33FFFFFF);

  /// A poster without image: a diagonal gradient from a warm colour to a dark tone.
  static const placeholder = [Color(0xFFB9693A), Color(0xFF3A2216)];
}

/// The focus ring of a theme (ui-spec 6.1, `focus` in a theme file), drawn in the `focus` colour.
@immutable
class DvlFocus {
  const DvlFocus({required this.width, required this.gap, required this.scale});

  /// The stroke of the ring.
  final double width;

  /// Between the element and the ring.
  final double gap;

  /// The size of a focused poster or card, 1 being its own size.
  final double scale;

  /// How far the ring reaches outside the element: the room a list leaves around its items, so the
  /// ring is never clipped.
  double get extent => width + gap;

  /// How far the ring reaches outside an element [height] high that grows to [scale]: the ring grows
  /// with it.
  double reach(double height) => (height / 2 + extent) * scale - height / 2;
}

/// The durations of ui-spec 11 (`motion` in `design-tokens.json`), the same in every theme. With
/// « Reduce animations » ([MediaQuery.disableAnimationsOf]) a movement is instant: [of] gives zero.
@immutable
class DvlMotion {
  const DvlMotion();

  /// A focused poster or card growing to the focus scale.
  final focusScale = const Duration(milliseconds: 150);

  /// A row or a grid scrolling to keep the focus in view.
  final scroll = const Duration(milliseconds: 200);

  /// A page appearing over another one, or leaving it (a fade).
  final pageFade = const Duration(milliseconds: 200);

  /// The player overlay appearing or hiding (linear).
  final overlayFade = const Duration(milliseconds: 150);

  /// The easing of every movement but the overlay fade.
  final curve = Curves.easeOutCubic;

  /// [duration], or zero when the system or the user asks for no animation.
  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

  /// For the Material calls that ignore [MediaQuery] and take a style instead (a dialog, a snack bar):
  /// no animation when the system or the user asks for none, else null, their own animation.
  static AnimationStyle? styleOf(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : null;
}

/// The page change of the whole app (ui-spec 11): the page on top fades in, and out when it closes.
/// Given by the theme, so every [MaterialPageRoute] uses it.
class DvlPageTransitions extends PageTransitionsBuilder {
  const DvlPageTransitions(this.transitionDuration);

  @override
  final Duration transitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: animation.drive(CurveTween(curve: const DvlMotion().curve)),
    child: child,
  );
}

/// A theme of the app, loaded from a theme file (`docs/design/theme-format.md`): colour roles, fonts,
/// focus ring and the layout of the home screen. Widgets read it with [DvlTheme.of].
class DvlTheme extends ThemeExtension<DvlTheme> {
  DvlTheme({
    required this.id,
    required this.name,
    required this.colors,
    required this.titleFont,
    required this.titleWeight,
    required this.textFont,
    required this.focus,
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
  final DvlFocus focus;

  /// The durations of the movements, the same in every theme.
  final motion = const DvlMotion();

  /// Whether the home screen shows the hero (ui-spec 6.10).
  // shortcut: the hero is not built yet; it reads this value when it is.
  final bool hero;

  /// The rows of the home screen, from top to bottom; a row not listed is hidden.
  final List<HomeRow> homeRows;

  Color color(ColorRole role) => colors[role]!;

  /// The text styles, in the fonts of this theme.
  late final DvlTextStyles text = DvlTextStyles(this);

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
    final ring = _get<Map<String, Object?>>(root, 'focus');
    final focus = DvlFocus(
      width: _get<num>(ring, 'width').toDouble(),
      gap: _get<num>(ring, 'offset').toDouble(),
      scale: _get<num>(ring, 'scale').toDouble(),
    );
    // WCAG 2.4.13 asks a focus indicator of 2 px at least; a scale under 1 would shrink the focus.
    if (focus.width < 2 || focus.gap < 0 || focus.scale < 1) {
      throw const FormatException(
        'focus: width of 2 at least, offset of 0 at least, scale of 1 at least',
      );
    }
    // The grids and the rows leave a fixed room around the posters: a ring past it would be clipped.
    final reach = focus.reach(PosterMeasures.height);
    if (reach > PosterMeasures.margin) {
      throw FormatException(
        'focus: the ring reaches ${reach.toStringAsFixed(1)} outside a focused poster, '
        'above ${PosterMeasures.margin}: lower width, offset or scale',
      );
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
      focus: focus,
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
      _checkContrast(
        '${fore.name} on ${back.name}',
        contrast(theme.color(fore), theme.color(back)),
        minimum,
      );
    }
    // Many phones do not read light modules on a dark square, whatever the contrast.
    if (theme.color(ColorRole.qrModule).computeLuminance() >
        theme.color(ColorRole.qrBackground).computeLuminance()) {
      throw const FormatException('qrModule must be darker than qrBackground');
    }
    // playerText is drawn on translucent veils over any picture: the lightest and the darkest ones
    // are the worst cases.
    final ink = theme.color(ColorRole.playerText);
    if (ink.a < 1) {
      throw const FormatException('colour playerText must be opaque (#RRGGBB)');
    }
    final veils = {
      'scrim': theme.color(ColorRole.scrim),
      'the poster veil': PictureShades.posterVeil,
    };
    for (final MapEntry(key: name, value: veil) in veils.entries) {
      for (final picture in const [Color(0xFFFFFFFF), Color(0xFF000000)]) {
        _checkContrast(
          'playerText on $name',
          contrast(ink, Color.alphaBlend(veil, picture)),
          4.5,
        );
      }
    }
    return theme;
  }

  static void _checkContrast(String pair, double ratio, double minimum) {
    if (ratio < minimum) {
      throw FormatException(
        '$pair has a contrast of ${ratio.toStringAsFixed(2)}:1, below $minimum:1',
      );
    }
  }

  /// The Material theme: the roles mapped as ui-spec 2.3 says, and this extension.
  late final ThemeData data = _data(still: false);

  /// [data] for « Reduce animations »: the page changes and the Material widgets that ignore
  /// [MediaQuery.disableAnimationsOf] are instant too.
  late final ThemeData stillData = _data(still: true);

  ThemeData _data({required bool still}) {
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
    // The Material slots point at the TV styles, so a Material widget (a text field, a button, a
    // dialog) gets them too: headlines are dialog titles, labels are button labels.
    final styles = text;
    // Every Material button shows the focus on its edge, in the colour and width of the ring.
    final edge = buttonFocus(color(ColorRole.focus), focus.width);
    // Still: the edge appears at once, and no tint, which always fades in; the edge shows the focus.
    final buttons = still
        ? edge.copyWith(
            animationDuration: Duration.zero,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          )
        : edge;
    final pages = DvlPageTransitions(still ? Duration.zero : motion.pageFade);
    return ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values) platform: pages,
        },
      ),
      // No ripple from the point pressed.
      splashFactory: still ? NoSplash.splashFactory : null,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: color(ColorRole.background),
      fontFamily: textFont,
      textTheme: TextTheme(
        displayLarge: styles.display,
        displayMedium: styles.screenTitle,
        displaySmall: styles.playerTitle.copyWith(color: color(ColorRole.text)),
        headlineLarge: styles.dialogTitle,
        headlineMedium: styles.dialogTitle,
        headlineSmall: styles.dialogTitle,
        titleLarge: styles.label,
        titleMedium: styles.label,
        titleSmall: styles.labelSmall,
        bodyLarge: styles.body,
        bodyMedium: styles.body,
        bodySmall: styles.bodySmall,
        labelLarge: styles.label,
        labelMedium: styles.labelSmall,
        labelSmall: styles.labelSmall,
      ),
      filledButtonTheme: FilledButtonThemeData(style: buttons),
      outlinedButtonTheme: OutlinedButtonThemeData(style: buttons),
      textButtonTheme: TextButtonThemeData(style: buttons),
      elevatedButtonTheme: ElevatedButtonThemeData(style: buttons),
      iconButtonTheme: IconButtonThemeData(style: buttons),
      // Material draws the label above a filled field at 75 % of its size: 32 gives the 24 of the
      // smallest text (ui-spec 4).
      inputDecorationTheme: InputDecorationThemeData(
        floatingLabelStyle: const TextStyle(fontSize: 24 / 0.75),
        // Always above the field, so it does not move there when the field gets the focus.
        floatingLabelBehavior: still
            ? FloatingLabelBehavior.always
            : FloatingLabelBehavior.auto,
      ),
      // ui-spec 6.11: a `surface` box with a `border` edge, over the `background` at 70 %.
      dialogTheme: DialogThemeData(
        backgroundColor: color(ColorRole.surface),
        barrierColor: color(ColorRole.background).withValues(alpha: 0.7),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: color(ColorRole.border), width: 2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: color(ColorRole.surface2),
        contentTextStyle: styles.body,
        actionTextColor: color(ColorRole.accent),
      ),
      extensions: [this],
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

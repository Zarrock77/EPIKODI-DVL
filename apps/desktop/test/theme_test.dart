import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/theme.dart';

import 'flutter_test_config.dart' show themeFiles;

/// The default theme file, decoded, with [change] applied to it.
Map<String, Object?> veillee([
  void Function(Map<String, dynamic> json)? change,
]) {
  final json = jsonDecode(
    themeFiles()['${ThemeCatalog.folder}veillee.json']!,
  ) as Map<String, dynamic>;
  change?.call(json);
  return json;
}

/// Why [json] is refused, or null when it is read.
String? refusal(Map<String, Object?> json) {
  try {
    DvlTheme.fromJson(json);
    return null;
  } on FormatException catch (e) {
    return e.message;
  }
}

void main() {
  group('the shipped themes', () {
    test('every theme file is read, Veillée and Repère among them', () {
      final files = themeFiles();
      final catalog = ThemeCatalog.parse(files);
      expect(catalog.themes.length, files.length); // none refused
      expect(catalog.themes.keys, containsAll(['veillee', 'repere']));
      expect(catalog.defaultTheme.name, 'Veillée');
    });

    // The contrast check of #389, for every theme file, today's and those added later.
    for (final MapEntry(key: path, value: text) in themeFiles().entries) {
      test('$path reaches the contrast of every pair it is used in', () {
        final colors = (jsonDecode(text) as Map)['color'] as Map;
        Color color(ColorRole role) {
          final hex = colors[role.name] as String;
          // #RRGGBB[AA] to 0xAARRGGBB: the alpha counts, a translucent text is drawn fainter.
          final alpha = hex.length == 9 ? hex.substring(7) : 'FF';
          return Color(int.parse('$alpha${hex.substring(1, 7)}', radix: 16));
        }

        for (final (fore, back, minimum) in contrastPairs) {
          expect(color(fore).a, 1, reason: '${fore.name} must be opaque');
          expect(color(back).a, 1, reason: '${back.name} must be opaque');
          expect(
            contrast(color(fore), color(back)),
            greaterThanOrEqualTo(minimum),
            reason: '${fore.name} on ${back.name}',
          );
        }
      });
    }
  });

  group('the loader', () {
    test('maps the roles to the Material theme (ui-spec 2.3)', () {
      final theme = DvlTheme.fromJson(veillee());
      final data = theme.data;
      expect(data.brightness, Brightness.dark);
      expect(data.scaffoldBackgroundColor, const Color(0xFF12141C));
      expect(data.colorScheme.primary, theme.color(ColorRole.accent));
      expect(data.colorScheme.onPrimary, theme.color(ColorRole.onAccent));
      expect(data.colorScheme.surface, theme.color(ColorRole.surface));
      expect(data.colorScheme.onSurface, theme.color(ColorRole.text));
      expect(data.colorScheme.error, theme.color(ColorRole.error));
      expect(data.colorScheme.outline, theme.color(ColorRole.border));
      expect(data.extension<DvlTheme>(), same(theme));
      expect(data.textTheme.displayLarge!.fontFamily, 'Fraunces');
      expect(data.textTheme.displayLarge!.fontWeight, FontWeight.w600);
      expect(
        data.textTheme.bodyLarge!.fontFamily,
        'Atkinson Hyperlegible Next',
      );
      // Alpha last in the file, as in design-tokens.json: black at 78 %.
      expect(theme.color(ColorRole.scrim), const Color(0xC7000000));
      expect(theme.homeRows, HomeRow.values);
      expect(theme.hero, isTrue);
    });

    test('reads the focus ring, and gives it to every Material button', () {
      final veillee = ThemeCatalog.shipped.defaultTheme;
      expect(
        (veillee.focus.width, veillee.focus.gap, veillee.focus.scale),
        (5, 6, 1.05),
      );
      expect(veillee.focus.extent, 11);
      // Repère has a thicker ring (design-tokens.json).
      expect(ThemeCatalog.shipped['repere'].focus.width, 6);

      final data = veillee.data;
      for (final style in [
        data.filledButtonTheme.style,
        data.outlinedButtonTheme.style,
        data.textButtonTheme.style,
        data.elevatedButtonTheme.style,
        data.iconButtonTheme.style,
      ]) {
        final side = style!.side!.resolve({WidgetState.focused})!;
        expect(side.width, 5);
        expect(side.color, veillee.color(ColorRole.focus));
        expect(
          style.side!.resolve({}),
          isNull,
        ); // the button's own edge otherwise
      }
      // Dialogs and notices on the roles too (ui-spec 6.11).
      expect(
        data.dialogTheme.backgroundColor,
        veillee.color(ColorRole.surface),
      );
      expect(
        data.snackBarTheme.backgroundColor,
        veillee.color(ColorRole.surface2),
      );
    });

    testWidgets('the label above a filled text field is drawn at 24', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeCatalog.shipped.defaultTheme.data,
          home: Scaffold(
            body: TextFormField(
              initialValue: 'NAS',
              decoration: const InputDecoration(labelText: 'Name'),
            ),
          ),
        ),
      );
      // Its line height is 1, so the height on the screen is the size of the text.
      expect(tester.getRect(find.text('Name')).height, closeTo(24, 0.01));
    });

    test('gives the TV text styles of ui-spec 4, none under 24', () {
      final theme = DvlTheme.fromJson(veillee());
      final text = theme.text;
      final styles = {
        'display': (text.display, 96, 'Fraunces', FontWeight.w600),
        'screenTitle': (text.screenTitle, 64, 'Fraunces', FontWeight.w600),
        'playerTitle': (text.playerTitle, 44, 'Fraunces', FontWeight.w600),
        'dialogTitle': (text.dialogTitle, 36, 'Fraunces', FontWeight.w600),
        'sectionTitle': (text.sectionTitle, 36, 'Fraunces', FontWeight.w600),
        'posterTitle': (text.posterTitle, 24, 'Fraunces', FontWeight.w700),
        'eyebrow': (
          text.eyebrow,
          24,
          'Atkinson Hyperlegible Next',
          FontWeight.w700,
        ),
        'lead': (text.lead, 28, 'Atkinson Hyperlegible Next', FontWeight.w400),
        'body': (text.body, 26, 'Atkinson Hyperlegible Next', FontWeight.w400),
        'bodySmall': (
          text.bodySmall,
          24,
          'Atkinson Hyperlegible Next',
          FontWeight.w400,
        ),
        'label': (
          text.label,
          26,
          'Atkinson Hyperlegible Next',
          FontWeight.w700,
        ),
        'labelSmall': (
          text.labelSmall,
          24,
          'Atkinson Hyperlegible Next',
          FontWeight.w700,
        ),
        'clock': (
          text.clock,
          30,
          'Atkinson Hyperlegible Next',
          FontWeight.w700,
        ),
        'subtitle': (
          text.subtitle,
          40,
          'Atkinson Hyperlegible Next',
          FontWeight.w700,
        ),
      };
      for (final MapEntry(key: name, value: (style, size, font, weight))
          in styles.entries) {
        expect(style.fontSize, size, reason: name);
        expect(style.fontFamily, font, reason: name);
        expect(style.fontWeight, weight, reason: name);
      }
      // Titles and one-line labels at 1.2, body text at 1.35 (ui-spec 4).
      expect(text.screenTitle.height, 1.2);
      expect(text.label.height, 1.2);
      expect(text.body.height, 1.35);
      expect(text.lead.height, 1.35);
      // Fraunces is variable: the weight is also set on its axis.
      expect(text.screenTitle.fontVariations, [
        const FontVariation.weight(600),
      ]);
      expect(text.body.color, theme.color(ColorRole.text));
      expect(text.eyebrow.color, theme.color(ColorRole.accent));
      expect(text.eyebrow.letterSpacing, 3);
      expect(text.posterTitle.color, theme.color(ColorRole.playerText));

      // Material widgets get the same styles: a button label, a text field, a dialog title.
      final material = theme.data.textTheme;
      (double?, String?, FontWeight?) look(TextStyle? style) =>
          (style?.fontSize, style?.fontFamily, style?.fontWeight);
      expect(look(material.labelLarge), look(text.label));
      expect(look(material.bodyLarge), look(text.body));
      expect(look(material.headlineSmall), look(text.dialogTitle));
      for (final style in [
        material.displayLarge,
        material.displayMedium,
        material.displaySmall,
        material.headlineLarge,
        material.headlineMedium,
        material.headlineSmall,
        material.titleLarge,
        material.titleMedium,
        material.titleSmall,
        material.bodyLarge,
        material.bodyMedium,
        material.bodySmall,
        material.labelLarge,
        material.labelMedium,
        material.labelSmall,
      ]) {
        expect(style!.fontSize, greaterThanOrEqualTo(24));
      }
    });

    test('the titles of a theme take its title font and weight', () {
      final theme = ThemeCatalog.shipped['repere'];
      expect(theme.text.screenTitle.fontFamily, 'Atkinson Hyperlegible Next');
      expect(theme.text.screenTitle.fontWeight, FontWeight.w800);
      // Poster titles are 700 in every theme (design-tokens.json).
      expect(theme.text.posterTitle.fontWeight, FontWeight.w700);
    });

    test('reads the order of the home rows, and hides the rows not listed', () {
      final theme = DvlTheme.fromJson(
        veillee((json) => json['home']['rows'] = ['movies', 'resume']),
      );
      expect(theme.homeRows, [HomeRow.movies, HomeRow.resume]);
    });

    final cases = <String, (void Function(Map<String, dynamic>), String)>{
      'a missing role': (
        (json) => (json['color'] as Map).remove('surface2'),
        '"surface2" is missing',
      ),
      'a colour that is not hex': (
        (json) => json['color']['accent'] = 'amber',
        'colour accent "amber"',
      ),
      'an unknown font': (
        (json) => json['font']['text']['family'] = 'Comic Sans MS',
        'unknown font Comic Sans MS',
      ),
      'an unknown row': (
        (json) => json['home']['rows'] = ['resume', 'weather'],
        'unknown home row weather',
      ),
      'a row listed twice': (
        (json) => json['home']['rows'] = ['resume', 'resume'],
        'listed twice',
      ),
      'another format version': ((json) => json['format'] = 2, 'format 2'),
      'a text below 4.5:1': (
        (json) => json['color']['textSecondary'] = '#555555',
        'textSecondary on background has a contrast of',
      ),
      'a translucent text, which the luminance would not see': (
        (json) => json['color']['text'] = '#F4F1EA33',
        'colour text must be opaque',
      ),
      'a missing focus ring': (
        (json) => json.remove('focus'),
        '"focus" is missing',
      ),
      'a focus ring thinner than 2': (
        (json) => json['focus']['width'] = 1,
        'focus: width of 2 at least',
      ),
      'a focus scale that shrinks': (
        (json) => json['focus']['scale'] = 0.9,
        'scale of 1 at least',
      ),
      'a focus scale that takes the ring past the room around a poster': (
        (json) => json['focus']['scale'] = 1.1,
        'focus: the ring reaches 25.3 outside a focused poster',
      ),
      'a focus ring too thick and too far for that room': (
        (json) => json['focus'] = {'width': 10, 'offset': 10, 'scale': 1.05},
        'focus: the ring reaches 27.6 outside a focused poster',
      ),
      'a QR code too faint for a phone': (
        (json) => json['color']['qrModule'] = '#777777',
        'qrModule on qrBackground has a contrast of',
      ),
      'a QR code with light modules on a dark square': (
        (json) => (json['color'] as Map<String, dynamic>).addAll({
          'qrModule': '#FFFFFF',
          'qrBackground': '#000000',
        }),
        'qrModule must be darker than qrBackground',
      ),
      'a scrim too thin for its text over a light poster': (
        (json) => json['color']['scrim'] = '#00000033',
        'playerText on scrim has a contrast of',
      ),
      'a dark player text, unreadable on the black veils': (
        (json) => (json['color'] as Map<String, dynamic>).addAll({
          'playerText': '#000000',
          'scrim': '#FFFFFFE6',
        }),
        'playerText on the poster veil has a contrast of',
      ),
      'a translucent player text': (
        (json) => json['color']['playerText'] = '#FFFFFF80',
        'colour playerText must be opaque',
      ),
      'a title weight out of range': (
        (json) => json['font']['title']['weight'] = 650,
        'weight 650',
      ),
    };
    for (final MapEntry(key: name, value: (change, reason)) in cases.entries) {
      test('refuses $name, and says why', () {
        expect(refusal(veillee(change)), contains(reason));
      });
    }

    test('leaves out a file it refuses, or whose id is not its name, and keeps the others', () {
      final catalog = ThemeCatalog.parse({
        'assets/themes/veillee.json': jsonEncode(veillee()),
        'assets/themes/broken.json': '{"format": 1',
        'assets/themes/other.json': jsonEncode(veillee()), // id veillee
      });
      expect(catalog.themes.keys, ['veillee']);
    });

    test('an unknown theme id gives the default theme', () {
      final catalog = ThemeCatalog.shipped;
      expect(catalog['repere'].id, 'repere');
      expect(catalog['removed-since'], same(catalog.defaultTheme));
      expect(catalog[null], same(catalog.defaultTheme));
    });

    test('there is no catalog without the default theme', () {
      expect(
        () => ThemeCatalog.parse({
          'assets/themes/repere.json':
              themeFiles()['assets/themes/repere.json']!,
        }),
        throwsStateError,
      );
    });
  });
}

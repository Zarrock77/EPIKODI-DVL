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

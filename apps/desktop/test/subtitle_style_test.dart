import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/subtitle_style.dart';
import 'package:salon_desktop/theme.dart' show contrast;

void main() {
  test('the values of the daemon are read as the choices of the screen', () {
    expect(
      SubtitleStyle.fromSettings(
        size: 150,
        color: '#F4F1EA',
        background: '#00000000',
        delayMs: -2500,
      ),
      const SubtitleStyle(
        size: 150,
        color: SubtitleColor.cream,
        background: SubtitleBackground.none,
        delay: Duration(milliseconds: -2500),
      ),
    );
    // The defaults of the daemon are the defaults of the screen.
    expect(
      SubtitleStyle.fromSettings(
        size: 100,
        color: '#FFFFFF',
        background: '#000000C7',
        delayMs: 0,
      ),
      const SubtitleStyle(),
    );
  });

  test('a value the screen does not offer goes to the nearest choice, or the default', () {
    final style = SubtitleStyle.fromSettings(
      size: 60, // the daemon accepts 50 to 200
      color: '#123456',
      background: '#FF0000',
      delayMs: 42_000, // the daemon accepts up to 60 s
    );
    expect(style.size, 75);
    expect(style.color, SubtitleColor.white);
    expect(style.background, SubtitleBackground.translucent);
    expect(style.delay, const Duration(seconds: 5));
    expect(
      SubtitleStyle.fromSettings(
        size: 112,
        color: '#FFFFFF',
        background: '#000000C7',
        delayMs: 1234,
      ),
      const SubtitleStyle(size: 100, delay: Duration(milliseconds: 1200)),
    );
  });

  test('the delays go from -5 s to +5 s by 0.1 s, and are named both ways', () {
    expect(SubtitleStyle.delays.first, const Duration(seconds: -5));
    expect(SubtitleStyle.delays.last, const Duration(seconds: 5));
    expect(SubtitleStyle.delays, hasLength(101));
    expect(delayName(Duration.zero), (written: '0 s', spoken: 'No delay'));
    expect(delayName(const Duration(milliseconds: 300)), (
      written: '+0.3 s',
      spoken: '0.3 seconds later',
    ));
    expect(delayName(const Duration(milliseconds: -1500)), (
      written: '-1.5 s',
      spoken: '1.5 seconds earlier',
    ));
  });

  test('every text colour has a contrast of 4.5:1 on both boxes, even over a white picture', () {
    const white = Color(0xFFFFFFFF);
    for (final background in [
      SubtitleBackground.translucent,
      SubtitleBackground.opaque,
    ]) {
      final box = Color.alphaBlend(background.color, white);
      for (final color in SubtitleColor.values) {
        expect(
          contrast(color.color, box),
          greaterThanOrEqualTo(4.5),
          reason: '${color.label} on ${background.label}',
        );
      }
    }
  });
}

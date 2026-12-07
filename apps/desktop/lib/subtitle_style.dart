import 'package:flutter/material.dart';

/// A colour of the subtitle text (T21). The list was chosen by the product owner on 5 December 2026
/// among the colours of `docs/design/design-tokens.json` (`subtitle.colors`); the daemon keeps its hex
/// code, the screen shows its name.
enum SubtitleColor {
  white('White', '#FFFFFF', Color(0xFFFFFFFF)), // playerText, the default
  yellow('Yellow', '#FFD60A', Color(0xFFFFD60A)), // accent of Repère
  amber('Amber', '#F2B544', Color(0xFFF2B544)), // accent of Veillée
  cream('Cream', '#F4F1EA', Color(0xFFF4F1EA)); // text of Veillée

  const SubtitleColor(this.label, this.hex, this.color);

  final String label;
  final String hex;
  final Color color;
}

/// What is drawn behind the subtitle text (T21): nothing, the translucent box of ui-spec 6.12
/// (`scrim`, black at 78 %), or an opaque black box.
enum SubtitleBackground {
  none('None', '#00000000', Color(0x00000000)),
  translucent('Translucent box', '#000000C7', Color(0xC7000000)),
  opaque('Opaque box', '#000000', Color(0xFF000000));

  const SubtitleBackground(this.label, this.hex, this.color);

  final String label;
  final String hex;
  final Color color;
}

/// How the subtitles of a profile look and when they show (`subtitle_*` settings of the daemon, #386).
@immutable
class SubtitleStyle {
  const SubtitleStyle({
    this.size = 100,
    this.color = SubtitleColor.white,
    this.background = SubtitleBackground.translucent,
    this.delay = Duration.zero,
  });

  /// From the values the daemon keeps. A value outside the choices of the screen (saved by another
  /// client, or by an older version) is brought to the nearest choice; an unknown colour gives the
  /// default one.
  factory SubtitleStyle.fromSettings({
    required int size,
    required String color,
    required String background,
    required int delayMs,
  }) {
    final step = delayStep.inMilliseconds;
    return SubtitleStyle(
      size: sizes.reduce((a, b) => (b - size).abs() < (a - size).abs() ? b : a),
      color: SubtitleColor.values.firstWhere(
        (c) => c.hex == color,
        orElse: () => SubtitleColor.white,
      ),
      background: SubtitleBackground.values.firstWhere(
        (b) => b.hex == background,
        orElse: () => SubtitleBackground.translucent,
      ),
      delay: Duration(
        milliseconds: ((delayMs / step).round() * step).clamp(
          -maxDelay.inMilliseconds,
          maxDelay.inMilliseconds,
        ),
      ),
    );
  }

  /// Percent of the Subtitle text style (ui-spec 4, 40 px).
  final int size;
  final SubtitleColor color;
  final SubtitleBackground background;

  /// Positive: the subtitles show later than the file says.
  final Duration delay;

  /// The sizes offered, in percent.
  static const sizes = [75, 100, 125, 150, 175, 200];
  static const delayStep = Duration(milliseconds: 100);
  static const maxDelay = Duration(seconds: 5);

  /// The delays offered, from -5 s to +5 s by 0.1 s.
  static final delays = [
    for (
      var ms = -maxDelay.inMilliseconds;
      ms <= maxDelay.inMilliseconds;
      ms += delayStep.inMilliseconds
    )
      Duration(milliseconds: ms),
  ];

  SubtitleStyle copyWith({
    int? size,
    SubtitleColor? color,
    SubtitleBackground? background,
    Duration? delay,
  }) => SubtitleStyle(
    size: size ?? this.size,
    color: color ?? this.color,
    background: background ?? this.background,
    delay: delay ?? this.delay,
  );

  @override
  bool operator ==(Object other) =>
      other is SubtitleStyle &&
      other.size == size &&
      other.color == color &&
      other.background == background &&
      other.delay == delay;

  @override
  int get hashCode => Object.hash(size, color, background, delay);
}

/// « 125 % ».
String sizeName(int size) => '$size %';

/// A delay as the screen writes it (« +0.3 s », « 0 s », « -1.5 s ») and as it is spoken (« 0.3
/// seconds later », « No delay », « 1.5 seconds earlier »).
({String written, String spoken}) delayName(Duration delay) {
  final ms = delay.inMilliseconds;
  if (ms == 0) return (written: '0 s', spoken: 'No delay');
  final seconds = (ms.abs() / 1000).toStringAsFixed(1);
  return ms > 0
      ? (written: '+$seconds s', spoken: '$seconds seconds later')
      : (written: '-$seconds s', spoken: '$seconds seconds earlier');
}

/// The subtitle style of the active profile, for the whole app: the app shell loads it, the settings
/// change it, the player draws with it.
class SubtitleStyleSelection extends ValueNotifier<SubtitleStyle> {
  SubtitleStyleSelection() : super(const SubtitleStyle());

  /// How many times [select] ran: an answer read before a later choice must not undo it.
  int get selections => _selections;
  var _selections = 0;

  void select(SubtitleStyle style) {
    _selections++;
    value = style;
  }
}

/// Measures of the subtitle box (ui-spec 6.12), in pixels of the design canvas, at 100 %.
abstract final class SubtitleMeasures {
  static const width = 800.0;
  static const radius = 8.0;
  static const padding = EdgeInsets.symmetric(horizontal: 24, vertical: 14);
  static const fontSize = 40.0;
  static const lineHeight = 1.35; // body text (ui-spec 4)
}

/// [text] drawn as the subtitles of [style] (ui-spec 6.12): bold, centred, at [SubtitleStyle.size]
/// percent of 40 px, on its background. The box at most 800 wide at 100 %, wider in proportion, so a
/// bigger text keeps about as many words per line. With no background, a black outline keeps the
/// text readable on a light picture.
class SubtitleBox extends StatelessWidget {
  const SubtitleBox({super.key, required this.text, required this.style});

  final String text;
  final SubtitleStyle style;

  @override
  Widget build(BuildContext context) {
    final scale = style.size / 100;
    final outline = SubtitleBackground.opaque.color;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: SubtitleMeasures.width * scale),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: style.background.color,
          borderRadius: BorderRadius.circular(SubtitleMeasures.radius),
        ),
        child: Padding(
          padding: SubtitleMeasures.padding,
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: style.color.color,
              fontSize: SubtitleMeasures.fontSize * scale,
              fontWeight: FontWeight.w700,
              height: SubtitleMeasures.lineHeight,
              shadows: style.background == SubtitleBackground.none
                  ? [
                      for (final (x, y) in const [
                        (-2.0, -2.0),
                        (2.0, -2.0),
                        (-2.0, 2.0),
                        (2.0, 2.0),
                      ])
                        Shadow(color: outline, offset: Offset(x, y)),
                    ]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

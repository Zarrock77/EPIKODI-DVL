import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'daemon_client.dart';

/// Measures of the watch marks, in pixels of the 1920 × 1080 design canvas (`docs/design/ui-spec.md`,
/// 6.6 and 6.9).
// shortcut: not scaled to the screen height and not read from the theme yet, like the app shell (#174).
abstract final class WatchMeasures {
  static const badgeInset = 10.0; // from the top and left edges of a poster
  static const badgeHeight = 37.0;
  static const badgeRadius = 20.0;
  static const badgePaddingLeft = 10.0;
  static const badgePaddingRight = 14.0;
  static const badgeIconSize = 22.0;
  static const badgeIconGap = 6.0;
  static const scrimOpacity = 0.78; // black
  static const barHeight = 10.0;
  static const barWidth = 560.0; // the bar of the home hero
  static const barTextGap = 24.0;
}

/// The state a mark shows, or null for an item never played.
// shortcut: the badge says « Started » where ui-spec 6.6 has « En cours »: in English, « In progress »
// does not fit a poster at the size of the spec. The spoken label says « in progress ».
enum WatchState {
  inProgress('Started', Icons.play_circle_outline),
  watched('Watched', Icons.check);

  const WatchState(this.label, this.icon);

  /// Written on the badge.
  final String label;
  final IconData icon;

  static WatchState? of(WatchProgress progress) => progress.inProgress
      ? inProgress
      : progress.watched
      ? watched
      : null;
}

/// The state as the spoken label of a poster or a row says it (ui-spec 6.6): « in progress, 9 minutes
/// left », « watched », or null for an item never played.
String? spokenState(WatchProgress progress) =>
    switch (WatchState.of(progress)) {
      WatchState.inProgress => [
        'in progress',
        if (progress.timeLeft case final left?) spokenTimeLeft(left),
      ].join(', '),
      WatchState.watched => 'watched',
      null => null,
    };

/// « 9 minutes left », « 1 hour 32 minutes left », « less than a minute left ».
String spokenTimeLeft(Duration left) => '${spokenDuration(left)} left';

/// The spoken name of a « Resume » button: « Resume at 12 minutes ».
String spokenResume(Duration at) => 'Resume at ${spokenDuration(at)}';

/// « 9 minutes », « 1 hour 32 minutes », « less than a minute »: rounded up to the minute.
String spokenDuration(Duration duration) {
  final minutes = (duration.inSeconds / 60).ceil();
  if (minutes < 1) return 'less than a minute';
  String count(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';
  final (hours, rest) = (minutes ~/ 60, minutes % 60);
  return [
    if (hours > 0) count(hours, 'hour'),
    if (rest > 0) count(rest, 'minute'),
  ].join(' ');
}

/// A duration as it is written (ui-spec 12): « 15 min », « 1 h 32 », « 2 h ». Under a minute: « 1 min ».
String shortDuration(Duration duration) {
  final minutes = math.max(1, (duration.inSeconds / 60).ceil());
  final (hours, rest) = (minutes ~/ 60, minutes % 60);
  if (hours == 0) return '$rest min';
  return rest == 0 ? '$hours h' : '$hours h ${rest.toString().padLeft(2, '0')}';
}

/// The badge of a started or watched item (ui-spec 6.6): an icon and a word on a dark backing, so it
/// reads on any poster and never by its colour alone. Not read out: the spoken label of the poster or
/// the row says the state.
class WatchBadge extends StatelessWidget {
  const WatchBadge(this.state, {super.key});

  final WatchState state;

  /// The backing: black at 78 %, whatever the poster under it.
  static const scrim = Color.fromRGBO(0, 0, 0, WatchMeasures.scrimOpacity);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: WatchMeasures.badgeHeight),
        padding: const EdgeInsets.only(
          left: WatchMeasures.badgePaddingLeft,
          right: WatchMeasures.badgePaddingRight,
        ),
        decoration: BoxDecoration(
          color: scrim,
          borderRadius: BorderRadius.circular(WatchMeasures.badgeRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              state.icon,
              size: WatchMeasures.badgeIconSize,
              color: Colors.white,
            ),
            const SizedBox(width: WatchMeasures.badgeIconGap),
            Flexible(
              child: Text(
                state.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How far a started item is (ui-spec 6.9): a bar, then the time left in text, so the bar is never
/// the only sign. Not read out: the spoken label of the page or the row says it.
class WatchBar extends StatelessWidget {
  const WatchBar(
    this.progress, {
    super.key,
    this.width = WatchMeasures.barWidth,
  });

  final WatchProgress progress;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final part = progress.part;
    final left = progress.timeLeft;
    return ExcludeSemantics(
      child: Wrap(
        spacing: WatchMeasures.barTextGap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (part != null)
            SizedBox(
              width: width,
              height: WatchMeasures.barHeight,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  WatchMeasures.barHeight / 2,
                ),
                child: ColoredBox(
                  color: colors.surfaceContainerHighest,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: part,
                    child: ColoredBox(color: colors.primary),
                  ),
                ),
              ),
            ),
          if (left != null)
            Text(
              '${shortDuration(left)} left',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

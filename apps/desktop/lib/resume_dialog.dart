import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'speech.dart';
import 'watch_marks.dart';

/// Measures of the resume dialog (`docs/design/ui-spec.md`, 6.11), in pixels of the design canvas.
// shortcut: not scaled to the screen yet, like the profile menu; comes with the default theme (#174).
// The buttons keep their standard height 68, not the 64 of a dialog, as in the profile menu.
abstract final class _Measures {
  static const width = 980.0;
  static const padding = 48.0;
  static const radius = 18.0;
  static const edge = 2.0;
  static const lineGap = 12.0; // between the title and its line
  static const buttonGap =
      20.0; // as between the buttons of the home hero (6.10)
}

/// The keys Flutter maps to activate the focused element.
final _activateKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.gameButtonA,
};

/// Where to start [title]: from the resume point of [progress], or from the beginning.
///
/// With a resume point it asks with [ResumeDialog]. Without one (never played, or watched to its
/// end: the daemon then clears the point) it is the beginning, without a question. Null: the dialog
/// was closed, and nothing plays.
Future<Duration?> chooseStart(
  BuildContext context, {
  required String title,
  required WatchProgress progress,
  Speak? speak,
}) async {
  final resumeAt = progress.resumeAt;
  if (resumeAt == null) return Duration.zero;
  return showDialog<Duration>(
    context: context,
    // The `background` role at 70 % (ui-spec 6.11).
    barrierColor: Theme.of(context).scaffoldBackgroundColor
        .withValues(alpha: 0.7),
    builder: (_) => ResumeDialog(
      title: title,
      resumeAt: resumeAt,
      timeLeft: progress.timeLeft,
      speak: speak,
    ),
  );
}

/// Asks whether to resume an item or start it over, when it is started from a poster or a row
/// rather than from its detail page: its title, where it stopped, then « Cancel », « Start over » and
/// « Resume ». The focus starts on « Resume », named with its position (« Resume at 12 minutes »).
/// The repeats of a held activation key are dropped: the press that opened the dialog does not also
/// choose in it, only a new press does. Closes with the start chosen; Back or « Cancel » closes it with null, and the focus goes back to
/// the element that opened it.
class ResumeDialog extends StatefulWidget {
  const ResumeDialog({
    super.key,
    required this.title,
    required this.resumeAt,
    this.timeLeft,
    this.speak,
  });

  final String title;
  final Duration resumeAt;

  /// What is left after [resumeAt]; null when the player reported no duration.
  final Duration? timeLeft;

  /// Built-in speech synthesis: reads the button that gets the focus. Null: silent.
  final Speak? speak;

  @override
  State<ResumeDialog> createState() => _ResumeDialogState();
}

class _ResumeDialogState extends State<ResumeDialog> {
  /// The title is read with the first button focused, as the dialog is announced on arrival.
  var _announced = false;

  void _focused(String label) {
    widget.speak?.call(_announced ? label : '${widget.title}. $label');
    _announced = true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (at, left) = (widget.resumeAt, widget.timeLeft);
    final resume = spokenResume(at);
    void close([Duration? start]) => Navigator.of(context).pop(start);
    return Dialog(
      backgroundColor: colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_Measures.radius),
        side: BorderSide(color: colors.outline, width: _Measures.edge),
      ),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) =>
            event is KeyRepeatEvent && _activateKeys.contains(event.logicalKey)
            ? KeyEventResult.handled
            : KeyEventResult.ignored,
        child: Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          child: SizedBox(
            width: _Measures.width,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(_Measures.padding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The title names the dialog, read once and first (ui-spec 6.11).
                  Semantics(
                    header: true,
                    headingLevel: 1,
                    namesRoute: true,
                    child: Text(
                      widget.title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(height: _Measures.lineGap),
                  // Written short, read in words.
                  Semantics(
                    label: [
                      'Stopped at ${spokenDuration(at)}',
                      if (left != null) spokenTimeLeft(left),
                    ].join(', '),
                    child: ExcludeSemantics(
                      child: Text(
                        [
                          'Stopped at ${shortDuration(at)}',
                          if (left != null) '${shortDuration(left)} left',
                        ].join(' · '),
                        // shortcut: Body small of ui-spec 6.11 is 24 px; Flutter's bodySmall is 12 until the
                        // type scale comes with the default theme (#174), so bodyLarge stands for it, as
                        // on the detail page and the episode rows.
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: _Measures.padding),
                  // Cancel at the left, the main action at the right (ui-spec 6.11).
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: _Measures.buttonGap,
                    runSpacing: _Measures.buttonGap,
                    children: [
                      DvlButton(
                        label: 'Cancel',
                        onPressed: close,
                        onFocused: () => _focused('Cancel'),
                      ),
                      DvlButton(
                        label: 'Start over',
                        icon: Icons.replay,
                        onPressed: () => close(Duration.zero),
                        onFocused: () => _focused('Start over'),
                      ),
                      DvlButton(
                        label: 'Resume',
                        semanticsLabel: resume,
                        icon: Icons.play_arrow,
                        primary: true,
                        autofocus: true,
                        onPressed: () => close(at),
                        onFocused: () => _focused(resume),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'focus_style.dart';
import 'theme.dart';

/// Measures of the shared parts of a screen, in pixels of the 1920 × 1080 design canvas
/// (`docs/design/ui-spec.md`, 3.2 and 6.2), scaled to the screen by `TvCanvas`.
abstract final class ScreenMeasures {
  /// From the bottom of the header (y 104) to the top of the screen title (y 150).
  static const titleGap = 46.0;
  static const buttonHeight = 68.0;

  /// A button in a dialog, an alert or a card (ui-spec 6.2), with Label small 24.
  static const compactButtonHeight = 64.0;
  static const buttonPadding = 24.0;
  static const buttonMinWidth = 200.0;
  static const buttonIconSize = 28.0;
  static const buttonIconGap = 12.0;
  static const alertIconSize = 28.0;
  static const alertEdge = 3.0;
  static const alertRadius = 18.0;
  static const alertPadding = 28.0;
  static const alertGap = 24.0;
  static const chipHeight = 52.0;
  static const chipPadding = 18.0;
  static const chipEdge = 2.0;
  static const chipIconSize = 24.0;
  static const chipIconGap = 8.0;
  static const chipGap = 14.0;
}

/// The title of a screen, under the header: a heading of level 1 for the screen reader.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: ScreenMeasures.titleGap),
      child: Semantics(
        header: true,
        headingLevel: 1,
        child: Text(text, style: DvlTheme.of(context).text.screenTitle),
      ),
    );
  }
}

/// Opens a dialog over the screen, at once with « Reduce animations »: [showDialog] does not read
/// [MediaQuery.disableAnimationsOf], so every dialog of the app opens with this one.
Future<T?> showDvlDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  animationStyle: DvlMotion.styleOf(context),
  builder: builder,
);

/// Something is on its way: an indicator that turns, named [label] for the screen reader. With
/// « Reduce animations », [label] written, and nothing turns.
class LoadingSign extends StatelessWidget {
  const LoadingSign(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? Text(label)
      : Semantics(label: label, child: const CircularProgressIndicator());
}

/// A section title of a panel or a dialog (ui-spec 4, Eyebrow): bold, upper case, letter spacing 3, accent.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      headingLevel: 2,
      label: text,
      excludeSemantics: true,
      child: Text(text.toUpperCase(), style: DvlTheme.of(context).text.eyebrow),
    );
  }
}

/// A button (ui-spec 6.2): [primary] for the one main action of a screen region, secondary for the
/// others. A pill with a bold label; the focus is the ring around it, the button itself does not
/// change.
class DvlButton extends StatefulWidget {
  const DvlButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.autofocus = false,
    this.semanticsLabel,
    this.compact = false,
    this.node,
  });

  final String label;
  final VoidCallback onPressed;

  /// 64 high with Label small 24, as in a dialog, an alert or a card (ui-spec 6.2).
  final bool compact;

  /// Decorative: the label names the button.
  final IconData? icon;
  final bool primary;
  final bool autofocus;

  /// The spoken name when it says more than [label] (« Resume at 12 minutes »). Null: [label].
  final String? semanticsLabel;

  /// Its focus, for a screen that moves it here. Null: its own.
  final FocusNode? node;

  @override
  State<DvlButton> createState() => _DvlButtonState();
}

class _DvlButtonState extends State<DvlButton> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final ink = widget.primary
        ? color(ColorRole.onAccent)
        : color(ColorRole.text);
    final height = widget.compact
        ? ScreenMeasures.compactButtonHeight
        : ScreenMeasures.buttonHeight;
    final radius = height / 2;
    final text = DvlTheme.of(context).text;
    return FocusableActionDetector(
      focusNode: widget.node,
      autofocus: widget.autofocus,
      mouseCursor: SystemMouseCursors.click,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed();
            return null;
          },
        ),
      },
      onFocusChange: (focused) => setState(() => _focused = focused),
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        button: true,
        enabled: true,
        label: widget.semanticsLabel ?? widget.label,
        onTap: widget.onPressed,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: widget.onPressed,
          child: FocusRing(
            focused: _focused,
            radius: radius,
            child: Container(
              height: height,
              constraints: const BoxConstraints(
                minWidth: ScreenMeasures.buttonMinWidth,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: ScreenMeasures.buttonPadding,
              ),
              decoration: BoxDecoration(
                color: widget.primary
                    ? color(ColorRole.accent)
                    : color(ColorRole.surface2),
                borderRadius: BorderRadius.circular(radius),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.icon case final icon?) ...[
                    Icon(icon, size: ScreenMeasures.buttonIconSize, color: ink),
                    const SizedBox(width: ScreenMeasures.buttonIconGap),
                  ],
                  // A label longer than the room it has (a button of an extension card) ends with an
                  // ellipsis; the spoken name is whole.
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (widget.compact ? text.labelSmall : text.label)
                          .copyWith(color: ink),
                    ),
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

/// Something could not be done (ui-spec 6.13, E03): a box with an error edge, an icon and a title (never
/// the colour alone), a [message] that says what happened and what to do, and its [actions]. The
/// title and the message are announced at once; the first action should take the focus. Without
/// [actions], what fixes it is elsewhere on the screen and takes the focus (E06, a wrong code).
class ErrorAlert extends StatelessWidget {
  const ErrorAlert({
    super.key,
    required this.title,
    required this.message,
    this.actions = const [],
  });

  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    return Container(
      padding: const EdgeInsets.all(ScreenMeasures.alertPadding),
      decoration: BoxDecoration(
        color: color(ColorRole.surface),
        borderRadius: BorderRadius.circular(ScreenMeasures.alertRadius),
        border: Border.all(
          color: color(ColorRole.error),
          width: ScreenMeasures.alertEdge,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            container: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: ScreenMeasures.alertIconSize,
                      color: color(ColorRole.error),
                    ),
                    const SizedBox(width: ScreenMeasures.buttonIconGap),
                    Text(
                      title,
                      style: text.label.copyWith(color: color(ColorRole.error)),
                    ),
                  ],
                ),
                const SizedBox(height: ScreenMeasures.alertGap),
                Text(message, style: text.bodySmall),
              ],
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: ScreenMeasures.alertGap),
            Wrap(
              spacing: ScreenMeasures.alertGap,
              runSpacing: ScreenMeasures.alertGap,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}

/// A chip of a group where one is chosen (ui-spec 6.7), such as the seasons of a series. The chosen
/// one has a fill, a check icon and a bold label, so it is not shown by colour alone; Enter chooses.
class DvlChip extends StatefulWidget {
  const DvlChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.focusNode,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  /// Lets the screen focus the chosen chip itself.
  final FocusNode? focusNode;

  @override
  State<DvlChip> createState() => _DvlChipState();
}

class _DvlChipState extends State<DvlChip> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    final selected = widget.selected;
    const radius = ScreenMeasures.chipHeight / 2;
    return FocusableActionDetector(
      focusNode: widget.focusNode,
      mouseCursor: SystemMouseCursors.click,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onSelected();
            return null;
          },
        ),
      },
      onFocusChange: (focused) => setState(() => _focused = focused),
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        button: true,
        selected: selected,
        label: widget.label,
        onTap: widget.onSelected,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: widget.onSelected,
          child: FocusRing(
            focused: _focused,
            radius: radius,
            child: Container(
              height: ScreenMeasures.chipHeight,
              padding: const EdgeInsets.symmetric(
                horizontal: ScreenMeasures.chipPadding,
              ),
              decoration: BoxDecoration(
                color: selected ? color(ColorRole.surface2) : null,
                border: selected
                    ? null
                    : Border.all(
                        color: color(ColorRole.border),
                        width: ScreenMeasures.chipEdge,
                      ),
                borderRadius: BorderRadius.circular(radius),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(
                      Icons.check,
                      size: ScreenMeasures.chipIconSize,
                      color: color(ColorRole.accent),
                    ),
                    const SizedBox(width: ScreenMeasures.chipIconGap),
                  ],
                  // Bold when chosen: the state is not shown by the fill alone.
                  Text(
                    widget.label,
                    style: selected ? text.labelSmall : text.bodySmall,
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

/// Moves a value picker one choice back or on (ui-spec 6.8: Left and Right).
class AdjustIntent extends Intent {
  const AdjustIntent({required this.forward});

  final bool forward;
}

/// The keys of a value picker: Left and Right change the value instead of moving the focus. At either
/// end they do nothing, so the focus does not jump away by surprise.
const adjustShortcuts = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.arrowLeft): AdjustIntent(forward: false),
  SingleActivator(LogicalKeyboardKey.arrowRight): AdjustIntent(forward: true),
};

/// The choices of a value picker and the one shown. They do not wrap around. Read it through its
/// members only ([written], [step]...): it is passed around as a `PickerChoices<Object?>`.
@immutable
class PickerChoices<T> {
  const PickerChoices({
    required this.options,
    required this.value,
    required this.describe,
    this.speak,
    required this.onChanged,
  });

  final List<T> options;
  final T value;

  /// The words written for a choice (« 125 % », « +0.3 s »).
  final String Function(T) describe;

  /// The words spoken for a choice (« 0.3 seconds later »); null: the written ones.
  final String Function(T)? speak;
  final ValueChanged<T> onChanged;

  T? get _previous {
    final index = options.indexOf(value);
    return index > 0 ? options[index - 1] : null;
  }

  T? get _next {
    final index = options.indexOf(value);
    return index >= 0 && index < options.length - 1 ? options[index + 1] : null;
  }

  bool get hasPrevious => _previous != null;
  bool get hasNext => _next != null;

  /// The value shown, written.
  String get written => describe(value);

  /// The value shown, spoken.
  String get spoken => _spoken(value);

  String _spoken(T choice) => (speak ?? describe)(choice);

  /// Moves one choice on ([forward]) or back; nothing at the ends.
  void step({required bool forward}) {
    if ((forward ? _next : _previous) case final choice?) onChanged(choice);
  }

  /// The actions of the focusable row that holds the picker, with [adjustShortcuts].
  Map<Type, Action<Intent>> get actions => {
    AdjustIntent: CallbackAction<AdjustIntent>(
      onInvoke: (intent) {
        step(forward: intent.forward);
        return null;
      },
    ),
  };

  /// The row as a screen reader knows it: an adjustable control named [label] (with its [hint]), its
  /// value and the values Left and Right would give.
  Widget semantics({
    required String label,
    String? hint,
    required Widget child,
  }) {
    final before = _previous;
    final after = _next;
    return Semantics(
      slider: true,
      label: label,
      hint: hint,
      value: spoken,
      increasedValue: after == null ? null : _spoken(after),
      decreasedValue: before == null ? null : _spoken(before),
      onIncrease: after == null ? null : () => onChanged(after),
      onDecrease: before == null ? null : () => onChanged(before),
      excludeSemantics: true,
      child: child,
    );
  }
}

/// The value of a value picker (ui-spec 6.8): « ‹ 125 % › », chevrons 24 `text`, the value in Label 26
/// `accent`, gap 16. A click on a chevron changes the value; the chevron of an end is left out (its room
/// kept), so the end is not shown by colour alone.
class ValuePicker extends StatelessWidget {
  const ValuePicker({super.key, required this.choices});

  final PickerChoices<Object?> choices;

  static const chevronSize = 24.0;
  static const gap = 16.0;

  @override
  Widget build(BuildContext context) {
    final theme = DvlTheme.of(context);
    Widget chevron(IconData icon, {required bool forward}) => SizedBox.square(
      dimension: chevronSize,
      child: (forward ? choices.hasNext : choices.hasPrevious)
          ? GestureDetector(
              onTap: () => choices.step(forward: forward),
              child: Icon(
                icon,
                size: chevronSize,
                color: theme.color(ColorRole.text),
              ),
            )
          : null,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chevron(Icons.chevron_left, forward: false),
        const SizedBox(width: gap),
        // Wraps when its row gives it a width (a long voice name), as ui-spec 2 asks at 150 % text.
        Flexible(
          child: Text(
            choices.written,
            textAlign: TextAlign.center,
            style: theme.text.label.copyWith(
              color: theme.color(ColorRole.accent),
            ),
          ),
        ),
        const SizedBox(width: gap),
        chevron(Icons.chevron_right, forward: true),
      ],
    );
  }
}

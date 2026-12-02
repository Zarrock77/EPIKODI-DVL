import 'package:flutter/material.dart';

import 'focus_style.dart';

/// Measures of the shared parts of a screen, in pixels of the 1920 × 1080 design canvas
/// (`docs/design/ui-spec.md`, 3.2 and 6.2).
// shortcut: not scaled to the screen height (ui-spec 3.1) and not read from the theme yet, like the
// app shell; both come with the default theme (#174).
abstract final class ScreenMeasures {
  /// From the bottom of the header (y 104) to the top of the screen title (y 150).
  static const titleGap = 46.0;
  static const buttonHeight = 68.0;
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
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: ScreenMeasures.titleGap),
      child: Semantics(
        header: true,
        headingLevel: 1,
        child: Text(
          text,
          style: theme.textTheme.displayLarge?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// A section title of a panel or a dialog (ui-spec 4, Eyebrow): bold, upper case, letter spacing 3, accent.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      headingLevel: 2,
      label: text,
      excludeSemantics: true,
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
          letterSpacing: 3,
        ),
      ),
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
    this.onFocused,
  });

  final String label;
  final VoidCallback onPressed;

  /// Decorative: the label names the button.
  final IconData? icon;
  final bool primary;
  final bool autofocus;

  /// The spoken name when it says more than [label] (« Resume at 12 minutes »). Null: [label].
  final String? semanticsLabel;

  /// Called when the button gets the focus.
  final VoidCallback? onFocused;

  @override
  State<DvlButton> createState() => _DvlButtonState();
}

class _DvlButtonState extends State<DvlButton> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = widget.primary ? colors.onPrimary : colors.onSurface;
    const radius = ScreenMeasures.buttonHeight / 2;
    return FocusableActionDetector(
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
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocused?.call();
      },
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
              height: ScreenMeasures.buttonHeight,
              constraints: const BoxConstraints(
                minWidth: ScreenMeasures.buttonMinWidth,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: ScreenMeasures.buttonPadding,
              ),
              decoration: BoxDecoration(
                color: widget.primary
                    ? colors.primary
                    : colors.surfaceContainerHighest,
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
                  Text(
                    widget.label,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w700,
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
/// title and the message are announced at once; the first action should take the focus.
class ErrorAlert extends StatelessWidget {
  const ErrorAlert({
    super.key,
    required this.title,
    required this.message,
    required this.actions,
  });

  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(ScreenMeasures.alertPadding),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(ScreenMeasures.alertRadius),
        border: Border.all(
          color: colors.error,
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
                      color: colors.error,
                    ),
                    const SizedBox(width: ScreenMeasures.buttonIconGap),
                    Text(
                      title,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colors.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: ScreenMeasures.alertGap),
                Text(
                  message,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: ScreenMeasures.alertGap),
          Wrap(
            spacing: ScreenMeasures.alertGap,
            runSpacing: ScreenMeasures.alertGap,
            children: actions,
          ),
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
    this.onFocused,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  /// Lets the screen focus the chosen chip itself.
  final FocusNode? focusNode;

  /// Called when the chip gets the focus.
  final VoidCallback? onFocused;

  @override
  State<DvlChip> createState() => _DvlChipState();
}

class _DvlChipState extends State<DvlChip> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocused?.call();
      },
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
                color: selected ? colors.surfaceContainerHighest : null,
                border: selected
                    ? null
                    : Border.all(
                        color: colors.outline,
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
                      color: colors.primary,
                    ),
                    const SizedBox(width: ScreenMeasures.chipIconGap),
                  ],
                  Text(
                    widget.label,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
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

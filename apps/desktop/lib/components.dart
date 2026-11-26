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
  });

  final String label;
  final VoidCallback onPressed;

  /// Decorative: the label names the button.
  final IconData? icon;
  final bool primary;
  final bool autofocus;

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
      onFocusChange: (focused) => setState(() => _focused = focused),
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        button: true,
        enabled: true,
        label: widget.label,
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

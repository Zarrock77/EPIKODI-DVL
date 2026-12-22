import 'package:flutter/material.dart';

import 'theme.dart';

/// The focus of a Material button: a stroke of the ring's [width] in [color] on its edge, so the focus
/// never relies on a colour change of the button. The theme gives it to every Material button
/// (`DvlTheme.data`); the player gives its own colour.
ButtonStyle buttonFocus(Color color, double width) => ButtonStyle(
  side: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: color, width: width)
        : null,
  ),
);

/// The focus ring of the interface (`docs/design/ui-spec.md`, 6.1): a stroke drawn outside the element,
/// so the element itself does not change and the focus never relies on its colour. Its width and gap
/// are those of the theme ([DvlFocus]); the ring is not clipped as long as the parent leaves
/// [DvlFocus.extent] free around the element.
class FocusRing extends StatelessWidget {
  const FocusRing({
    super.key,
    required this.focused,
    required this.radius,
    required this.child,
  });

  final bool focused;

  /// The corner radius of the element; the ring follows it at [DvlFocus.extent].
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = DvlTheme.of(context);
    final extent = theme.focus.extent;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        if (focused)
          Positioned(
            left: -extent,
            top: -extent,
            right: -extent,
            bottom: -extent,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: theme.color(ColorRole.focus),
                    width: theme.focus.width,
                  ),
                  borderRadius: BorderRadius.circular(radius + extent),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A card that Enter (or a click) activates. The focus shows from a sofa 3 m away, without relying on
/// color: an outline of the ring's width in the `focus` colour AND a bigger card (the focus scale of
/// the theme). The growth is instant with « Reduce animations ».
class FocusableCard extends StatefulWidget {
  const FocusableCard({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
    this.selected = false,
    this.autofocus = false,
    this.focusNode,
  });

  /// The spoken name: the card's content is not read out on its own.
  final String label;
  final VoidCallback onPressed;
  final Widget child;

  /// Announced as selected, for a card whose content is shown elsewhere (the details of the library).
  final bool selected;
  final bool autofocus;

  /// To move the focus to this card from the outside (after a list is reloaded).
  final FocusNode? focusNode;

  @override
  State<FocusableCard> createState() => _FocusableCardState();
}

class _FocusableCardState extends State<FocusableCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = DvlTheme.of(context);
    // excludeSemantics drops the InkWell's own focus node, so the focused state is set here: a screen
    // reader follows the node flagged as focused.
    return Semantics(
      label: widget.label,
      button: true,
      selected: widget.selected,
      focusable: true,
      focused: _focused,
      excludeSemantics: true,
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _focused ? theme.focus.scale : 1,
        duration: DvlMotion.of(context, theme.motion.focusScale),
        curve: theme.motion.curve,
        child: InkWell(
          autofocus: widget.autofocus,
          focusNode: widget.focusNode,
          onTap: widget.onPressed,
          // How long its tint takes when it gets the focus. Null: the default of Material.
          hoverDuration: DvlMotion.styleOf(context)?.duration,
          borderRadius: BorderRadius.circular(12),
          onFocusChange: (focused) {
            setState(() => _focused = focused);
            if (focused) Scrollable.ensureVisible(context, alignment: 0.5);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                width: _focused ? theme.focus.width : 1,
                color: theme.color(
                  _focused ? ColorRole.focus : ColorRole.border,
                ),
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

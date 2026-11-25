import 'package:flutter/material.dart';

/// A thick white side on the focused button, so the focus never relies on color alone.
final focusRing = ButtonStyle(
  side: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? const BorderSide(color: Colors.white, width: 4)
        : null,
  ),
);

/// A card that Enter (or a click) activates. The focus shows from a sofa 3 m away, without relying on
/// color: a thick white outline AND a bigger card. The growth is instant when the system turns
/// animations off.
class FocusableCard extends StatefulWidget {
  const FocusableCard({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
    this.selected = false,
    this.autofocus = false,
    this.focusNode,
    this.onFocused,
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
  final VoidCallback? onFocused;

  static const focusedScale = 1.05;

  @override
  State<FocusableCard> createState() => _FocusableCardState();
}

class _FocusableCardState extends State<FocusableCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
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
        scale: _focused ? FocusableCard.focusedScale : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        child: InkWell(
          autofocus: widget.autofocus,
          focusNode: widget.focusNode,
          onTap: widget.onPressed,
          borderRadius: BorderRadius.circular(12),
          onFocusChange: (focused) {
            setState(() => _focused = focused);
            if (focused) {
              widget.onFocused?.call();
              Scrollable.ensureVisible(context, alignment: 0.5);
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                width: _focused ? 4 : 1,
                color: _focused ? Colors.white : Colors.white24,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

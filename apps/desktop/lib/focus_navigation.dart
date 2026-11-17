import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Goes back to the previous screen: closes the dialog or the page on top. Nothing on the first one.
class BackIntent extends Intent {
  const BackIntent({this.whileTyping = true});

  /// False for Backspace: in a text field it deletes a character instead.
  final bool whileTyping;
}

class _BackAction extends ContextAction<BackIntent> {
  @override
  bool isEnabled(BackIntent intent, [BuildContext? context]) =>
      intent.whileTyping ||
      context?.findAncestorWidgetOfExactType<EditableText>() == null;

  @override
  Object? invoke(BackIntent intent, [BuildContext? context]) {
    // The context is the focused widget's: its navigator holds the dialog or the page to close.
    if (context != null) Navigator.maybeOf(context)?.maybePop();
    return null;
  }
}

/// The keys of a 10-foot UI, shared by every screen: the arrows move the focus, Enter (or OK)
/// activates, Escape, Backspace or the Back key of a PC remote (Browser Back) goes back. Flutter
/// already maps the arrows and Enter; this adds Back and removes the two places where the arrows
/// would keep the focus:
/// - a text field keeps Left and Right for the cursor, but Up and Down leave it;
/// - the directional navigation mode makes a slider keep only Left and Right too (it takes the four
///   arrows otherwise), and lets a disabled control get the focus, so it can still be read out.
class FocusNavigation extends StatelessWidget {
  const FocusNavigation({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(navigationMode: NavigationMode.directional),
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape): BackIntent(),
          SingleActivator(LogicalKeyboardKey.browserBack): BackIntent(),
          SingleActivator(LogicalKeyboardKey.backspace): BackIntent(
            whileTyping: false,
          ),
          SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
            TraversalDirection.up,
            ignoreTextFields: false,
          ),
          SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
            TraversalDirection.down,
            ignoreTextFields: false,
          ),
        },
        child: Actions(actions: {BackIntent: _BackAction()}, child: child),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The keys that go back ([BackIntent]): Escape, the Back key of a PC remote (Browser Back), and
/// Backspace outside a text field.
final backKeys = {
  LogicalKeyboardKey.escape,
  LogicalKeyboardKey.browserBack,
  LogicalKeyboardKey.backspace,
};

/// The keys Flutter maps to activate the focused element.
final _activateKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.gameButtonA,
};

/// Whether the focus is in a text field.
bool _typing(BuildContext? focused) =>
    focused?.findAncestorWidgetOfExactType<EditableText>() != null;

/// Goes back to the previous screen: closes the dialog or the page on top. Nothing on the first one.
class BackIntent extends Intent {
  const BackIntent({this.whileTyping = true});

  /// False for Backspace: in a text field it deletes a character instead.
  final bool whileTyping;
}

/// What Back does. By default it closes the dialog or the page on top; a screen that goes back inside
/// itself first (the app shell, from its content to its menu) puts its own `BackAction(onBack)` in an
/// [Actions] around that part.
class BackAction extends ContextAction<BackIntent> {
  BackAction([this.onBack]);

  /// Null: close the dialog or the page on top.
  final VoidCallback? onBack;

  @override
  bool isEnabled(BackIntent intent, [BuildContext? context]) =>
      intent.whileTyping || !_typing(context);

  @override
  Object? invoke(BackIntent intent, [BuildContext? context]) {
    final onBack = this.onBack;
    if (onBack != null) {
      onBack();
    } else if (context != null) {
      // The context is the focused widget's: its navigator holds the dialog or the page to close.
      Navigator.maybeOf(context)?.maybePop();
    }
    return null;
  }
}

/// The global key handlers that also see the keys of [pressKey]. A widget that watches every key with
/// [HardwareKeyboard.addHandler] adds its handler here too: the keyboard does not see those keys.
final remoteKeyHandlers = <KeyEventCallback>[];

/// Presses and releases [key] for the focused widget, as the keyboard does, for a key that does not
/// come from the keyboard (the remote of a phone). Each event goes to [remoteKeyHandlers], then to the
/// focused node and up its ancestors until one handles it, the path [FocusManager] gives a real key:
/// the same [Shortcuts], [Actions] and `onKeyEvent` handlers act, with the same focus moves and
/// announcements. No platform key event is faked: the event never reaches [HardwareKeyboard], so the
/// keyboard state stays true, and it has no character, so it never types into a text field.
///
/// The keys also act while the window is not the foreground one (see [_restoreParkedFocus]).
void pressKey(LogicalKeyboardKey key, PhysicalKeyboardKey physicalKey) {
  _restoreParkedFocus();
  final timeStamp = Duration(
    microseconds: DateTime.now().microsecondsSinceEpoch,
  );
  for (final event in [
    KeyDownEvent(
      physicalKey: physicalKey,
      logicalKey: key,
      timeStamp: timeStamp,
    ),
    KeyUpEvent(physicalKey: physicalKey, logicalKey: key, timeStamp: timeStamp),
  ]) {
    for (final handler in remoteKeyHandlers.toList()) {
      handler(event);
    }
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null) continue;
    for (final node in [focus, ...focus.ancestors]) {
      final result = node.onKeyEvent?.call(node, event);
      if (result != null && result != KeyEventResult.ignored) break;
    }
  }
}

/// Gives the focus back to the widget that had it, when the window lost the system focus. Another
/// window in front (a click elsewhere, a notification) makes the app `inactive`, and [FocusManager]
/// then parks the focus on its root scope until the window comes back: a key would reach no widget, and
/// the [Shortcuts] read the primary focus, not the node a key is sent to. The focus scopes still
/// remember their focused child, so asking the root scope for the focus finds that widget again (or
/// the one before it, if it is gone). Applied at once, for the key that follows. Back in front, the
/// window keeps that focus.
void _restoreParkedFocus() {
  final manager = FocusManager.instance;
  if (manager.primaryFocus != manager.rootScope) return;
  manager.rootScope.requestFocus();
  manager.applyFocusChangesIfNeeded();
}

/// The keys of a 10-foot UI, shared by every screen: the arrows move the focus, Enter (or OK)
/// activates, Escape, Backspace or the Back key of a PC remote (Browser Back) goes back. Flutter
/// already maps the arrows and Enter; this adds Back and removes the two places where the arrows
/// would keep the focus:
/// - a text field keeps Left and Right for the cursor, but Up and Down leave it;
/// - the directional navigation mode makes a slider keep only Left and Right too (it takes the four
///   arrows otherwise), and lets a disabled control get the focus, so it can still be read out.
///
/// Held down, the arrows repeat, but Enter and Back act once ([_dropRepeats]).
class FocusNavigation extends StatelessWidget {
  const FocusNavigation({super.key, required this.child});

  final Widget child;

  /// Drops the repeats of a held Enter or Back. Otherwise the press that opens a dialog also answers it,
  /// then opens it again: the screen flashes 15 times per second (WCAG 2.3.1 allows 3). In a text field,
  /// Space and Backspace keep writing and deleting.
  static KeyEventResult _dropRepeats(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    final edits =
        key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.backspace;
    return event is KeyRepeatEvent &&
            (_activateKeys.contains(key) || backKeys.contains(key)) &&
            !(edits && _typing(primaryFocus?.context))
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(navigationMode: NavigationMode.directional),
      child: Shortcuts(
        shortcuts: {
          for (final key in backKeys)
            SingleActivator(key): BackIntent(
              whileTyping: key != LogicalKeyboardKey.backspace,
            ),
          const SingleActivator(
            LogicalKeyboardKey.arrowUp,
          ): const DirectionalFocusIntent(
            TraversalDirection.up,
            ignoreTextFields: false,
          ),
          const SingleActivator(
            LogicalKeyboardKey.arrowDown,
          ): const DirectionalFocusIntent(
            TraversalDirection.down,
            ignoreTextFields: false,
          ),
        },
        child: Actions(
          actions: {BackIntent: BackAction()},
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _dropRepeats,
            child: child,
          ),
        ),
      ),
    );
  }
}

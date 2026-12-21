import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_style.dart';
import 'speech.dart';
import 'theme.dart';

/// Measures of the code field and its screen (T02). `docs/design/ui-spec.md` draws no code box: these
/// are the measures of an option row (6.11) and of a button (6.2).
abstract final class _Measures {
  static const box = ScreenMeasures.buttonHeight;
  static const boxRadius = 14.0;
  static const boxGap = 20.0; // leaves the focus ring free, as between buttons
  static const boxEdge = 2.0;
  static const dot = ScreenMeasures.chipIconSize;
  static const width = 980.0;
  static const gap = 48.0;
  static const lineGap = 12.0;
  static const buttonGap = 20.0;
}

/// The number of digits of the code of a child profile (`_four_digits` in `mediad/api/profiles.py`).
const codeLength = 4;

/// Sends [request] without a code, and only when the daemon answers that one is needed, asks it on
/// [ProfileCodePage] under [message], then sends [request] again with it. The daemon alone decides when
/// a code is needed. Null when the person went back without the right code. Any other refusal is
/// thrown, as by [request] itself.
Future<T?> withProfileCode<T extends Object>(
  BuildContext context, {
  required String message,
  required Future<T> Function(String? code) request,
}) async {
  try {
    return await request(null);
  } on DaemonException catch (e) {
    if (e.code != 'pin_required' || !context.mounted) rethrow;
  }
  final answer = await Navigator.of(context).push<T Function()>(
    MaterialPageRoute(
      builder: (_) => ProfileCodePage<T>(message: message, request: request),
    ),
  );
  return answer?.call();
}

/// The profile code screen (ui-spec, T02): the code of a child profile, then Cancel and Confirm. The
/// focus starts on the first digit; Back goes back without changing anything. A refused code is
/// written (E06) and announced, the boxes are emptied and the focus goes back to the first one.
///
/// Pops a function that gives the answer of [request], or throws its refusal when it is not about the
/// code (see [withProfileCode]).
class ProfileCodePage<T extends Object> extends StatefulWidget {
  const ProfileCodePage({
    super.key,
    required this.message,
    required this.request,
  });

  /// Whose code it is, and what it is needed for.
  final String message;
  final Future<T> Function(String code) request;

  @override
  State<ProfileCodePage<T>> createState() => _ProfileCodePageState<T>();
}

class _ProfileCodePageState<T extends Object>
    extends State<ProfileCodePage<T>> {
  static const _title = 'Profile code';

  final _field = GlobalKey<CodeFieldState>();

  /// The title and the message of the last refusal.
  (String, String)? _error;
  var _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      announce(context, _title);
      announce(context, widget.message);
    });
  }

  Future<void> _send(String code) async {
    if (_sending) return;
    _sending = true;
    try {
      final answer = await widget.request(code);
      if (mounted) Navigator.of(context).pop(() => answer);
    } on DaemonException catch (e) {
      if (!mounted) return;
      final error = switch (e.code) {
        'wrong_pin' => ('Wrong code', 'Type the code again.'),
        'too_many_attempts' => (
          'Too many wrong codes',
          'Try again in ${spokenWait(e.retryAfter)}.',
        ),
        // The daemon did not answer: the code can be sent again.
        null => ('The code could not be checked', e.message),
        _ =>
          null, // the code is right, the request is refused for another reason
      };
      if (error == null) {
        Navigator.of(context).pop(() => throw e);
        return;
      }
      setState(() => _error = error);
      announce(
        context,
        '${error.$1}. ${error.$2}',
        assertiveness: Assertiveness.assertive,
      );
      _field.currentState!.restart();
    } finally {
      _sending = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(_Measures.gap),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _Measures.width),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    headingLevel: 1,
                    child: Text(
                      _title,
                      style: text.screenTitle,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: _Measures.lineGap),
                  Text(
                    widget.message,
                    style: text.body,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: _Measures.gap),
                  CodeField(
                    key: _field,
                    label: 'Code',
                    autofocus: true,
                    onConfirm: _send,
                  ),
                  const SizedBox(height: _Measures.boxGap),
                  Text(
                    CodeField.help,
                    style: text.bodySmall.copyWith(
                      color: color(ColorRole.textSecondary),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (_error case (final title, final message)?) ...[
                    const SizedBox(height: _Measures.gap),
                    ErrorAlert(title: title, message: message),
                  ],
                  const SizedBox(height: _Measures.gap),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: _Measures.buttonGap,
                    runSpacing: _Measures.buttonGap,
                    children: [
                      DvlButton(
                        label: 'Cancel',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      DvlButton(
                        label: 'Confirm',
                        primary: true,
                        onPressed: () => _field.currentState!.confirm(),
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

/// How long to wait, in words: in seconds under a minute, then in minutes rounded up.
@visibleForTesting
String spokenWait(Duration? wait) {
  if (wait == null) return 'a few minutes';
  final seconds = wait.inSeconds;
  final (count, unit) = seconds < 60
      ? (seconds, 'second')
      : ((seconds / 60).ceil(), 'minute');
  return '$count $unit${count == 1 ? '' : 's'}';
}

/// The digits of the keyboard and of the numeric pad. By the place of the key: the digit row of a
/// French keyboard then needs no Shift.
final _digitKeys = {
  PhysicalKeyboardKey.digit0: 0,
  PhysicalKeyboardKey.digit1: 1,
  PhysicalKeyboardKey.digit2: 2,
  PhysicalKeyboardKey.digit3: 3,
  PhysicalKeyboardKey.digit4: 4,
  PhysicalKeyboardKey.digit5: 5,
  PhysicalKeyboardKey.digit6: 6,
  PhysicalKeyboardKey.digit7: 7,
  PhysicalKeyboardKey.digit8: 8,
  PhysicalKeyboardKey.digit9: 9,
  PhysicalKeyboardKey.numpad0: 0,
  PhysicalKeyboardKey.numpad1: 1,
  PhysicalKeyboardKey.numpad2: 2,
  PhysicalKeyboardKey.numpad3: 3,
  PhysicalKeyboardKey.numpad4: 4,
  PhysicalKeyboardKey.numpad5: 5,
  PhysicalKeyboardKey.numpad6: 6,
  PhysicalKeyboardKey.numpad7: 7,
  PhysicalKeyboardKey.numpad8: 8,
  PhysicalKeyboardKey.numpad9: 9,
};

final _confirmKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.gameButtonA,
};

/// A code of [codeLength] digits, one box per digit, for a keyboard and for the arrows and OK alone
/// (the remote of a phone sends no digits):
/// - a digit key fills the box and goes to the next one; Backspace empties it, then the one before;
/// - Up and Down change the digit, from 9 to 0 and back; Right and Left go to the next and previous
///   box, and out of the field at its ends;
/// - Enter (OK) confirms, or goes to the first empty box.
///
/// The code is a secret: a typed digit is hidden and never spoken. A digit chosen with Up and Down is
/// shown and read out while its box has the focus, else nobody could choose it, then it is hidden.
class CodeField extends StatefulWidget {
  const CodeField({
    super.key,
    required this.label,
    required this.onConfirm,
    this.onLeave,
    this.autofocus = false,
    this.optional = false,
  });

  /// The name of the code, spoken with the place of the digit (« Code, digit 1 of 4 »).
  final String label;

  /// Enter with every box filled, and [CodeFieldState.confirm].
  final ValueChanged<String> onConfirm;

  /// Enter with no digit at all goes on too, with an empty code: the present code is kept.
  final bool optional;

  /// Left on the first box. Null: the focus stays there.
  final VoidCallback? onLeave;

  /// Puts the focus on the first box.
  final bool autofocus;

  /// How the arrows work here, to write near the field.
  static const help =
      'Type the digits, or choose each one with Up and Down, then go on with Right. OK confirms.';

  @override
  State<CodeField> createState() => CodeFieldState();
}

class CodeFieldState extends State<CodeField> {
  final _digits = List<int?>.filled(codeLength, null);
  late final _boxes = [
    for (var i = 0; i < codeLength; i++)
      FocusNode(debugLabel: '${widget.label}: digit ${i + 1}'),
  ];

  /// The box whose digit is being chosen with Up and Down: the only one shown.
  int? _shown;

  @override
  void dispose() {
    for (final node in _boxes) {
      node.dispose();
    }
    super.dispose();
  }

  /// The code, or null while a box is empty.
  String? get code => _digits.contains(null) ? null : _digits.join();

  /// No digit was given at all.
  bool get isEmpty => _digits.every((digit) => digit == null);

  /// Puts the focus on the first box.
  void focus() => _boxes.first.requestFocus();

  /// Empties the boxes and puts the focus back on the first one.
  void restart() {
    setState(() {
      _digits.fillRange(0, codeLength, null);
      _shown = null;
    });
    _boxes.first.requestFocus();
  }

  /// Gives the code to [CodeField.onConfirm], or says what is missing and goes to the first empty box.
  void confirm() {
    if (code case final code?) return widget.onConfirm(code);
    if (widget.optional && isEmpty) return widget.onConfirm('');
    _boxes[_digits.indexOf(null)].requestFocus();
    announce(context, 'The code has $codeLength digits.');
  }

  void _choose(int box, {required bool up}) {
    final digit = _digits[box];
    final next = digit == null ? (up ? 0 : 9) : (digit + (up ? 1 : -1)) % 10;
    setState(() {
      _digits[box] = next;
      _shown = box;
    });
    announce(context, '$next');
  }

  void _type(int box, int digit) {
    setState(() {
      _digits[box] = digit;
      _shown = null;
    });
    if (box < codeLength - 1) return _boxes[box + 1].requestFocus();
    // The focus does not move: say that the digit was taken, not which one.
    announce(context, 'Digit $codeLength typed');
  }

  void _move(int box, {required bool forward}) {
    final target = box + (forward ? 1 : -1);
    if (target < 0) return widget.onLeave?.call();
    if (target == codeLength) {
      _boxes[box].nextFocus();
    } else {
      _boxes[target].requestFocus();
    }
  }

  /// Empties the box, or the one before when it is already empty. False: there was nothing to erase.
  bool _erase(int box) {
    final target = _digits[box] == null ? box - 1 : box;
    if (target < 0) return false;
    setState(() {
      _digits[target] = null;
      _shown = null;
    });
    _boxes[target].requestFocus();
    return true;
  }

  KeyEventResult _onKey(int box, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final repeated = event is KeyRepeatEvent;
    switch (event.logicalKey) {
      // First: with Num Lock off, an arrow of the numeric pad sits on a digit key.
      case LogicalKeyboardKey.arrowUp:
        _choose(box, up: true);
      case LogicalKeyboardKey.arrowDown:
        _choose(box, up: false);
      case LogicalKeyboardKey.arrowLeft:
        _move(box, forward: false);
      case LogicalKeyboardKey.arrowRight:
        _move(box, forward: true);
      case final key when _confirmKeys.contains(key):
        // The press that opened the screen, still held, does not confirm in it.
        if (!repeated) confirm();
      case LogicalKeyboardKey.backspace:
        // With nothing to erase it goes back, but not while it is held to erase.
        if (!_erase(box) && !repeated) return KeyEventResult.ignored;
      default:
        final digit =
            _digitKeys[event.physicalKey] ??
            int.tryParse(event.character ?? '');
        if (digit == null) return KeyEventResult.ignored;
        if (!repeated) _type(box, digit);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < codeLength; i++) ...[
          if (i > 0) const SizedBox(width: _Measures.boxGap),
          _CodeBox(
            focusNode: _boxes[i],
            autofocus: widget.autofocus && i == 0,
            label: '${widget.label}, digit ${i + 1} of $codeLength',
            hint: i == 0 ? 'Up and Down choose a digit' : null,
            digit: _digits[i],
            shown: _shown == i,
            onKey: (event) => _onKey(i, event),
            onChoose: ({required up}) => _choose(i, up: up),
            onBlur: () {
              if (_shown == i) setState(() => _shown = null);
            },
          ),
        ],
      ],
    );
  }
}

class _CodeBox extends StatefulWidget {
  const _CodeBox({
    required this.focusNode,
    required this.autofocus,
    required this.label,
    required this.hint,
    required this.digit,
    required this.shown,
    required this.onKey,
    required this.onChoose,
    required this.onBlur,
  });

  final FocusNode focusNode;
  final bool autofocus;
  final String label;
  final String? hint;
  final int? digit;

  /// The digit is written and spoken; else a dot stands for it.
  final bool shown;
  final KeyEventResult Function(KeyEvent event) onKey;
  final void Function({required bool up}) onChoose;
  final VoidCallback onBlur;

  @override
  State<_CodeBox> createState() => _CodeBoxState();
}

class _CodeBoxState extends State<_CodeBox> {
  var _focused = false;

  /// What a screen reader may say of [digit]: the digit itself only while it is chosen.
  String _spoken(int? digit) => digit == null ? 'empty' : 'hidden digit';

  @override
  Widget build(BuildContext context) {
    final theme = DvlTheme.of(context);
    final digit = widget.digit;
    final value = widget.shown ? '$digit' : _spoken(digit);
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onKeyEvent: (_, event) => widget.onKey(event),
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) {
          unawaited(Scrollable.ensureVisible(context, alignment: 0.5));
        } else {
          widget.onBlur();
        }
      },
      child: Semantics(
        slider: true,
        label: widget.label,
        hint: widget.hint,
        value: value,
        // Required with the actions below; the digit they give is announced.
        increasedValue: 'next digit',
        decreasedValue: 'previous digit',
        onIncrease: () => widget.onChoose(up: true),
        onDecrease: () => widget.onChoose(up: false),
        excludeSemantics: true,
        child: GestureDetector(
          onTap: widget.focusNode.requestFocus,
          child: FocusRing(
            focused: _focused,
            radius: _Measures.boxRadius,
            child: Container(
              constraints: const BoxConstraints(
                minWidth: _Measures.box,
                minHeight: _Measures.box,
              ),
              decoration: BoxDecoration(
                color: theme.color(ColorRole.surface),
                borderRadius: BorderRadius.circular(_Measures.boxRadius),
                border: Border.all(
                  color: theme.color(ColorRole.border),
                  width: _Measures.boxEdge,
                ),
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: digit == null
                    ? null
                    : widget.shown
                    ? Text('$digit', style: theme.text.dialogTitle)
                    : Icon(
                        Icons.circle,
                        size: _Measures.dot,
                        color: theme.color(ColorRole.text),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

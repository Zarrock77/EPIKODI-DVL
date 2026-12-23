import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_style.dart';
import 'theme.dart';

/// Measures of the inside of a setting row and of its switch, in pixels of the design canvas
/// (`docs/design/ui-spec.md`, 6.8). Those a row drawn elsewhere also needs are on [SettingRow].
abstract final class _Measures {
  static const rowIconSize = 32.0;
  static const switchWidth = 84.0;
  static const switchHeight = 44.0;
  static const knobWidth = 34.0;
  static const knobHeight = 32.0;
  static const knobInset = 6.0;
  static const knobCheckSize = 20.0;
  static const switchEdge = 2.0;
  static const switchStateGap = 16.0;
}

/// A focusable row of the settings and of the profile form (ui-spec 6.8): Enter (or a click) runs
/// [onPressed]. The ring is around the whole row. [label] is the spoken name, a button for a screen
/// reader, or a switch with its state when [toggled] is set. A row with a [picker] is a value picker
/// instead: Left and Right change its value, shown at the right. A row with neither only shows
/// something (the credits): it takes the focus, so that it is reached with the arrows and read, and
/// is no button; with a [leading] picture it is read as that image, [label] giving its text.
class SettingRow extends StatefulWidget {
  const SettingRow({
    super.key,
    this.node,
    required this.label,
    this.toggled,
    this.icon,
    this.leading,
    required this.name,
    this.description,
    this.trailing,
    this.selected,
    this.onPressed,
    this.picker,
    this.autofocus = false,
  }) : assert(onPressed == null || picker == null),
       assert(icon == null || leading == null);

  static const radius = 16.0;
  static const padding = 28.0;
  static const minHeight = 78.0;

  /// Between two rows.
  static const gap = 10.0;

  /// Between the icon, the texts and what is at the right.
  static const iconGap = 16.0;

  /// Between the name and the description.
  static const descriptionGap = 6.0;

  /// An icon at the right of a row (the chevron), and the icon of a [StatusLine].
  static const chevronSize = 24.0;

  final FocusNode? node;
  final String label;

  /// The state of a switch row (« Speech, switch, on »). Null: not a switch.
  final bool? toggled;

  /// Announced as selected or not, in a list of choices (the themes). Null: no selected state.
  final bool? selected;

  /// Null for a switch row: the mockup gives it no icon.
  final IconData? icon;

  /// In the place of [icon], a picture (a logo), sized by its caller; [label] says what it shows.
  final Widget? leading;
  final String name;
  final String? description;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final PickerChoices<Object?>? picker;
  final bool autofocus;

  @override
  State<SettingRow> createState() => _SettingRowState();
}

class _SettingRowState extends State<SettingRow> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    final description = widget.description;
    final picker = widget.picker;
    final onPressed = widget.onPressed;
    final trailing = picker == null
        ? widget.trailing
        : ValuePicker(choices: picker);
    Widget spoken(Widget child) => picker != null
        ? picker.semantics(label: widget.label, hint: description, child: child)
        : Semantics(
            button: widget.toggled == null && onPressed != null,
            image: onPressed == null && widget.leading != null,
            toggled: widget.toggled,
            selected: widget.selected,
            label: widget.label,
            hint: description,
            onTap: onPressed,
            excludeSemantics: true,
            child: child,
          );
    return FocusableActionDetector(
      focusNode: widget.node,
      autofocus: widget.autofocus,
      mouseCursor: onPressed != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      shortcuts: picker == null ? const {} : adjustShortcuts,
      actions: {
        if (onPressed != null)
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onPressed();
              return null;
            },
          ),
        ...?picker?.actions,
      },
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) {
          final box = context.findRenderObject()! as RenderBox;
          box.showOnScreen(
            rect: (Offset.zero & box.size).inflate(
              DvlTheme.of(context).focus.extent,
            ),
          );
        }
      },
      child: spoken(
        GestureDetector(
          onTap: onPressed,
          child: FocusRing(
            focused: _focused,
            radius: SettingRow.radius,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: SettingRow.minHeight,
              ),
              padding: const EdgeInsets.all(SettingRow.padding),
              decoration: BoxDecoration(
                color: color(ColorRole.surface),
                borderRadius: BorderRadius.circular(SettingRow.radius),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    if (widget.icon case final icon?) ...[
                      Icon(
                        icon,
                        size: _Measures.rowIconSize,
                        color: color(ColorRole.text),
                      ),
                      const SizedBox(width: SettingRow.iconGap),
                    ],
                    if (widget.leading case final leading?) ...[
                      leading,
                      const SizedBox(width: SettingRow.iconGap),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.name, style: text.label),
                          if (description != null) ...[
                            const SizedBox(height: SettingRow.descriptionGap),
                            Text(
                              description,
                              style: text.bodySmall.copyWith(
                                color: color(ColorRole.textSecondary),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: SettingRow.iconGap),
                      // At most half of the row: a long value (a voice name) wraps, the name keeps
                      // its room.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth / 2,
                        ),
                        child: trailing,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The switch of a setting row (ui-spec 6.8), its state also written at its left (« On », « Off »),
/// so it is not told by the knob or the colour alone. The row holds the focus and the semantics.
class SettingSwitch extends StatelessWidget {
  const SettingSwitch({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final theme = DvlTheme.of(context);
    final color = theme.color;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          on ? 'On' : 'Off',
          style: theme.text.bodySmall.copyWith(
            color: color(ColorRole.textSecondary),
          ),
        ),
        const SizedBox(width: _Measures.switchStateGap),
        Container(
          width: _Measures.switchWidth,
          height: _Measures.switchHeight,
          padding: const EdgeInsets.symmetric(horizontal: _Measures.knobInset),
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: color(on ? ColorRole.accent : ColorRole.surface2),
            borderRadius: BorderRadius.circular(_Measures.switchHeight / 2),
            border: on
                ? null
                : Border.all(
                    color: color(ColorRole.border),
                    width: _Measures.switchEdge,
                  ),
          ),
          child: Container(
            width: _Measures.knobWidth,
            height: _Measures.knobHeight,
            decoration: BoxDecoration(
              color: color(on ? ColorRole.onAccent : ColorRole.textSecondary),
              borderRadius: BorderRadius.circular(_Measures.knobHeight / 2),
            ),
            child: on
                ? Icon(
                    Icons.check,
                    size: _Measures.knobCheckSize,
                    color: color(ColorRole.accent),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

/// A line of text with its icon, so a state is never shown by colour alone.
class StatusLine extends StatelessWidget {
  const StatusLine({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = DvlTheme.of(context).text.body;
    return Row(
      children: [
        Icon(icon, size: SettingRow.chevronSize, color: style.color),
        const SizedBox(width: SettingRow.gap),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}

/// Saves of one setting, one after the other: the daemon keeps the last choice, as the screen shows it.
class SettingSaves {
  var _choice = 0;

  /// The number of the latest choice.
  int get choice => _choice;
  Future<void> _last = Future.value();

  /// Runs [save] once the saves before it are done. Gives the daemon's reason when it refuses the
  /// latest choice; null when it saved it, and for a choice already replaced (its refusal is not news).
  Future<String?> run(Future<void> Function() save) async {
    final choice = ++_choice;
    final running = _last.then((_) => save());
    _last = running.then<void>((_) {}, onError: (_) {});
    try {
      await running;
      return null;
    } on DaemonException catch (e) {
      return choice == _choice ? e.message : null;
    }
  }
}

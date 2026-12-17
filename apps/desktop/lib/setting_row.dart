import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_style.dart';
import 'theme.dart';

/// Measures of the setting rows (`docs/design/ui-spec.md`, 6.8), in pixels of the design canvas,
/// scaled to the screen by `TvCanvas`.
abstract final class SettingRowMeasures {
  static const radius = 16.0;
  static const padding = 28.0;
  static const gap = 10.0; // between two rows
  static const minHeight = 78.0;
  static const iconSize = 32.0;
  static const iconGap = 16.0;
  static const descriptionGap = 6.0;
  static const chevronSize = 24.0;
  static const sectionGap = 40.0;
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
        Icon(icon, size: SettingRowMeasures.chevronSize, color: style.color),
        const SizedBox(width: SettingRowMeasures.gap),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}

/// A focusable row of the panel (ui-spec 6.8): Enter (or a click) runs [onPressed]. The ring is around
/// the whole row. [label] is the spoken name, a button for a screen reader, or a switch with its
/// state when [toggled] is set. A row with a [picker] is a value picker instead: Left and Right change
/// its value, shown at the right.
class SettingRow extends StatefulWidget {
  const SettingRow({
    super.key,
    this.node,
    required this.label,
    this.toggled,
    this.icon,
    required this.name,
    this.description,
    this.trailing,
    this.selected,
    this.onPressed,
    this.picker,
    this.autofocus = false,
  }) : assert((onPressed == null) != (picker == null));

  final FocusNode? node;
  final String label;

  /// The state of a switch row (« Speech, switch, on »). Null: not a switch.
  final bool? toggled;

  /// Announced as selected or not, in a list of choices (the themes). Null: no selected state.
  final bool? selected;

  /// Null for a switch row: the mockup gives it no icon.
  final IconData? icon;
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
            button: widget.toggled == null,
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
      mouseCursor: picker == null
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
            radius: SettingRowMeasures.radius,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: SettingRowMeasures.minHeight,
              ),
              padding: const EdgeInsets.all(SettingRowMeasures.padding),
              decoration: BoxDecoration(
                color: color(ColorRole.surface),
                borderRadius: BorderRadius.circular(SettingRowMeasures.radius),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    if (widget.icon case final icon?) ...[
                      Icon(
                        icon,
                        size: SettingRowMeasures.iconSize,
                        color: color(ColorRole.text),
                      ),
                      const SizedBox(width: SettingRowMeasures.iconGap),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.name, style: text.label),
                          if (description != null) ...[
                            const SizedBox(
                              height: SettingRowMeasures.descriptionGap,
                            ),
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
                      const SizedBox(width: SettingRowMeasures.iconGap),
                      // At most half the row: the name keeps room, a long value wraps.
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

/// Saves of one setting, one after the other: the daemon keeps the last choice, as the screen shows it.
class SettingSaves {
  var _choice = 0;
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

import 'package:flutter/material.dart';

import '../theme/dvl_theme.dart';

/// The phone buttons: at least 48 dp, a visible label, and a spoken label when the visible one
/// is not enough ([semanticLabel]). Callers keep [DvlSizes.targetGap] between two buttons.
class DvlButton extends StatelessWidget {
  /// The one main action of a screen: `accent` fill, `onAccent` label.
  const DvlButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
  }) : _primary = true;

  /// Any other action: `surface2` fill, `text` label.
  const DvlButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
  }) : _primary = false;

  final String label;

  /// Null disables the button.
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final bool _primary;

  @override
  Widget build(BuildContext context) {
    final dvl = DvlTheme.of(context);
    final color = dvl.color;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: _primary ? color.accent : color.surface2,
        foregroundColor: _primary ? color.onAccent : color.text,
        disabledBackgroundColor: color.surface,
        disabledForegroundColor: color.textSecondary,
        minimumSize: const Size(DvlSizes.touchTarget, DvlSizes.touchTarget),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: dvl.text.label,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DvlSizes.buttonRadius),
        ),
      ),
      onPressed: onPressed,
      child: Text(
        label,
        semanticsLabel: semanticLabel,
        textAlign: TextAlign.center,
      ),
    );
  }
}

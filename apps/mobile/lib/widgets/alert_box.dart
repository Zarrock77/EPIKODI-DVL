import 'package:flutter/material.dart';

import '../theme/dvl_theme.dart';

/// An error or a warning (ui-spec 6.13, E03): `surface` box with an `error` edge, an alert icon and
/// a short title in `error`, the explanation in `text`. Announced when it appears.
class AlertBox extends StatelessWidget {
  const AlertBox({super.key, required this.title, required this.message});

  final String title;

  /// What happened and what to do.
  final String message;

  @override
  Widget build(BuildContext context) {
    final dvl = DvlTheme.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: dvl.color.surface,
          borderRadius: BorderRadius.circular(DvlSizes.alertRadius),
          border: Border.all(color: dvl.color.error, width: 3),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.error_outline,
                    size: 24,
                    color: dvl.color.error,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: dvl.text.label.copyWith(color: dvl.color.error),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(message, style: dvl.text.bodySmall),
          ],
        ),
      ),
    );
  }
}

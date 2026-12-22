import 'package:flutter/material.dart';

import '../connection/player_link.dart';
import '../theme/dvl_theme.dart';

/// The connection chip of the status line (ui-spec 9): words and an icon, announced on change.
class LinkChip extends StatelessWidget {
  const LinkChip({super.key, required this.player});

  final PlayerLink player;

  @override
  Widget build(BuildContext context) {
    final dvl = DvlTheme.of(context);
    return ValueListenableBuilder(
      valueListenable: player,
      builder: (context, state, _) {
        final connected = state.link == LinkState.connected;
        return Semantics(
          container: true,
          liveRegion: true,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: dvl.color.surface,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    connected ? Icons.wifi : Icons.wifi_off,
                    size: 20,
                    color: connected ? dvl.color.success : dvl.color.warning,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    connected ? 'Connected' : 'Reconnecting...',
                    style: dvl.text.label,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

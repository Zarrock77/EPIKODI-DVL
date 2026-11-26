import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'devices_dialog.dart';
import 'focus_style.dart';
import 'pairing_dialog.dart';
import 'sources_page.dart';

/// Measures of a link row (ui-spec 6.8), in pixels of the 1920 × 1080 design canvas.
// shortcut: not scaled to the screen height and not read from the theme yet, like the app shell (#174).
abstract final class _RowMeasures {
  static const panelWidth = 1048.0;
  static const height = 78.0;
  static const radius = 16.0;
  static const padding = 28.0;
  static const gap = 10.0;
  static const iconSize = 32.0;
  static const chevronSize = 24.0;
  static const iconGap = 16.0;
}

/// The Settings section, for now the rows that open the sources and the paired phones.
// shortcut: one list of link rows; the tabs of the settings (screens T20 to T27, ui-spec 6.8) and the
// administration screens (T28 to T34) come with their stories (#259 for the paired phones).
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.client,
    required this.onSourcesChanged,
    this.defaultShareUrl = 'http://127.0.0.1:8080/media',
  });

  final DaemonClient client;

  /// Called when the sources page closes: the library sections read the library again.
  final VoidCallback onSourcesChanged;

  /// The share URL proposed when adding a network source.
  final String defaultShareUrl;

  Future<void> _openSources(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SourcesPage(client: client, defaultShareUrl: defaultShareUrl),
      ),
    );
    onSourcesChanged();
  }

  @override
  Widget build(BuildContext context) {
    final rows = [
      _LinkRow(
        icon: Icons.folder_open,
        label: 'Sources',
        autofocus: true,
        onOpen: () => _openSources(context),
      ),
      _LinkRow(
        icon: Icons.phonelink_setup,
        label: 'Paired phones',
        onOpen: () => showDialog<void>(
          context: context,
          builder: (_) => DevicesDialog(client: client),
        ),
      ),
      _LinkRow(
        icon: Icons.smartphone,
        label: 'Pair a phone',
        onOpen: () => showDialog<void>(
          context: context,
          builder: (_) => PairingDialog(client: client),
        ),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ScreenTitle('Settings'),
        const SizedBox(height: 24),
        Expanded(
          child: SingleChildScrollView(
            // Room for the ring of the first and last rows.
            padding: const EdgeInsets.all(FocusRing.extent),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: _RowMeasures.panelWidth,
              ),
              child: Column(
                children: [
                  for (final row in rows) ...[
                    if (row != rows.first)
                      const SizedBox(height: _RowMeasures.gap),
                    row,
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A row that opens a page or a dialog (ui-spec 6.8): icon, name and a chevron; the ring goes around
/// the whole row.
class _LinkRow extends StatefulWidget {
  const _LinkRow({
    required this.icon,
    required this.label,
    required this.onOpen,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onOpen;
  final bool autofocus;

  @override
  State<_LinkRow> createState() => _LinkRowState();
}

class _LinkRowState extends State<_LinkRow> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return FocusableActionDetector(
      autofocus: widget.autofocus,
      mouseCursor: SystemMouseCursors.click,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onOpen();
            return null;
          },
        ),
      },
      onFocusChange: (focused) => setState(() => _focused = focused),
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        button: true,
        label: widget.label,
        onTap: widget.onOpen,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: widget.onOpen,
          child: FocusRing(
            focused: _focused,
            radius: _RowMeasures.radius,
            child: Container(
              constraints: const BoxConstraints(minHeight: _RowMeasures.height),
              padding: const EdgeInsets.symmetric(
                horizontal: _RowMeasures.padding,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(_RowMeasures.radius),
              ),
              child: Row(
                children: [
                  Icon(
                    widget.icon,
                    size: _RowMeasures.iconSize,
                    color: colors.onSurface,
                  ),
                  const SizedBox(width: _RowMeasures.iconGap),
                  Expanded(
                    child: Text(
                      widget.label,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: _RowMeasures.chevronSize,
                    color: colors.onSurface,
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

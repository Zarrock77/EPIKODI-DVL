import 'package:api_client/export.dart' show SourceOut;
import 'package:flutter/material.dart';

import '../connection/app_error.dart';
import '../connection/daemon_session.dart';
import '../dev/latency_screen.dart';
import '../haptics.dart';
import '../theme/dvl_theme.dart';
import '../widgets/alert_box.dart';
import '../widgets/dvl_button.dart';

/// Settings, opened from the status line: the media center this phone is paired with and its
/// sources; the vibration of this phone; the developer tools when the build enables them.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.session,
    required this.onForget,
    this.devTools = devToolsEnabled,
  });

  final DaemonSession session;

  /// "Forget this media center": the shell drops the token and goes back to the list.
  final VoidCallback onForget;
  final bool devTools;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  List<SourceOut>? _sources;
  AppError? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final sources = await widget.session.call(
        (rest) => rest.sources.listSources(),
      );
      if (mounted) setState(() => _sources = sources);
    } on AppError catch (error) {
      // unauthorized is handled by the shell, which leaves this screen.
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sources = _sources;
    final error = _error;
    final dvl = DvlTheme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(DvlSizes.sideMargin),
          children: [
            Semantics(
              header: true,
              child: Text('Media center', style: dvl.text.cardTitle),
            ),
            const SizedBox(height: 8),
            Text(
              '${widget.session.endpoint.name} · '
              '${widget.session.endpoint.baseUrl.authority}',
            ),
            const SizedBox(height: 8),
            // Only this phone forgets: the TV lists it until it is revoked there.
            DvlButton.secondary(
              label: 'Forget this media center',
              onPressed: widget.onForget,
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text('Remote', style: dvl.text.cardTitle),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: haptics.enabled,
              builder: (context, enabled, _) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Vibration'),
                subtitle: const Text(
                  'Android can turn off touch vibration for all apps: '
                  'if so, the phone does not vibrate.',
                ),
                inactiveThumbColor: dvl.color.textSecondary,
                // The state has a shape, not only a colour (ui-spec 6.8).
                thumbIcon: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? Icon(Icons.check, color: dvl.color.accent)
                      : null,
                ),
                value: enabled,
                onChanged: haptics.setEnabled,
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text('Sources', style: dvl.text.cardTitle),
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
              AlertBox(title: error.title, message: error.message),
            ],
            if (sources == null && error == null)
              const Text('Loading the sources…'),
            if (sources != null && sources.isEmpty)
              const Text('No source is registered on the media center yet.'),
            for (final source in sources ?? const <SourceOut>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(source.name),
                subtitle: Text(source.url),
              ),
            const SizedBox(height: 16),
            DvlButton.secondary(label: 'Refresh', onPressed: _load),
            if (widget.devTools) ...[
              const SizedBox(height: DvlSizes.targetGap),
              DvlButton.secondary(
                label: 'Latency benchmark',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => LatencyScreen(session: widget.session),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

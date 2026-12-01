import 'package:api_client/export.dart' show SourceOut;
import 'package:flutter/material.dart';

import '../connection/app_error.dart';
import '../connection/daemon_session.dart';
import '../dev/latency_screen.dart';
import 'pairing_screen.dart' show minTarget;

/// Settings, opened from the status line: the media center this phone is paired with and its
/// sources; the developer tools when the build enables them.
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
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _message = null);
    try {
      final sources = await widget.session.call(
        (rest) => rest.sources.listSources(),
      );
      if (mounted) setState(() => _sources = sources);
    } on AppError catch (error) {
      // unauthorized is handled by the shell, which leaves this screen.
      if (mounted) setState(() => _message = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sources = _sources;
    final message = _message;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Semantics(
              header: true,
              child: Text('Media center', style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: 8),
            Text(
              '${widget.session.endpoint.name} · '
              '${widget.session.endpoint.baseUrl.authority}',
            ),
            const SizedBox(height: 8),
            // Only this phone forgets: the TV lists it until it is revoked there.
            _button('Forget this media center', widget.onForget),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text('Sources', style: theme.textTheme.titleMedium),
            ),
            if (message != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    message,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ),
            if (sources == null && message == null)
              const Text('Loading the sources…'),
            if (sources != null && sources.isEmpty)
              const Text('No source is registered on the media center yet.'),
            for (final source in sources ?? const <SourceOut>[])
              ListTile(
                minTileHeight: minTarget,
                title: Text(source.name),
                subtitle: Text(source.url),
              ),
            const SizedBox(height: 16),
            _button('Refresh', _load),
            if (widget.devTools) ...[
              const SizedBox(height: 8),
              _button(
                'Latency benchmark',
                () => Navigator.of(context).push(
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

  Widget _button(String label, VoidCallback onPressed) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: const Size(minTarget, minTarget),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}

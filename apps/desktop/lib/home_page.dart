import 'package:flutter/material.dart';

import 'daemon_client.dart';
import 'devices_dialog.dart';
import 'pairing_dialog.dart';
import 'player_link.dart';
import 'player_page.dart';
import 'speech.dart';

enum _Phase { loading, needsSource, ready, failed }

/// Library screen: a list on the left, the details of the focused item on the right.
/// Everything is reachable with the arrow keys and Enter (no mouse needed).
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.client,
    this.link,
    this.defaultSourceUrl = 'http://127.0.0.1:8080/media',
    this.speak,
  });

  final DaemonClient client;

  /// Built-in speech synthesis: reads the title of the item that gets the focus. Null: silent.
  final Speak? speak;

  /// The player channel: a video started here is reported to the daemon and obeys pause/resume too.
  final PlayerLink? link;
  final String defaultSourceUrl;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  _Phase _phase = _Phase.loading;
  String? _error;
  String? _formError;
  ScanResult? _result;
  MediaItem? _selected;
  String _sourceId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _phase = _Phase.loading;
      _error = null;
    });
    try {
      final sources = await widget.client.sources();
      if (sources.isEmpty) {
        setState(() => _phase = _Phase.needsSource);
        return;
      }
      await _scan(sources.first);
    } on DaemonException catch (e) {
      setState(() {
        _phase = _Phase.failed;
        _error = e.message;
      });
    }
  }

  Future<void> _scan(Source source) async {
    setState(() => _phase = _Phase.loading);
    final result = await widget.client.scan(source.id);
    setState(() {
      _sourceId = source.id;
      _result = result;
      _selected = result.items.isEmpty ? null : result.items.first;
      _phase = _Phase.ready;
    });
  }

  Future<void> _connect(String url, String username, String password) async {
    setState(() => _formError = null);
    try {
      final source = await widget.client.addSource(
        url,
        username: username,
        password: password,
      );
      await _scan(source);
    } on DaemonException catch (e) {
      setState(() {
        _phase = _Phase.needsSource;
        _formError = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: switch (_phase) {
          _Phase.loading => Center(
            child: Semantics(
              label: 'Loading the library',
              child: const CircularProgressIndicator(),
            ),
          ),
          _Phase.failed => _Message(
            text: _error ?? 'Something went wrong.',
            onRetry: _load,
          ),
          _Phase.needsSource => _ConnectForm(
            initialUrl: widget.defaultSourceUrl,
            error: _formError,
            onSubmit: _connect,
          ),
          _Phase.ready => _Library(
            result: _result!,
            selected: _selected,
            onSelect: (item) {
              setState(() => _selected = item);
              widget.speak?.call(item.label);
            },
            onPair: () => showDialog<void>(
              context: context,
              builder: (_) => PairingDialog(client: widget.client),
            ),
            onPlay: (item) => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PlayerPage(
                  title: item.label,
                  url: widget.client.streamUrl(_sourceId, item.path),
                  headers: widget.client.authHeaders,
                  onReport: widget.link?.report,
                  pauses: widget.link?.pauses,
                ),
              ),
            ),
            onDevices: () => showDialog<void>(
              context: context,
              builder: (_) => DevicesDialog(client: widget.client),
            ),
          ),
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 48),
          const SizedBox(height: 16),
          Text(
            text,
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            autofocus: true,
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _ConnectForm extends StatefulWidget {
  const _ConnectForm({
    required this.initialUrl,
    required this.onSubmit,
    this.error,
  });

  final String initialUrl;
  final String? error;
  final Future<void> Function(String url, String username, String password)
  onSubmit;

  @override
  State<_ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<_ConnectForm> {
  late final _url = TextEditingController(text: widget.initialUrl);
  final _user = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: FocusTraversalGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add a WebDAV source',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _url,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Address',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _user,
                decoration: const InputDecoration(
                  labelText: 'User name (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (widget.error != null) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.error_outline),
                    const SizedBox(width: 8),
                    Expanded(child: Text(widget.error!)),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => widget.onSubmit(
                  _url.text.trim(),
                  _user.text,
                  _password.text,
                ),
                child: const Text('Connect'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Library extends StatelessWidget {
  const _Library({
    required this.result,
    required this.selected,
    required this.onSelect,
    required this.onPlay,
    required this.onPair,
    required this.onDevices,
  });

  final ScanResult result;
  final MediaItem? selected;
  final ValueChanged<MediaItem> onSelect;
  final ValueChanged<MediaItem> onPlay;
  final VoidCallback onPair;
  final VoidCallback onDevices;

  /// Warnings are written out (with an icon), never conveyed by color alone.
  List<String> get _notices => [
    if (result.errors.isNotEmpty)
      '${result.errors.length} folder(s) could not be read; the rest of the library is shown.',
    if (result.tmdb == 'unavailable')
      'TMDB cannot be reached: details are missing.',
    if (result.tmdb == 'no_token') 'No TMDB token is set: details are missing.',
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Wrap(
              spacing: 12,
              children: [
                OutlinedButton.icon(
                  style: focusRing,
                  onPressed: onDevices,
                  icon: const Icon(Icons.phonelink_setup),
                  label: const Text('Paired phones'),
                ),
                OutlinedButton.icon(
                  style: focusRing,
                  onPressed: onPair,
                  icon: const Icon(Icons.smartphone),
                  label: const Text('Pair a phone'),
                ),
              ],
            ),
          ),
        ),
        for (final notice in _notices)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Row(
              children: [
                const Icon(Icons.info_outline),
                const SizedBox(width: 8),
                Expanded(child: Text(notice)),
              ],
            ),
          ),
        Expanded(
          child: result.items.isEmpty
              ? const Center(child: Text('No video found in this source.'))
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 5,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(24),
                        itemCount: result.items.length,
                        itemBuilder: (context, i) => _MediaTile(
                          item: result.items[i],
                          autofocus: i == 0,
                          selected: result.items[i] == selected,
                          onFocused: () => onSelect(result.items[i]),
                          onPlay: () => onPlay(result.items[i]),
                        ),
                      ),
                    ),
                    Expanded(flex: 6, child: _Details(item: selected)),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            result.attribution,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _MediaTile extends StatefulWidget {
  const _MediaTile({
    required this.item,
    required this.autofocus,
    required this.selected,
    required this.onFocused,
    required this.onPlay,
  });

  final MediaItem item;
  final bool autofocus;
  final bool selected;
  final VoidCallback onFocused;
  final VoidCallback onPlay;

  @override
  State<_MediaTile> createState() => _MediaTileState();
}

class _MediaTileState extends State<_MediaTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final rating = widget.item.metadata?.rating;
    final spoken = rating == null
        ? widget.item.label
        : '${widget.item.label}, rated ${rating.toStringAsFixed(1)} out of 10';
    // The focus is shown by a thick white outline AND a bigger shape, so it never relies on color.
    // excludeSemantics drops the InkWell's own focus node, so the focused state is set here: a screen
    // reader follows the node flagged as focused.
    return Semantics(
      label: spoken,
      button: true,
      selected: widget.selected,
      focusable: true,
      focused: _focused,
      excludeSemantics: true,
      onTap: widget.onPlay,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: InkWell(
          autofocus: widget.autofocus,
          onTap: widget.onPlay,
          borderRadius: BorderRadius.circular(12),
          onFocusChange: (focused) {
            setState(() => _focused = focused);
            if (focused) {
              widget.onFocused();
              Scrollable.ensureVisible(context, alignment: 0.5);
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                width: _focused ? 4 : 1,
                color: _focused ? Colors.white : Colors.white24,
              ),
            ),
            child: Row(
              children: [
                Icon(widget.item.isEpisode ? Icons.tv : Icons.movie_outlined),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    widget.item.label,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (rating != null) Text(rating.toStringAsFixed(1)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.item});

  final MediaItem? item;

  @override
  Widget build(BuildContext context) {
    final item = this.item;
    if (item == null) return const SizedBox.shrink();
    final meta = item.metadata;
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (meta?.posterUrl != null)
            Padding(
              padding: const EdgeInsets.only(right: 24),
              child: Image.network(
                meta!.posterUrl!,
                width: 200,
                semanticLabel: 'Poster of ${meta.title}',
                errorBuilder: (_, _, _) =>
                    const SizedBox.shrink(), // offline: just no poster
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.label, style: theme.textTheme.headlineMedium),
                const SizedBox(height: 12),
                if (meta?.rating != null)
                  Text('Rating: ${meta!.rating!.toStringAsFixed(1)} / 10'),
                const SizedBox(height: 12),
                Text(
                  meta?.overview.isNotEmpty == true
                      ? meta!.overview
                      : 'No description available.',
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 24),
                Text('File: ${item.path}', style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

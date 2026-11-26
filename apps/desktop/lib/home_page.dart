import 'package:flutter/material.dart';

import 'daemon_client.dart';
import 'devices_dialog.dart';
import 'focus_style.dart';
import 'pairing_dialog.dart';
import 'player_link.dart';
import 'player_page.dart';
import 'sources_page.dart';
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

  /// The player channel: a video started here is reported to the daemon and obeys pause and resume.
  final PlayerLink? link;
  final String defaultSourceUrl;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  _Phase _phase = _Phase.loading;
  String? _error;
  ScanResult? _result;
  MediaItem? _selected;

  /// The source each listed item comes from, to build its stream URL.
  final _sourceOf = <MediaItem, String>{};

  /// Sources whose scan failed, written out above the rest of the library.
  List<String> _skipped = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Scans every source and lists their media together.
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
      final items = <MediaItem>[], errors = <String>[], skipped = <String>[];
      var tmdb = 'ok';
      var attribution = '';
      _sourceOf.clear();
      for (final source in sources) {
        try {
          final r = await widget.client.scan(source.id);
          items.addAll(r.items);
          for (final item in r.items) {
            _sourceOf[item] = source.id;
          }
          errors.addAll(r.errors);
          if (r.tmdb != 'ok') tmdb = r.tmdb;
          attribution = r.attribution;
        } on DaemonException catch (e) {
          skipped.add(
            '${source.name.isEmpty ? source.url : source.name}: ${e.message}',
          );
        }
      }
      setState(() {
        _result = ScanResult(
          items: items,
          errors: errors,
          tmdb: tmdb,
          attribution: attribution,
        );
        _skipped = skipped;
        _selected = items.isEmpty ? null : items.first;
        _phase = _Phase.ready;
      });
    } on DaemonException catch (e) {
      setState(() {
        _phase = _Phase.failed;
        _error = e.message;
      });
    }
  }

  Future<void> _addSource() async {
    final added = await showAddSource(
      context,
      widget.client,
      defaultShareUrl: widget.defaultSourceUrl,
    );
    if (added) await _load();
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
          _Phase.needsSource => _EmptyLibrary(onAdd: _addSource),
          _Phase.ready => _Library(
            result: _result!,
            skipped: _skipped,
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
                  // shortcut: no media id, the scan results carry none; it comes with the grids
                  // that read the catalogue (#286).
                  media: NowPlaying(title: item.label, kind: item.kind),
                  url: widget.client.streamUrl(_sourceOf[item]!, item.path),
                  headers: widget.client.authHeaders,
                  link: widget.link,
                ),
              ),
            ),
            onDevices: () => showDialog<void>(
              context: context,
              builder: (_) => DevicesDialog(client: widget.client),
            ),
            onSources: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SourcesPage(
                    client: widget.client,
                    defaultShareUrl: widget.defaultSourceUrl,
                  ),
                ),
              );
              await _load(); // a removed source takes its media away
            },
          ),
        },
      ),
    );
  }
}

/// No source yet: adding one is the main action, and has the focus.
class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.video_library_outlined, size: 48),
          const SizedBox(height: 16),
          Text(
            'The library is empty.',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          const Text('Add a folder of this computer or a network share.'),
          const SizedBox(height: 24),
          FilledButton.icon(
            autofocus: true,
            style: focusRing,
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: const Text('Add a source'),
          ),
        ],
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

class _Library extends StatelessWidget {
  const _Library({
    required this.result,
    required this.skipped,
    required this.selected,
    required this.onSelect,
    required this.onPlay,
    required this.onPair,
    required this.onDevices,
    required this.onSources,
  });

  final ScanResult result;
  final List<String> skipped;
  final MediaItem? selected;
  final ValueChanged<MediaItem> onSelect;
  final ValueChanged<MediaItem> onPlay;
  final VoidCallback onPair;
  final VoidCallback onDevices;
  final VoidCallback onSources;

  /// Warnings are written out (with an icon), never conveyed by color alone.
  List<String> get _notices => [
    for (final source in skipped) 'This source could not be scanned: $source',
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
                  onPressed: onSources,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Sources'),
                ),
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
              ? const Center(child: Text('No video found in the sources.'))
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

class _MediaTile extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final rating = item.metadata?.rating;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: FocusableCard(
        label: rating == null
            ? item.label
            : '${item.label}, rated ${rating.toStringAsFixed(1)} out of 10',
        selected: selected,
        autofocus: autofocus,
        onFocused: onFocused,
        onPressed: onPlay,
        child: Row(
          children: [
            Icon(item.isEpisode ? Icons.tv : Icons.movie_outlined),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                item.label,
                style: Theme.of(context).textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (rating != null) Text(rating.toStringAsFixed(1)),
          ],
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

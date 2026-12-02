import 'dart:async';

import 'package:flutter/material.dart';

import 'daemon_client.dart';
import 'focus_style.dart';

/// The steps that add a source: its kind, then for a local folder its content and the folder, for a
/// network share the WebDAV form. True once the daemon saved one (its index then runs on the daemon).
Future<bool> showAddSource(
  BuildContext context,
  DaemonClient client, {
  required String defaultShareUrl,
}) async {
  final navigator = Navigator.of(context);
  final kind = await showDialog<String>(
    context: context,
    builder: (_) => const _ChoiceDialog(
      title: 'Add a source',
      choices: {
        'local': 'A folder of this computer',
        'webdav': 'A network share (WebDAV)',
      },
    ),
  );
  if (kind == null) return false;
  if (kind == 'webdav') {
    final added = await navigator.push<bool>(
      MaterialPageRoute(
        builder: (_) => _SharePage(client: client, initialUrl: defaultShareUrl),
      ),
    );
    return added ?? false;
  }
  if (!context.mounted) return false;
  final content = await showDialog<String>(
    context: context,
    builder: (_) => const _ChoiceDialog(
      title: 'What does this folder hold?',
      choices: {
        'movies': 'Movies',
        'series': 'Series',
        'mixed': 'Movies and series',
      },
    ),
  );
  if (content == null) return false;
  final added = await navigator.push<bool>(
    MaterialPageRoute(
      builder: (_) => FolderPicker(client: client, content: content),
    ),
  );
  return added ?? false;
}

/// The sources the library is made of, their scan, and the actions to add or remove one.
// shortcut: a page of its own opened from the library; it moves under the administration part of
// the settings once the app shell exists (#282).
class SourcesPage extends StatefulWidget {
  const SourcesPage({
    super.key,
    required this.client,
    required this.defaultShareUrl,
    this.pollEvery = const Duration(seconds: 1),
  });

  final DaemonClient client;
  final String defaultShareUrl;

  /// How often the progress is asked again while a source is being indexed.
  final Duration pollEvery;

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  List<Source>? _sources;
  Map<String, IndexProgress> _progress = {};
  String? _loadError;

  /// The outcome of the last action, written out: a refusal is not shown by its colour only.
  ({String text, bool failed})? _feedback;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _poll?.cancel();
    try {
      final sources = await widget.client.sources();
      final progress = {
        for (final s in sources) s.id: await widget.client.indexProgress(s.id),
      };
      if (!mounted) return;
      setState(() {
        _sources = sources;
        _progress = progress;
        _loadError = null;
      });
      if (progress.values.any((p) => p.state == 'running')) {
        _poll = Timer(widget.pollEvery, _load);
      }
    } on DaemonException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  Future<void> _add() async {
    final added = await showAddSource(
      context,
      widget.client,
      defaultShareUrl: widget.defaultShareUrl,
    );
    if (!added) return;
    _feedback = (
      text: 'The source was added and its scan has started.',
      failed: false,
    );
    await _load();
  }

  Future<void> _remove(Source source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmRemove(name: source.name),
    );
    if (confirmed != true) return;
    try {
      await widget.client.removeSource(source.id);
      _feedback = (text: '${source.name} was removed.', failed: false);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _feedback = (text: e.message, failed: true));
      return;
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final sources = _sources;
    final feedback = _feedback;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                headingLevel: 1,
                child: Text(
                  'Sources',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                autofocus: true,
                style: focusRing,
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: const Text('Add a source'),
              ),
              if (feedback != null) ...[
                const SizedBox(height: 16),
                _Notice(
                  text: feedback.text,
                  icon: feedback.failed
                      ? Icons.error_outline
                      : Icons.check_circle_outline,
                ),
              ],
              const SizedBox(height: 16),
              Expanded(
                child: _loadError != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Notice(text: _loadError!, icon: Icons.error_outline),
                          const SizedBox(height: 16),
                          OutlinedButton(
                            style: focusRing,
                            onPressed: _load,
                            child: const Text('Retry'),
                          ),
                        ],
                      )
                    : sources == null
                    ? Semantics(
                        label: 'Loading the sources',
                        child: const Center(child: CircularProgressIndicator()),
                      )
                    : sources.isEmpty
                    ? const Text('No source yet: the library is empty.')
                    : ListView(
                        children: [
                          for (final (i, s) in sources.indexed)
                            _SourceRow(
                              source: s,
                              position: '${i + 1} of ${sources.length}',
                              progress: _progress[s.id],
                              onRemove: () => _remove(s),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.source,
    required this.position,
    required this.progress,
    required this.onRemove,
  });

  final Source source;

  /// Its place in the list, spoken with the button: « 1 of 2 ».
  final String position;
  final IndexProgress? progress;
  final VoidCallback onRemove;

  (IconData, String) get _scanState => switch (progress) {
    IndexProgress(state: 'running', :final found) => (
      Icons.sync,
      'Scan running: $found files found so far',
    ),
    IndexProgress(state: 'failed', :final error) => (
      Icons.error_outline,
      'Scan failed: ${error ?? 'no reason given'}',
    ),
    IndexProgress(state: 'done', :final found) => (
      Icons.check_circle_outline,
      'Scan done: $found files found',
    ),
    _ => (Icons.schedule, 'No scan running'),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, scan) = _scanState;
    final last = source.lastScanAt;
    final kind = source.kind == 'local' ? 'Local folder' : 'Network share';
    final lastScan = last == null
        ? 'Never scanned completely'
        : 'Last scan: ${last.toLocal().toString().substring(0, 16)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(source.kind == 'local' ? Icons.folder_outlined : Icons.lan),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(source.name, style: theme.textTheme.titleMedium),
                Text('$kind · ${source.url}'),
                Row(
                  children: [
                    Icon(icon),
                    const SizedBox(width: 8),
                    Expanded(child: Text(scan)),
                  ],
                ),
                Text(lastScan, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // The name of the source is in the spoken label, not only in the tooltip: NVDA on Windows
          // does not read a tooltip.
          Tooltip(
            message: 'Remove ${source.name}',
            excludeFromSemantics: true,
            child: OutlinedButton.icon(
              style: focusRing,
              onPressed: onRemove,
              icon: const Icon(Icons.delete_outline),
              label: Text(
                'Remove',
                semanticsLabel: 'Remove ${source.name}, $position',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Removing a source takes its media out of the library: the person confirms first. Cancel has the
/// focus.
class _ConfirmRemove extends StatelessWidget {
  const _ConfirmRemove({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Semantics(
        header: true,
        headingLevel: 1,
        child: Text('Remove $name?'),
      ),
      content: const Text(
        'The media of this source will leave the library. Its files stay where they are.',
      ),
      actions: [
        TextButton(
          autofocus: true,
          style: focusRing,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: focusRing,
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Remove'),
        ),
      ],
    );
  }
}

/// One question, one button per answer; the first answer has the focus. Back or Cancel answers null.
class _ChoiceDialog extends StatelessWidget {
  const _ChoiceDialog({required this.title, required this.choices});

  final String title;

  /// Value returned -> visible (and spoken) label.
  final Map<String, String> choices;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Semantics(header: true, headingLevel: 1, child: Text(title)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, choice) in choices.entries.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: OutlinedButton(
                autofocus: i == 0,
                style: focusRing,
                onPressed: () => Navigator.of(context).pop(choice.key),
                child: Text(choice.value),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          style: focusRing,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Browses the folders of the daemon's machine with the arrows and saves one as a local source
/// holding [content]. Pops true once the daemon saved it.
class FolderPicker extends StatefulWidget {
  const FolderPicker({super.key, required this.client, required this.content});

  final DaemonClient client;
  final String content;

  @override
  State<FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<FolderPicker> {
  FolderList? _list;
  String? _error;
  bool _saving = false; // a second Enter must not save the folder twice

  @override
  void initState() {
    super.initState();
    _open(null);
  }

  /// Lists [path] (the roots when null). On a refusal the folder shown stays, with the reason.
  Future<void> _open(String? path) async {
    try {
      final list = await widget.client.folders(path);
      if (mounted) {
        setState(() {
          _list = list;
          _error = null;
        });
      }
    } on DaemonException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _choose(String path) async {
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    final name = parts.isEmpty ? path : parts.last;
    setState(() => _saving = true);
    try {
      await widget.client.addSource(
        path,
        kind: 'local',
        content: widget.content,
        name: name.length > 64
            ? name.substring(0, 64)
            : name, // the daemon's limit
      );
      if (mounted) Navigator.of(context).pop(true);
    } on DaemonException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final path = list?.path;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                headingLevel: 1,
                child: Text(
                  'Choose a folder',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  path == null
                      ? 'Current folder: none, pick a drive'
                      : 'Current folder: $path',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _Notice(text: _error!, icon: Icons.error_outline),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                style: focusRing,
                onPressed: path == null || _saving ? null : () => _choose(path),
                icon: const Icon(Icons.check),
                label: const Text('Use this folder'),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: list == null
                    ? (_error != null
                          ? const SizedBox.shrink()
                          : Semantics(
                              label: 'Loading the folders',
                              child: const Center(
                                child: CircularProgressIndicator(),
                              ),
                            ))
                    // A new key per folder: the list is rebuilt, so its autofocus applies again.
                    : ListView(
                        key: ValueKey(path),
                        padding: const EdgeInsets.all(12),
                        children: [
                          if (path != null)
                            _FolderRow(
                              label: list.parent == null
                                  ? 'Up: all drives'
                                  : 'Up: ${list.parent}',
                              icon: Icons.arrow_upward,
                              autofocus: list.folders.isEmpty,
                              onPressed: () => _open(list.parent),
                            ),
                          for (final (i, folder) in list.folders.indexed)
                            _FolderRow(
                              label: folder.name,
                              position: '${i + 1} of ${list.folders.length}',
                              icon: Icons.folder_outlined,
                              autofocus: i == 0,
                              onPressed: () => _open(folder.path),
                            ),
                          if (list.folders.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('This folder has no sub folder.'),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.label,
    this.position,
    required this.icon,
    required this.autofocus,
    required this.onPressed,
  });

  final String label;

  /// Its place among the folders, spoken after the name: « 2 of 5 ». Null for « Up ».
  final String? position;
  final IconData icon;
  final bool autofocus;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: FocusableCard(
        label: [label, ?position].join(', '),
        autofocus: autofocus,
        onPressed: onPressed,
        child: Row(
          children: [
            Icon(icon),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The WebDAV form of the POC, the "network share" kind until #89 reworks it. Pops true once saved.
class _SharePage extends StatefulWidget {
  const _SharePage({required this.client, required this.initialUrl});

  final DaemonClient client;
  final String initialUrl;

  @override
  State<_SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<_SharePage> {
  late final _url = TextEditingController(text: widget.initialUrl);
  final _user = TextEditingController();
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final url = _url.text.trim();
    final host = Uri.tryParse(url)?.host ?? '';
    try {
      await widget.client.addSource(
        url,
        name: host.isEmpty ? 'WebDAV share' : host, // no name field yet (#89)
        username: _user.text,
        password: _password.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: FocusTraversalGroup(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Add a WebDAV source',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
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
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    _Notice(text: _error!, icon: Icons.error_outline),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    style: focusRing,
                    onPressed: _connect,
                    child: const Text('Connect'),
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

/// A message written out with an icon, read by a screen reader as soon as it appears.
class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

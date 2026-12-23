import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_style.dart';
import 'speech.dart';
import 'theme.dart';

/// The steps that add a source: its kind, then for a local folder its content and the folder, for a
/// network share the [SharePage]. True once the daemon saved one (its index then runs on the daemon).
Future<bool> showAddSource(
  BuildContext context,
  DaemonClient client, {
  required String defaultShareUrl,
}) async {
  final navigator = Navigator.of(context);
  final kind = await showDvlDialog<String>(
    context,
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
        builder: (_) => SharePage(client: client, initialUrl: defaultShareUrl),
      ),
    );
    return added ?? false;
  }
  if (!context.mounted) return false;
  final content = await showDvlDialog<String>(
    context,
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

  /// How often the progress is asked again while a source is being scanned, or its information
  /// fetched.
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

  /// Bumped by each reading and each scan started: a reading that a newer one replaced writes nothing.
  var _reads = 0;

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
    final read = ++_reads;
    _poll?.cancel();
    try {
      final sources = await widget.client.sources();
      final progress = {
        for (final s in sources) s.id: await widget.client.indexProgress(s.id),
      };
      if (!mounted || read != _reads) return;
      _announceEnds(sources, _progress, progress);
      setState(() {
        _sources = sources;
        _progress = progress;
        _loadError = null;
      });
      if (progress.values.any((p) => p.indexing || p.enriching)) {
        _poll = Timer(widget.pollEvery, _load);
      }
    } on DaemonException catch (e) {
      if (mounted && read == _reads) setState(() => _loadError = e.message);
    }
  }

  /// Says what ended since the [before] reading: a scan, the information that follows it. In one
  /// announcement, as a second one would cut the first.
  void _announceEnds(
    List<Source> sources,
    Map<String, IndexProgress> before,
    Map<String, IndexProgress> now,
  ) {
    final ends = <String>[];
    for (final source in sources) {
      final (old, current) = (before[source.id], now[source.id]!);
      if (old == null || current.indexing) continue;
      if (!old.indexing && (!old.enriching || current.enriching)) continue;
      ends.add(
        [
          source.name,
          if (old.indexing) _scanState(current).$2,
          if (_informationState(current) case (_, final text)?) text,
        ].join('. '),
      );
    }
    if (ends.isNotEmpty) announce(context, ends.join('. '));
  }

  /// Scans [source] again. Its row writes the scan running, so the start is only announced.
  Future<void> _scan(Source source) async {
    setState(() => _feedback = null);
    try {
      final started = await widget.client.startIndex(source.id);
      if (!mounted) return;
      _reads++; // a reading on its way may say that the scan before is done
      setState(() => _progress = {..._progress, source.id: started});
      announce(context, 'The scan of ${source.name} has started.');
    } on DaemonException catch (e) {
      if (!mounted) return;
      // `conflict`: started meanwhile from somewhere else. The list then shows it.
      final text = e.code == 'conflict'
          ? '${source.name} is already being scanned: wait for the end of this scan.'
          : e.message;
      setState(() => _feedback = (text: text, failed: true));
    }
    await _load();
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
    final confirmed = await showDvlDialog<bool>(
      context,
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
                  style: DvlTheme.of(context).text.screenTitle,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                autofocus: true,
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
                            onPressed: _load,
                            child: const Text('Retry'),
                          ),
                        ],
                      )
                    : sources == null
                    ? const Center(child: LoadingSign('Loading the sources'))
                    : sources.isEmpty
                    ? const Text('No source yet: the library is empty.')
                    : ListView(
                        children: [
                          for (final (i, s) in sources.indexed)
                            _SourceRow(
                              source: s,
                              position: '${i + 1} of ${sources.length}',
                              progress: _progress[s.id],
                              onScan: () => _scan(s),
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

/// The state of the scan of a source, in words and with an icon.
(IconData, String) _scanState(IndexProgress? progress) => switch (progress) {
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

/// The state of the information (synopses, posters) of a source, in words and with an icon. Null when
/// there is nothing to say: the scan it follows is not over, or no information is missing.
(IconData, String)? _informationState(IndexProgress? progress) {
  if (progress == null || progress.indexing) return null;
  return switch (progress.enrichment) {
    Enrichment(state: 'running') => (
      Icons.cloud_download_outlined,
      'Fetching the information and the posters…',
    ),
    Enrichment(state: 'done') => (
      Icons.check_circle_outline,
      'Information and posters up to date',
    ),
    Enrichment(state: 'no_token', left: > 0) => (
      Icons.key_off_outlined,
      'Information missing: no TMDB token is set, so the films and series keep the names of their '
          'files. Set the token as the user guide explains, start DVL again, then choose Scan again.',
    ),
    Enrichment(state: 'token_refused') => (
      Icons.block,
      'Information missing: TMDB refused the token of DVL, so nothing new can be fetched. Install '
          'the latest version of DVL, or check your personal TMDB token if you set one, then choose '
          'Scan again.',
    ),
    Enrichment(state: 'unavailable' || 'failed') => (
      Icons.cloud_off_outlined,
      'Information incomplete: some of it could not be fetched from TMDB. Check the internet '
          'connection, then choose Scan again later.',
    ),
    _ => null,
  };
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.source,
    required this.position,
    required this.progress,
    required this.onScan,
    required this.onRemove,
  });

  final Source source;

  /// Its place in the list, spoken with the button: « 1 of 2 ».
  final String position;
  final IndexProgress? progress;
  final VoidCallback onScan;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final text = DvlTheme.of(context).text;
    final last = source.lastScanAt;
    // The videos of an extension have no address to show and are removed with it (#463).
    final fromExtension = source.kind == 'extension';
    final (kindIcon, about) = switch (source.kind) {
      'local' => (Icons.folder_outlined, 'Local folder · ${source.url}'),
      'extension' => (
        Icons.extension,
        'Videos of an extension · removed with the extension',
      ),
      _ => (Icons.lan, 'Network share · ${source.url}'),
    };
    final lastScan = last == null
        ? 'Never scanned completely'
        : 'Last scan: ${last.toLocal().toString().substring(0, 16)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(kindIcon),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(source.name, style: text.label),
                Text(about),
                for (final (icon, state) in [
                  _scanState(progress),
                  ?_informationState(progress),
                ])
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon),
                      const SizedBox(width: 8),
                      Expanded(child: Text(state)),
                    ],
                  ),
                Text(lastScan, style: text.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // The name of the source is in the spoken label, not only in the tooltip: NVDA on Windows
          // does not read a tooltip.
          Tooltip(
            message: 'Scan ${source.name} again',
            excludeFromSemantics: true,
            child: OutlinedButton.icon(
              // Unavailable while a scan runs, it keeps the focus: the app navigates with the arrows
              // (`NavigationMode.directional`), where a disabled button can still be focused.
              onPressed: progress?.indexing ?? false ? null : onScan,
              icon: const Icon(Icons.refresh),
              label: Text(
                'Scan again',
                semanticsLabel: 'Scan ${source.name} again, $position',
              ),
            ),
          ),
          if (!fromExtension) ...[
            const SizedBox(width: 12),
            Tooltip(
              message: 'Remove ${source.name}',
              excludeFromSemantics: true,
              child: OutlinedButton.icon(
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline),
                label: Text(
                  'Remove',
                  semanticsLabel: 'Remove ${source.name}, $position',
                ),
              ),
            ),
          ],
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
      semanticLabel: 'Remove $name?',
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
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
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
      semanticLabel: title,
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
                onPressed: () => Navigator.of(context).pop(choice.key),
                child: Text(choice.value),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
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
                  style: DvlTheme.of(context).text.screenTitle,
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  path == null
                      ? 'Current folder: none, pick a drive'
                      : 'Current folder: $path',
                  style: DvlTheme.of(context).text.body,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _Notice(text: _error!, icon: Icons.error_outline),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: path == null || _saving ? null : () => _choose(path),
                icon: const Icon(Icons.check),
                label: const Text('Use this folder'),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: list == null
                    ? (_error != null
                          ? const SizedBox.shrink()
                          : const Center(
                              child: LoadingSign('Loading the folders'),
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
              child: Text(label, style: DvlTheme.of(context).text.labelSmall),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where a refusal is written: next to the field to fix, which then takes the focus.
enum _ShareField { address, login, name }

/// Adds a network share (ui-spec T31): its address, an optional login, a name and what it holds, a
/// connection test, then Add. The daemon checks the share in both cases (`POST /sources/check`, then
/// `POST /sources`). A refusal is written next to the field to fix and in the outcome line with its
/// icon, and announced at once. Pops true once the daemon saved the share.
class SharePage extends StatefulWidget {
  const SharePage({super.key, required this.client, required this.initialUrl});

  final DaemonClient client;

  /// Prefilled: the address of the demo share.
  final String initialUrl;

  /// The longest name the daemon accepts (`SourceIn.name` in `mediad/api/app.py`).
  static const nameMaxLength = 64;

  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<SharePage> {
  // shortcut: plain text fields, so typing needs a physical keyboard; the on-screen keyboard driven
  // by the arrows comes with #117.
  late final _url = TextEditingController(text: widget.initialUrl);
  final _user = TextEditingController();
  final _password = TextEditingController();
  late final _name = TextEditingController(text: _nameFrom(widget.initialUrl));
  final _focus = {for (final field in _ShareField.values) field: FocusNode()};
  final _passwordFocus = FocusNode();
  var _content = 'mixed';
  var _showPassword = false;

  /// The name follows the host of the address until the user types one.
  var _nameTyped = false;

  /// A second Enter must not add the share twice.
  var _busy = false;

  /// While the share is being added, Cancel and Back do not close the page: the daemon would still
  /// save it, and the list behind would not know.
  var _adding = false;

  /// The last outcome, written with its icon under the buttons.
  ({IconData icon, String text})? _outcome;

  /// The field the last refusal is about, and its explanation.
  ({_ShareField field, String text})? _refusal;

  static const _title = 'Add a network share';

  @override
  void initState() {
    super.initState();
    _url.addListener(() {
      if (!_nameTyped) _name.text = _nameFrom(_url.text);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _announce(_title);
    });
  }

  @override
  void dispose() {
    for (final controller in [_url, _user, _password, _name]) {
      controller.dispose();
    }
    for (final node in [..._focus.values, _passwordFocus]) {
      node.dispose();
    }
    super.dispose();
  }

  static String _nameFrom(String url) {
    final host = Uri.tryParse(url.trim())?.host ?? '';
    return host.length > SharePage.nameMaxLength
        ? host.substring(0, SharePage.nameMaxLength)
        : host;
  }

  void _announce(String text, {bool assertive = false}) => announce(
    context,
    text,
    assertiveness: assertive ? Assertiveness.assertive : Assertiveness.polite,
  );

  /// Tests the connection, or adds the share when [add] (the daemon runs the same test first).
  Future<void> _run({required bool add}) async {
    if (_busy) return;
    final url = _url.text.trim();
    final name = _name.text.trim();
    if (url.isEmpty) {
      return _refuse(
        _ShareField.address,
        Icons.error_outline,
        'Type the address of the share, for example http://192.168.1.20:5005/media.',
      );
    }
    if (name.isEmpty) {
      return _refuse(
        _ShareField.name,
        Icons.error_outline,
        'Type a name for the share, as the library will show it.',
      );
    }
    if (_password.text.isNotEmpty && _user.text.isEmpty) {
      return _refuse(
        _ShareField.login,
        Icons.error_outline,
        'Type the user name that goes with this password, or clear the password.',
      );
    }
    setState(() {
      _busy = true;
      _adding = add;
      _refusal = null;
      _outcome = (
        icon: Icons.sync,
        text: add ? 'Adding the share…' : 'Testing the connection…',
      );
    });
    try {
      final call = add ? widget.client.addSource : widget.client.checkSource;
      await call(
        url,
        name: name,
        content: _content,
        username: _user.text,
        password: _password.text,
      );
      if (!mounted) return;
      if (add) {
        Navigator.of(context).pop(true);
        return;
      }
      final text = _user.text.isEmpty
          ? 'The connection works: the share answers. It can be added.'
          : 'The connection works: the share accepts this login. It can be added.';
      setState(() => _outcome = (icon: Icons.check_circle_outline, text: text));
      _announce(text);
    } on DaemonException catch (e) {
      if (mounted) _refuseFor(e);
    } finally {
      if (mounted) setState(() => _busy = _adding = false);
    }
  }

  /// Says what to do for each way the daemon refuses a share (`docs/daemon/control-api.md`).
  void _refuseFor(DaemonException e) => switch (e.code) {
    'share_login_refused' => _refuse(
      _ShareField.login,
      Icons.lock_outline,
      'Login refused: the share refused this user name or password. Check them, and that this user '
      'may open the folder.',
    ),
    'source_unreachable' => _refuse(
      _ShareField.address,
      Icons.cloud_off_outlined,
      'Unreachable: the share does not answer. Check the address, and that the NAS is on and on the '
      'same network. An https address with a self-signed certificate is refused: use the http '
      'address of the NAS.',
    ),
    'not_a_share' => _refuse(
      _ShareField.address,
      Icons.folder_off_outlined,
      'Not a share: this address answers, but not as a WebDAV folder. Check the path of the shared '
      'folder, and that the WebDAV service of the NAS is on.',
    ),
    // A refused address (`invalid_body`): the daemon's sentence says what is wrong with it.
    'invalid_body' => _refuse(
      _ShareField.address,
      Icons.error_outline,
      'Address refused: ${e.message}.',
    ),
    // The daemon itself: its message already says what to do.
    _ => _refuse(null, Icons.error_outline, e.message),
  };

  void _refuse(_ShareField? field, IconData icon, String text) {
    setState(() {
      _outcome = (icon: icon, text: text);
      _refusal = field == null ? null : (field: field, text: text);
    });
    if (field != null) _focus[field]!.requestFocus();
    _announce(text, assertive: true);
  }

  String? _errorFor(_ShareField field) =>
      _refusal?.field == field ? _refusal!.text : null;

  @override
  Widget build(BuildContext context) {
    final text = DvlTheme.of(context).text;
    final outcome = _outcome;
    void add() => _run(add: true);
    return PopScope(
      canPop: !_adding,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _announce(
            'The share is being added: wait for the answer.',
            assertive: true,
          );
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 48),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: FocusTraversalGroup(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        headingLevel: 1,
                        child: Text(_title, style: text.screenTitle),
                      ),
                      const SizedBox(height: 32),
                      _ShareTextField(
                        label: 'Address',
                        hint: 'http://192.168.1.20:5005/media',
                        controller: _url,
                        focusNode: _focus[_ShareField.address]!,
                        autofocus: true,
                        errorText: _errorFor(_ShareField.address),
                        onSubmitted: add,
                      ),
                      const SizedBox(height: 24),
                      _ShareTextField(
                        label: 'User name (optional)',
                        controller: _user,
                        focusNode: _focus[_ShareField.login]!,
                        errorText: _errorFor(_ShareField.login),
                        onSubmitted: add,
                      ),
                      const SizedBox(height: 24),
                      _ShareTextField(
                        label: 'Password (optional)',
                        controller: _password,
                        focusNode: _passwordFocus,
                        obscureText: !_showPassword,
                        onSubmitted: add,
                      ),
                      const SizedBox(height: 24),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: DvlChip(
                          label: 'Show the password',
                          selected: _showPassword,
                          onSelected: () =>
                              setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                      const SizedBox(height: 24),
                      _ShareTextField(
                        label: 'Name',
                        controller: _name,
                        focusNode: _focus[_ShareField.name]!,
                        maxLength: SharePage.nameMaxLength,
                        errorText: _errorFor(_ShareField.name),
                        onChanged: () => _nameTyped = true,
                        onSubmitted: add,
                      ),
                      const SizedBox(height: 24),
                      Semantics(
                        header: true,
                        headingLevel: 2,
                        child: Text(
                          'What does this share hold?',
                          style: text.label,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: ScreenMeasures.chipGap,
                        runSpacing: ScreenMeasures.chipGap,
                        children: [
                          for (final (value, label) in const [
                            ('movies', 'Movies'),
                            ('series', 'Series'),
                            ('mixed', 'Movies and series'),
                          ])
                            DvlChip(
                              label: label,
                              selected: _content == value,
                              onSelected: () =>
                                  setState(() => _content = value),
                            ),
                        ],
                      ),
                      const SizedBox(height: 32),
                      Wrap(
                        spacing: 24,
                        runSpacing: 24,
                        children: [
                          DvlButton(
                            label: 'Cancel',
                            onPressed: () =>
                                Navigator.of(context).maybePop(false),
                          ),
                          DvlButton(
                            label: 'Test the connection',
                            icon: Icons.network_check,
                            onPressed: () => _run(add: false),
                          ),
                          DvlButton(
                            label: 'Add the share',
                            icon: Icons.add,
                            primary: true,
                            onPressed: add,
                          ),
                        ],
                      ),
                      if (outcome != null) ...[
                        const SizedBox(height: 24),
                        // Announced by _announce: not a live region, or it would be read twice.
                        Row(
                          children: [
                            Icon(outcome.icon),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(outcome.text, style: text.body),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A text field of the share form, with the focus ring of ui-spec 6.1 around it and its error
/// written under it (in the error colour, and in words).
class _ShareTextField extends StatelessWidget {
  const _ShareTextField({
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    this.hint,
    this.autofocus = false,
    this.obscureText = false,
    this.maxLength,
    this.errorText,
    this.onChanged,
  });

  final String label;
  final String? hint;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool autofocus;
  final bool obscureText;
  final int? maxLength;
  final String? errorText;
  final VoidCallback? onChanged;

  /// Enter in the field: adds the share.
  final VoidCallback onSubmitted;

  static const _radius = 4.0; // the default of OutlineInputBorder

  /// The label sits across the top edge of a filled field: the ring leaves it this room.
  static const _labelRoom = 6.0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: focusNode,
      builder: (context, field) => FocusRing(
        focused: focusNode.hasFocus,
        radius: _radius,
        child: Padding(
          padding: const EdgeInsets.only(top: _labelRoom),
          child: field,
        ),
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        obscureText: obscureText,
        maxLength: maxLength,
        onChanged: onChanged == null ? null : (_) => onChanged!(),
        onSubmitted: (_) => onSubmitted(),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
          errorText: errorText,
          errorMaxLines: 4,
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

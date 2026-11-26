import 'dart:async';

import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'poster_grid.dart';
import 'sources_page.dart';
import 'speech.dart';

/// What a library section lists.
enum LibraryKind {
  movies('Movies', 'movies', Icons.movie_outlined),
  series('Series', 'series', Icons.tv_outlined);

  const LibraryKind(this.title, this.noun, this.icon);

  /// The screen title.
  final String title;

  /// In a sentence: « No movies yet ».
  final String noun;

  /// The type icon of a poster without an image.
  final IconData icon;
}

/// Measures of the states of a section (ui-spec 6.13), in pixels of the 1920 × 1080 design canvas.
// shortcut: not scaled to the screen height and not read from the theme yet, like the app shell (#174).
abstract final class _StateMeasures {
  static const iconSize = 96.0;
  static const alertIconSize = 28.0;
  static const alertEdge = 3.0;
  static const alertRadius = 18.0;
  static const alertPadding = 28.0;
  static const gap = 24.0;
  static const skeletons = 14; // two rows on the canvas
}

/// The Movies or the Series section (screens T05 and T07): the screen title, then the poster grid,
/// or the state that stands for it: loading, sources still being indexed, empty, or an error.
class LibrarySection extends StatefulWidget {
  const LibrarySection({
    super.key,
    required this.client,
    required this.kind,
    required this.sourcesChanged,
    required this.onSourcesChanged,
    this.onOpen,
    this.speak,
    this.defaultShareUrl = 'http://127.0.0.1:8080/media',
    this.pollEvery = const Duration(seconds: 1),
  });

  final DaemonClient client;
  final LibraryKind kind;

  /// Notifies when a source was added or removed anywhere in the app: the section reads the library
  /// again.
  final Listenable sourcesChanged;

  /// Called after this section added a source or opened the sources page.
  final VoidCallback onSourcesChanged;

  /// Enter on a poster. Null: the posters cannot be opened yet.
  final ValueChanged<CatalogueItem>? onOpen;
  final Speak? speak;

  /// The share URL proposed when adding a network source.
  final String defaultShareUrl;

  /// How often the progress of a running index is read.
  final Duration pollEvery;

  @override
  State<LibrarySection> createState() => _LibrarySectionState();
}

sealed class _State {
  const _State();
}

class _Loading extends _State {
  const _Loading();
}

/// No item yet, and a source is being indexed.
class _Indexing extends _State {
  const _Indexing(this.found);

  final int found;
}

class _Empty extends _State {
  const _Empty({required this.hasSources});

  final bool hasSources;
}

class _Failed extends _State {
  const _Failed(this.message);

  final String message;
}

class _Ready extends _State {
  const _Ready(this.first);

  final CataloguePage first;
}

class _LibrarySectionState extends State<LibrarySection> {
  _State _state = const _Loading();
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    widget.sourcesChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.sourcesChanged.removeListener(_load);
    _poll?.cancel();
    super.dispose();
  }

  PageLoader get _list => switch (widget.kind) {
    LibraryKind.movies => widget.client.movies,
    LibraryKind.series => widget.client.series,
  };

  /// Reads the first page, and whether a source is still being indexed: its items only reach the
  /// catalogue at the end of the index, so the section reads the library again then.
  Future<void> _load() async {
    _poll?.cancel();
    if (_state is _Failed) setState(() => _state = const _Loading());
    try {
      final first = await _list(offset: 0, limit: gridPageSize);
      final sources = await widget.client.sources();
      final indexing = await _indexing(sources);
      if (!mounted) return;
      setState(() {
        _state = switch ((first.total, indexing)) {
          (> 0, _) => _Ready(first),
          (_, final found?) => _Indexing(found),
          _ => _Empty(hasSources: sources.isNotEmpty),
        };
      });
      if (indexing != null) _poll = Timer(widget.pollEvery, _check);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _state = _Failed(e.message));
    }
  }

  /// The files found so far by the indexes that run, or null when none runs.
  Future<int?> _indexing(List<Source> sources) async {
    int? found;
    for (final source in sources) {
      final progress = await widget.client.indexProgress(source.id);
      if (progress.state == 'running') found = (found ?? 0) + progress.found;
    }
    return found;
  }

  Future<void> _check() async {
    try {
      final found = await _indexing(await widget.client.sources());
      if (!mounted) return;
      if (found == null) {
        _load(); // the index is over: its items are in the catalogue now
        return;
      }
      if (_state is _Indexing) setState(() => _state = _Indexing(found));
      _poll = Timer(widget.pollEvery, _check);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _state = _Failed(e.message));
    }
  }

  Future<void> _addSource() async {
    final added = await showAddSource(
      context,
      widget.client,
      defaultShareUrl: widget.defaultShareUrl,
    );
    if (added) widget.onSourcesChanged();
  }

  Future<void> _openSources() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SourcesPage(
          client: widget.client,
          defaultShareUrl: widget.defaultShareUrl,
        ),
      ),
    );
    widget.onSourcesChanged();
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenTitle(kind.title),
        const SizedBox(height: _StateMeasures.gap),
        Expanded(
          child: switch (_state) {
            _Loading() => _Waiting(text: 'Loading the ${kind.noun}…'),
            _Indexing(:final found) => _Waiting(
              text: 'Indexing the sources: $found files found so far…',
            ),
            _Empty(:final hasSources) => _EmptyState(
              kind: kind,
              hasSources: hasSources,
              onAdd: _addSource,
            ),
            _Failed(:final message) => Align(
              alignment: Alignment.topLeft,
              child: _Alert(
                message: message,
                onRetry: _load,
                onSources: _openSources,
              ),
            ),
            _Ready(:final first) => PosterGrid(
              first: first,
              load: _list,
              icon: kind.icon,
              onOpen: widget.onOpen,
              speak: widget.speak,
            ),
          },
        ),
      ],
    );
  }
}

/// Loading or indexing (ui-spec 6.13, E02): plain skeleton posters and a sentence that says what
/// happens, read out once by the screen reader. Never a spinner alone.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            text,
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: _StateMeasures.gap),
        Expanded(
          child: ClipRect(
            child: ExcludeSemantics(
              child: Wrap(
                spacing: PosterMeasures.columnGap,
                runSpacing: PosterMeasures.rowGap,
                children: [
                  for (var i = 0; i < _StateMeasures.skeletons; i++)
                    Container(
                      width: PosterMeasures.width,
                      height: PosterMeasures.height,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(
                          PosterMeasures.radius,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Nothing to list (ui-spec 6.13, E01): what is missing, and the one action that fixes it, focused.
class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.kind,
    required this.hasSources,
    required this.onAdd,
  });

  final LibraryKind kind;
  final bool hasSources;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            kind.icon,
            size: _StateMeasures.iconSize,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: _StateMeasures.gap),
          Semantics(
            header: true,
            headingLevel: 2,
            child: Text(
              hasSources ? 'No ${kind.noun} yet' : 'The library is empty',
              style: theme.textTheme.headlineLarge?.copyWith(
                color: colors.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: _StateMeasures.gap),
          Text(
            hasSources
                ? 'Your sources hold no ${kind.noun}. Add a folder or a network share that does.'
                : 'Add a folder of this computer or a network share.',
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: _StateMeasures.gap),
          DvlButton(
            label: 'Add a source',
            icon: Icons.add,
            primary: true,
            autofocus: true,
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

/// The library cannot be read (ui-spec 6.13, E03): what happened and what to do, announced at once;
/// Retry has the focus.
class _Alert extends StatelessWidget {
  const _Alert({
    required this.message,
    required this.onRetry,
    required this.onSources,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSources;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(_StateMeasures.alertPadding),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(_StateMeasures.alertRadius),
        border: Border.all(
          color: colors.error,
          width: _StateMeasures.alertEdge,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            container: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: _StateMeasures.alertIconSize,
                      color: colors.error,
                    ),
                    const SizedBox(width: ScreenMeasures.buttonIconGap),
                    Text(
                      'The library cannot be shown',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colors.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: _StateMeasures.gap),
                Text(
                  '$message Retry, or check the sources.',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: _StateMeasures.gap),
          Wrap(
            spacing: _StateMeasures.gap,
            runSpacing: _StateMeasures.gap,
            children: [
              DvlButton(
                label: 'Retry',
                icon: Icons.refresh,
                primary: true,
                autofocus: true,
                onPressed: onRetry,
              ),
              DvlButton(
                label: 'Sources',
                icon: Icons.folder_open,
                onPressed: onSources,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A notifier the app shell owns: [notify] tells every section that the sources changed.
class SourcesChanged extends ChangeNotifier {
  void notify() => notifyListeners();
}

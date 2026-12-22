import 'dart:async';

import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'detail_page.dart' show Attribution;
import 'poster_grid.dart';
import 'sources_page.dart';
import 'theme.dart';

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
abstract final class _StateMeasures {
  static const iconSize = 96.0;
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
    this.routes,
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

  /// Tells when a page pushed above the section closes (a movie page, the player): the library is
  /// read again, in place, as the states of its posters may have changed. Null: it is not.
  final RouteObserver<PageRoute<void>>? routes;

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

/// What the daemon still does to the library.
typedef _Work = ({int? found, bool enriching});

class _LibrarySectionState extends State<LibrarySection> with RouteAware {
  _State _state = const _Loading();
  Timer? _poll;

  /// The TMDB notice, once a page of the grid carries TMDB data.
  String? _attribution;

  /// Bumped by each read of the library: a read, or a check of the index, that a newer read
  /// replaced writes nothing and polls no more.
  var _reads = 0;

  @override
  void initState() {
    super.initState();
    widget.sourcesChanged.addListener(_load);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context) case final PageRoute<void> route) {
      widget.routes?.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    widget.sourcesChanged.removeListener(_load);
    widget.routes?.unsubscribe(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didPopNext() => _load();

  PageLoader get _list => switch (widget.kind) {
    LibraryKind.movies => widget.client.movies,
    LibraryKind.series => widget.client.series,
  };

  /// A page of the grid after the first one.
  Future<CataloguePage> _page({required int offset, required int limit}) async {
    final read = _reads;
    final page = await _list(offset: offset, limit: limit);
    if (_attribution == null && page.attribution != null && _current(read)) {
      setState(() => _attribution = page.attribution);
    }
    return page;
  }

  /// Reads the first page, and what the daemon still does to the library: the items of a source only
  /// reach the catalogue at the end of its index, and their posters at the end of the enrichment that
  /// follows, so the section reads the library again at each of these ends.
  Future<void> _load() async {
    final read = ++_reads;
    _poll?.cancel();
    if (_state is _Failed) setState(() => _state = const _Loading());
    try {
      final first = await _list(offset: 0, limit: gridPageSize);
      final sources = await widget.client.sources();
      final work = await _work(sources);
      if (!_current(read)) return;
      setState(() {
        _attribution = first.attribution;
        _state = switch ((first.total, work.found)) {
          (> 0, _) => _Ready(first),
          (_, final found?) => _Indexing(found),
          _ => _Empty(hasSources: sources.isNotEmpty),
        };
      });
      if (work.found != null || work.enriching) _checkLater(read, work);
    } on DaemonException catch (e) {
      if (_current(read)) setState(() => _state = _Failed(e.message));
    }
  }

  /// Whether [read] is still the latest read of a mounted section.
  bool _current(int read) => mounted && read == _reads;

  /// The files found so far by the indexes that run, or null when none runs, and whether the
  /// information of a source is being fetched.
  Future<_Work> _work(List<Source> sources) async {
    int? found;
    var enriching = false;
    for (final source in sources) {
      final progress = await widget.client.indexProgress(source.id);
      if (progress.indexing) found = (found ?? 0) + progress.found;
      enriching = enriching || progress.enriching;
    }
    return (found: found, enriching: enriching);
  }

  void _checkLater(int read, _Work before) =>
      _poll = Timer(widget.pollEvery, () => _check(read, before));

  Future<void> _check(int read, _Work before) async {
    try {
      final work = await _work(await widget.client.sources());
      if (!_current(read)) return;
      final indexed = before.found != null && work.found == null;
      if (indexed || before.enriching && !work.enriching) {
        _load(); // the items, or their posters, are in the catalogue now
        return;
      }
      if ((_state, work.found) case (_Indexing(), final found?)) {
        setState(() => _state = _Indexing(found));
      }
      _checkLater(read, work);
    } on DaemonException catch (e) {
      if (_current(read)) setState(() => _state = _Failed(e.message));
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
              child: ErrorAlert(
                title: 'The library cannot be shown',
                message: '$message Retry, or check the sources.',
                actions: [
                  DvlButton(
                    label: 'Retry',
                    icon: Icons.refresh,
                    primary: true,
                    autofocus: true,
                    onPressed: _load,
                  ),
                  DvlButton(
                    label: 'Sources',
                    icon: Icons.folder_open,
                    onPressed: _openSources,
                  ),
                ],
              ),
            ),
            _Ready(:final first) => PosterGrid(
              first: first,
              load: _page,
              icon: kind.icon,
              headers: widget.client.authHeaders,
              onOpen: widget.onOpen,
            ),
          },
        ),
        // Under the grid, not at its end: it would only show after the last row.
        if (_attribution case final notice? when _state is _Ready)
          Attribution(notice),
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
    final color = DvlTheme.of(context).color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            text,
            style: DvlTheme.of(context).text.body
                .copyWith(color: color(ColorRole.textSecondary)),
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
                        color: color(ColorRole.surface2),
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
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            kind.icon,
            size: _StateMeasures.iconSize,
            color: color(ColorRole.textSecondary),
          ),
          const SizedBox(height: _StateMeasures.gap),
          Semantics(
            header: true,
            headingLevel: 2,
            child: Text(
              hasSources ? 'No ${kind.noun} yet' : 'The library is empty',
              style: text.sectionTitle,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: _StateMeasures.gap),
          Text(
            hasSources
                ? 'Your sources hold no ${kind.noun}. Add a folder or a network share that does.'
                : 'Add a folder of this computer or a network share.',
            style: text.body,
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

/// A notifier the app shell owns: [notify] tells every section that the sources changed.
class SourcesChanged extends ChangeNotifier {
  void notify() => notifyListeners();
}

import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'app_shell.dart' show ShellSection;
import 'components.dart';
import 'daemon_client.dart';
import 'detail_page.dart' show Attribution;
import 'event_link.dart';
import 'player_link.dart';
import 'poster_row.dart';
import 'theme.dart';
import 'resume_dialog.dart';
import 'speech.dart';
import 'watch_marks.dart';
import 'widget_band.dart';

/// How many posters a row of the home screen shows at most.
const homeRowLimit = 20;

/// Between two rows, in pixels of the 1920 × 1080 design canvas.
const _rowGap = 24.0;

/// How often the progress of a running index is read.
const _indexPoll = Duration(seconds: 1);

/// The home screen (screen T04): « Continue watching », what the active profile stopped in the middle
/// of, « Recently added », the movies and series that entered the library last, then a row per
/// section, each with the entry that opens it.
///
/// The arrows stay in the rows: Left and Right move in a row (Left from its first poster goes to the
/// menu), Up and Down go to the row above or below that has something to focus, on the element it
/// had focused last. The first row that has something to focus takes the initial focus.
///
/// The rows are read again, in place, when the active profile changes, when a source is added or
/// removed and once its index ends, and when a page above Home closes (the player or a detail page:
/// the progress and the « Watched » marks may have changed).
///
/// The cards of the extensions ([WidgetBand]) come after « Recently added », or first when the theme
/// hides it, as a row of their own for Up and Down. They are read with the rows, and again each time
/// Home is shown.
class HomeSection extends StatefulWidget {
  const HomeSection({
    super.key,
    required this.client,
    required this.profileId,
    required this.sourcesChanged,
    required this.onPlay,
    required this.onOpenMovie,
    required this.onOpenSeries,
    required this.onOpenSection,
    required this.onLeftEdge,
    this.changes,
    this.routes,
  });

  final DaemonClient client;

  /// The active profile: « Continue watching » is its own. Another one reads the rows again.
  final int profileId;

  /// Notifies when a source was added or removed: the rows are read again, and once more when the
  /// index it started ends.
  final Listenable sourcesChanged;

  /// What changes on the daemon ([EventLink.changes]): the cards of the extensions are read again.
  final Stream<DaemonChange>? changes;

  /// Tells when a page pushed above Home closes. Null: the rows are not read again then.
  final RouteObserver<PageRoute<void>>? routes;

  /// Enter on « Continue watching », once « Resume » or « Start over » is chosen: plays from there.
  final PlayFrom onPlay;

  /// Enter on a movie or a series of a row.
  final ValueChanged<CatalogueItem> onOpenMovie;
  final ValueChanged<CatalogueItem> onOpenSeries;

  /// Enter on the entry of a section row: opens it, as its menu entry does.
  final ValueChanged<ShellSection> onOpenSection;

  /// Left from the first element of a row.
  final VoidCallback onLeftEdge;

  @override
  State<HomeSection> createState() => _HomeSectionState();
}

// The rows and their order come from the theme (DvlTheme.homeRows). The slot of the extension widgets
// goes after « Recently added » (`docs/desktop/home-screen.md`): without a card, it is neither drawn
// nor focused.

/// The slot of the extension widgets, a band of Home as each [HomeRow] is.
enum _Slot { widgets }

class _HomeSectionState extends State<HomeSection> with RouteAware {
  final _content = <HomeRow, RowContent>{
    HomeRow.resume: const RowLoading('Loading what you were watching…'),
    HomeRow.recent: const RowLoading('Loading the latest additions…'),
    HomeRow.movies: const RowLoading('Loading the movies…'),
    HomeRow.series: const RowLoading('Loading the series…'),
  };

  /// One node around each band (a row, or the slot of the widgets), to know which one has the focus.
  final _rows = <Object, FocusNode>{
    for (final band in <Object>[...HomeRow.values, _Slot.widgets])
      band: FocusNode(
        debugLabel: 'Home row ${band is Enum ? band.name : band}',
        canRequestFocus: false,
        skipTraversal: true,
      ),
  };

  /// The element each band had focused when Up or Down left it.
  final _left = <Object, FocusNode>{};

  /// The cards of the extensions, and why the last action of one failed (by extension id).
  var _widgets = const <HomeWidget>[];
  final _failures = <String, String>{};

  /// The number of the last reading of the cards started, and of the one shown: several can run at
  /// once, and one started earlier than the one shown is dropped.
  var _widgetsAsked = 0, _widgetsShown = 0;

  /// Whether Home was shown at the last look: the cards are read again when it is shown again.
  bool? _visible;

  StreamSubscription<DaemonChange>? _changes;

  /// Every row was read once. Until then nothing here takes the focus: the entries of the sections
  /// that are there from the start would take it before the first poster (the initial focus).
  var _read = false;

  /// The next reading of the index progress, while an index or its enrichment runs.
  Timer? _indexWatch;

  /// The resume dialog is open: a reading of the rows (an index that ends, a source that changes)
  /// waits for it to close, so the poster that opened it is still there to get the focus back
  /// (ui-spec 8). [_reloadWaiting]: one is waiting.
  var _asking = false, _reloadWaiting = false;

  @override
  void initState() {
    super.initState();
    widget.sourcesChanged.addListener(_onSourcesChanged);
    // Out of sight, the cards wait: they are read when Home is shown again.
    _changes = widget.changes
        ?.where((change) => change == DaemonChange.widgets)
        .listen((_) {
          if (_visible ?? false) _loadWidgets();
        });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context) case final PageRoute<void> route) {
      widget.routes?.subscribe(this, route);
    }
    // The first reading, and another one when a new theme shows other rows.
    if (!listEquals(_order, _shown)) _loadAll();
    // The app shell keeps the sections it hid; their tickers stop meanwhile.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && _visible == false) _loadWidgets();
    _visible = visible;
  }

  @override
  void didUpdateWidget(HomeSection old) {
    super.didUpdateWidget(old);
    if (widget.profileId != old.profileId) {
      _left.clear(); // the positions belonged to the rows of the other profile
      _loadAll();
    }
  }

  @override
  void dispose() {
    widget.sourcesChanged.removeListener(_onSourcesChanged);
    _changes?.cancel();
    widget.routes?.unsubscribe(this);
    _indexWatch?.cancel();
    for (final node in _rows.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// A page above Home closed: the player may have saved a new resume point, or marked a media
  /// watched, so every row is read again, in place.
  @override
  void didPopNext() => _loadAll();

  void _onSourcesChanged() {
    _loadAll();
    _followIndex();
  }

  /// The items of an index reach the catalogue only when it ends, and their posters when the
  /// enrichment that follows ends: while one runs, its progress is read every second, and the rows
  /// are read again at each of these ends.
  // shortcut: the daemon publishes no event for the end of an index, nor for a profile change; with
  // `/ws/events`, these readings would go.
  Future<void> _followIndex({
    bool wasIndexing = false,
    bool wasEnriching = false,
  }) async {
    _indexWatch?.cancel();
    try {
      var indexing = false, enriching = false;
      for (final source in await widget.client.sources()) {
        final progress = await widget.client.indexProgress(source.id);
        indexing = indexing || progress.indexing;
        enriching = enriching || progress.enriching;
      }
      if (!mounted) return;
      if (indexing || enriching) {
        _indexWatch = Timer(
          _indexPoll,
          () => _followIndex(wasIndexing: indexing, wasEnriching: enriching),
        );
      }
      if (wasIndexing && !indexing || wasEnriching && !enriching) _loadAll();
    } on DaemonException {
      // The rows say it when they are read; the end of the index is then not followed.
    }
  }

  /// Every row is read at the start; later, in place: each keeps what it shows until its answer, so
  /// the focus stays where it is.
  void _loadAll() {
    final shown = _shown = _order;
    _reloadWaiting = _asking;
    if (_asking) return;
    _loadWidgets();
    // Only the rows the theme shows: a hidden row that fails or hangs must not hold the first focus.
    if (shown.contains(HomeRow.resume)) _loadResume();
    if (shown.contains(HomeRow.recent)) _loadRecent();
    for (final row in [HomeRow.movies, HomeRow.series]) {
      if (shown.contains(row)) _loadSection(row);
    }
  }

  /// The rows the last reading was for.
  List<HomeRow>? _shown;

  void _show(HomeRow row, RowContent content) {
    if (!mounted) return;
    final hadFocus = _rows[row]!.hasFocus;
    setState(() {
      _content[row] = content;
      _read = _read || _order.every((row) => _contentOf(row) is! RowLoading);
    });
    if (!hadFocus) return;
    // The focused element may go with the old content (« Retry » once the row is read). Flutter
    // would then focus the element focused before it, in another row: it is asked for this row
    // instead, after the frame and before Flutter applies its choice.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_focusRow(row)) _focusFirstRow();
    });
  }

  /// Reads the cards of the extensions; they replace the others in place, so the focus stays on its
  /// card or button. When that one went, the band (or the first row) gets the focus. A daemon that
  /// does not answer keeps the cards shown.
  Future<void> _loadWidgets() async {
    final reading = ++_widgetsAsked;
    final List<HomeWidget> cards;
    try {
      cards = await widget.client.widgets();
    } on DaemonException {
      return; // shortcut: not said on screen; the next reading may bring them
    }
    if (!mounted || reading < _widgetsShown) return;
    _widgetsShown = reading;
    final hadFocus = _rows[_Slot.widgets]!.hasFocus;
    setState(() {
      _widgets = cards;
      _failures.removeWhere(
        (id, _) => !cards.any((card) => card.extensionId == id),
      );
    });
    if (!hadFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _rows[_Slot.widgets]!.hasFocus) return;
      if (!_focusRow(_Slot.widgets)) _focusFirstRow();
    });
  }

  /// Enter on a button of a card: the action runs, then the card is read again (the daemon asked
  /// the extension for it before answering) and read out. The focus stays on the button.
  Future<void> _runAction(HomeWidget card, WidgetBlock action) async {
    final id = card.extensionId;
    try {
      await widget.client.runWidgetAction(id, action.actionId!);
      _failures.remove(id);
    } on DaemonException catch (e) {
      if (!mounted) return;
      final failure = '${action.label} did not work: ${e.message}';
      setState(() => _failures[id] = failure);
      announce(context, failure);
      return;
    }
    await _loadWidgets();
    if (!mounted) return;
    final now = _widgets.where((c) => c.extensionId == id).firstOrNull;
    if (now != null) announce(context, widgetSpoken(now));
  }

  Future<void> _loadResume() async {
    try {
      final resume = await widget.client.continueWatching(limit: homeRowLimit);
      _show(
        HomeRow.resume,
        resume.items.isEmpty
            ? const RowEmpty(
                'Nothing to continue yet: a movie or an episode stopped before its end shows here.',
              )
            : RowPosters([
                for (final entry in resume.items) _resumePoster(entry),
              ], attribution: resume.attribution),
      );
    } on DaemonException catch (e) {
      _show(
        HomeRow.resume,
        e.code == 'no_active_profile'
            ? const RowEmpty(
                'No profile is chosen yet: once one is, what it stopped in the middle shows here.',
              )
            : RowFailed(e.message, _loadResume),
      );
    }
  }

  Future<void> _loadRecent() async {
    try {
      final [movies, series] = await Future.wait([
        widget.client.movies(offset: 0, limit: homeRowLimit, newestFirst: true),
        widget.client.series(offset: 0, limit: homeRowLimit, newestFirst: true),
      ]);
      final recent = _newestFirst(movies.items, series.items);
      _show(
        HomeRow.recent,
        recent.isEmpty
            ? const RowEmpty(
                'The library is empty: add a source in Settings, and its movies and series show here.',
              )
            : RowPosters([
                for (final (item, isSeries) in recent)
                  _cataloguePoster(item, isSeries: isSeries, sayKind: true),
              ], attribution: movies.attribution ?? series.attribution),
      );
    } on DaemonException catch (e) {
      _show(HomeRow.recent, RowFailed(e.message, _loadRecent));
    }
  }

  /// The first movies or series by title, as in their section, and the entry to the section.
  Future<void> _loadSection(HomeRow row) async {
    final isSeries = row == HomeRow.series;
    final (noun, section) = isSeries
        ? ('series', ShellSection.series)
        : ('movies', ShellSection.movies);
    final all = RowLink(
      'All $noun',
      section.icon,
      () => widget.onOpenSection(section),
    );
    try {
      final list = isSeries ? widget.client.series : widget.client.movies;
      final page = await list(offset: 0, limit: homeRowLimit);
      _show(
        row,
        page.items.isEmpty
            ? RowEmpty(
                'No $noun yet: add a source that holds some in Settings, and they show here.',
                link: RowLink(
                  'Open ${section.label}',
                  section.icon,
                  all.onOpen,
                ),
              )
            : RowPosters(
                [
                  for (final item in page.items)
                    _cataloguePoster(item, isSeries: isSeries, sayKind: false),
                ],
                total: page.total,
                link: all,
                attribution: page.attribution,
              ),
      );
    } on DaemonException catch (e) {
      _show(row, RowFailed(e.message, () => _loadSection(row)));
    }
  }

  /// The rows of the sections that are not built yet: what they will hold, and the entry to them.
  RowContent _comingSoon(ShellSection section, String text) => RowEmpty(
    text,
    link: RowLink(
      'Open ${section.label}',
      section.icon,
      () => widget.onOpenSection(section),
    ),
  );

  RowContent _contentOf(HomeRow row) => switch (row) {
    HomeRow.music => _comingSoon(
      ShellSection.music,
      'No music yet: the albums and artists of your sources show here once DVL plays music.',
    ),
    HomeRow.podcasts => _comingSoon(
      ShellSection.podcasts,
      'No podcasts yet: the podcasts you follow show here once DVL has podcasts.',
    ),
    HomeRow.extensions => _comingSoon(
      ShellSection.extensions,
      'No extensions yet: the extensions you install show here once DVL takes extensions.',
    ),
    _ => _content[row]!,
  };

  /// The movies and the series, each newest first, as one list newest first, [homeRowLimit] long.
  static List<(CatalogueItem, bool)> _newestFirst(
    List<CatalogueItem> movies,
    List<CatalogueItem> series,
  ) {
    final never = DateTime.utc(0);
    final merged = <(CatalogueItem, bool)>[];
    var (m, s) = (0, 0);
    while (merged.length < homeRowLimit &&
        (m < movies.length || s < series.length)) {
      final movieFirst =
          s == series.length ||
          (m < movies.length &&
              !(movies[m].addedAt ?? never).isBefore(
                series[s].addedAt ?? never,
              ));
      merged.add(movieFirst ? (movies[m++], false) : (series[s++], true));
    }
    return merged;
  }

  RowPoster _resumePoster(ResumeEntry entry) {
    final title = [
      entry.title,
      if (entry.isEpisode) 'S${entry.season} E${entry.episode}',
      ?entry.episodeTitle,
    ].join(' · ');
    return RowPoster(
      title: title,
      label: [
        entry.title,
        if (entry.year != null) '${entry.year}',
        if (entry.isEpisode) ...[
          'season ${entry.season} episode ${entry.episode}',
          ?entry.episodeTitle,
        ] else
          'movie',
        ?spokenState(entry.watch),
      ].join(', '),
      icon: entry.isEpisode ? Icons.tv_outlined : Icons.movie_outlined,
      image: entry.poster,
      progress: entry.watch,
      onOpen: () => _resume(entry, title),
    );
  }

  /// Asks whether to resume [entry] or start it over, then plays it from there.
  Future<void> _resume(ResumeEntry entry, String title) async {
    _asking = true;
    final start = await chooseStart(
      context,
      title: title,
      progress: entry.watch,
    );
    _asking = false;
    if (!mounted) return;
    if (start == null) {
      // Closed: the focus is back on the poster, the rows waiting are read from there. Played, they
      // are read when the player closes ([didPopNext]).
      if (_reloadWaiting) _loadAll();
      return;
    }
    widget.onPlay(
      NowPlaying(
        title: title,
        kind: entry.isEpisode ? 'episode' : 'movie',
        mediaId: '${entry.mediaId}',
      ),
      entry.streamUrl,
      start,
    );
  }

  /// [sayKind] in a row that mixes movies and series, whose icon shows the kind on screen.
  RowPoster _cataloguePoster(
    CatalogueItem item, {
    required bool isSeries,
    required bool sayKind,
  }) => RowPoster(
    title: item.title,
    label: [
      item.title,
      if (item.year != null) '${item.year}',
      if (sayKind) isSeries ? 'series' : 'movie',
      ?spokenState(item.progress),
    ].join(', '),
    icon: isSeries ? Icons.tv_outlined : Icons.movie_outlined,
    image: item.poster,
    progress: item.progress,
    onOpen: () =>
        isSeries ? widget.onOpenSeries(item) : widget.onOpenMovie(item),
  );

  /// The arrows inside the rows; see [HomeSection].
  void _move(DirectionalFocusIntent intent) {
    // Only the bands are under these actions: one of them has the focus.
    final order = _bands;
    final from = order.firstWhere((band) => _rows[band]!.hasFocus);
    switch (intent.direction) {
      case TraversalDirection.left || TraversalDirection.right:
        final targets = _targets(from);
        final at = targets.indexOf(FocusManager.instance.primaryFocus!);
        final to = at + (intent.direction == TraversalDirection.left ? -1 : 1);
        if (to < 0) {
          widget.onLeftEdge();
        } else if (to < targets.length) {
          targets[to].requestFocus();
        } // the last one: the focus stays
      case TraversalDirection.up || TraversalDirection.down:
        _left[from] = FocusManager.instance.primaryFocus!;
        final step = intent.direction == TraversalDirection.up ? -1 : 1;
        for (
          var i = order.indexOf(from) + step;
          i >= 0 && i < order.length;
          i += step
        ) {
          if (_focusRow(order[i])) return;
        }
        // Nothing beyond in Home: the screen around decides (the shell goes to its message above).
        if (step < 0) Actions.maybeInvoke(context, intent);
    }
  }

  /// The elements of [row] that take the focus, from left to right; in a card, its buttons follow it
  /// from top to bottom.
  List<FocusNode> _targets(Object row) =>
      _rows[row]!.traversalDescendants.toList()..sort(
        (a, b) => a.rect.left != b.rect.left
            ? a.rect.left.compareTo(b.rect.left)
            : a.rect.top.compareTo(b.rect.top),
      );

  /// Focuses the element [row] had focused last, or its first one. False when it has none.
  bool _focusRow(Object row) {
    final targets = _targets(row);
    final last = _left[row];
    final target = last != null && targets.contains(last)
        ? last
        : targets.firstOrNull;
    target?.requestFocus();
    return target != null;
  }

  void _focusFirstRow() => _order.any(_focusRow);

  /// The rows shown, from top to bottom, as the theme orders them.
  List<HomeRow> get _order => DvlTheme.of(context).homeRows;

  /// The rows and, when there is a card, the slot of the widgets after « Recently added » (first when
  /// the theme hides it).
  List<Object> get _bands {
    final rows = _order;
    if (_widgets.isEmpty) return rows;
    return [...rows]..insert(rows.indexOf(HomeRow.recent) + 1, _Slot.widgets);
  }

  @override
  Widget build(BuildContext context) {
    // The initial focus, once every row is read: the first row that has a poster, or « Retry ». An
    // entry to a section does not count: with no poster at all, the focus stays on the menu.
    final first = _read
        ? _order
              .where(
                (row) => switch (_contentOf(row)) {
                  RowPosters() || RowFailed() => true,
                  _ => false,
                },
              )
              .firstOrNull
        : null;
    final attribution = _order
        .map(_contentOf)
        .whereType<RowPosters>()
        .map((row) => row.attribution)
        .nonNulls
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // shortcut: a screen title where the hero of ui-spec 6.10 goes (backdrop, « Resume »), not built.
        const ScreenTitle('Home'),
        Expanded(
          child: Actions(
            actions: {
              DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
                onInvoke: (intent) {
                  _move(intent);
                  return null;
                },
              ),
            },
            child: ExcludeFocus(
              excluding: !_read,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final row in _bands) ...[
                      const SizedBox(height: _rowGap),
                      Focus(
                        focusNode: _rows[row],
                        // Never focused itself: the title, the count and the posters keep their nodes.
                        includeSemantics: false,
                        child: row is HomeRow
                            ? _posterRow(row, first)
                            : WidgetBand(
                                widgets: _widgets,
                                imageHeaders: widget.client.authHeaders,
                                failures: _failures,
                                onAction: _runAction,
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        // Under the rows, not at their end: nothing there takes the focus, so it would stay out of view.
        if (attribution != null) Attribution(attribution),
      ],
    );
  }

  Widget _posterRow(HomeRow row, HomeRow? first) => PosterRow(
    title: switch (row) {
      HomeRow.resume => 'Continue watching',
      HomeRow.recent => 'Recently added',
      HomeRow.movies => 'Movies',
      HomeRow.series => 'Series',
      HomeRow.music => 'Music',
      HomeRow.podcasts => 'Podcasts',
      HomeRow.extensions => 'Extensions',
    },
    content: _contentOf(row),
    headers: widget.client.authHeaders,
    autofocus: row == first,
  );
}

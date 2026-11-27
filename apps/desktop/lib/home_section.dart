import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'player_link.dart';
import 'poster_row.dart';
import 'speech.dart';

/// How many posters a row of the home screen shows at most.
const homeRowLimit = 20;

/// Plays [media] from [url], from [start] on.
typedef PlayFrom = void Function(NowPlaying media, String url, Duration start);

/// Between two rows, in pixels of the 1920 × 1080 design canvas (#174 scales it).
const _rowGap = 24.0;

/// The home screen (screen T04): « Continue watching », what the active profile stopped in the middle
/// of, and « Recently added », the movies and series that entered the library last.
///
/// The arrows stay in the rows: Left and Right move in a row (Left from its first poster goes to the
/// menu), Up and Down go to the row above or below that has something to focus, on the element it
/// had focused last. The first row that has something to focus takes the initial focus.
class HomeSection extends StatefulWidget {
  const HomeSection({
    super.key,
    required this.client,
    required this.sourcesChanged,
    required this.onPlay,
    required this.onOpenMovie,
    required this.onOpenSeries,
    required this.onLeftEdge,
    this.speak,
  });

  final DaemonClient client;

  /// Notifies when a source was added or removed: the rows are read again.
  final Listenable sourcesChanged;

  /// Enter on « Continue watching »: plays from the resume point.
  final PlayFrom onPlay;

  /// Enter on a movie or a series of « Recently added ».
  final ValueChanged<CatalogueItem> onOpenMovie;
  final ValueChanged<CatalogueItem> onOpenSeries;

  /// Left from the first element of a row.
  final VoidCallback onLeftEdge;
  final Speak? speak;

  @override
  State<HomeSection> createState() => _HomeSectionState();
}

/// The rows, from top to bottom.
enum _Row { resume, recent }

class _HomeSectionState extends State<HomeSection> {
  final _content = <_Row, RowContent>{
    _Row.resume: const RowLoading('Loading what you were watching…'),
    _Row.recent: const RowLoading('Loading the latest additions…'),
  };

  /// One node around each row, to know which row has the focus.
  final _rows = {
    for (final row in _Row.values)
      row: FocusNode(
        debugLabel: 'Home row ${row.name}',
        canRequestFocus: false,
        skipTraversal: true,
      ),
  };

  /// The element each row had focused when Up or Down left it.
  final _left = <_Row, FocusNode>{};

  @override
  void initState() {
    super.initState();
    widget.sourcesChanged.addListener(_loadAll);
    _loadAll();
  }

  @override
  void dispose() {
    widget.sourcesChanged.removeListener(_loadAll);
    for (final node in _rows.values) {
      node.dispose();
    }
    super.dispose();
  }

  // shortcut: read again when a source is added or removed only; after an index, a change of profile
  // and the return from the player, with #285.
  void _loadAll() {
    _loadResume();
    _loadRecent();
  }

  void _show(_Row row, RowContent content) {
    if (!mounted) return;
    final hadFocus = _rows[row]!.hasFocus;
    setState(() => _content[row] = content);
    if (!hadFocus) return;
    // The focused element may go with the old content (« Retry » once the row is read). Flutter
    // would then focus the element focused before it, in another row: it is asked for this row
    // instead, after the frame and before Flutter applies its choice.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_focusRow(row)) _focusFirstRow();
    });
  }

  /// [again]: « Retry », whose alert stays until the answer, so the focus stays in the row.
  Future<void> _loadResume({bool again = false}) async {
    if (!again) {
      _show(_Row.resume, const RowLoading('Loading what you were watching…'));
    }
    try {
      final entries = await widget.client.continueWatching(limit: homeRowLimit);
      _show(
        _Row.resume,
        entries.isEmpty
            ? const RowEmpty(
                'Nothing to continue yet: a movie or an episode stopped before its end shows here.',
              )
            : RowPosters([for (final entry in entries) _resumePoster(entry)]),
      );
    } on DaemonException catch (e) {
      _show(
        _Row.resume,
        e.code == 'no_active_profile'
            ? const RowEmpty(
                'No profile is chosen yet: once one is, what it stopped in the middle shows here.',
              )
            : RowFailed(e.message, () => _loadResume(again: true)),
      );
    }
  }

  Future<void> _loadRecent({bool again = false}) async {
    if (!again) {
      _show(_Row.recent, const RowLoading('Loading the latest additions…'));
    }
    try {
      final [movies, series] = await Future.wait([
        widget.client.movies(offset: 0, limit: homeRowLimit, newestFirst: true),
        widget.client.series(offset: 0, limit: homeRowLimit, newestFirst: true),
      ]);
      final recent = _newestFirst(movies.items, series.items);
      _show(
        _Row.recent,
        recent.isEmpty
            ? const RowEmpty(
                'The library is empty: add a source in Settings, and its movies and series show here.',
              )
            : RowPosters([
                for (final (item, isSeries) in recent)
                  _recentPoster(item, isSeries: isSeries),
              ]),
      );
    } on DaemonException catch (e) {
      _show(_Row.recent, RowFailed(e.message, () => _loadRecent(again: true)));
    }
  }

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
    final left = entry.timeLeft;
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
        'in progress',
        if (left != null) _timeLeft(left),
      ].join(', '),
      icon: entry.isEpisode ? Icons.tv_outlined : Icons.movie_outlined,
      progress: entry.progress,
      // shortcut: resumes without asking; the choice « Resume » or « Start over » comes with #297.
      onOpen: () => widget.onPlay(
        NowPlaying(
          title: title,
          kind: entry.isEpisode ? 'episode' : 'movie',
          mediaId: '${entry.mediaId}',
        ),
        entry.streamUrl,
        entry.resumeAt,
      ),
    );
  }

  RowPoster _recentPoster(CatalogueItem item, {required bool isSeries}) =>
      RowPoster(
        title: item.title,
        label: [
          item.title,
          if (item.year != null) '${item.year}',
          isSeries ? 'series' : 'movie',
        ].join(', '),
        icon: isSeries ? Icons.tv_outlined : Icons.movie_outlined,
        onOpen: () =>
            isSeries ? widget.onOpenSeries(item) : widget.onOpenMovie(item),
      );

  /// The arrows inside the rows; see [HomeSection].
  void _move(DirectionalFocusIntent intent) {
    // Only the rows are under these actions: one of them has the focus.
    final from = _Row.values.firstWhere((row) => _rows[row]!.hasFocus);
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
          var i = from.index + step;
          i >= 0 && i < _Row.values.length;
          i += step
        ) {
          if (_focusRow(_Row.values[i])) return;
        }
      // Nothing to focus beyond: the focus stays.
    }
  }

  /// The elements of [row] that take the focus, from left to right.
  List<FocusNode> _targets(_Row row) =>
      _rows[row]!.traversalDescendants.toList()
        ..sort((a, b) => a.rect.left.compareTo(b.rect.left));

  /// Focuses the element [row] had focused last, or its first one. False when it has none.
  bool _focusRow(_Row row) {
    final targets = _targets(row);
    final last = _left[row];
    final target = last != null && targets.contains(last)
        ? last
        : targets.firstOrNull;
    target?.requestFocus();
    return target != null;
  }

  void _focusFirstRow() => _Row.values.any(_focusRow);

  @override
  Widget build(BuildContext context) {
    // The initial focus, once every row is read: the first row that has something to focus.
    final settled = _content.values.every((content) => content is! RowLoading);
    final first = settled
        ? _Row.values
              .where(
                (row) =>
                    _content[row] is RowPosters || _content[row] is RowFailed,
              )
              .firstOrNull
        : null;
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
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final row in _Row.values) ...[
                    const SizedBox(height: _rowGap),
                    Focus(
                      focusNode: _rows[row],
                      // Never focused itself: the title, the count and the posters keep their nodes.
                      includeSemantics: false,
                      child: PosterRow(
                        title: switch (row) {
                          _Row.resume => 'Continue watching',
                          _Row.recent => 'Recently added',
                        },
                        content: _content[row]!,
                        autofocus: row == first,
                        speak: widget.speak,
                      ),
                    ),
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

/// « 9 minutes left », « 1 hour 32 minutes left », « less than a minute left ».
String _timeLeft(Duration left) {
  final minutes = (left.inSeconds / 60).ceil();
  if (minutes < 1) return 'less than a minute left';
  String count(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';
  final (hours, rest) = (minutes ~/ 60, minutes % 60);
  final parts = [
    if (hours > 0) count(hours, 'hour'),
    if (rest > 0) count(rest, 'minute'),
  ];
  return '${parts.join(' ')} left';
}

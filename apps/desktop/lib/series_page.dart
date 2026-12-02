import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'detail_page.dart';
import 'focus_style.dart';
import 'player_link.dart';
import 'resume_dialog.dart';
import 'speech.dart';
import 'watch_marks.dart';

/// Measures of the episode rows, in pixels of the 1920 × 1080 design canvas (`docs/design/ui-spec.md`,
/// 6.8).
// shortcut: not scaled to the screen height and not read from the theme yet, like the app shell (#174).
abstract final class _RowMeasures {
  static const listWidth = 1048.0; // the panel of the setting rows
  static const height = 78.0;
  static const withTextHeight = 108.0;
  static const radius = 16.0;
  static const padding = 28.0;
  static const gap = 10.0;
  static const textGap = 6.0;
  static const textLines = 2;
  static const synopsisLines =
      3; // of the series, as in the home hero: the episodes come next
}

/// The page of a series (screen T08): the header of a detail page, then its seasons and the episodes
/// of the season chosen. The specials (season 0) come after the other seasons; a series with one
/// season shows its episodes at once. Each episode shows its state; the focus starts on the one to
/// continue: the first one in progress, else the first one not watched. Enter on an episode plays it;
/// on one stopped in the middle it first asks « Resume » or « Start over » ([chooseStart]). Back
/// returns to the grid, on its poster.
///
/// The episodes are read again when a page above it closes (the player): their states follow.
// shortcut: the page opens on the first season, even when the episode to continue is in another one;
// the runtime of an episode is not in the catalogue yet.
class SeriesPage extends StatefulWidget {
  const SeriesPage({
    super.key,
    required this.client,
    required this.series,
    required this.onPlay,
    this.routes,
    this.speak,
  });

  final DaemonClient client;

  /// The poster it was opened from: its title and year show while the details load.
  final CatalogueItem series;
  final PlayFrom onPlay;

  /// Tells when a page pushed above this one closes. Null: the episodes are read once.
  final RouteObserver<PageRoute<void>>? routes;

  /// Built-in speech synthesis: reads the season or the episode that gets the focus. Null: silent.
  final Speak? speak;

  @override
  State<SeriesPage> createState() => _SeriesPageState();
}

class _SeriesPageState extends State<SeriesPage> with RouteAware {
  SeriesDetail? _detail;
  String? _error;

  /// The seasons in the order shown: the regular ones, then the specials.
  var _seasons = <SeasonSummary>[];
  SeasonSummary? _season;

  /// The episodes of each season read so far, and the seasons whose episodes could not be read.
  final _episodes = <int, SeasonEpisodes>{};
  final _episodeErrors = <int, String>{};

  /// The focus node of each season chip: Up from the first episode goes to the chosen season.
  final _chips = <int, FocusNode>{};

  @override
  void initState() {
    super.initState();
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
    widget.routes?.unsubscribe(this);
    for (final node in _chips.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// The player closed: the episodes of the season shown are read again, in place, so the focus
  /// stays on its row.
  @override
  void didPopNext() {
    if (_season case final season?) _readEpisodes(season);
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final detail = await widget.client.seriesDetail(widget.series.id);
      if (!mounted) return;
      final seasons = [
        ...detail.seasons.where((s) => s.number > 0),
        ...detail.seasons.where((s) => s.number == 0),
      ];
      setState(() {
        _detail = detail;
        _seasons = seasons;
      });
      if (seasons.isNotEmpty) _select(seasons.first);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _select(SeasonSummary season) async {
    setState(() {
      _season = season;
      _episodeErrors.remove(season.id);
    });
    if (!_episodes.containsKey(season.id)) await _readEpisodes(season);
  }

  Future<void> _readEpisodes(SeasonSummary season) async {
    try {
      final episodes = await widget.client.episodes(season.id);
      if (mounted) setState(() => _episodes[season.id] = episodes);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _episodeErrors[season.id] = e.message);
    }
  }

  /// Plays [episode]; one stopped in the middle asks first whether to resume it or start it over.
  Future<void> _play(SeasonSummary season, EpisodeItem episode) async {
    final title = [
      _detail?.title ?? widget.series.title,
      'S${season.number} E${episode.number}',
      ?episode.title,
    ].join(' · ');
    final start = await chooseStart(
      context,
      title: title,
      progress: episode.progress,
      speak: widget.speak,
    );
    if (start == null || !mounted) return;
    widget.onPlay(
      NowPlaying(title: title, kind: 'episode', mediaId: '${episode.mediaId}'),
      episode.streamUrl,
      start,
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final error = _error;
    final regular = _seasons.where((s) => s.number > 0).length;
    final season = _season;
    final attribution =
        detail?.attribution ?? _episodes[season?.id]?.attribution;
    return DetailFrame(
      backdrop: detail?.backdrop,
      headers: widget.client.authHeaders,
      children: [
        DetailHeader(
          title: widget.series.title,
          year: widget.series.year,
          detail: detail,
          icon: Icons.tv_outlined,
          headers: widget.client.authHeaders,
          length: switch (regular) {
            0 => null,
            1 => '1 season',
            _ => '$regular seasons',
          },
          overviewLines: _RowMeasures.synopsisLines,
        ),
        const SizedBox(height: DetailMeasures.gap),
        if (error != null)
          ErrorAlert(
            title: 'The series cannot be shown',
            message: '$error Retry, or go back to the series.',
            actions: [
              DvlButton(
                label: 'Retry',
                icon: Icons.refresh,
                primary: true,
                autofocus: true,
                onPressed: _load,
              ),
              DvlButton(
                label: 'Back',
                icon: Icons.arrow_back,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          )
        else if (detail == null)
          const Waiting('Loading the seasons…')
        else
          ..._seasonsAndEpisodes(season),
        if (attribution != null) Attribution(attribution),
      ],
    );
  }

  List<Widget> _seasonsAndEpisodes(SeasonSummary? season) {
    final episodes = _episodes[season?.id];
    final error = _episodeErrors[season?.id];
    return [
      if (_seasons.length > 1)
        Padding(
          // Room for the ring of a focused chip.
          padding: const EdgeInsets.all(FocusRing.extent),
          child: Wrap(
            spacing: ScreenMeasures.chipGap,
            runSpacing: ScreenMeasures.chipGap,
            children: [
              for (final s in _seasons)
                DvlChip(
                  label: _seasonName(s),
                  selected: s == season,
                  onSelected: () => _select(s),
                  focusNode: _chips[s.id] ??= FocusNode(
                    debugLabel: 'Season ${s.number}',
                  ),
                  onFocused: () => widget.speak?.call(
                    s == season
                        ? '${_seasonName(s)}, selected'
                        : _seasonName(s),
                  ),
                ),
            ],
          ),
        ),
      switch ((error, episodes)) {
        (final error?, _) => ErrorAlert(
          title: 'The episodes cannot be shown',
          message: '$error Retry, or choose another season.',
          actions: [
            DvlButton(
              label: 'Retry',
              icon: Icons.refresh,
              primary: true,
              autofocus: true,
              onPressed: () => _select(season!),
            ),
          ],
        ),
        (_, null) => const Waiting('Loading the episodes…'),
        (_, final episodes?) => _EpisodeList(
          episodes: episodes.items,
          onPlay: (episode) => _play(season!, episode),
          onUpFromFirst: _seasons.length > 1
              ? () => _chips[season!.id]?.requestFocus()
              : null,
          speak: widget.speak,
        ),
      },
    ];
  }

  static String _seasonName(SeasonSummary season) =>
      season.title ??
      (season.number == 0 ? 'Specials' : 'Season ${season.number}');
}

/// The episodes of a season, one row each; the episode to continue has the focus when the page opens.
class _EpisodeList extends StatefulWidget {
  const _EpisodeList({
    required this.episodes,
    required this.onPlay,
    this.onUpFromFirst,
    this.speak,
  });

  final List<EpisodeItem> episodes;
  final ValueChanged<EpisodeItem> onPlay;

  /// Up on the first episode. Null: the default move.
  final VoidCallback? onUpFromFirst;
  final Speak? speak;

  @override
  State<_EpisodeList> createState() => _EpisodeListState();
}

class _EpisodeListState extends State<_EpisodeList> {
  final _first = FocusNode(debugLabel: 'First episode');

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  void _move(DirectionalFocusIntent intent) {
    final up = widget.onUpFromFirst;
    if (intent.direction == TraversalDirection.up &&
        _first.hasPrimaryFocus &&
        up != null) {
      // The default move would take the chip closest to the middle of the row.
      up();
      return;
    }
    // The page decides: the next row, or a scroll at the end of the list.
    Actions.maybeInvoke(context, intent);
  }

  /// The first episode in progress, else the first one not watched, else the first one.
  static int _toContinue(List<EpisodeItem> episodes) {
    final started = episodes.indexWhere((e) => e.progress.inProgress);
    if (started >= 0) return started;
    final next = episodes.indexWhere((e) => !e.progress.watched);
    return next >= 0 ? next : 0;
  }

  @override
  Widget build(BuildContext context) {
    final episodes = widget.episodes;
    final initial = _toContinue(episodes);
    return Actions(
      actions: {DirectionalFocusIntent: _MoveAction(_move)},
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: _RowMeasures.listWidth + 2 * FocusRing.extent,
        ),
        child: Padding(
          // Room for the ring of the first and last rows.
          padding: const EdgeInsets.all(FocusRing.extent),
          child: Column(
            children: [
              for (final (i, episode) in episodes.indexed) ...[
                if (i > 0) const SizedBox(height: _RowMeasures.gap),
                _episodeRow(
                  episode,
                  i,
                  count: episodes.length,
                  autofocus: i == initial,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _episodeRow(
    EpisodeItem episode,
    int i, {
    required int count,
    required bool autofocus,
  }) {
    final number = 'Episode ${episode.number}';
    final title = episode.title;
    return _EpisodeRow(
      key: ValueKey(episode.id),
      node: i == 0 ? _first : null,
      name: title == null ? number : '$number · $title',
      label: [
        number,
        ?title,
        ?spokenState(episode.progress),
        '${i + 1} of $count',
      ].join(', '),
      text: episode.overview,
      progress: episode.progress,
      autofocus: autofocus,
      onPlay: () => widget.onPlay(episode),
      speak: widget.speak,
    );
  }
}

/// The arrows in the list of episodes; see [_EpisodeListState._move].
class _MoveAction extends Action<DirectionalFocusIntent> {
  _MoveAction(this.onMove);

  final ValueChanged<DirectionalFocusIntent> onMove;

  @override
  void invoke(DirectionalFocusIntent intent) => onMove(intent);
}

/// An episode (ui-spec 6.8 row): its number and title, its state, and its synopsis under them.
/// Announced with its number, its title and its state; the ring goes around the whole row.
class _EpisodeRow extends StatefulWidget {
  const _EpisodeRow({
    super.key,
    this.node,
    required this.name,
    required this.label,
    required this.text,
    required this.progress,
    required this.autofocus,
    required this.onPlay,
    this.speak,
  });

  final FocusNode? node;
  final String name;
  final String label;
  final String? text;
  final WatchProgress progress;
  final bool autofocus;
  final VoidCallback onPlay;
  final Speak? speak;

  @override
  State<_EpisodeRow> createState() => _EpisodeRowState();
}

class _EpisodeRowState extends State<_EpisodeRow> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = widget.text;
    final state = WatchState.of(widget.progress);
    return FocusableActionDetector(
      focusNode: widget.node,
      autofocus: widget.autofocus,
      mouseCursor: SystemMouseCursors.click,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPlay();
            return null;
          },
        ),
      },
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (!focused) return;
        widget.speak?.call(widget.label);
        // Just enough scroll to show the row with its ring.
        final box = context.findRenderObject()! as RenderBox;
        box.showOnScreen(
          rect: (Offset.zero & box.size).inflate(FocusRing.extent),
        );
      },
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        button: true,
        label: widget.label,
        onTap: widget.onPlay,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: widget.onPlay,
          child: FocusRing(
            focused: _focused,
            radius: _RowMeasures.radius,
            // The full width of the list: the ring is drawn at that width.
            child: Container(
              width: double.infinity,
              constraints: BoxConstraints(
                minHeight: text == null
                    ? _RowMeasures.height
                    : _RowMeasures.withTextHeight,
              ),
              padding: const EdgeInsets.all(_RowMeasures.padding),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(_RowMeasures.radius),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    widget.name,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (state != null) ...[
                    const SizedBox(height: _RowMeasures.textGap),
                    Wrap(
                      spacing: DetailMeasures.gap,
                      runSpacing: _RowMeasures.textGap,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        WatchBadge(state),
                        if (state == WatchState.inProgress)
                          WatchBar(widget.progress),
                      ],
                    ),
                  ],
                  if (text != null) ...[
                    const SizedBox(height: _RowMeasures.textGap),
                    Text(
                      text,
                      maxLines: _RowMeasures.textLines,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

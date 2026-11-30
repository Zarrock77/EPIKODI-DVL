import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_style.dart';
import 'player_link.dart';
import 'speech.dart';

/// Measures of the series page, in pixels of the 1920 × 1080 design canvas (`docs/design/ui-spec.md`,
/// 3.2, 6.8 and 6.10).
// shortcut: not scaled to the screen height and not read from the theme yet, like the app shell (#174).
abstract final class _PageMeasures {
  static const side = 96.0; // the margins of a full-screen screen
  static const top = 48.0;
  static const gap = 24.0;
  static const synopsisWidth = 800.0;
  static const synopsisLines = 3;
  static const listWidth = 1048.0; // the panel of the setting rows
  static const rowHeight = 78.0;
  static const rowWithTextHeight = 108.0;
  static const rowRadius = 16.0;
  static const rowPadding = 28.0;
  static const rowGap = 10.0;
  static const rowTextGap = 6.0;
  static const rowTextLines = 2;
}

/// Plays a media of the library from the URL that streams it.
typedef PlayMedia = void Function(NowPlaying media, String url);

/// The page of a series (screen T08): its title, year and synopsis, its seasons, and the episodes of the
/// season chosen. The specials (season 0) come after the other seasons; a series with one season shows
/// its episodes at once. Enter on an episode plays it; Back returns to the grid, on its poster.
// shortcut: no state on the episodes (in progress, watched) and the focus starts on the first episode,
// not on the one to continue: both come with the progress of the catalogue (#296, #289); the runtime
// of an episode is not in the catalogue yet. The page covers the menu of the app shell.
class SeriesPage extends StatefulWidget {
  const SeriesPage({
    super.key,
    required this.client,
    required this.series,
    required this.onPlay,
    this.speak,
  });

  final DaemonClient client;

  /// The poster it was opened from: its title and year show while the details load.
  final CatalogueItem series;
  final PlayMedia onPlay;

  /// Built-in speech synthesis: reads the season or the episode that gets the focus. Null: silent.
  final Speak? speak;

  @override
  State<SeriesPage> createState() => _SeriesPageState();
}

class _SeriesPageState extends State<SeriesPage> {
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
  void dispose() {
    for (final node in _chips.values) {
      node.dispose();
    }
    super.dispose();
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
    if (_episodes.containsKey(season.id)) return;
    try {
      final episodes = await widget.client.episodes(season.id);
      if (mounted) setState(() => _episodes[season.id] = episodes);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _episodeErrors[season.id] = e.message);
    }
  }

  void _play(SeasonSummary season, EpisodeItem episode) {
    final title = [
      _detail?.title ?? widget.series.title,
      'S${season.number} E${episode.number}',
      ?episode.title,
    ].join(' · ');
    widget.onPlay(
      NowPlaying(title: title, kind: 'episode', mediaId: '${episode.mediaId}'),
      episode.streamUrl,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final detail = _detail;
    final regular = _seasons.where((s) => s.number > 0).length;
    final facts = [
      if ((detail?.year ?? widget.series.year) case final year?) '$year',
      if (regular > 0) regular == 1 ? '1 season' : '$regular seasons',
    ];
    final overview = detail?.overview;
    final season = _season;
    final attribution =
        detail?.attribution ?? _episodes[season?.id]?.attribution;
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.fromLTRB(
          _PageMeasures.side,
          _PageMeasures.top,
          _PageMeasures.side,
          0,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              headingLevel: 1,
              child: Text(
                detail?.title ?? widget.series.title,
                style: theme.textTheme.displayLarge?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
            if (facts.isNotEmpty)
              Text(
                facts.join(' · '),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            if (overview != null) ...[
              const SizedBox(height: _PageMeasures.gap),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: _PageMeasures.synopsisWidth,
                ),
                child: Text(
                  overview,
                  maxLines: _PageMeasures.synopsisLines,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
            const SizedBox(height: _PageMeasures.gap),
            Expanded(
              child: switch ((_error, detail)) {
                (final error?, _) => Align(
                  alignment: Alignment.topLeft,
                  child: ErrorAlert(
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
                  ),
                ),
                (_, null) => const _Waiting('Loading the seasons…'),
                _ => _seasonsAndEpisodes(season),
              },
            ),
            if (attribution != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: _PageMeasures.gap,
                ),
                child: Text(
                  attribution,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _seasonsAndEpisodes(SeasonSummary? season) {
    final episodes = _episodes[season?.id];
    final error = _episodeErrors[season?.id];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
        Expanded(
          child: switch ((error, episodes)) {
            (final error?, _) => Align(
              alignment: Alignment.topLeft,
              child: ErrorAlert(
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
            ),
            (_, null) => const _Waiting('Loading the episodes…'),
            (_, final episodes?) => _EpisodeList(
              episodes: episodes.items,
              onPlay: (episode) => _play(season!, episode),
              onUpFromFirst: _seasons.length > 1
                  ? () => _chips[season!.id]?.requestFocus()
                  : null,
              speak: widget.speak,
            ),
          },
        ),
      ],
    );
  }

  static String _seasonName(SeasonSummary season) =>
      season.title ??
      (season.number == 0 ? 'Specials' : 'Season ${season.number}');
}

/// A sentence that says what is loading, read once by the screen reader. Never a spinner alone.
class _Waiting extends StatelessWidget {
  const _Waiting(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: theme.textTheme.titleLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The episodes of a season, one row each; the first one has the focus when the page opens.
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
    primaryFocus?.focusInDirection(intent.direction);
  }

  @override
  Widget build(BuildContext context) {
    final episodes = widget.episodes;
    return Actions(
      actions: {DirectionalFocusIntent: _MoveAction(_move)},
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: _PageMeasures.listWidth + 2 * FocusRing.extent,
          ),
          child: ListView.separated(
            // Room for the ring of the first and last rows.
            padding: const EdgeInsets.all(FocusRing.extent),
            itemCount: episodes.length,
            separatorBuilder: (_, _) =>
                const SizedBox(height: _PageMeasures.rowGap),
            itemBuilder: (context, i) {
              final episode = episodes[i];
              final number = 'Episode ${episode.number}';
              final title = episode.title;
              return _EpisodeRow(
                node: i == 0 ? _first : null,
                name: title == null ? number : '$number · $title',
                label: title == null ? number : '$number, $title',
                text: episode.overview,
                autofocus: i == 0,
                onPlay: () => widget.onPlay(episode),
                speak: widget.speak,
              );
            },
          ),
        ),
      ),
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

/// An episode (ui-spec 6.8 row): its number and title, and its synopsis under them. Announced with its
/// number and its title; the ring goes around the whole row.
class _EpisodeRow extends StatefulWidget {
  const _EpisodeRow({
    this.node,
    required this.name,
    required this.label,
    required this.text,
    required this.autofocus,
    required this.onPlay,
    this.speak,
  });

  final FocusNode? node;
  final String name;
  final String label;
  final String? text;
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
            radius: _PageMeasures.rowRadius,
            // The full width of the list: the ring is drawn at that width.
            child: Container(
              width: double.infinity,
              constraints: BoxConstraints(
                minHeight: text == null
                    ? _PageMeasures.rowHeight
                    : _PageMeasures.rowWithTextHeight,
              ),
              padding: const EdgeInsets.all(_PageMeasures.rowPadding),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(_PageMeasures.rowRadius),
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
                  if (text != null) ...[
                    const SizedBox(height: _PageMeasures.rowTextGap),
                    Text(
                      text,
                      maxLines: _PageMeasures.rowTextLines,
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

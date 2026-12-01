import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'player_link.dart';
import 'poster_grid.dart';
import 'speech.dart';
import 'watch_marks.dart';

/// Measures of the detail pages, in pixels of the 1920 × 1080 design canvas (`docs/design/ui-spec.md`,
/// 3.2, 6.2, 6.6 and 6.10).
// shortcut: not scaled to the screen height and not read from the theme yet, like the app shell (#174).
abstract final class DetailMeasures {
  static const side = 96.0; // the margins of a full-screen screen
  static const top = 48.0;
  static const bottom = 48.0;
  static const posterGap = 40.0;
  static const gap = 24.0;
  static const smallGap = 12.0;
  static const buttonGap = 20.0;
  static const textWidth = 800.0; // the synopsis of the home hero
  static const leftVeilWidth = 1300.0;
  static const leftVeilOpacity = 0.92;
  static const bottomVeilTop = 560.0;
  static const bottomVeilOpacity = 0.96;
}

/// The frame of a detail page (screens T06 and T08): the backdrop over the whole screen, under the
/// veils of the home hero (ui-spec 6.10) so that text never sits on the bare picture, and the
/// [children] in a column that scrolls. The page covers the menu of the app shell.
///
/// The arrows move the focus; Up or Down with nothing to focus that way scrolls the page instead, so
/// a long synopsis or cast can be read with the remote.
class DetailFrame extends StatefulWidget {
  const DetailFrame({
    super.key,
    required this.backdrop,
    required this.headers,
    required this.children,
  });

  /// The absolute URL of the backdrop; null: the plain background.
  final String? backdrop;

  /// The headers the daemon needs to give an image (its token).
  final Map<String, String> headers;
  final List<Widget> children;

  @override
  State<DetailFrame> createState() => _DetailFrameState();
}

class _DetailFrameState extends State<DetailFrame> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _move(DirectionalFocusIntent intent) {
    final moved = primaryFocus?.focusInDirection(intent.direction) ?? false;
    final down = intent.direction == TraversalDirection.down;
    if (moved || !(down || intent.direction == TraversalDirection.up)) return;
    final position = _scroll.position;
    final step = position.viewportDimension / 2;
    final to = (position.pixels + (down ? step : -step)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(to);
    } else {
      _scroll.animateTo(
        to,
        duration: PosterMeasures.scrollDuration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    final backdrop = widget.backdrop;
    Color veil(double opacity) => background.withValues(alpha: opacity);
    return Scaffold(
      body: Actions(
        actions: {DirectionalFocusIntent: _MoveAction(_move)},
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (backdrop != null) ...[
              Image.network(
                backdrop,
                headers: widget.headers,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                // Not in the cache of the daemon: the plain background.
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: DetailMeasures.leftVeilWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [veil(DetailMeasures.leftVeilOpacity), veil(0)],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: DetailMeasures.bottomVeilTop,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [veil(0), veil(DetailMeasures.bottomVeilOpacity)],
                    ),
                  ),
                ),
              ),
            ],
            SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(
                DetailMeasures.side,
                DetailMeasures.top,
                DetailMeasures.side,
                DetailMeasures.bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: widget.children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The arrows of a detail page; see [DetailFrame].
class _MoveAction extends Action<DirectionalFocusIntent> {
  _MoveAction(this.onMove);

  final ValueChanged<DirectionalFocusIntent> onMove;

  @override
  void invoke(DirectionalFocusIntent intent) => onMove(intent);
}

/// The top of a detail page, the same for a movie and a series: the poster, then the title (a
/// heading of level 1), a line of facts, the state, the [actions], the synopsis and the cast.
///
/// Without TMDB data it shows what the file name gave (the title and the year) and says that no
/// description is available. The rating and the state are written, never shown by a colour alone.
class DetailHeader extends StatelessWidget {
  const DetailHeader({
    super.key,
    required this.title,
    required this.year,
    required this.detail,
    required this.icon,
    required this.headers,
    this.length,
    this.progress = WatchProgress.none,
    this.actions = const [],
    this.overviewLines,
  });

  /// From the poster the page was opened from, until [detail] is read.
  final String title;
  final int? year;

  /// Null while it is read, or when it could not be.
  final TitleDetail? detail;

  /// The type icon of the poster without an image.
  final IconData icon;

  /// The headers the daemon needs to give an image (its token).
  final Map<String, String> headers;

  /// The runtime of a movie (« 1 h 32 ») or the seasons of a series (« 2 seasons »).
  final String? length;
  final WatchProgress progress;
  final List<Widget> actions;

  /// The most lines of the synopsis; null: all of it.
  final int? overviewLines;

  /// The line under the title: year, length, genres, age and rating, joined with « · » (ui-spec 12).
  List<String> get facts {
    final detail = this.detail;
    return [
      if ((detail?.year ?? year) case final year?) '$year',
      ?length,
      if (detail != null && detail.genres.isNotEmpty) detail.genres.join(', '),
      if (detail?.ageRating case final age?) age == 0 ? 'All ages' : '$age+',
      if (detail?.rating case final rating?)
        'Rated ${rating.toStringAsFixed(1)} out of 10',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final detail = this.detail;
    final facts = this.facts;
    final state = WatchState.of(progress);
    final overview = detail?.overview;
    final cast = detail?.cast ?? const [];
    final secondary = theme.textTheme.titleLarge?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DetailPoster(
          title: detail?.title ?? title,
          image: detail?.poster,
          icon: icon,
          headers: headers,
        ),
        const SizedBox(width: DetailMeasures.posterGap),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: DetailMeasures.textWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  headingLevel: 1,
                  child: Text(
                    detail?.title ?? title,
                    style: theme.textTheme.displayLarge?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
                if (facts.isNotEmpty) Text(facts.join(' · '), style: secondary),
                if (state != null) ...[
                  const SizedBox(height: DetailMeasures.smallGap),
                  // The badge and the bar are not read: this label says the same.
                  Semantics(
                    container: true,
                    label: _capitalized(spokenState(progress)!),
                    child: Wrap(
                      spacing: DetailMeasures.gap,
                      runSpacing: DetailMeasures.smallGap,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        WatchBadge(state),
                        if (state == WatchState.inProgress) WatchBar(progress),
                      ],
                    ),
                  ),
                ],
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: DetailMeasures.gap),
                  Wrap(
                    spacing: DetailMeasures.buttonGap,
                    runSpacing: DetailMeasures.buttonGap,
                    children: actions,
                  ),
                ],
                // Nothing to say before the details are read.
                if (detail != null) ...[
                  const SizedBox(height: DetailMeasures.gap),
                  if (overview != null)
                    Text(
                      overview,
                      maxLines: overviewLines,
                      overflow: overviewLines == null
                          ? null
                          : TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colors.onSurface,
                        height: 1.35,
                      ),
                    )
                  else
                    Text('No description available.', style: secondary),
                  if (cast.isNotEmpty) ...[
                    const SizedBox(height: DetailMeasures.gap),
                    Semantics(
                      header: true,
                      headingLevel: 2,
                      child: Text(
                        'Cast',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: DetailMeasures.smallGap),
                    Text(
                      [
                        for (final member in cast)
                          switch (member.character) {
                            final role? => '${member.name} ($role)',
                            null => member.name,
                          },
                      ].join(' · '),
                      style: secondary?.copyWith(height: 1.35),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _capitalized(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// The poster of a detail page, at the size of a grid poster: the large image the daemon keeps, or
/// the poster without image. Not read out: the title is the heading next to it.
class _DetailPoster extends StatelessWidget {
  const _DetailPoster({
    required this.title,
    required this.image,
    required this.icon,
    required this.headers,
  });

  final String title;
  final String? image;
  final IconData icon;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final placeholder = Poster(title: title, icon: icon);
    final image = this.image;
    return ExcludeSemantics(
      child: SizedBox(
        width: PosterMeasures.width,
        height: PosterMeasures.height,
        child: image == null
            ? placeholder
            : ClipRRect(
                borderRadius: BorderRadius.circular(PosterMeasures.radius),
                child: Image.network(
                  image,
                  headers: headers,
                  fit: BoxFit.cover,
                  // Not in the cache of the daemon: the poster without image.
                  errorBuilder: (_, _, _) => placeholder,
                ),
              ),
      ),
    );
  }
}

/// The TMDB notice, at the end of a page that shows TMDB data (ui-spec 12).
class Attribution extends StatelessWidget {
  const Attribution(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: DetailMeasures.gap),
      child: Text(
        text,
        style: theme.textTheme.bodyLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A sentence that says what is loading, read once by the screen reader. Never a spinner alone.
class Waiting extends StatelessWidget {
  const Waiting(this.text, {super.key});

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

/// The page of a movie (screen T06): its poster, backdrop and details, and « Play », or « Resume »
/// and « Start over » when the active profile stopped in the middle; the first one has the focus.
/// Back returns to the poster it was opened from.
///
/// The details are read again when a page above it closes (the player): the state follows.
class MoviePage extends StatefulWidget {
  const MoviePage({
    super.key,
    required this.client,
    required this.movie,
    required this.onPlay,
    this.routes,
    this.speak,
  });

  final DaemonClient client;

  /// The poster it was opened from: its title, year and state show at once, and it can be played
  /// before the details are read.
  final CatalogueItem movie;
  final PlayFrom onPlay;

  /// Tells when a page pushed above this one closes. Null: the details are read once.
  final RouteObserver<ModalRoute<void>>? routes;

  /// Built-in speech synthesis: reads the button that gets the focus. Null: silent.
  final Speak? speak;

  @override
  State<MoviePage> createState() => _MoviePageState();
}

class _MoviePageState extends State<MoviePage> with RouteAware {
  MovieDetail? _detail;
  String? _error;

  /// The title is read with the first button focused, as the screen is announced on arrival.
  var _announced = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context) case final route?) {
      widget.routes?.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    widget.routes?.unsubscribe(this);
    super.dispose();
  }

  /// The player closed: it may have saved a new resume point, or marked the movie watched.
  @override
  void didPopNext() => _load();

  /// Reads the details; the page keeps what it shows until the answer, so the focus stays.
  Future<void> _load() async {
    try {
      final detail = await widget.client.movieDetail(widget.movie.id);
      if (mounted) {
        setState(() {
          _detail = detail;
          _error = null;
        });
      }
    } on DaemonException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _play(Duration start) {
    final movie = widget.movie;
    widget.onPlay(
      NowPlaying(
        title: _detail?.title ?? movie.title,
        kind: 'movie',
        mediaId: '${_detail?.mediaId ?? movie.mediaId}',
      ),
      _detail?.streamUrl ?? movie.streamUrl!,
      start,
    );
  }

  void _focused(String label) {
    final title = _detail?.title ?? widget.movie.title;
    widget.speak?.call(_announced ? label : '$title. $label');
    _announced = true;
  }

  List<Widget> _actions(WatchProgress progress) {
    final resumeAt = progress.resumeAt;
    if (resumeAt == null) {
      return [
        DvlButton(
          label: 'Play',
          icon: Icons.play_arrow,
          primary: true,
          autofocus: true,
          onPressed: () => _play(Duration.zero),
          onFocused: () => _focused('Play'),
        ),
      ];
    }
    final resume = 'Resume at ${spokenDuration(resumeAt)}';
    return [
      DvlButton(
        label: 'Resume',
        semanticsLabel: resume,
        icon: Icons.play_arrow,
        primary: true,
        autofocus: true,
        onPressed: () => _play(resumeAt),
        onFocused: () => _focused(resume),
      ),
      DvlButton(
        label: 'Start over',
        icon: Icons.replay,
        onPressed: () => _play(Duration.zero),
        onFocused: () => _focused('Start over'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final error = _error;
    final movie = widget.movie;
    final progress = detail?.progress ?? movie.progress;
    final attribution = detail?.attribution;
    return DetailFrame(
      backdrop: detail?.backdrop,
      headers: widget.client.authHeaders,
      children: [
        DetailHeader(
          title: movie.title,
          year: movie.year,
          detail: detail,
          icon: Icons.movie_outlined,
          headers: widget.client.authHeaders,
          length: switch (detail?.runtime) {
            final runtime? => shortDuration(runtime),
            null => null,
          },
          progress: progress,
          actions: _actions(progress),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: DetailMeasures.gap),
            child: ErrorAlert(
              title: 'The details cannot be shown',
              message:
                  '$error The movie can still be played. Retry, or go back.',
              actions: [
                DvlButton(
                  label: 'Retry',
                  icon: Icons.refresh,
                  onPressed: _load,
                ),
              ],
            ),
          )
        else if (detail == null)
          const Padding(
            padding: EdgeInsets.only(top: DetailMeasures.gap),
            child: Waiting('Loading the details…'),
          ),
        if (attribution != null) Attribution(attribution),
      ],
    );
  }
}

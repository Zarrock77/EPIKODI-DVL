import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'poster_grid.dart';
import 'theme.dart';

/// Measures of a row of posters, in pixels of the 1920 × 1080 design canvas (`docs/design/ui-spec.md`,
/// 6.6 and 6.10).
abstract final class RowMeasures {
  /// Between two posters.
  static const posterGap = 24.0;

  /// Between the title of the row and its count.
  static const countGap = 24.0;

  /// Between a title and the text of an empty or loading row.
  static const textGap = 12.0;

  /// Skeletons of a loading row: as many as fit on the canvas.
  static const skeletons = 7;

  /// The height of the strip of posters, with room for the ring of a focused, grown poster.
  static const stripHeight =
      PosterMeasures.rowHeight + 2 * PosterMeasures.margin;
}

/// What a [PosterRow] shows under its title.
sealed class RowContent {
  const RowContent();
}

/// Still asked to the daemon: skeleton posters, and [text] for the screen reader too.
class RowLoading extends RowContent {
  const RowLoading(this.text);

  final String text;
}

/// Nothing to show: [text] says what will appear there, and how to get it; [link] opens the section.
class RowEmpty extends RowContent {
  const RowEmpty(this.text, {this.link});

  final String text;
  final RowLink? link;
}

/// The daemon could not give the row: [message] says why, and [onRetry] asks again.
class RowFailed extends RowContent {
  const RowFailed(this.message, this.onRetry);

  final String message;
  final VoidCallback onRetry;
}

/// The [posters], out of [total] when the row shows only the first ones; [link] opens the section,
/// after the last poster.
class RowPosters extends RowContent {
  const RowPosters(this.posters, {this.total, this.link, this.attribution});

  final List<RowPoster> posters;
  final int? total;
  final RowLink? link;

  /// The TMDB notice to show on the screen of the row, null when it shows no TMDB data.
  final String? attribution;
}

/// The entry of a row that opens its whole section: « All movies », « Open Music ».
class RowLink {
  const RowLink(this.label, this.icon, this.onOpen);

  final String label;
  final IconData icon;
  final VoidCallback onOpen;
}

/// One poster of a [PosterRow].
class RowPoster {
  const RowPoster({
    required this.title,
    required this.label,
    required this.icon,
    required this.onOpen,
    this.image,
    this.progress = WatchProgress.none,
  });

  /// Written on the poster.
  final String title;

  /// The spoken label without the position in the row, which the row adds.
  final String label;

  /// The type icon of a poster without an image.
  final IconData icon;

  /// The absolute URL of its image; null: none.
  final String? image;

  /// Drawn as a badge, and as a bar when started.
  final WatchProgress progress;
  final VoidCallback onOpen;
}

/// A row of the home screen (ui-spec 6.10): its title, a heading, with its count, then its posters,
/// which scroll sideways so that the focused one stays fully visible with its ring. Moving between
/// the posters and between the rows is left to the screen around ([HomeSection]).
class PosterRow extends StatefulWidget {
  const PosterRow({
    super.key,
    required this.title,
    required this.content,
    required this.headers,
    this.autofocus = false,
  });

  final String title;
  final RowContent content;

  /// The headers the daemon needs to give a poster image (its token).
  final Map<String, String> headers;

  /// The first poster, or « Retry », takes the focus: this row holds the initial focus of the screen.
  final bool autofocus;

  @override
  State<PosterRow> createState() => _PosterRowState();
}

class _PosterRowState extends State<PosterRow> {
  /// One focus node per poster, kept while the row lives: the screen gives the focus back to the
  /// poster focused last.
  final _nodes = <int, FocusNode>{};
  late final _linkNode = FocusNode(debugLabel: '${widget.title}: all');

  @override
  void dispose() {
    for (final node in [..._nodes.values, _linkNode]) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _node(int index) =>
      _nodes[index] ??= FocusNode(debugLabel: '${widget.title}: poster $index');

  /// The ring of a focused, grown poster reaches this far outside it.
  double get _reach =>
      DvlTheme.of(context).focus.reach(PosterMeasures.rowHeight);

  void _focused(String label, BuildContext cell) {
    final motion = DvlTheme.of(context).motion;
    final duration = DvlMotion.of(cell, motion.scroll);
    // Sideways, just enough to show the poster with its ring...
    final poster = cell.findRenderObject()! as RenderBox;
    poster.showOnScreen(
      rect: (Offset.zero & poster.size).inflate(_reach),
      duration: duration,
      curve: motion.curve,
    );
    _showRow();
  }

  /// Shows the whole row, its title included, in the screen that scrolls the rows.
  void _showRow() {
    final motion = DvlTheme.of(context).motion;
    (context.findRenderObject()! as RenderBox).showOnScreen(
      duration: DvlMotion.of(context, motion.scroll),
      curve: motion.curve,
    );
  }

  /// The button of a row without posters: like a poster, it shows its row when it gets the focus.
  Widget _button(DvlButton button) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) {
      if (focused) _showRow();
    },
    child: button,
  );

  Widget _cell(int index, RowPoster poster, int count) {
    final label = '${poster.label}, ${index + 1} of $count';
    const size = Size(PosterMeasures.rowWidth, PosterMeasures.rowHeight);
    return PosterCell(
      node: _node(index),
      autofocus: widget.autofocus && index == 0,
      label: label,
      onFocused: (cell) => _focused(label, cell),
      onOpen: poster.onOpen,
      child: SizedBox.fromSize(
        size: size,
        child: Poster(
          title: poster.title,
          icon: poster.icon,
          image: poster.image,
          headers: widget.headers,
          size: size,
          progress: poster.progress,
        ),
      ),
    );
  }

  /// The tile after the last poster: the size of a poster, its icon and its label.
  Widget _linkTile(RowLink link) {
    final color = DvlTheme.of(context).color;
    return PosterCell(
      node: _linkNode,
      autofocus: false,
      label: link.label,
      onFocused: (cell) => _focused(link.label, cell),
      onOpen: link.onOpen,
      child: Container(
        width: PosterMeasures.rowWidth,
        height: PosterMeasures.rowHeight,
        padding: const EdgeInsets.all(PosterMeasures.titleInset),
        decoration: BoxDecoration(
          color: color(ColorRole.surface2),
          borderRadius: BorderRadius.circular(PosterMeasures.radius),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              link.icon,
              size: PosterMeasures.iconSize,
              color: color(ColorRole.text),
            ),
            const SizedBox(height: RowMeasures.textGap),
            Text(
              link.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: DvlTheme.of(context).text.labelSmall,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    final content = widget.content;
    final secondary = text.body.copyWith(color: color(ColorRole.textSecondary));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Semantics(
                header: true,
                headingLevel: 2,
                child: Text(widget.title, style: text.sectionTitle),
              ),
            ),
            if (content case RowPosters(:final posters, :final total)) ...[
              const SizedBox(width: RowMeasures.countGap),
              Text(
                switch (total ?? posters.length) {
                  1 => '1 item',
                  final count => '$count items',
                },
                style: text.bodySmall.copyWith(
                  color: color(ColorRole.textSecondary),
                ),
              ),
            ],
          ],
        ),
        switch (content) {
          RowLoading(text: final message) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: RowMeasures.textGap),
              Semantics(
                liveRegion: true,
                child: Text(message, style: secondary),
              ),
              ExcludeSemantics(
                child: _Strip(
                  scrollable: false,
                  children: [
                    for (var i = 0; i < RowMeasures.skeletons; i++)
                      Container(
                        width: PosterMeasures.rowWidth,
                        height: PosterMeasures.rowHeight,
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
            ],
          ),
          RowEmpty(text: final message, :final link) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: RowMeasures.textGap),
              Text(message, style: text.body),
              if (link != null)
                // Room around it for its ring, as around the posters.
                Padding(
                  padding: const EdgeInsets.all(PosterMeasures.margin),
                  child: _button(
                    DvlButton(
                      label: link.label,
                      icon: link.icon,
                      onPressed: link.onOpen,
                    ),
                  ),
                ),
            ],
          ),
          RowFailed(:final message, :final onRetry) => Padding(
            padding: const EdgeInsets.only(top: PosterMeasures.margin),
            child: ErrorAlert(
              title: '${widget.title} cannot be shown',
              message: '$message Retry, or restart DVL if it keeps failing.',
              actions: [
                _button(
                  DvlButton(
                    label: 'Retry',
                    icon: Icons.refresh,
                    primary: true,
                    autofocus: widget.autofocus,
                    onPressed: onRetry,
                  ),
                ),
              ],
            ),
          ),
          RowPosters(:final posters, :final link) => _Strip(
            children: [
              for (final (i, poster) in posters.indexed)
                _cell(i, poster, posters.length),
              if (link != null) _linkTile(link),
            ],
          ),
        },
      ],
    );
  }
}

/// The strip of a row: posters side by side, with room around them for the ring of the focused one.
/// A row holds a few posters (`homeRowLimit`), so they are all built: the arrows always find the next
/// one.
class _Strip extends StatelessWidget {
  const _Strip({required this.children, this.scrollable = true});

  final List<Widget> children;

  /// False for the skeletons: nothing in them takes the focus, so nothing scrolls them.
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: RowMeasures.stripHeight,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: scrollable ? null : const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(PosterMeasures.margin),
        child: Row(
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0) const SizedBox(width: RowMeasures.posterGap),
              child,
            ],
          ],
        ),
      ),
    );
  }
}

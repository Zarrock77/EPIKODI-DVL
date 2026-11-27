import 'package:flutter/material.dart';

import 'components.dart';
import 'focus_style.dart';
import 'poster_grid.dart';
import 'speech.dart';

/// Measures of a row of posters, in pixels of the 1920 × 1080 design canvas (`docs/design/ui-spec.md`,
/// 6.6 and 6.10).
// shortcut: not scaled to the screen height (ui-spec 3.1) and not read from the theme yet, like the
// app shell; both come with the default theme (#174).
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

/// Nothing to show: [text] says what will appear there, and how to get it.
class RowEmpty extends RowContent {
  const RowEmpty(this.text);

  final String text;
}

/// The daemon could not give the row: [message] says why, and [onRetry] asks again.
class RowFailed extends RowContent {
  const RowFailed(this.message, this.onRetry);

  final String message;
  final VoidCallback onRetry;
}

class RowPosters extends RowContent {
  const RowPosters(this.posters);

  final List<RowPoster> posters;
}

/// One poster of a [PosterRow].
class RowPoster {
  const RowPoster({
    required this.title,
    required this.label,
    required this.icon,
    required this.onOpen,
    this.progress,
  });

  /// Written on the poster.
  final String title;

  /// The spoken label without the position in the row, which the row adds.
  final String label;

  /// The type icon of a poster without an image.
  final IconData icon;

  /// The part watched, from 0 to 1, drawn as a bar; null: no bar.
  final double? progress;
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
    this.autofocus = false,
    this.speak,
  });

  final String title;
  final RowContent content;

  /// The first poster, or « Retry », takes the focus: this row holds the initial focus of the screen.
  final bool autofocus;

  /// Built-in speech synthesis: reads the poster that gets the focus. Null: silent.
  final Speak? speak;

  @override
  State<PosterRow> createState() => _PosterRowState();
}

class _PosterRowState extends State<PosterRow> {
  /// One focus node per poster, kept while the row lives: the screen gives the focus back to the
  /// poster focused last.
  final _nodes = <int, FocusNode>{};

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _node(int index) =>
      _nodes[index] ??= FocusNode(debugLabel: '${widget.title}: poster $index');

  /// The ring of a focused, grown poster reaches this far outside it.
  static const _reach =
      FocusRing.extent +
      PosterMeasures.rowHeight * (PosterMeasures.focusedScale - 1) / 2;

  void _focused(String label, BuildContext cell) {
    widget.speak?.call(label);
    final duration = MediaQuery.disableAnimationsOf(cell)
        ? Duration.zero
        : PosterMeasures.scrollDuration;
    // Sideways, just enough to show the poster with its ring...
    final poster = cell.findRenderObject()! as RenderBox;
    poster.showOnScreen(
      rect: (Offset.zero & poster.size).inflate(_reach),
      duration: duration,
      curve: Curves.easeOutCubic,
    );
    // ... and the whole row, its title included, in the screen that scrolls the rows.
    (context.findRenderObject()! as RenderBox).showOnScreen(
      duration: duration,
      curve: Curves.easeOutCubic,
    );
  }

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
          size: size,
          progress: poster.progress,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = widget.content;
    final textStyle = theme.textTheme.titleLarge;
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
                child: Text(
                  widget.title,
                  style: theme.textTheme.displaySmall?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
            ),
            if (content case RowPosters(:final posters)) ...[
              const SizedBox(width: RowMeasures.countGap),
              Text(
                '${posters.length} ${posters.length == 1 ? 'item' : 'items'}',
                style: textStyle?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ],
        ),
        switch (content) {
          RowLoading(:final text) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: RowMeasures.textGap),
              Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  style: textStyle?.copyWith(color: colors.onSurfaceVariant),
                ),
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
                          color: colors.surfaceContainerHigh,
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
          RowEmpty(:final text) => Padding(
            padding: const EdgeInsets.only(top: RowMeasures.textGap),
            child: Text(
              text,
              style: textStyle?.copyWith(color: colors.onSurface),
            ),
          ),
          RowFailed(:final message, :final onRetry) => Padding(
            padding: const EdgeInsets.only(top: PosterMeasures.margin),
            child: ErrorAlert(
              title: '${widget.title} cannot be shown',
              message: '$message Retry, or restart DVL if it keeps failing.',
              actions: [
                DvlButton(
                  label: 'Retry',
                  icon: Icons.refresh,
                  primary: true,
                  autofocus: widget.autofocus,
                  onPressed: onRetry,
                ),
              ],
            ),
          ),
          RowPosters(:final posters) => _Strip(
            children: [
              for (final (i, poster) in posters.indexed)
                _cell(i, poster, posters.length),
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

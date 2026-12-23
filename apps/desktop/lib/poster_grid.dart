import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import 'daemon_client.dart';
import 'focus_style.dart';
import 'theme.dart';
import 'watch_marks.dart';

/// Loads [limit] items of a catalogue list from [offset].
typedef PageLoader = Future<CataloguePage> Function({
  required int offset,
  required int limit,
});

/// Measures of the posters and of the grid, in pixels of the 1920 × 1080 design canvas
/// (`docs/design/ui-spec.md`, 6.1, 6.6 and 11).
abstract final class PosterMeasures {
  /// A poster in a grid.
  static const width = 176.0;
  static const height = 264.0;

  /// A poster in a row of the home screen.
  static const rowWidth = 180.0;
  static const rowHeight = 246.0;
  static const columnGap = 24.0;
  static const rowGap = 38.0;
  static const radius = 18.0;
  static const titleInset = 14.0;
  static const iconSize = 35.0;
  static const veilHeight = 0.55; // of the poster, from its bottom
  static const barHeight = 6.0;
  static const barSide = 14.0;
  static const barBottom = 12.0;

  /// Room left around the grid so the ring of a focused, grown poster is never clipped. A theme whose
  /// ring reaches further is refused (`DvlTheme.fromJson`).
  static const margin = 24.0;
}

/// Items asked to the daemon at once.
const gridPageSize = 50;

/// A grid of posters (ui-spec 6.6 and 8): as many columns as fit, built lazily, and loaded page by
/// page as the user moves. [first] is the first page, loaded by the caller to choose its state.
///
/// The arrows move cell by cell; Down from the row above an incomplete last row goes to the last
/// item; Left in the first column hands over to the screen around (the menu); the other edges keep
/// the focus where it is. The focused poster is scrolled fully into view with its ring.
class PosterGrid extends StatefulWidget {
  const PosterGrid({
    super.key,
    required this.first,
    required this.load,
    required this.icon,
    required this.headers,
    required this.onOpen,
  });

  final CataloguePage first;
  final PageLoader load;

  /// The type icon of a poster without an image (a film, a series).
  final IconData icon;

  /// The headers the daemon needs to give a poster image (its token).
  final Map<String, String> headers;

  /// Enter on a loaded poster. Null: the posters cannot be opened yet.
  final ValueChanged<CatalogueItem>? onOpen;

  @override
  State<PosterGrid> createState() => _PosterGridState();
}

class _PosterGridState extends State<PosterGrid> {
  final _scroll = ScrollController();

  /// Loaded items by index; a missing index is not loaded yet.
  final _items = <int, CatalogueItem>{};

  /// Pages asked and not answered yet, and pages whose request failed: they are asked again only
  /// when one of their posters gets the focus, so a daemon that is down is not asked in a loop.
  final _asked = <int>{}, _failed = <int>{};

  /// One focus node per index, kept while the grid lives: the shell remembers the last focused one.
  final _nodes = <int, FocusNode>{};

  /// Bumped when the library is read again: an answer to an older read is dropped.
  var _generation = 0;

  late int _total;
  var _columns = 1;
  var _current = 0;

  @override
  void initState() {
    super.initState();
    _take(0, widget.first);
  }

  @override
  void didUpdateWidget(PosterGrid old) {
    super.didUpdateWidget(old);
    if (widget.first != old.first) {
      // The library was read again: the old pages are stale, and so are the answers on their way.
      // The focus stays on its index, or on the last poster when the list got shorter.
      _generation++;
      _items.clear();
      _asked.clear();
      _failed.clear();
      _take(0, widget.first);
      if (_current >= _total && _total > 0) {
        final hadFocus = _node(_current).hasFocus;
        _current = _total - 1;
        if (hadFocus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _focus(_current);
          });
        }
      }
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _take(int page, CataloguePage answer) {
    _total = answer.total;
    for (final (i, item) in answer.items.indexed) {
      _items[page * gridPageSize + i] = item;
    }
  }

  Future<void> _ask(int page) async {
    if (!_asked.add(page)) return;
    _failed.remove(page);
    final generation = _generation;
    bool current() => mounted && generation == _generation;
    try {
      final answer = await widget.load(
        offset: page * gridPageSize,
        limit: gridPageSize,
      );
      if (current()) setState(() => _take(page, answer));
    } on DaemonException {
      if (current()) setState(() => _failed.add(page));
    } finally {
      // After a new read, the same page may be asked again: that request is not this one's.
      if (generation == _generation) _asked.remove(page);
    }
  }

  FocusNode _node(int index) =>
      _nodes[index] ??= FocusNode(debugLabel: 'Poster $index');

  /// The index an arrow leads to from [from], or null at an edge.
  int? _target(int from, TraversalDirection direction) {
    final column = from % _columns;
    final lastRow = (_total - 1) ~/ _columns;
    return switch (direction) {
      TraversalDirection.left when column > 0 => from - 1,
      TraversalDirection.right
          when column < _columns - 1 && from + 1 < _total =>
        from + 1,
      TraversalDirection.up when from >= _columns => from - _columns,
      TraversalDirection.down when from + _columns < _total => from + _columns,
      // The row below is the incomplete last one, and has nothing under this poster.
      TraversalDirection.down when from ~/ _columns < lastRow => _total - 1,
      _ => null,
    };
  }

  void _move(DirectionalFocusIntent intent) {
    final target = _target(_current, intent.direction);
    if (target == null) {
      // The first column or the first row: the screen around decides (the shell goes to the menu, or to
      // its message above).
      if (intent.direction
          case TraversalDirection.left || TraversalDirection.up) {
        Actions.maybeInvoke(context, intent);
      }
      return;
    }
    // Where the focus goes from now on: a key held down moves one poster per press, even while the
    // focus of the previous press is still on its way.
    _current = target;
    _focus(target);
  }

  /// Focuses the poster at [index], once its row is built if it is not.
  void _focus(int index) {
    final node = _node(index);
    // A node keeps the context of a poster scrolled out of the grid: only a mounted one is built.
    if (node.context?.mounted ?? false) {
      node.requestFocus();
      return;
    }
    // Not built: the scroll of the previous presses is still running behind a key held down. Jump
    // just enough to show its row, and focus it once the row is built.
    _jumpToRow(index ~/ _columns);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) node.requestFocus();
    });
  }

  /// The ring of a focused poster, grown or not, reaches this far outside the poster.
  double get _reach => DvlTheme.of(context).focus.reach(PosterMeasures.height);

  void _jumpToRow(int row) {
    final position = _scroll.position;
    final top =
        PosterMeasures.margin +
        row * (PosterMeasures.height + PosterMeasures.rowGap) -
        _reach;
    final bottom = top + PosterMeasures.height + 2 * _reach;
    final offset = bottom > position.pixels + position.viewportDimension
        ? bottom - position.viewportDimension
        : math.min(top, position.pixels);
    _scroll.jumpTo(
      offset.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  void _focused(int index, BuildContext cell) {
    _current = index;
    final page = index ~/ gridPageSize;
    if (_failed.contains(page)) {
      _ask(page);
      setState(
        () {},
      ); // its posters are loading again, no longer « Not loaded »
    }
    // Just enough scroll to show the poster with its ring, grown or not.
    final box = cell.findRenderObject()! as RenderBox;
    final motion = DvlTheme.of(context).motion;
    box.showOnScreen(
      rect: (Offset.zero & box.size).inflate(_reach),
      duration: DvlMotion.of(cell, motion.scroll),
      curve: motion.curve,
    );
  }

  /// The spoken label: title, year, state and position (ui-spec 6.6).
  String _label(int index, CatalogueItem? item) {
    final position = '${index + 1} of $_total';
    if (item == null) {
      return _failed.contains(index ~/ gridPageSize)
          ? 'Not loaded, $position'
          : 'Loading, $position';
    }
    return [
      item.title,
      if (item.year != null) '${item.year}',
      ?spokenState(item.progress),
      position,
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const pitch = PosterMeasures.width + PosterMeasures.columnGap;
        final room =
            constraints.maxWidth -
            2 * PosterMeasures.margin +
            PosterMeasures.columnGap;
        _columns = math.max(1, (room / pitch).floor());
        final width =
            _columns * pitch -
            PosterMeasures.columnGap +
            2 * PosterMeasures.margin;
        return Actions(
          actions: {DirectionalFocusIntent: _GridMoveAction(_move)},
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: GridView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(PosterMeasures.margin),
                // The row under the last visible one is built, so Down always finds its poster.
                scrollCacheExtent: const ScrollCacheExtent.pixels(
                  PosterMeasures.height + PosterMeasures.rowGap,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: _columns,
                  mainAxisExtent: PosterMeasures.height,
                  mainAxisSpacing: PosterMeasures.rowGap,
                  crossAxisSpacing: PosterMeasures.columnGap,
                ),
                itemCount: _total,
                itemBuilder: (context, index) {
                  final item = _items[index];
                  final page = index ~/ gridPageSize;
                  if (item == null && !_failed.contains(page)) _ask(page);
                  final onOpen = widget.onOpen;
                  return PosterCell(
                    node: _node(index),
                    autofocus: index == 0,
                    label: _label(index, item),
                    onFocused: (cell) => _focused(index, cell),
                    onOpen: item == null || onOpen == null
                        ? null
                        : () => onOpen(item),
                    child: item != null
                        ? Poster(
                            title: item.title,
                            icon: widget.icon,
                            image: item.poster,
                            headers: widget.headers,
                            progress: item.progress,
                          )
                        : _failed.contains(page)
                        ? const _NotLoaded()
                        : const _Skeleton(),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The arrows in the grid; see [PosterGrid].
class _GridMoveAction extends Action<DirectionalFocusIntent> {
  _GridMoveAction(this.onMove);

  final ValueChanged<DirectionalFocusIntent> onMove;

  @override
  void invoke(DirectionalFocusIntent intent) => onMove(intent);
}

/// One focusable poster: the ring 6 px outside it and a growth to 1.05 (instant when animations are
/// off), so the focus never relies on colour. A button named [label]; its content is not read.
class PosterCell extends StatefulWidget {
  const PosterCell({
    super.key,
    required this.node,
    required this.autofocus,
    required this.label,
    required this.onFocused,
    required this.onOpen,
    required this.child,
  });

  final FocusNode node;
  final bool autofocus;
  final String label;

  /// Gets the focus: [cell] is the context to scroll into view.
  final void Function(BuildContext cell) onFocused;

  /// Enter or a click. Null: the poster cannot be opened yet (announced as disabled).
  final VoidCallback? onOpen;
  final Widget child;

  @override
  State<PosterCell> createState() => _PosterCellState();
}

class _PosterCellState extends State<PosterCell> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = DvlTheme.of(context);
    final onOpen = widget.onOpen;
    return FocusableActionDetector(
      focusNode: widget.node,
      autofocus: widget.autofocus,
      mouseCursor: onOpen == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      actions: {
        if (onOpen != null)
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onOpen();
              return null;
            },
          ),
      },
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocused(context);
      },
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        button: true,
        enabled: onOpen != null,
        label: widget.label,
        onTap: onOpen,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onOpen,
          child: AnimatedScale(
            scale: _focused ? theme.focus.scale : 1,
            duration: DvlMotion.of(context, theme.motion.focusScale),
            curve: theme.motion.curve,
            child: FocusRing(
              focused: _focused,
              radius: PosterMeasures.radius,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// A poster (ui-spec 6.6): its image, or a gradient with the type icon while it loads, when there is
/// none and when it cannot be loaded. Above it the title on its veil, and the state of the item: a
/// « Started » badge and a bar of the part watched, or a « Watched » badge.
// shortcut: without an image every item has the same gradient, `placeholderBackdrop` of the design
// tokens: the daemon gives no colour per item, and the « motif » circle of ui-spec 6.6 is not drawn.
class Poster extends StatelessWidget {
  const Poster({
    super.key,
    required this.title,
    required this.icon,
    this.image,
    this.headers = const {},
    this.size = const Size(PosterMeasures.width, PosterMeasures.height),
    this.progress = WatchProgress.none,
  });

  final String title;

  /// The type icon, under the image.
  final IconData icon;

  /// The absolute URL of the image, asked to the daemon with [headers] (its token); null: none.
  final String? image;
  final Map<String, String> headers;

  /// The size of a poster in a grid, or [PosterMeasures.rowWidth] × [PosterMeasures.rowHeight] in a
  /// row.
  final Size size;
  final WatchProgress progress;

  static const _radius = Radius.circular(PosterMeasures.radius);

  /// Over an image, where the veil is already at its full strength, from its top (ui-spec 6.6): a
  /// title of two lines above a progress bar then keeps 4.5:1 on a white poster.
  static const imageVeilStop = 1 / 3;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final state = WatchState.of(progress);
    final part = progress.part;
    final image = this.image;
    final veil = Size(size.width, size.height * PosterMeasures.veilHeight);
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        _Gradient(
          colors: PictureShades.placeholder,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          size: size,
          borderRadius: const BorderRadius.all(_radius),
        ),
        Positioned(
          left: PosterMeasures.titleInset,
          // Under the badge when there is one.
          top: state == null
              ? PosterMeasures.titleInset
              : 2 * WatchMeasures.badgeInset + WatchMeasures.badgeHeight,
          child: Icon(
            icon,
            size: PosterMeasures.iconSize,
            color: color(ColorRole.playerText),
          ),
        ),
        if (image != null)
          ClipRRect(
            borderRadius: const BorderRadius.all(_radius),
            child: _PosterImage(
              url: image,
              headers: headers,
              width: size.width,
            ),
          ),
        if (state != null)
          Positioned(
            left: WatchMeasures.badgeInset,
            right: WatchMeasures.badgeInset,
            top: WatchMeasures.badgeInset,
            child: Align(
              alignment: Alignment.topLeft,
              child: WatchBadge(state),
            ),
          ),
        // The title always sits on the dark veil, never on the bare picture. One pixel past the edges:
        // on a screen where they fall between two pixels, a light picture would show as a line there.
        Positioned(
          left: -1,
          right: -1,
          bottom: -1,
          height: veil.height + 1,
          child: _Gradient(
            colors: [
              PictureShades.posterVeil.withValues(alpha: 0),
              if (image != null) PictureShades.posterVeil,
              PictureShades.posterVeil,
            ],
            stops: image == null ? null : const [0, imageVeilStop, 1],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            size: veil,
            borderRadius: const BorderRadius.vertical(bottom: _radius),
          ),
        ),
        Positioned(
          left: PosterMeasures.titleInset,
          right: PosterMeasures.titleInset,
          // Above the bar when there is one.
          bottom: part == null
              ? PosterMeasures.titleInset
              : PosterMeasures.barBottom +
                    PosterMeasures.barHeight +
                    PosterMeasures.titleInset,
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DvlTheme.of(context).text.posterTitle,
          ),
        ),
        if (part != null)
          Positioned(
            left: PosterMeasures.barSide,
            right: PosterMeasures.barSide,
            bottom: PosterMeasures.barBottom,
            height: PosterMeasures.barHeight,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(PosterMeasures.barHeight / 2),
              child: ColoredBox(
                color: PictureShades.posterTrack,
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: part,
                  child: ColoredBox(color: color(ColorRole.accent)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The image of a poster, decoded at the size it is shown (never above its own): nothing is drawn
/// until it is there, nor when it cannot be loaded, so what is under it shows. An image that failed
/// is asked again when the poster is built again: the library was read again (the daemon may have
/// downloaded it meanwhile), or the poster was scrolled away and back.
class _PosterImage extends StatefulWidget {
  const _PosterImage({
    required this.url,
    required this.headers,
    required this.width,
  });

  final String url;
  final Map<String, String> headers;

  /// In pixels of the canvas.
  final double width;

  @override
  State<_PosterImage> createState() => _PosterImageState();
}

class _PosterImageState extends State<_PosterImage> {
  var _failed = false;
  var _attempt = 0;

  @override
  void didUpdateWidget(_PosterImage old) {
    super.didUpdateWidget(old);
    if (_failed) {
      _failed = false;
      _attempt++;
    }
  }

  @override
  Widget build(BuildContext context) => Image.network(
    widget.url,
    key: ValueKey(_attempt),
    headers: widget.headers,
    cacheWidth: (widget.width * MediaQuery.devicePixelRatioOf(context)).ceil(),
    fit: BoxFit.cover,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) {
      _failed = true;
      return const SizedBox.shrink();
    },
  );
}

/// A linear gradient painted from an image made once, with rounded corners. Impeller on OpenGL ES
/// (the renderer of the Windows app) is slow to fill a shape with a shader: two gradients per
/// poster took most of each frame while the grid scrolled. The gradient is drawn once into an
/// image, which each poster draws as a textured rectangle (`docs/desktop/grid-measurements.md`).
class _Gradient extends StatelessWidget {
  const _Gradient({
    required this.colors,
    required this.begin,
    required this.end,
    required this.size,
    required this.borderRadius,
    this.stops,
  });

  final List<Color> colors;
  final Alignment begin;
  final Alignment end;

  /// The size the image is made at; it is stretched to the size laid out.
  final Size size;
  final BorderRadius borderRadius;

  /// Where each colour is, from 0 to 1; null: evenly spread.
  final List<double>? stops;

  /// One image per gradient: a few, as there are a few themes and posters of one size.
  static final _images = <Object, ui.Image>{};

  ui.Image _image() => _images.putIfAbsent(
    (
      colors.map((color) => color.toARGB32()).join(','),
      stops?.join(','),
      begin,
      end,
      size,
    ),
    () {
      final rect = Offset.zero & size;
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: begin,
            end: end,
            colors: colors,
            stops: stops,
          ).createShader(rect),
      );
      final picture = recorder.endRecording();
      final image = picture.toImageSync(size.width.ceil(), size.height.ceil());
      picture.dispose();
      return image;
    },
  );

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _ImagePainter(_image(), borderRadius), size: size);
}

class _ImagePainter extends CustomPainter {
  _ImagePainter(this.image, this.borderRadius);

  final ui.Image image;
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // A textured rectangle inside a rounded clip: filling the rounded shape with an image shader
    // instead cost about as much as the gradient itself.
    canvas
      ..save()
      ..clipRRect(borderRadius.toRRect(rect))
      ..drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        rect,
        Paint()..filterQuality = FilterQuality.low,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ImagePainter old) =>
      old.image != image || old.borderRadius != borderRadius;
}

/// A poster whose page is not loaded yet (ui-spec 6.13): a plain shape, no shimmer.
class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: DvlTheme.of(context).color(ColorRole.surface2),
        borderRadius: BorderRadius.circular(PosterMeasures.radius),
      ),
    );
  }
}

/// A poster whose page could not be loaded (ui-spec 6.13): an alert icon and a short text, so a
/// sighted user does not wait for it. Its page is asked again when one of its posters is focused.
class _NotLoaded extends StatelessWidget {
  const _NotLoaded();

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color(ColorRole.surface2),
        borderRadius: BorderRadius.circular(PosterMeasures.radius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PosterMeasures.titleInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Icon(
              Icons.error_outline,
              size: PosterMeasures.iconSize,
              color: color(ColorRole.error),
            ),
            const SizedBox(height: PosterMeasures.titleInset),
            // Each text gives way to the other in a narrow poster, as the title of [Poster] does.
            Flexible(
              child: Text(
                'Not loaded',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: DvlTheme.of(context).text.labelSmall,
              ),
            ),
            Flexible(
              child: Text(
                'Focus it to try again',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: DvlTheme.of(context).text.bodySmall
                    .copyWith(color: color(ColorRole.textSecondary)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

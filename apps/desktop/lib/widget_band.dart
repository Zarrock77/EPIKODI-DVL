import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_style.dart';
import 'poster_grid.dart' show PosterMeasures;
import 'theme.dart';

/// Measures of the extension widgets on Home, in pixels of the design canvas
/// (`docs/desktop/home-screen.md#the-widget-slot`, ui-spec 6.2 and 6.6).
abstract final class WidgetMeasures {
  /// Two posters of a row and their gap wide, one poster high.
  static const cardWidth = 384.0;
  static const cardHeight = 246.0;
  static const padding = 24.0;
  static const radius = 18.0;

  /// Between two cards, as between two posters.
  static const gap = 24.0;
  static const iconSize = 32.0;

  /// From an icon to the text of its line, and above a button: the gap of an icon and its label in a
  /// button (ui-spec 6.2).
  static const iconGap = 12.0;

  /// The icon of the line « Not up to date »: the size of a list icon (ui-spec 5).
  static const statusIconSize = 24.0;

  /// The room inside a card.
  static const inner = cardHeight - 2 * padding;
}

/// The icon of a widget icon name (ui-spec 5, « Widget icons »); a name this app does not know (a
/// newer daemon) shows the extension icon.
IconData widgetIcon(String? name) => switch (name) {
  'sun' => Icons.wb_sunny_outlined,
  'sun-cloud' => Icons.wb_cloudy_outlined,
  'cloud' => Icons.cloud_outlined,
  'rain' => Icons.umbrella_outlined,
  'storm' => Icons.thunderstorm_outlined,
  'snow' => Icons.ac_unit,
  'fog' => Icons.foggy,
  'wind' => Icons.air,
  'moon' => Icons.nightlight_outlined,
  'thermometer' => Icons.thermostat,
  'info' => Icons.info_outline,
  'alert' => Icons.warning_amber_outlined,
  'check' => Icons.check_circle_outline,
  'star' => Icons.star_outline,
  'clock' => Icons.schedule,
  'calendar' => Icons.calendar_today_outlined,
  'film' => Icons.movie_outlined,
  'series' => Icons.tv_outlined,
  'music' => Icons.music_note_outlined,
  'podcast' => Icons.podcasts,
  'news' => Icons.article_outlined,
  _ => Icons.extension_outlined,
};

/// What a card says, as one text: the name of its extension, then its blocks in order (the buttons
/// are read on their own), then « not up to date » or why its last action failed.
String widgetSpoken(HomeWidget card, {String? failure}) => [
  card.name,
  for (final b in card.blocks)
    ?switch (b.type) {
      'text' => b.text,
      'icon' || 'image' => b.label,
      'value' => [?b.label, ?b.value, ?b.unit].join(' '),
      _ => null,
    },
  if (failure != null) failure else if (card.stale) 'not up to date',
].join(', ');

/// The slot of the extension widgets on Home: their cards side by side, in the order of the daemon,
/// scrolling sideways as a row of posters. Without a card, the home screen does not build it.
///
/// Each card is one focus stop read as one text ([widgetSpoken]); its buttons follow it. [failures]:
/// why the last action of a card failed, by extension id, written on the card.
class WidgetBand extends StatelessWidget {
  const WidgetBand({
    super.key,
    required this.widgets,
    required this.imageHeaders,
    required this.failures,
    required this.onAction,
  });

  final List<HomeWidget> widgets;

  /// The token, for the images of the extensions (served by the daemon).
  final Map<String, String> imageHeaders;
  final Map<String, String> failures;
  final void Function(HomeWidget card, WidgetBlock action) onAction;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: WidgetMeasures.cardHeight + 2 * PosterMeasures.margin,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        // As the posters of the rows: they start at the same place, with room for the ring.
        padding: const EdgeInsets.all(PosterMeasures.margin),
        // Inside the scroll view, whose node would stand between the list and its items.
        child: Semantics(
          role: SemanticsRole.list,
          label: 'Extension widgets',
          container: true,
          explicitChildNodes: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, card) in widgets.indexed) ...[
                if (i > 0) const SizedBox(width: WidgetMeasures.gap),
                _WidgetCard(
                  key: ValueKey(card.extensionId),
                  card: card,
                  imageHeaders: imageHeaders,
                  failure: failures[card.extensionId],
                  onAction: (action) => onAction(card, action),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A line of a card: its height, known before the layout (one line of text, an icon, a button), so
/// the lines that do not fit are left out instead of being cut.
class _Line {
  const _Line(this.height, this.child);

  final double height;
  final Widget child;
}

class _WidgetCard extends StatefulWidget {
  const _WidgetCard({
    super.key,
    required this.card,
    required this.imageHeaders,
    required this.failure,
    required this.onAction,
  });

  final HomeWidget card;
  final Map<String, String> imageHeaders;
  final String? failure;
  final ValueChanged<WidgetBlock> onAction;

  @override
  State<_WidgetCard> createState() => _WidgetCardState();
}

class _WidgetCardState extends State<_WidgetCard> {
  late final _node = FocusNode(
    debugLabel: 'Widget: ${widget.card.extensionId}',
  );

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final card = widget.card;
    final actions = _actions(context);
    final room =
        WidgetMeasures.inner -
        actions.fold(0.0, (sum, line) => sum + line.height);
    final lines = <_Line>[];
    var used = 0.0;
    for (final line in _texts(context)) {
      // Left out of the picture, still in the spoken text.
      if (used + line.height > room) break;
      lines.add(line);
      used += line.height;
    }
    return Focus(
      // The card or one of its buttons has the focus: the band scrolls to show the card.
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (focused) {
        if (focused) Scrollable.ensureVisible(context, alignment: 0.5);
      },
      child: ListenableBuilder(
        listenable: _node,
        builder: (context, child) => FocusRing(
          focused: _node.hasPrimaryFocus,
          radius: WidgetMeasures.radius,
          child: child!,
        ),
        child: Focus(
          focusNode: _node,
          includeSemantics: false,
          child: ListenableBuilder(
            listenable: _node,
            builder: (context, content) => Semantics(
              role: SemanticsRole.listItem,
              container: true,
              explicitChildNodes: true,
              label: widgetSpoken(card, failure: widget.failure),
              focusable: true,
              focused: _node.hasPrimaryFocus,
              child: content,
            ),
            child: Container(
              width: WidgetMeasures.cardWidth,
              height: WidgetMeasures.cardHeight,
              padding: const EdgeInsets.all(WidgetMeasures.padding),
              decoration: BoxDecoration(
                color: color(ColorRole.surface),
                borderRadius: BorderRadius.circular(WidgetMeasures.radius),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The card says them: read once, in its text.
                  ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final line in lines) line.child],
                    ),
                  ),
                  for (final line in actions) line.child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The height of one line of [style], at the text size of the device.
  double _height(BuildContext context, TextStyle style) =>
      MediaQuery.textScalerOf(context).scale(style.fontSize!) *
      (style.height ?? 1);

  Widget _text(String text, TextStyle style) => Text(
    text,
    style: style,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
  );

  /// The buttons, under the other lines so that they stay usable; as many as fit.
  List<_Line> _actions(BuildContext context) {
    final lines = <_Line>[];
    var used = 0.0;
    for (final block in widget.card.blocks) {
      if (block.type != 'action' || block.actionId == null) continue;
      const height =
          WidgetMeasures.iconGap + ScreenMeasures.compactButtonHeight;
      if (used + height > WidgetMeasures.inner) break;
      used += height;
      lines.add(
        _Line(
          height,
          Padding(
            padding: const EdgeInsets.only(top: WidgetMeasures.iconGap),
            child: DvlButton(
              key: ValueKey(block.actionId),
              label: block.label ?? '',
              compact: true,
              onPressed: () => widget.onAction(block),
            ),
          ),
        ),
      );
    }
    return lines;
  }

  /// The other lines, from top to bottom: « Not up to date » or a failed action, then the blocks. An
  /// icon or an image stands at the start of the line of the block after it.
  List<_Line> _texts(BuildContext context) {
    final theme = DvlTheme.of(context);
    final text = theme.text;
    final secondary = text.bodySmall.copyWith(
      color: theme.color(ColorRole.textSecondary),
    );
    final lines = <_Line>[];
    final failure = widget.failure;
    if (failure != null || widget.card.stale) {
      lines.add(
        _Line(
          _lineHeight(context, secondary, WidgetMeasures.statusIconSize),
          _withLead(
            Icon(
              failure != null ? Icons.error_outline : Icons.history,
              size: WidgetMeasures.statusIconSize,
              color: theme.color(
                failure != null ? ColorRole.error : ColorRole.textSecondary,
              ),
            ),
            _text(failure ?? 'Not up to date', secondary),
          ),
        ),
      );
    }
    Widget? lead;
    for (final block in widget.card.blocks) {
      switch (block.type) {
        case 'icon' || 'image':
          // Two in a row: the first stands alone.
          if (lead != null) lines.add(_iconLine(lead));
          lead = block.type == 'icon'
              ? Icon(
                  widgetIcon(block.icon),
                  size: WidgetMeasures.iconSize,
                  color: theme.color(ColorRole.text),
                )
              : _image(block.imageUrl);
        case 'text' || 'value':
          final style = block.type == 'value'
              ? text.label
              : block.style == 'title'
              ? text.label
              : text.body;
          final content = block.type == 'value'
              ? Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${block.label ?? ''}  ',
                        style: text.body.copyWith(
                          color: theme.color(ColorRole.textSecondary),
                        ),
                      ),
                      TextSpan(
                        text: [block.value ?? '', ?block.unit].join(' '),
                        style: text.label,
                      ),
                    ],
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                )
              : _text(block.text ?? '', style);
          final height = block.type == 'value'
              ? [
                  _height(context, text.body),
                  _height(context, text.label),
                ].reduce((a, b) => a > b ? a : b)
              : _height(context, style);
          lines.add(
            _Line(
              lead == null
                  ? height
                  : height > WidgetMeasures.iconSize
                  ? height
                  : WidgetMeasures.iconSize,
              lead == null ? content : _withLead(lead, content),
            ),
          );
          lead = null;
      }
    }
    if (lead != null) lines.add(_iconLine(lead));
    return lines;
  }

  double _lineHeight(BuildContext context, TextStyle style, double icon) {
    final height = _height(context, style);
    return height > icon ? height : icon;
  }

  _Line _iconLine(Widget lead) => _Line(WidgetMeasures.iconSize, lead);

  Widget _withLead(Widget lead, Widget content) => Row(
    children: [
      lead,
      const SizedBox(width: WidgetMeasures.iconGap),
      Expanded(child: content),
    ],
  );

  /// An image of the extension, through the daemon with the token; a blank of its size while it loads
  /// or when it cannot be read.
  Widget _image(String? url) => SizedBox.square(
    dimension: WidgetMeasures.iconSize,
    child: url == null
        ? null
        : Image.network(
            url,
            headers: widget.imageHeaders,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
  );
}

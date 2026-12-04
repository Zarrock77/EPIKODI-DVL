import 'package:flutter/widgets.dart';

/// The design canvas of the TV interface (`docs/design/ui-spec.md`, 3.1): every size in the app is a
/// pixel of a 1080-high screen, and this widget scales the whole interface to the real height (720p
/// shrinks it by a third, 4K doubles it), so the layout is the same on every TV. It is the single
/// scale of the app: no widget scales a size of its own.
///
/// The width follows the window: 1920 on a 16:9 screen, more or less on another ratio. [MediaQuery]
/// gives the canvas size inside, so nothing mixes canvas and screen pixels.
class TvCanvas extends StatelessWidget {
  const TvCanvas({super.key, required this.child});

  static const height = 1080.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = constraints.maxHeight / height;
        final size = Size(constraints.maxWidth / scale, height);
        return FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(size: size),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

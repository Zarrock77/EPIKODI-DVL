import 'package:flutter/widgets.dart';

/// The design canvas of the TV interface (`docs/design/ui-spec.md`, 3.1): every size in the app is a
/// pixel of a 1080-high screen, and this widget scales the whole interface to the real height (720p
/// shrinks it by a third, 4K doubles it), so the layout is the same on every TV. It is the single
/// scale of the app: no widget scales a size of its own.
///
/// The width follows the window: 1920 on a 16:9 screen, more or less on another ratio. [MediaQuery]
/// gives the canvas size inside, so nothing mixes canvas and screen pixels, and its pixel ratio is the
/// screen pixels of one canvas pixel: an image is decoded at the size it is shown.
///
/// A window without a surface (0 high: minimised) has no scale. The child is then laid out on the
/// 16:9 canvas and not drawn; it stays mounted, so the open page and the player are still there when
/// the window comes back.
class TvCanvas extends StatelessWidget {
  const TvCanvas({super.key, required this.child});

  static const height = 1080.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final window = constraints.biggest;
        final size = window.isEmpty
            ? const Size(1920, height)
            : Size(window.width * height / window.height, height);
        final media = MediaQuery.of(context);
        return FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(
              data: media.copyWith(
                size: size,
                devicePixelRatio: window.isEmpty
                    ? null
                    : media.devicePixelRatio * window.height / height,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

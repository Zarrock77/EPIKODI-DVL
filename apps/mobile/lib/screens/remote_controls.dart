import 'dart:async';

import 'package:api_client/export.dart' as api;
import 'package:flutter/material.dart';

import '../connection/daemon_session.dart';
import '../connection/remote_commands.dart';
import '../haptics.dart';
import '../theme/dvl_theme.dart';
import '../widgets/alert_box.dart';
import 'track_sheet.dart';

/// The controls of the "Remote" tab (ui-spec section 9): every press is a call to the daemon.
class RemoteControls extends StatefulWidget {
  const RemoteControls({super.key, required this.session});

  final DaemonSession session;

  /// A held arrow repeats about 8 times per second (ADR 0003 section 8).
  static const repeatEvery = Duration(milliseconds: 125);

  @override
  State<RemoteControls> createState() => _RemoteControlsState();
}

class _RemoteControlsState extends State<RemoteControls> {
  late final _commands = RemoteCommands(widget.session);

  @override
  void dispose() {
    _commands.dispose();
    super.dispose();
  }

  /// What every button of the remote does on a press: one vibration, then its action. The
  /// repeats of a held arrow skip it.
  void _pressed(VoidCallback action) {
    haptics.press();
    action();
  }

  void _key(api.KeyRequestKey key) => _commands.send(
    (rest) => rest.remote.pressKey(body: api.KeyRequest(key: key)),
  );

  // The steps of the TV (`seekStep` and `volumeStep` of the desktop player).
  // shortcut: the daemon moves from the last report of the TV, so two presses close together can
  // count for one; send the final value from the player state if this is felt in use.
  void _seek(int deltaMs) => _commands.send(
    (rest) => rest.player.seek(body: api.SeekRequest(deltaMs: deltaMs)),
  );

  void _volume(int delta) => _commands.send(
    (rest) => rest.player.setVolume(body: api.VolumeRequest(delta: delta)),
  );

  void _openTracks(TrackKind kind) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) =>
        TrackSheet(kind: kind, session: widget.session, commands: _commands),
  );

  @override
  Widget build(BuildContext context) {
    // The message is pinned under the scrolled controls: seen without scrolling, and no button
    // moves under the finger.
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(DvlSizes.sideMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: _pad(context)),
                const SizedBox(height: DvlSizes.gridGap),
                _row([
                  _GridButton(
                    icon: Icons.arrow_back,
                    label: 'Back',
                    width: DvlSizes.gridWidth,
                    onPressed: () =>
                        _pressed(() => _key(api.KeyRequestKey.back)),
                  ),
                  _GridButton(
                    icon: Icons.home_outlined,
                    label: 'Home',
                    width: DvlSizes.gridWidth,
                    onPressed: () =>
                        _pressed(() => _key(api.KeyRequestKey.home)),
                  ),
                ]),
                const SizedBox(height: DvlSizes.gridGap),
                ValueListenableBuilder(
                  valueListenable: widget.session.player,
                  builder: (context, state, _) =>
                      _playback(state.playback?.playing),
                ),
                const SizedBox(height: DvlSizes.gridGap),
                _row([
                  _GridButton(
                    icon: Icons.volume_down,
                    label: 'Volume -',
                    semanticLabel: 'Volume down',
                    width: DvlSizes.smallGridWidth,
                    onPressed: () => _pressed(() => _volume(-5)),
                  ),
                  _GridButton(
                    icon: Icons.volume_up,
                    label: 'Volume +',
                    semanticLabel: 'Volume up',
                    width: DvlSizes.smallGridWidth,
                    onPressed: () => _pressed(() => _volume(5)),
                  ),
                ]),
                const SizedBox(height: DvlSizes.gridGap),
                _row([
                  _GridButton(
                    icon: Icons.subtitles_outlined,
                    label: 'Subtitles',
                    width: DvlSizes.gridWidth,
                    onPressed: () =>
                        _pressed(() => _openTracks(TrackKind.subtitles)),
                  ),
                  _GridButton(
                    icon: Icons.audiotrack,
                    label: 'Audio',
                    width: DvlSizes.gridWidth,
                    onPressed: () =>
                        _pressed(() => _openTracks(TrackKind.audio)),
                  ),
                ]),
              ],
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: _commands.error,
          builder: (context, error, _) => error == null
              ? const SizedBox.shrink()
              // A third of the screen at most, for a large text.
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height / 3,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      DvlSizes.sideMargin,
                      DvlSizes.targetGap,
                      DvlSizes.sideMargin,
                      DvlSizes.targetGap,
                    ),
                    child: AlertBox(title: error.title, message: error.message),
                  ),
                ),
        ),
      ],
    );
  }

  /// "Play/Pause" until the phone knows what the TV does.
  Widget _playback(bool? playing) {
    final (icon, label, spoken) = switch (playing) {
      true => (Icons.pause, 'Pause', 'Pause'),
      false => (Icons.play_arrow, 'Play', 'Play'),
      null => (Icons.play_arrow, 'Play/Pause', 'Play or pause'),
    };
    return _row([
      _GridButton(
        icon: Icons.replay_10,
        label: 'Back 10 s',
        semanticLabel: 'Back 10 seconds',
        width: DvlSizes.gridWidth,
        onPressed: () => _pressed(() => _seek(-10000)),
      ),
      _GridButton(
        icon: icon,
        label: label,
        semanticLabel: spoken,
        width: DvlSizes.playWidth,
        primary: true,
        onPressed: () => _pressed(() => _key(api.KeyRequestKey.playPause)),
      ),
      _GridButton(
        icon: Icons.forward_10,
        label: 'Forward 10 s',
        semanticLabel: 'Forward 10 seconds',
        width: DvlSizes.gridWidth,
        onPressed: () => _pressed(() => _seek(10000)),
      ),
    ]);
  }

  /// Buttons side by side at their width of ui-spec 9, narrower on a small phone; one per line
  /// with a large system text, so that no word is broken.
  Widget _row(List<_GridButton> buttons) {
    if (MediaQuery.textScalerOf(context).scale(1) > 1.3) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: DvlSizes.gridGap,
        children: buttons,
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: DvlSizes.gridGap,
      children: [
        for (final button in buttons)
          Flexible(
            flex: button.width.round(),
            child: SizedBox(width: button.width, child: button),
          ),
      ],
    );
  }

  Widget _pad(BuildContext context) {
    final color = DvlTheme.of(context).color;
    return Container(
      width: DvlSizes.padDiameter,
      height: DvlSizes.padDiameter,
      padding: const EdgeInsets.all(DvlSizes.targetGap),
      decoration: BoxDecoration(color: color.surface, shape: BoxShape.circle),
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final (key, label, icon, alignment) in const [
            (
              api.KeyRequestKey.up,
              'Up',
              Icons.keyboard_arrow_up,
              Alignment.topCenter,
            ),
            (
              api.KeyRequestKey.left,
              'Left',
              Icons.keyboard_arrow_left,
              Alignment.centerLeft,
            ),
            (
              api.KeyRequestKey.right,
              'Right',
              Icons.keyboard_arrow_right,
              Alignment.centerRight,
            ),
            (
              api.KeyRequestKey.down,
              'Down',
              Icons.keyboard_arrow_down,
              Alignment.bottomCenter,
            ),
          ])
            Align(
              alignment: alignment,
              child: _Arrow(
                label: label,
                icon: icon,
                onPressed: () => _pressed(() => _key(key)),
                // Not while the previous one is on its way, so nothing piles up to act later.
                onRepeat: () {
                  if (!_commands.busy) _key(key);
                },
              ),
            ),
          Semantics(
            button: true,
            label: 'OK',
            excludeSemantics: true,
            onTap: () => _pressed(() => _key(api.KeyRequestKey.ok)),
            child: Material(
              color: color.accent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _pressed(() => _key(api.KeyRequestKey.ok)),
                child: SizedBox.square(
                  dimension: DvlSizes.okDiameter,
                  child: Center(
                    child: Text(
                      'OK',
                      style: DvlTheme.of(context).text.buttonLarge
                          .copyWith(color: color.onAccent),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// An arrow of the pad: a tap presses once, a hold repeats until the finger lifts or the app
/// leaves the front.
class _Arrow extends StatefulWidget {
  const _Arrow({
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.onRepeat,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final VoidCallback onRepeat;

  @override
  State<_Arrow> createState() => _ArrowState();
}

class _ArrowState extends State<_Arrow> {
  Timer? _repeat;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onInactive: _stop);
  }

  @override
  void dispose() {
    _stop();
    _lifecycle.dispose();
    super.dispose();
  }

  void _start() {
    _stop();
    widget.onPressed();
    _repeat = Timer.periodic(
      RemoteControls.repeatEvery,
      (_) => widget.onRepeat(),
    );
  }

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  Widget build(BuildContext context) {
    // TalkBack gets a tap only: a long press from it would have no release to stop on.
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onPressed,
      // The pointer, not the gesture: a cancelled long press reports no end.
      child: Listener(
        onPointerUp: (_) => _stop(),
        onPointerCancel: (_) => _stop(),
        child: GestureDetector(
          onLongPressStart: (_) => _start(),
          child: InkResponse(
            onTap: widget.onPressed,
            child: SizedBox.square(
              dimension: DvlSizes.touchTarget,
              child: Icon(
                widget.icon,
                size: DvlSizes.padArrow,
                color: DvlTheme.of(context).color.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A button of the grid: icon above its visible label, spoken as [semanticLabel] when the label
/// is not enough. It grows with the text, so nothing is cut.
class _GridButton extends StatelessWidget {
  const _GridButton({
    required this.icon,
    required this.label,
    required this.width,
    required this.onPressed,
    this.semanticLabel,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final String? semanticLabel;
  final double width;
  final bool primary;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final dvl = DvlTheme.of(context);
    final foreground = primary ? dvl.color.onAccent : dvl.color.text;
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      onTap: onPressed,
      child: Material(
        color: primary ? dvl.color.accent : dvl.color.surface,
        borderRadius: BorderRadius.circular(DvlSizes.buttonRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(DvlSizes.buttonRadius),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DvlSizes.gridHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DvlSizes.targetGap / 2,
                vertical: DvlSizes.targetGap,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 24, color: foreground),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: dvl.text.label.copyWith(color: foreground),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

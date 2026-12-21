import 'dart:async';
import 'dart:ui' show AppExitType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'daemon_client.dart';
import 'speech.dart';
import 'theme.dart';

/// Shows a startup screen while [start] runs, then [builder]. When [start] fails, a full-screen
/// error says why, with Retry (focused) and Quit. After a restart on [events], a notice is shown and
/// [builder] is built again (the screen reloads).
class DaemonGate extends StatefulWidget {
  const DaemonGate({
    super.key,
    required this.start,
    required this.builder,
    this.events,
    this.onQuit = quitApp,
  });

  /// Makes sure a daemon answers; throws [DaemonException] with a message for the user.
  final Future<void> Function() start;

  /// The app, once the daemon answers.
  final WidgetBuilder builder;

  /// What happened to the daemon once it answered (`DaemonLauncher.events`): null for a restart,
  /// an error when it stopped for good.
  final Stream<DaemonException?>? events;
  final VoidCallback onQuit;

  @override
  State<DaemonGate> createState() => _DaemonGateState();
}

/// Closes the app through the exit hook of main.dart, which stops the daemon.
void quitApp() =>
    unawaited(ServicesBinding.instance.exitApplication(AppExitType.cancelable));

class _DaemonGateState extends State<DaemonGate> {
  bool _running = false;
  String? _error;
  int _reloads = 0;
  StreamSubscription<DaemonException?>? _events;

  static const restartNotice =
      'The daemon stopped and was started again. The screen was reloaded.';

  @override
  void initState() {
    super.initState();
    _events = widget.events?.listen(_onEvent);
    _start();
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  void _onEvent(DaemonException? stopped) {
    if (!mounted || !_running) return;
    // Back to this screen: a player or a dialog on top used the old daemon, and would hide the error.
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (stopped != null) return _fail(stopped.message);
    setState(() => _reloads++);
    ScaffoldMessenger.of(context).showSnackBar(
      snackBarAnimationStyle: DvlMotion.styleOf(context),
      SnackBar(
        duration: const Duration(seconds: 10),
        content: Row(
          children: [
            Icon(
              Icons.restart_alt,
              color: DvlTheme.of(context).color(ColorRole.text),
            ),
            const SizedBox(width: 12),
            const Expanded(child: Text(restartNotice)),
          ],
        ),
      ),
    );
    _announce(restartNotice);
  }

  void _fail(String message) {
    setState(() {
      _running = false;
      _error = message;
    });
    // The focus goes to Retry, so the message itself is announced.
    _announce(message);
  }

  void _announce(String text) => announce(context, text);

  Future<void> _start() async {
    setState(() {
      _running = false;
      _error = null;
    });
    try {
      await widget.start();
      if (mounted) setState(() => _running = true);
    } on DaemonException catch (e) {
      if (mounted) _fail(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_running) {
      return KeyedSubtree(
        key: ValueKey(_reloads),
        child: widget.builder(context),
      );
    }
    final text = DvlTheme.of(context).text;
    final error = _error;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: error == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Not a LoadingSign: its label would repeat the sentence below.
                        if (!MediaQuery.disableAnimationsOf(context))
                          const CircularProgressIndicator(),
                        const SizedBox(height: 24),
                        Text(
                          'Starting the daemon, this takes a few seconds.',
                          style: text.body,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          header: true,
                          headingLevel: 1,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.error_outline,
                                size: 48,
                                color: DvlTheme.of(context)
                                    .color(ColorRole.error),
                              ),
                              const SizedBox(width: 16),
                              Flexible(
                                child: Text(
                                  'The daemon is not available',
                                  style: text.sectionTitle.copyWith(
                                    color: DvlTheme.of(context)
                                        .color(ColorRole.error),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          error,
                          style: text.body,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 32),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FilledButton(
                              autofocus: true,
                              onPressed: _start,
                              child: const Text('Retry'),
                            ),
                            const SizedBox(width: 24),
                            OutlinedButton(
                              onPressed: widget.onQuit,
                              child: const Text('Quit'),
                            ),
                          ],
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

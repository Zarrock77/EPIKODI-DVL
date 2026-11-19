import 'dart:async';
import 'dart:ui' show AppExitType;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'daemon_client.dart';
import 'focus_style.dart';

/// Shows a startup screen while [start] runs, then [builder]. When [start] fails, a full-screen
/// error says why, with Retry (focused) and Quit.
class DaemonGate extends StatefulWidget {
  const DaemonGate({
    super.key,
    required this.start,
    required this.builder,
    this.onQuit = _quit,
  });

  /// Makes sure a daemon answers; throws [DaemonException] with a message for the user.
  final Future<void> Function() start;

  /// The app, once the daemon answers.
  final WidgetBuilder builder;
  final VoidCallback onQuit;

  @override
  State<DaemonGate> createState() => _DaemonGateState();
}

// Through the exit hook of main.dart, which stops the daemon.
void _quit() =>
    unawaited(ServicesBinding.instance.exitApplication(AppExitType.cancelable));

class _DaemonGateState extends State<DaemonGate> {
  bool _running = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _running = false;
      _error = null;
    });
    try {
      await widget.start();
      if (mounted) setState(() => _running = true);
    } on DaemonException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
      // The focus goes to Retry, so the message itself is announced.
      SemanticsService.sendAnnouncement(
        View.of(context),
        e.message,
        TextDirection.ltr,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_running) return widget.builder(context);
    final theme = Theme.of(context);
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
                        if (!MediaQuery.disableAnimationsOf(context))
                          const CircularProgressIndicator(),
                        const SizedBox(height: 24),
                        Text(
                          'Starting the daemon, this takes a few seconds.',
                          style: theme.textTheme.headlineSmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          header: true,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.error_outline,
                                size: 48,
                                color: theme.colorScheme.error,
                              ),
                              const SizedBox(width: 16),
                              Flexible(
                                child: Text(
                                  'The daemon is not available',
                                  style: theme.textTheme.headlineMedium
                                      ?.copyWith(
                                        color: theme.colorScheme.error,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          error,
                          style: theme.textTheme.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 32),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FilledButton(
                              style: focusRing,
                              autofocus: true,
                              onPressed: _start,
                              child: const Text('Retry'),
                            ),
                            const SizedBox(width: 24),
                            OutlinedButton(
                              style: focusRing,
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

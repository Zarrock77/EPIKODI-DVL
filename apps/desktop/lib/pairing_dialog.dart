import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'daemon_client.dart';

/// A thick white side on the focused button, so the focus never relies on color alone.
final focusRing = ButtonStyle(
  side: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? const BorderSide(color: Colors.white, width: 4)
        : null,
  ),
);

/// Asks the daemon for a pairing code and shows it with the time left (ADR 0004). The phone types it.
class PairingDialog extends StatefulWidget {
  const PairingDialog({super.key, required this.client});

  final DaemonClient client;

  @override
  State<PairingDialog> createState() => _PairingDialogState();
}

class _PairingDialogState extends State<PairingDialog> {
  PairingCode? _code;
  String? _error;
  int _left = 0;
  Timer? _timer;

  String get _address {
    final uri = Uri.parse(widget.client.baseUrl);
    return '${uri.host}:${uri.port}';
  }

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _request() async {
    _timer?.cancel();
    setState(() {
      _code = null;
      _error = null;
    });
    try {
      final code = await widget.client.createPairingCode();
      if (!mounted) return;
      setState(() {
        _code = code;
        _left = code.expiresIn.inSeconds;
      });
      // The focus is on Close and a live region is not read by Orca: announce the code when it appears.
      SemanticsService.sendAnnouncement(
        View.of(context),
        'Pairing code: ${code.code.split('').join(' ')}',
        TextDirection.ltr,
      );
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() => _left--);
        if (_left <= 0) timer.cancel();
      });
    } on DaemonException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    final expired = code != null && _left <= 0;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Semantics(header: true, child: const Text('Pair a phone')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null)
              Row(
                children: [
                  const Icon(Icons.error_outline),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!)),
                ],
              )
            else if (code == null)
              Semantics(
                label: 'Requesting a pairing code',
                child: const CircularProgressIndicator(),
              )
            else ...[
              const Text('Enter this code in the phone app:'),
              const SizedBox(height: 16),
              // The phone shows the address it found: the person compares the two before typing.
              Text('Daemon address: $_address'),
              const SizedBox(height: 16),
              // Spoken digit by digit; the visible spaces keep the digits apart for a person.
              Semantics(
                label: 'Pairing code: ${code.code.split('').join(' ')}',
                child: ExcludeSemantics(
                  child: Text(
                    code.code.split('').join(' '),
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // A ticking value would be read out every second: the readout is silent, the label is static.
              Semantics(
                liveRegion: expired,
                label: expired
                    ? 'The code has expired'
                    : 'The code is valid for ${code.expiresIn.inSeconds} seconds',
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        expired
                            ? Icons.timer_off_outlined
                            : Icons.timer_outlined,
                      ),
                      const SizedBox(width: 8),
                      Text(expired ? 'Expired' : 'Valid for $_left s'),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_error != null || expired)
          FilledButton(
            autofocus: true,
            style: focusRing,
            onPressed: _request,
            child: const Text('New code'),
          ),
        TextButton(
          autofocus: _error == null && !expired,
          style: focusRing,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

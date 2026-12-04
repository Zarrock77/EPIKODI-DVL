import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'daemon_client.dart';
import 'theme.dart';

/// Measures of the pairing dialog (D4 in `docs/design/ui-spec.md`, 6.11), in pixels of the design canvas.
abstract final class _Measures {
  static const contentWidth =
      884.0; // the dialog width 980 minus its padding 48 on each side
  static const qr =
      400.0; // the white square of the QR code, quiet zone included
  static const gap = 48.0; // between the QR code and the code
}

/// Asks the daemon for a pairing code and shows it with the time left (ADR 0004). The phone scans the
/// QR code or types the code.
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
    return AlertDialog(
      scrollable: true,
      title: Semantics(header: true, child: const Text('Pair a phone')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _Measures.contentWidth),
        child: _error != null
            ? Row(
                children: [
                  const Icon(Icons.error_outline),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!)),
                ],
              )
            : code == null
            ? Semantics(
                label: 'Requesting a pairing code',
                child: const CircularProgressIndicator(),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (code.pairingUri == null)
                    SizedBox(
                      width: _Measures.qr,
                      child: const Text(
                        'Phones cannot reach the media center: it only listens on this computer. '
                        'Quit this app and start it again with the environment variable '
                        'MEDIAD_HOST=0.0.0.0 (or restart the daemon with it, if you started it '
                        'yourself). See docs/daemon/configuration.md.',
                      ),
                    )
                  else if (!expired)
                    PairingQr(data: code.pairingUri!, size: _Measures.qr),
                  const SizedBox(width: _Measures.gap),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Enter this code in the phone app:'),
                        const SizedBox(height: 16),
                        // The phone shows the address it found: the person compares the two before typing.
                        Text('Daemon address: $_address'),
                        const SizedBox(height: 16),
                        // Spoken digit by digit; the visible spaces keep the digits apart for a person.
                        Semantics(
                          label:
                              'Pairing code: ${code.code.split('').join(' ')}',
                          // Display size (ui-spec 6.11), on one line: shrunk only if the column is
                          // narrower, at a large text size.
                          child: ExcludeSemantics(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                code.code.split('').join(' '),
                                style: DvlTheme.of(context).text.display
                                    .copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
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
                                Text(
                                  expired ? 'Expired' : 'Valid for $_left s',
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        if (_error != null || expired)
          FilledButton(
            autofocus: true,
            onPressed: _request,
            child: const Text('New code'),
          ),
        TextButton(
          autofocus: _error == null && !expired,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// The QR code of [data] (`mediad://pair?...`, ADR 0004): dark modules on a white square with its
/// 4-module quiet zone, whatever the theme, so a phone camera reads it from a sofa.
class PairingQr extends StatefulWidget {
  const PairingQr({super.key, required this.data, required this.size});

  final String data;

  /// Side of the white square, quiet zone included.
  final double size;

  @override
  State<PairingQr> createState() => _PairingQrState();
}

class _PairingQrState extends State<PairingQr> {
  // Encoded once per code, not on every tick of the countdown that rebuilds the dialog.
  late QrCode _qr = _encode();

  QrCode _encode() => QrCode.fromData(
    data: widget.data,
    errorCorrectLevel: QrErrorCorrectLevel.L,
  );

  @override
  void didUpdateWidget(PairingQr old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _qr = _encode();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final theme = DvlTheme.of(context);
    // A plain painter, not QrImageView: AlertDialog measures intrinsic sizes, which its LayoutBuilder refuses.
    return Semantics(
      image: true,
      label: 'QR code for the phone app. The pairing code that follows does the same job.',
      child: Container(
        width: size,
        height: size,
        // The QR roles of the theme: dark modules on a light square in every theme, the way cameras
        // read them (ui-spec 2.1).
        color: theme.color(ColorRole.qrBackground),
        // size = modules + 2 × 4 quiet modules, all of the same width.
        padding: EdgeInsets.all(4 * size / (_qr.moduleCount + 8)),
        child: CustomPaint(
          painter: QrPainter.withQr(
            qr: _qr,
            gapless: true,
            eyeStyle: QrEyeStyle(
              eyeShape: QrEyeShape.square,
              color: theme.color(ColorRole.qrModule),
            ),
            dataModuleStyle: QrDataModuleStyle(
              dataModuleShape: QrDataModuleShape.square,
              color: theme.color(ColorRole.qrModule),
            ),
          ),
        ),
      ),
    );
  }
}

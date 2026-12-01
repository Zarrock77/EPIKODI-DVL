import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../connection/pairing_uri.dart';
import 'pairing_screen.dart' show minTarget;

/// Builds the camera view; it calls `onScanned` with the text of each code it reads.
/// Tests replace it with a fake.
typedef ScannerView = Widget Function(ValueChanged<String> onScanned);

/// The phone camera (`mobile_scanner`). The plugin asks for the camera permission when the view
/// starts; a refusal comes back through `errorBuilder`.
Widget cameraScanner(ValueChanged<String> onScanned) => MobileScanner(
  onDetect: (capture) {
    final text = capture.barcodes.firstOrNull?.rawValue;
    if (text != null) onScanned(text);
  },
  errorBuilder: (context, error) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Semantics(
        liveRegion: true,
        child: Text(
          error.errorCode == MobileScannerErrorCode.permissionDenied
              ? 'Camera access refused. Type the 6-digit code shown on the TV '
                    'instead, or allow the camera in the phone settings.'
              : 'The camera could not start. Type the 6-digit code shown on '
                    'the TV instead.',
          textAlign: TextAlign.center,
        ),
      ),
    ),
  ),
);

/// Opens the scan screen; returns the invite read, or null when the user goes back to the typed code.
Future<PairingInvite?> scanPairingQr(
  BuildContext context,
  ScannerView scanner,
) => Navigator.of(context).push<PairingInvite>(
  MaterialPageRoute(builder: (_) => QrScanScreen(scanner: scanner)),
);

class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key, required this.scanner});

  final ScannerView scanner;

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  String? _message;
  // The camera reports the same code many times per second: pop once.
  bool _done = false;

  void _onScanned(String text) {
    if (_done) return;
    try {
      final invite = parsePairingUri(text);
      _done = true;
      Navigator.of(context).pop(invite);
    } on PairingUriException catch (error) {
      final message = error.otherVersion
          ? 'This QR code comes from a newer version of DVL that this app '
                'does not know. Type the 6-digit code shown on the TV instead.'
          : 'This is not a DVL pairing QR code. Aim at the QR code shown on '
                'the TV, or type the code.';
      if (message != _message) setState(() => _message = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = _message;
    return Scaffold(
      appBar: AppBar(title: const Text('Scan the QR code')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Aim the camera at the QR code shown on the TV, in the '
                '"Pair a phone" window. Scanning is optional: you can type the '
                'code instead.',
              ),
            ),
            Expanded(
              child: Semantics(
                label: 'Camera preview',
                child: widget.scanner(_onScanned),
              ),
            ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(minTarget, minTarget),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Type the code instead'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

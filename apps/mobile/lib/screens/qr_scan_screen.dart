import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../connection/pairing_uri.dart';
import '../theme/dvl_theme.dart';
import '../widgets/alert_box.dart';
import '../widgets/dvl_button.dart';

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
  errorBuilder: (context, error) => Padding(
    padding: const EdgeInsets.all(DvlSizes.sideMargin),
    child: error.errorCode == MobileScannerErrorCode.permissionDenied
        ? const AlertBox(
            title: 'Camera access refused',
            message:
                'Type the 6-digit code shown on the TV instead, or allow the '
                'camera in the phone settings.',
          )
        : const AlertBox(
            title: 'The camera could not start',
            message: 'Type the 6-digit code shown on the TV instead.',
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
  // Title and explanation of the last unreadable code, null while none.
  (String, String)? _problem;
  // The camera reports the same code many times per second: pop once.
  bool _done = false;

  void _onScanned(String text) {
    if (_done) return;
    try {
      final invite = parsePairingUri(text);
      _done = true;
      Navigator.of(context).pop(invite);
    } on PairingUriException catch (error) {
      final problem = error.otherVersion
          ? (
              'QR code of a newer version',
              'This QR code comes from a newer version of DVL that this app '
                  'does not know. Type the 6-digit code shown on the TV instead.',
            )
          : (
              'Not a pairing QR code',
              'This is not a DVL pairing QR code. Aim at the QR code shown on '
                  'the TV, or type the code.',
            );
      if (problem != _problem) setState(() => _problem = problem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Scaffold(
      appBar: AppBar(title: const Text('Scan the QR code')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(DvlSizes.sideMargin),
          children: [
            const Text(
              'Aim the camera at the QR code shown on the TV, in the '
              '"Pair a phone" window. Scanning is optional: you can type the '
              'code instead.',
            ),
            const SizedBox(height: 16),
            // A square preview: the list scrolls when large text needs the room.
            AspectRatio(
              aspectRatio: 1,
              child: Semantics(
                label: 'Camera preview',
                child: widget.scanner(_onScanned),
              ),
            ),
            const SizedBox(height: 16),
            if (problem != null) ...[
              AlertBox(title: problem.$1, message: problem.$2),
              const SizedBox(height: 16),
            ],
            DvlButton.secondary(
              label: 'Type the code instead',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

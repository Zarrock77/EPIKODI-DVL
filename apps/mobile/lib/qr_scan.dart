import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'daemon_page.dart' show minTarget;
import 'discovery.dart';

/// What the QR code of the TV gives (ADR 0004): the daemon and its one-time code.
typedef PairingInvite = ({DaemonEndpoint daemon, String code});

/// Thrown by [parsePairingUri]. [otherVersion] tells a QR code of a newer format apart from
/// one that is not a pairing QR code at all.
class PairingUriException implements Exception {
  const PairingUriException({this.otherVersion = false});

  final bool otherVersion;
}

/// Reads `mediad://pair?v=1&host=...&port=...&code=...`. The text comes from the camera, so it is
/// untrusted: host and port go through [parseAddress], like a typed address.
PairingInvite parsePairingUri(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null || uri.scheme != 'mediad' || uri.host != 'pair') {
    throw const PairingUriException();
  }
  final query = uri.queryParameters;
  final version = query['v'];
  if (version == null) throw const PairingUriException();
  if (version != '1') throw const PairingUriException(otherVersion: true);
  final host = query['host'];
  final port = query['port'];
  final code = query['code'];
  final daemon = host == null || port == null
      ? null
      : parseAddress('$host:$port');
  if (daemon == null || code == null || !RegExp(r'^\d{6}$').hasMatch(code)) {
    throw const PairingUriException();
  }
  return (daemon: daemon, code: code);
}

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
  MaterialPageRoute(builder: (_) => QrScanPage(scanner: scanner)),
);

class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key, required this.scanner});

  final ScannerView scanner;

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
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

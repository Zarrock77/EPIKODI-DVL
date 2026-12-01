import 'package:flutter/material.dart';

import 'discovery.dart';
import 'pairing_client.dart';
import 'qr_scan.dart';
import 'reconnect.dart';
import 'token_store.dart';

void main() {
  runApp(
    RemoteApp(
      discovery: NsdDaemonDiscovery(),
      pairingClient: HttpPairingClient(),
      tokenStore: SecureTokenStore(),
      probe: const HttpDaemonProbe(),
    ),
  );
}

class RemoteApp extends StatelessWidget {
  const RemoteApp({
    super.key,
    required this.discovery,
    required this.pairingClient,
    required this.tokenStore,
    required this.probe,
    this.scanner = cameraScanner,
  });

  final DaemonDiscovery discovery;
  final PairingClient pairingClient;
  final TokenStore tokenStore;
  final DaemonProbe probe;
  final ScannerView scanner;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Media center remote',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      home: LaunchPage(
        discovery: discovery,
        pairingClient: pairingClient,
        tokenStore: tokenStore,
        probe: probe,
        scanner: scanner,
      ),
    );
  }
}

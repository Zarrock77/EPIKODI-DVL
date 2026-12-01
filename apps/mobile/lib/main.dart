import 'package:flutter/material.dart';

import 'connection/daemon_session.dart';
import 'connection/discovery.dart';
import 'connection/token_store.dart';
import 'screens/launch_screen.dart';
import 'screens/qr_scan_screen.dart';

void main() {
  runApp(
    RemoteApp(
      discovery: NsdDaemonDiscovery(),
      connector: DaemonConnector(store: SecureTokenStore()),
    ),
  );
}

class RemoteApp extends StatelessWidget {
  const RemoteApp({
    super.key,
    required this.discovery,
    required this.connector,
    this.scanner = cameraScanner,
  });

  final DaemonDiscovery discovery;
  final DaemonConnector connector;
  final ScannerView scanner;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DVL',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      home: LaunchScreen(
        discovery: discovery,
        connector: connector,
        scanner: scanner,
      ),
    );
  }
}

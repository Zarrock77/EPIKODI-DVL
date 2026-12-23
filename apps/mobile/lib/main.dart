import 'package:flutter/material.dart';

import 'connection/daemon_session.dart';
import 'connection/discovery.dart';
import 'connection/token_store.dart';
import 'haptics.dart';
import 'screens/launch_screen.dart';
import 'screens/qr_scan_screen.dart';
import 'theme/dvl_theme.dart';

void main() {
  runApp(
    RemoteApp(
      discovery: NsdDaemonDiscovery(),
      connector: DaemonConnector(store: SecureTokenStore()),
    ),
  );
  haptics.load();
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
      theme: dvlTheme(),
      home: LaunchScreen(
        discovery: discovery,
        connector: connector,
        scanner: scanner,
      ),
    );
  }
}

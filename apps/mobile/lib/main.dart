import 'package:flutter/material.dart';

import 'connection/daemon_session.dart';
import 'connection/discovery.dart';
import 'connection/token_store.dart';
import 'screens/discovery_screen.dart';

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
  });

  final DaemonDiscovery discovery;
  final DaemonConnector connector;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DVL',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      home: DiscoveryScreen(discovery: discovery, connector: connector),
    );
  }
}

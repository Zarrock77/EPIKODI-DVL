import 'package:flutter/material.dart';

import 'discovery.dart';
import 'home_page.dart';
import 'pairing_client.dart';
import 'token_store.dart';

void main() {
  runApp(
    RemoteApp(
      discovery: NsdDaemonDiscovery(),
      pairingClient: HttpPairingClient(),
      tokenStore: SecureTokenStore(),
    ),
  );
}

class RemoteApp extends StatelessWidget {
  const RemoteApp({
    super.key,
    required this.discovery,
    required this.pairingClient,
    required this.tokenStore,
  });

  final DaemonDiscovery discovery;
  final PairingClient pairingClient;
  final TokenStore tokenStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Media center remote',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      home: HomePage(
        discovery: discovery,
        pairingClient: pairingClient,
        tokenStore: tokenStore,
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'discovery.dart';
import 'health_client.dart';
import 'home_page.dart';

void main() {
  runApp(
    RemoteApp(
      discovery: NsdDaemonDiscovery(),
      healthClient: HttpHealthClient(),
    ),
  );
}

class RemoteApp extends StatelessWidget {
  const RemoteApp({
    super.key,
    required this.discovery,
    required this.healthClient,
  });

  final DaemonDiscovery discovery;
  final HealthClient healthClient;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Media center remote',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      home: HomePage(discovery: discovery, healthClient: healthClient),
    );
  }
}

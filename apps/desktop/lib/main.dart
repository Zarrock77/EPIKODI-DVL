import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'daemon_client.dart';
import 'home_page.dart';

// Override with: flutter run --dart-define=DAEMON_URL=http://192.168.1.10:8000
const daemonUrl = String.fromEnvironment('DAEMON_URL', defaultValue: 'http://127.0.0.1:8000');

void main() {
  MediaKit.ensureInitialized();
  runApp(SalonApp(client: HttpDaemonClient(daemonUrl)));
}

class SalonApp extends StatelessWidget {
  const SalonApp({super.key, required this.client});

  final DaemonClient client;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Media center',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: Brightness.dark),
      ),
      // Bigger text for a TV 3 m away, on top of the system text size setting (not instead of it).
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(MediaQuery.textScalerOf(context).scale(1.0) * 1.15),
        ),
        child: child!,
      ),
      home: HomePage(client: client),
    );
  }
}

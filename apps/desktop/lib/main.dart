import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show defaultEnterNativeFullscreen;

import 'daemon_client.dart';
import 'daemon_launcher.dart';
import 'focus_navigation.dart';
import 'home_page.dart';
import 'player_link.dart';
import 'player_page.dart';
import 'speech.dart';

// Override with: flutter run --dart-define=DAEMON_URL=http://192.168.1.10:8000
const daemonUrl = String.fromEnvironment(
  'DAEMON_URL',
  defaultValue: 'http://127.0.0.1:8000',
);

// Command line that starts the daemon when it is not running: --dart-define=MEDIAD_COMMAND=... or the
// environment variable of the same name. Default: see DaemonLauncher.resolveCommand.
const _daemonCommand = String.fromEnvironment('MEDIAD_COMMAND');

// Built-in speech synthesis (Linux only), for use without a screen reader: --dart-define=SPEECH=true
const _speech = bool.fromEnvironment('SPEECH');

// The app starts full screen, as on a TV. To keep a window while developing: --dart-define=WINDOWED=true
const _windowed = bool.fromEnvironment('WINDOWED');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized(); // before runApp: the exit listener below needs the binding
  MediaKit.ensureInitialized();
  final launcher = DaemonLauncher(
    daemonUrl,
    command: _daemonCommand.isNotEmpty
        ? _daemonCommand
        : Platform.environment['MEDIAD_COMMAND'],
  );
  try {
    await launcher.ensureRunning();
  } on DaemonException catch (e) {
    // The library screen then says the daemon cannot be reached, and offers Retry.
    debugPrint(e.message);
  }
  final link = PlayerLink(daemonUrl, token: launcher.token)..start();
  AppLifecycleListener(
    onExitRequested: () async {
      await link.close();
      await launcher.stop();
      return AppExitResponse.exit;
    },
  );
  runApp(
    SalonApp(
      client: HttpDaemonClient(daemonUrl, token: launcher.token),
      link: link,
      speak: _speech && Platform.isLinux ? speakWithSpeechDispatcher : null,
    ),
  );
  // After the first frame: the window is only shown then (Windows and Linux runners).
  if (!_windowed) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => defaultEnterNativeFullscreen(),
    );
  }
}

/// The token only goes to the daemon: a play command may carry any URL.
Map<String, String>? headersFor(DaemonClient client, String url) {
  final target = Uri.tryParse(url);
  final daemon = Uri.parse(client.baseUrl);
  final sameOrigin =
      target != null &&
      target.scheme == daemon.scheme &&
      target.host == daemon.host &&
      target.port == daemon.port;
  return sameOrigin ? client.authHeaders : null;
}

class SalonApp extends StatefulWidget {
  const SalonApp({
    super.key,
    required this.client,
    this.link,
    this.playerBuilder,
    this.speak,
  });

  final DaemonClient client;

  /// Built-in speech synthesis, passed to the library. Null: silent (a screen reader does the job).
  final Speak? speak;

  /// Where play commands come from, and where the position goes. Null: a standalone app.
  final PlayerLink? link;

  /// Builds the page opened by a play command. Tests replace it: libmpv is not available there.
  final Widget Function(PlayCommand command)? playerBuilder;

  @override
  State<SalonApp> createState() => _SalonAppState();
}

class _SalonAppState extends State<SalonApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final _volume = PlayerVolume();
  StreamSubscription<PlayCommand>? _commands;

  @override
  void initState() {
    super.initState();
    _commands = widget.link?.commands.listen(_play);
  }

  @override
  void dispose() {
    _commands?.cancel();
    _volume.dispose();
    super.dispose();
  }

  void _play(PlayCommand command) {
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    // Back to the library first, so a new command replaces the video that is playing.
    navigator.popUntil((route) => route.isFirst);
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            widget.playerBuilder?.call(command) ??
            PlayerPage(
              title: command.title,
              url: command.url,
              headers: headersFor(widget.client, command.url),
              onReport: widget.link?.report,
              pauses: widget.link?.pauses,
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigator,
      title: 'Media center',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.dark,
        ),
      ),
      // Bigger text for a TV 3 m away, on top of the system text size setting (not instead of it).
      // FocusNavigation wraps the navigator, so its keys work on every page and dialog; the volume
      // scope too, so every player page shares one volume.
      builder: (context, child) => FocusNavigation(
        child: PlayerVolumeScope(
          volume: _volume,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(
                MediaQuery.textScalerOf(context).scale(1.0) * 1.15,
              ),
            ),
            child: child!,
          ),
        ),
      ),
      home: HomePage(
        client: widget.client,
        link: widget.link,
        speak: widget.speak,
      ),
    );
  }
}

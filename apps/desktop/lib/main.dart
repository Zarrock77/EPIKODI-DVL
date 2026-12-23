import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show defaultEnterNativeFullscreen;

import 'app_shell.dart';
import 'canvas.dart';
import 'daemon_client.dart';
import 'daemon_gate.dart';
import 'daemon_launcher.dart';
import 'device_settings.dart';
import 'event_link.dart';
import 'focus_navigation.dart';
import 'player_link.dart';
import 'player_page.dart';
import 'profiles_page.dart';
import 'speech.dart';
import 'stopped_extensions.dart';
import 'subtitle_style.dart';
import 'theme.dart';

// Override with: flutter run --dart-define=DAEMON_URL=http://192.168.1.10:8000
const daemonUrl = String.fromEnvironment(
  'DAEMON_URL',
  defaultValue: 'http://127.0.0.1:8000',
);

// Command line that starts the daemon when it is not running: --dart-define=MEDIAD_COMMAND=... or the
// environment variable of the same name. Default: see DaemonLauncher.resolveCommand.
const _daemonCommand = String.fromEnvironment('MEDIAD_COMMAND');

// The app starts full screen, as on a TV. To keep a window while developing: --dart-define=WINDOWED=true
const _windowed = bool.fromEnvironment('WINDOWED');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized(); // before runApp: the exit listener below needs the binding
  MediaKit.ensureInitialized();
  ThemeCatalog.shipped = await ThemeCatalog.load(rootBundle);
  final launcher = DaemonLauncher(
    daemonUrl,
    command: _daemonCommand.isNotEmpty
        ? _daemonCommand
        : Platform.environment['MEDIAD_COMMAND'],
  );
  final client = HttpDaemonClient(daemonUrl);
  // Read before the first screen: the built-in speech also reads the startup screen.
  final settings = await DeviceSettings.load(DeviceSettings.defaultFile());
  final voice = systemVoice(() => settings.voiceOptions);
  // It retries until the daemon answers and the token below is set, and reconnects after a restart.
  final link = PlayerLink(daemonUrl)..start();
  final events = EventLink(daemonUrl)..start();
  void useToken() => client.token = link.token = events.token = launcher.token;
  AppLifecycleListener(
    onExitRequested: () async {
      // Bounded: a daemon that cannot be stopped must not keep the app open. It quits by itself
      // once our stdin pipe closes (MEDIAD_EXIT_WITH_PARENT).
      await Future.wait([link.close(), events.close(), launcher.stop()])
          .timeout(const Duration(seconds: 5), onTimeout: () => const []);
      return AppExitResponse.exit;
    },
  );
  // runApp first: the startup screen shows while the daemon starts.
  runApp(
    SalonApp(
      client: client,
      link: link,
      start: () async {
        await launcher.ensureRunning();
        useToken();
      },
      // A restart brings a new token: set it before the screen reloads.
      events: launcher.events.map((stopped) {
        useToken();
        return stopped;
      }),
      changes: events.changes,
      settings: settings,
      speak: voice?.speak,
      voices: voice?.englishVoices,
    ),
  );
  // After the first frame: the window is only shown then (Windows and Linux runners).
  if (!_windowed) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => defaultEnterNativeFullscreen(),
    );
  }
}

/// The keyboard key each key of the phone's remote stands for. Home has none: [SalonApp] closes every
/// page above the first screen, and the app shell, when it is that screen, opens its Home section.
const remoteKeyboardKeys = {
  RemoteKey.up: (LogicalKeyboardKey.arrowUp, PhysicalKeyboardKey.arrowUp),
  RemoteKey.down: (LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown),
  RemoteKey.left: (LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft),
  RemoteKey.right: (
    LogicalKeyboardKey.arrowRight,
    PhysicalKeyboardKey.arrowRight,
  ),
  RemoteKey.ok: (LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter),
  RemoteKey.back: (LogicalKeyboardKey.escape, PhysicalKeyboardKey.escape),
  RemoteKey.playPause: (
    LogicalKeyboardKey.mediaPlayPause,
    PhysicalKeyboardKey.mediaPlayPause,
  ),
};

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
    this.settings,
    this.speak,
    this.voices,
    this.start,
    this.events,
    this.changes,
  });

  final DaemonClient client;

  /// Makes sure the daemon answers, behind a startup screen and an error screen ([DaemonGate]).
  /// Null: the library is shown at once.
  final Future<void> Function()? start;

  /// [DaemonLauncher.events], for the notice after a restart and the error when the daemon stopped.
  final Stream<DaemonException?>? events;

  /// What changes on the daemon ([EventLink.changes]). Null: the screens only read it when they open.
  final Stream<DaemonChange>? changes;

  /// The settings of this device (the built-in speech, « Reduce animations »). Null: the defaults, kept
  /// in memory.
  final DeviceSettings? settings;

  /// The voice of the built-in speech synthesis, used while [DeviceSettings.speech] is on. Null: none
  /// on this system, a screen reader does the job.
  final Speak? speak;

  /// The voices of [speak] to choose from in Settings. Null: the automatic voice alone.
  final Future<List<SpeechVoice>> Function()? voices;

  /// Where play commands come from, and where playback and the volume are reported. Null: a
  /// standalone app.
  final PlayerLink? link;

  /// Builds the page that plays a media, from a play command or from the library. Null: the
  /// [PlayerPage]. Tests replace it: libmpv is not available there.
  final PlayerBuilder? playerBuilder;

  @override
  State<SalonApp> createState() => _SalonAppState();
}

class _SalonAppState extends State<SalonApp> {
  final _navigator = GlobalKey<NavigatorState>();

  /// Tells the home screen when the player, or any page above it, closes. Not a dialog: none
  /// changes the progress, and reading the screen again would lose the focus it gives back.
  final _routes = RouteObserver<PageRoute<void>>();
  final _volume = PlayerVolume();
  late final _settings = widget.settings ?? DeviceSettings();
  late final _speech = switch (widget.speak) {
    final speak? => BuiltInSpeech(
      speak: speak,
      enabled: _settings.speechOn,
      voices: widget.voices,
    ),
    null => null,
  };

  /// The theme shown: the one of the active profile, switched from the settings.
  final _themes = ThemeSelection(ThemeCatalog.shipped);

  /// The subtitle style of the active profile, also for a video sent from the phone.
  final _subtitles = SubtitleStyleSelection();

  /// From the start of the app: an extension may stop before a profile is chosen.
  StoppedExtensions? _stopped;
  StreamSubscription<PlayCommand>? _commands;
  StreamSubscription<RemoteKey>? _keys;
  StreamSubscription<PlaybackCommand>? _volumeCommands;

  @override
  void initState() {
    super.initState();
    _commands = widget.link?.commands.listen(_play);
    _keys = widget.link?.keys.listen(_press);
    _volumeCommands = widget.link?.playback.listen((command) {
      if (command is VolumeCommand) _setVolume(command);
    });
    if (widget.changes case final changes?) {
      _stopped = StoppedExtensions(widget.client, changes);
    }
    // The daemon keeps the volume even when nothing plays: it is reported from the start.
    _volume.addListener(_reportVolume);
    _reportVolume();
  }

  void _reportVolume() =>
      widget.link?.reportVolume(_volume.level, _volume.muted);

  @override
  void dispose() {
    _commands?.cancel();
    _keys?.cancel();
    _volumeCommands?.cancel();
    _stopped?.dispose();
    _volume.dispose();
    _speech?.dispose();
    _themes.dispose();
    _subtitles.dispose();
    super.dispose();
  }

  void _play(PlayCommand command) {
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    // Back to the app shell first, so a new command replaces the video that is playing.
    navigator.popUntil((route) => route.isFirst);
    // A command carries a URL only: for the daemon it is a media outside the library.
    final media = NowPlaying(title: command.title, kind: 'video');
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            widget.playerBuilder?.call(media, command.url, Duration.zero) ??
            PlayerPage(
              media: media,
              url: command.url,
              headers: headersFor(widget.client, command.url),
              link: widget.link,
              subtitleStyle: _subtitles,
            ),
      ),
    );
  }

  /// The volume from the phone: the app's, whether a media plays or not. It is reported back like any
  /// change, and announced as the keyboard would announce it, since no key was pressed here.
  void _setVolume(VolumeCommand command) {
    final message = _volume.set(command.level, muted: command.muted);
    // The context of the navigator: below the speech of the app.
    final context = _navigator.currentContext;
    if (context != null) announce(context, message);
  }

  /// A key of the phone's remote acts as its keyboard key, on whatever screen has the focus. Home
  /// closes whatever is above the first screen (a page, the player, a dialog), so it also stops a video
  /// cast on « Who is watching? » or on the error screen, before the app shell exists.
  void _press(RemoteKey key) {
    if (remoteKeyboardKeys[key] case (final logical, final physical)) {
      pressKey(logical, physical);
    } else if (key == RemoteKey.home) {
      _navigator.currentState?.popUntil((route) => route.isFirst);
    }
  }

  Widget _gate(Widget library) {
    final start = widget.start;
    return start == null
        ? library
        : DaemonGate(
            start: start,
            events: widget.events,
            builder: (_) => library,
          );
  }

  @override
  Widget build(BuildContext context) {
    // A new theme rebuilds the app in place: the routes and the focused element stay.
    return ValueListenableBuilder(
      valueListenable: _themes,
      builder: (context, theme, _) => _app(theme),
    );
  }

  Widget _app(DvlTheme theme) {
    return MaterialApp(
      navigatorKey: _navigator,
      navigatorObservers: [_routes],
      title: 'Media center',
      debugShowCheckedModeBanner: false,
      theme: theme.data,
      // The switch is instant: no animation to remove for « Reduce animations ».
      themeAnimationDuration: Duration.zero,
      // The canvas scales every page and dialog to the screen; the text sizes are those of a TV 3 m
      // away already, so only the system text size is added on top. FocusNavigation wraps the
      // navigator, so its keys work on every page and dialog; the volume scope too, so every player
      // page shares one volume; the settings of the device and the built-in speech too, so every
      // screen reaches them, and « Reduce animations » applies to all of them.
      builder: (context, child) => DeviceSettingsScope(
        settings: _settings,
        child: ReduceAnimations(
          child: SpeechScope(
            speech: _speech,
            child: TvCanvas(
              child: FocusNavigation(
                child: PlayerVolumeScope(volume: _volume, child: child!),
              ),
            ),
          ),
        ),
      ),
      home: _gate(
        ProfileGate(
          client: widget.client,
          home: (profile, onChanged) => AppShell(
            client: widget.client,
            profile: profile,
            onProfileChanged: onChanged,
            themes: _themes,
            subtitles: _subtitles,
            routes: _routes,
            link: widget.link,
            changes: widget.changes,
            stopped: _stopped,
            playerBuilder: widget.playerBuilder,
          ),
        ),
      ),
    );
  }
}

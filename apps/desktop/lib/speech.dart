import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Reads a text aloud, cutting the sentence read before.
typedef Speak = Future<void> Function(String text);

/// A speed of the built-in speech: the same levels on both systems, with the rate each one is given.
/// Normal gives no rate, so it is the speed the voice had before this setting existed.
///
/// `System.Speech` takes a `Rate` from -10 to 10 (10 is about three times as fast); `spd-say` a
/// `--rate` from -100 to 100. The two columns sound close with the default voices (Zira, espeak-ng).
enum SpeechSpeed {
  verySlow('Very slow', windowsRate: -5, speechDispatcherRate: -60),
  slow('Slow', windowsRate: -2, speechDispatcherRate: -30),
  normal('Normal', windowsRate: 0, speechDispatcherRate: 0),
  fast('Fast', windowsRate: 3, speechDispatcherRate: 30),
  veryFast('Very fast', windowsRate: 6, speechDispatcherRate: 60);

  const SpeechSpeed(
    this.label, {
    required this.windowsRate,
    required this.speechDispatcherRate,
  });

  final String label;
  final int windowsRate;
  final int speechDispatcherRate;
}

/// The volumes of the built-in speech, in percent of the volume of the voice. Never 0: the speech
/// would be on and silent, the « Speech » switch is there for that. The volume of the films is
/// another one.
const speechVolumes = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100];

/// A voice installed on the system: [name] selects it, [label] is shown (« Zira »).
typedef SpeechVoice = ({String name, String label});

/// How the built-in speech sounds: [voice] is the [SpeechVoice.name] of the chosen voice, or null
/// for the automatic choice (an English voice when there is one, #446).
@immutable
class VoiceOptions {
  const VoiceOptions({
    this.voice,
    this.speed = SpeechSpeed.normal,
    this.volume = 100,
  }) : assert(volume > 0 && volume <= 100);

  final String? voice;
  final SpeechSpeed speed;

  /// One of [speechVolumes].
  final int volume;

  @override
  bool operator ==(Object other) =>
      other is VoiceOptions &&
      other.voice == voice &&
      other.speed == speed &&
      other.volume == volume;

  @override
  int get hashCode => Object.hash(voice, speed, volume);
}

/// The speech synthesis of the system, for a person with no screen reader.
abstract interface class SystemVoice {
  /// Reads [text] with the voice, speed and volume of the options at that time.
  Future<void> speak(String text);

  /// The English voices installed, to choose from. Empty when there is none, or when the system
  /// cannot tell: the automatic choice is then the only one.
  Future<List<SpeechVoice>> englishVoices();
}

/// speech-dispatcher on Linux, the Windows voice (SAPI) on Windows, null elsewhere. [options] is read
/// at each sentence, so a change applies to the next one.
SystemVoice? systemVoice(VoiceOptions Function() options) => Platform.isLinux
    ? SpeechDispatcherVoice(options)
    : Platform.isWindows
    ? WindowsVoice(options)
    : null;

/// The voice of speech-dispatcher, through `spd-say`.
///
/// `shortcut:` needs the speech-dispatcher package on the system and starts one process per sentence;
/// replace it by a binding if the built-in speech is kept.
@visibleForTesting
class SpeechDispatcherVoice implements SystemVoice {
  SpeechDispatcherVoice(this.options, {this.run = Process.run});

  final VoiceOptions Function() options;

  /// Runs `spd-say`; the tests replace it.
  final Future<ProcessResult> Function(String command, List<String> arguments)
  run;

  /// Read once, to know whether the chosen voice is still installed; read again by [englishVoices].
  Future<List<SpeechVoice>>? _voices;

  @override
  Future<void> speak(String text) async {
    final options = this.options();
    final installed = options.voice == null
        ? const <SpeechVoice>[]
        : await (_voices ??= englishVoices());
    try {
      await run('spd-say', ['--cancel']); // the previous sentence is cut
      await run('spd-say', speechDispatcherArguments(text, options, installed));
    } on ProcessException catch (e) {
      debugPrint('Speech synthesis unavailable: ${e.message}');
    }
  }

  @override
  Future<List<SpeechVoice>> englishVoices() => _voices = () async {
    try {
      final result = await run('spd-say', ['--list-synthesis-voices']);
      if (result.exitCode == 0) {
        return speechDispatcherVoices(result.stdout as String);
      }
      debugPrint('Speech synthesis: no list of voices: ${result.stderr}');
    } on ProcessException catch (e) {
      debugPrint('Speech synthesis unavailable: ${e.message}');
    } on FormatException catch (e) {
      // A name that is not UTF-8: the speech goes on with the automatic choice.
      debugPrint('Speech synthesis: unreadable list of voices: ${e.message}');
    }
    return const <SpeechVoice>[];
  }();
}

/// The `spd-say` arguments that read [text] with [options]. A voice that is not in [installed] gives
/// the automatic choice: an English voice when one is installed, else the default one. Normal speed
/// and 100 % give no option, so they keep the speed and the volume of the system.
@visibleForTesting
List<String> speechDispatcherArguments(
  String text,
  VoiceOptions options,
  List<SpeechVoice> installed,
) {
  final voice = options.voice;
  return [
    if (voice != null && installed.any((v) => v.name == voice)) ...[
      '--synthesis-voice',
      voice,
    ] else ...[
      '--language',
      'en',
    ],
    if (options.speed != SpeechSpeed.normal) ...[
      '--rate',
      '${options.speed.speechDispatcherRate}',
    ],
    // From -100 to 100: 100 % is 100, the default volume of speech-dispatcher, 50 % is 0.
    if (options.volume < 100) ...['--volume', '${options.volume * 2 - 100}'],
    '--',
    text,
  ];
}

/// The English voices in the output of `spd-say --list-synthesis-voices`: a « NAME LANGUAGE
/// VARIANT » header, then one voice per line in columns. A name may hold spaces (« English
/// (America) »), the language and the variant never do.
@visibleForTesting
List<SpeechVoice> speechDispatcherVoices(String output) {
  final line = RegExp(r'^\s*(.+?)\s+(\S+)\s+(\S+)\s*$');
  final names = <String>{};
  for (final match in output.split('\n').map(line.firstMatch).nonNulls) {
    final [name!, language!] = match.groups([1, 2]);
    if (name == 'NAME' && language == 'LANGUAGE') continue;
    if (RegExp(r'^en($|[-_])', caseSensitive: false).hasMatch(language)) {
      names.add(name); // the variants of a voice share its name
    }
  }
  return [for (final name in names) (name: name, label: name)];
}

/// The Windows voice, through `System.Speech` in one PowerShell process that lives as long as the
/// app: it reads one sentence per line of its input, and each line cuts the one before. It stops by
/// itself when the app closes its input (when the app quits).
///
/// Each line is a JSON object: the text, the voice, the rate and the volume to read it with. A voice
/// name is therefore data, never PowerShell code, and a change applies to the next sentence without
/// a restart. For each line, the process writes the voice, rate and volume it used on its output
/// ([used]).
///
/// Dart opens that input as an overlapped (asynchronous) pipe. `[Console]::In` reads it synchronously
/// and never gets a line written while it waits: the voice stopped after one sentence. The script
/// therefore reads the same handle through an asynchronous pipe stream. .NET Framework has no public
/// way to get the handle, hence the reflection.
@visibleForTesting
class WindowsVoice implements SystemVoice {
  WindowsVoice(this.options, {this.silent = false});

  final VoiceOptions Function() options;

  /// Volume 0 whatever the options: the tests stay silent.
  final bool silent;

  /// The PowerShell lines that make `$out`, the output of the process in UTF-8. By default it has the
  /// code page of the console, which is not the one Dart reads: the « é » of a voice name was lost, and
  /// the voice could not be selected by that name.
  @visibleForTesting
  static const utf8Output = r'''
$out = New-Object System.IO.StreamWriter([Console]::OpenStandardOutput(), (New-Object System.Text.UTF8Encoding $false))
$out.AutoFlush = $true
''';

  /// The PowerShell lines that make `$voice`. The app is in English: an English voice when one is
  /// installed, else the default one stays.
  @visibleForTesting
  static const voiceSetup = r'''
Add-Type -AssemblyName System.Speech
$voice = New-Object System.Speech.Synthesis.SpeechSynthesizer
$voice.SelectVoiceByHints('NotSet', 'NotSet', 0, [Globalization.CultureInfo]'en-US')
''';

  // A voice no longer installed (or disabled) makes SelectVoice fail: the automatic one is used. Only
  // [speak] writes the lines it reads, so each one is valid JSON.
  static const _script =
      utf8Output +
      r'''
$handle = [Console].GetProperty('ConsoleInputHandle', [System.Reflection.BindingFlags]'NonPublic,Static').GetValue($null, $null)
$safe = New-Object Microsoft.Win32.SafeHandles.SafePipeHandle($handle, $false)
$pipe = New-Object System.IO.Pipes.NamedPipeClientStream([System.IO.Pipes.PipeDirection]::In, $true, $true, $safe)
$reader = New-Object System.IO.StreamReader($pipe, [System.Text.Encoding]::UTF8)
''' +
      voiceSetup +
      r'''
$automatic = $voice.Voice.Name
$chosen = ''
while ($null -ne ($line = $reader.ReadLine())) {
  $voice.SpeakAsyncCancelAll()
  $sentence = ConvertFrom-Json $line
  if ($sentence.voice -ne $chosen) {
    $chosen = $sentence.voice
    try { $voice.SelectVoice($(if ($chosen) { $chosen } else { $automatic })) }
    catch { $voice.SelectVoice($automatic) }
  }
  $voice.Rate = $sentence.rate
  $voice.Volume = $sentence.volume
  $out.WriteLine("$($voice.Voice.Name)|$($voice.Rate)|$($voice.Volume)")
  if ($sentence.text) { [void]$voice.SpeakAsync($sentence.text) }
}
''';

  /// The installed voices whose language is English, one name per line.
  static const _listScript =
      utf8Output +
      r'''
Add-Type -AssemblyName System.Speech
(New-Object System.Speech.Synthesis.SpeechSynthesizer).GetInstalledVoices() |
  Where-Object { $_.Enabled -and $_.VoiceInfo.Culture.TwoLetterISOLanguageName -eq 'en' } |
  ForEach-Object { $out.WriteLine($_.VoiceInfo.Name) }
''';

  Future<Process>? _process;
  final _used = StreamController<String>.broadcast();

  /// What the process used for each sentence: « Microsoft Zira Desktop|3|80 » (voice, rate, volume).
  @visibleForTesting
  Stream<String> get used => _used.stream;

  @override
  Future<void> speak(String text) async {
    final options = this.options();
    try {
      final process = await (_process ??= _start());
      process.stdin.writeln(
        jsonEncode({
          // One sentence per line: the line breaks of the text become spaces.
          'text': text.replaceAll(RegExp(r'\s+'), ' '),
          'voice': options.voice ?? '',
          'rate': options.speed.windowsRate,
          'volume': silent ? 0 : options.volume,
        }),
      );
    } on ProcessException catch (e) {
      _process = null;
      debugPrint('Speech synthesis unavailable: ${e.message}');
    }
  }

  @override
  Future<List<SpeechVoice>> englishVoices() async {
    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        _listScript,
      ], stdoutEncoding: utf8);
      if (result.exitCode == 0) {
        return [
          for (final name in const LineSplitter().convert(
            result.stdout as String,
          ))
            if (name.trim().isNotEmpty)
              (name: name.trim(), label: windowsVoiceLabel(name.trim())),
        ];
      }
      debugPrint('Speech synthesis: no list of voices: ${result.stderr}');
    } on ProcessException catch (e) {
      debugPrint('Speech synthesis unavailable: ${e.message}');
    }
    return const [];
  }

  /// Closes the input of the voice, as when the app quits, and waits for its end.
  Future<void> close() async {
    final process = await _process;
    if (process == null) return;
    await process.stdin.close();
    await process.exitCode;
  }

  Future<Process> _start() async {
    final process = await Process.start('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      _script,
    ]);
    process.stdin.encoding = utf8;
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_used.add);
    process.stderr
        .transform(const SystemEncoding().decoder)
        .listen((error) => debugPrint('Speech synthesis: $error'));
    // A voice that stopped is started again for the next sentence.
    unawaited(process.exitCode.then((_) => _process = null));
    unawaited(process.stdin.done.catchError((Object _) {}));
    return process;
  }
}

/// The name of a Windows voice as it is shown: « Microsoft Zira Desktop » is « Zira ».
@visibleForTesting
String windowsVoiceLabel(String name) => name
    .replaceFirst(RegExp(r'^Microsoft\s+'), '')
    .replaceFirst(RegExp(r'\s+Desktop$'), '');

/// Announces [text] to the screen reader and to the built-in speech synthesis, for a change the
/// focus does not show (an error, a value, a command from the phone).
void announce(
  BuildContext context,
  String text, {
  Assertiveness assertiveness = Assertiveness.polite,
}) => announcerOf(context)(text, assertiveness: assertiveness);

/// [announce] for a result that may come once [context] is gone (a panel closed meanwhile): read it
/// from the context first, call it later.
void Function(String text, {Assertiveness assertiveness}) announcerOf(
  BuildContext context,
) {
  final view = View.of(context);
  final speech = SpeechScope.maybeOf(context);
  return (text, {assertiveness = Assertiveness.polite}) {
    unawaited(
      SemanticsService.sendAnnouncement(
        view,
        text,
        TextDirection.ltr,
        assertiveness: assertiveness,
      ),
    );
    speech?.say(text);
  };
}

/// The built-in speech synthesis, for a person with no screen reader: while [enabled] is true it
/// reads the element that gets the focus, on every screen, and the announcements ([announce]).
///
/// What it reads comes from the semantics tree, as a screen reader would: the label, the value, the
/// role, the state and the hint of the focused node. When the focus enters a new page, dialog or
/// section of the app shell, the title of it is read first (ui-spec 10: the screen name, then the
/// focused element). The texts of two frames in a row are read together, the announcements first.
class BuiltInSpeech {
  BuiltInSpeech({required this.speak, required this.enabled, this.voices}) {
    enabled.addListener(_switch);
    _switch();
  }

  final Speak speak;
  final ValueListenable<bool> enabled;

  /// The voices to choose from in Settings ([SystemVoice.englishVoices]). Null: the automatic voice
  /// alone.
  final Future<List<SpeechVoice>> Function()? voices;

  SemanticsHandle? _semantics;
  final _pending = <String>[];

  /// What the last flush read: a title just announced by its screen is not read again.
  var _lastSaid = const <String>[];
  var _flushScheduled = false;

  /// Where the focus was read last: to read the title of a page or a section only on the way in.
  FocusNode? _lastFocus;
  int? _lastRoute;
  String? _lastRegion;

  /// Since when the focus is on an element that is not in the semantics tree yet, and how long to wait
  /// for it: while a dialog or a page closes, what is under it is hidden until the end of the animation.
  Duration? _waitingSince;
  static const _longestWait = Duration(milliseconds: 500);

  void _switch() {
    if (enabled.value && _semantics == null) {
      // The tree is built only while an assistive technology asks for it: the speech asks too.
      _semantics = SemanticsBinding.instance.ensureSemantics();
      FocusManager.instance.addListener(_focusChanged);
      _lastFocus = null;
      _lastRoute = null;
      _lastRegion = null;
      _focusChanged(); // what has the focus when it is turned on
    } else if (!enabled.value && _semantics != null) {
      FocusManager.instance.removeListener(_focusChanged);
      _semantics!.dispose();
      _semantics = null;
      _pending.clear();
    }
  }

  void dispose() {
    enabled.removeListener(_switch);
    FocusManager.instance.removeListener(_focusChanged);
    _semantics?.dispose();
    _semantics = null;
  }

  /// Reads [text] at the end of the next frame, before the element that gets the focus meanwhile.
  void say(String text) {
    if (_semantics == null) return;
    _pending.add(text);
    _scheduleFlush();
  }

  void _focusChanged() {
    if (FocusManager.instance.primaryFocus == _lastFocus) return;
    _scheduleFlush();
  }

  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    // At the end of the next frame, not of this one: the semantics tree then says which node has the
    // focus, and a screen that announces an error then focuses its button in the frame after (the
    // startup error and Retry) is read in one go, the button not cutting the error.
    _afterFrame(() => _afterFrame(_flush));
  }

  static void _afterFrame(VoidCallback callback) {
    SchedulerBinding.instance.addPostFrameCallback((_) => callback());
    SchedulerBinding.instance.scheduleFrame();
  }

  void _flush() {
    _flushScheduled = false;
    if (_semantics == null) return;
    final focus = FocusManager.instance.primaryFocus;
    final node = focus == _lastFocus ? null : _focusedNode();
    if (focus != _lastFocus && node == null) {
      final now = SchedulerBinding.instance.currentFrameTimeStamp;
      // The announcements wait too: read now, they would be cut by the element that comes.
      if (now - (_waitingSince ??= now) < _longestWait) return _scheduleFlush();
    }
    _waitingSince = null;
    final texts = [..._pending];
    _pending.clear();
    if (focus != _lastFocus) {
      _lastFocus = focus;
      if (node != null) {
        final (title, element) = _read(node);
        if (title != null &&
            !texts.contains(title) &&
            !_lastSaid.contains(title)) {
          texts.add(title);
        }
        if (element.isNotEmpty && element != title) texts.add(element);
      }
    }
    if (texts.isEmpty) return;
    _lastSaid = texts;
    unawaited(speak(_sentences(texts)));
  }

  /// The title of the page or section the focus just entered (null when it stays in the same), and
  /// what the focused element is.
  (String?, String) _read(SemanticsNode node) {
    final route = _ancestor(node, (data) => data.flagsCollection.scopesRoute);
    final region = _ancestor(node, (data) => data.role == SemanticsRole.main);
    final regionName = region?.getSemanticsData().label;
    String? title;
    if (route?.id != _lastRoute) {
      title = _titleOf(route);
      _lastRoute = route?.id;
      _lastRegion = regionName;
    } else if (regionName != null && regionName != _lastRegion) {
      title = _titleOf(region);
      _lastRegion = regionName;
    }
    return (title, describeNode(node.getSemanticsData()));
  }
}

/// [texts] read one after the other: « Who is watching? Camille, profile », « Home. Spring, button ».
String _sentences(List<String> texts) => texts
    .skip(1)
    .fold(
      texts.first,
      (read, text) =>
          '$read${RegExp(r'[.?!]$').hasMatch(read) ? '' : '.'} $text',
    );

/// The node a screen reader would follow: the one flagged as focused.
SemanticsNode? _focusedNode() {
  SemanticsNode? found;
  bool visit(SemanticsNode node) {
    if (!node.isMergedIntoParent &&
        node.getSemanticsData().flagsCollection.isFocused == Tristate.isTrue) {
      found = node;
      return false;
    }
    node.visitChildren(visit);
    return found == null;
  }

  void visitOwner(PipelineOwner owner) {
    final root = owner.semanticsOwner?.rootSemanticsNode;
    if (root != null && found == null) visit(root);
    owner.visitChildren(visitOwner);
  }

  visitOwner(RendererBinding.instance.rootPipelineOwner);
  return found;
}

SemanticsNode? _ancestor(
  SemanticsNode node,
  bool Function(SemanticsData data) test,
) {
  for (SemanticsNode? n = node.parent; n != null; n = n.parent) {
    if (test(n.getSemanticsData())) return n;
  }
  return null;
}

/// The name of a page, a dialog or a section: the node that names the route, or else its first
/// heading of level 1.
String? _titleOf(SemanticsNode? scope) {
  if (scope == null) return null;
  String? named;
  String? heading;
  bool visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.flagsCollection.namesRoute && data.label.isNotEmpty) {
      named = data.label;
      return false;
    }
    if (heading == null && data.headingLevel == 1 && data.label.isNotEmpty) {
      heading = data.label;
    }
    node.visitChildren(visit);
    return named == null;
  }

  visit(scope); // a route may name itself
  return named ?? heading;
}

/// What a screen reader says for a node: its label, value, role, state and hint, in that order
/// (« Speech, switch, on », « Spring, 2 of 2, button », « Home, link, selected »).
@visibleForTesting
String describeNode(SemanticsData data) {
  final flags = data.flagsCollection;
  final role = flags.isToggled != Tristate.none
      ? 'switch'
      : flags.isChecked != CheckedState.none
      ? 'checkbox'
      : flags.isSlider
      ? 'slider'
      : flags.isTextField
      ? (flags.isObscured ? 'password field' : 'text field')
      : flags.isLink
      ? 'link'
      : flags.isButton
      ? 'button'
      : flags.isHeader
      ? 'heading'
      : flags.isImage
      ? 'image'
      : null;
  return [
    if (data.label.isNotEmpty) data.label,
    // The value of a hidden password is its bullets: nothing to read.
    if (data.value.isNotEmpty && !flags.isObscured) data.value,
    ?role,
    if (flags.isToggled == Tristate.isTrue) 'on',
    if (flags.isToggled == Tristate.isFalse) 'off',
    if (flags.isChecked == CheckedState.isTrue) 'checked',
    if (flags.isChecked == CheckedState.isFalse) 'not checked',
    if (flags.isSelected == Tristate.isTrue) 'selected',
    if (flags.isEnabled == Tristate.isFalse) 'unavailable',
    if (data.hint.isNotEmpty) data.hint,
  ].join(', ');
}

/// Gives [announce] the built-in speech of the app. Null: no speech, the screen reader alone.
class SpeechScope extends InheritedWidget {
  const SpeechScope({super.key, required this.speech, required super.child});

  final BuiltInSpeech? speech;

  static BuiltInSpeech? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SpeechScope>()?.speech;

  @override
  bool updateShouldNotify(SpeechScope oldWidget) => speech != oldWidget.speech;
}

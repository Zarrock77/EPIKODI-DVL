import 'dart:async';
import 'dart:ui' show FlutterView;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack, SubtitleTrack;

import 'components.dart';
import 'daemon_client.dart' show SubtitleFile;
import 'focus_style.dart';
import 'subtitle_style.dart';

/// Measures of the track panel (T15 in `docs/design/ui-spec.md`), in pixels of the design canvas: a
/// dialog of 6.11, its rows as the option rows of the profile menu (D1), the check icon of a list item.
// shortcut: not scaled to the screen yet, like the other dialogs; comes with the default theme (#174).
abstract final class _Measures {
  static const width = 980.0;
  static const padding = 48.0;
  static const radius = 18.0;
  static const edge = 2.0;
  static const sectionGap = 24.0; // between the title and the sections
  static const eyebrowGap =
      12.0; // as between the title of a dialog and its line
  static const rowHeight = 68.0;
  static const rowRadius = 14.0;
  static const rowGap = 12.0;
  static const icon = 24.0;
}

/// The audio tracks of the media that plays, as the panel shows them.
@immutable
class AudioTracks {
  const AudioTracks({
    this.tracks = const [],
    this.selectedId,
    this.described = const {},
  });

  /// The media's own tracks, without libmpv's `auto` and `no`.
  final List<AudioTrack> tracks;

  /// libmpv's id of the track that plays (its `aid`); null: none, or not known yet.
  final String? selectedId;

  /// The ids of the tracks the file flags as audio description (libmpv's `visual-impaired`).
  final Set<String> described;

  /// Whether [track] is an audio description: flagged by the file, or named so.
  bool isDescription(AudioTrack track) =>
      described.contains(track.id) || isDescriptionTitle(track.title);
}

/// Whether a track [title] says it is an audio description (« Audio description », « Audiodescription »,
/// « Described video », « English AD »...). The flag of the file is checked first; many files only have
/// the title.
bool isDescriptionTitle(String? title) =>
    title != null &&
    (RegExp(
          r'audio[ -]?descri|described|descriptive|visually impaired',
          caseSensitive: false,
        ).hasMatch(title) ||
        RegExp(r'\bAD\b').hasMatch(title));

/// English names of the languages, by ISO 639-1 code and by the two ISO 639-2 codes (bibliographic
/// and terminology) that libmpv may give.
// shortcut: the most common languages only; any other code is shown as written in the file.
const _languages = {
  'ar': 'Arabic',
  'ara': 'Arabic',
  'zh': 'Chinese',
  'chi': 'Chinese',
  'zho': 'Chinese',
  'cs': 'Czech',
  'cze': 'Czech',
  'ces': 'Czech',
  'da': 'Danish',
  'dan': 'Danish',
  'nl': 'Dutch',
  'dut': 'Dutch',
  'nld': 'Dutch',
  'en': 'English',
  'eng': 'English',
  'fi': 'Finnish',
  'fin': 'Finnish',
  'fr': 'French',
  'fre': 'French',
  'fra': 'French',
  'de': 'German',
  'ger': 'German',
  'deu': 'German',
  'el': 'Greek',
  'gre': 'Greek',
  'ell': 'Greek',
  'he': 'Hebrew',
  'heb': 'Hebrew',
  'hi': 'Hindi',
  'hin': 'Hindi',
  'hu': 'Hungarian',
  'hun': 'Hungarian',
  'it': 'Italian',
  'ita': 'Italian',
  'ja': 'Japanese',
  'jpn': 'Japanese',
  'ko': 'Korean',
  'kor': 'Korean',
  'no': 'Norwegian',
  'nor': 'Norwegian',
  'nb': 'Norwegian',
  'nob': 'Norwegian',
  'pl': 'Polish',
  'pol': 'Polish',
  'pt': 'Portuguese',
  'por': 'Portuguese',
  'ro': 'Romanian',
  'rum': 'Romanian',
  'ron': 'Romanian',
  'ru': 'Russian',
  'rus': 'Russian',
  'es': 'Spanish',
  'spa': 'Spanish',
  'sv': 'Swedish',
  'swe': 'Swedish',
  'tr': 'Turkish',
  'tur': 'Turkish',
  'uk': 'Ukrainian',
  'ukr': 'Ukrainian',
};

/// The name of the language [code] (« eng », « fr », « pt-BR »), or the code itself when it is not
/// listed. Null for no code, and for the codes that name no language (`und`, `mul`, `zxx`, `mis`).
String? languageName(String? code) {
  final base = code?.trim().split(RegExp('[-_]')).first.toLowerCase() ?? '';
  if (base.isEmpty || const {'und', 'mul', 'zxx', 'mis'}.contains(base)) {
    return null;
  }
  return _languages[base] ?? code!.trim();
}

/// The channels of [track] in words: « Mono », « Stereo », « 5.1 », « 7.1 », else « 3 channels »; null
/// when libmpv does not know them.
String? channelsName(AudioTrack track) => switch (track.channelscount) {
  null || 0 => null,
  1 => 'Mono',
  2 => 'Stereo',
  6 => '5.1',
  8 => '7.1',
  final count => '$count channels',
};

/// What the panel writes and the screen reader says of the audio track [track], the [number]th of the
/// list: its language (else « Track 2 »), its title, its channels, and « Audio description ». The
/// title is left out when it adds nothing: the language again, or the description the mark says.
({String written, String spoken}) describeAudioTrack(
  AudioTrack track,
  int number, {
  required bool description,
}) {
  final language = languageName(track.language);
  final title = track.title?.trim() ?? '';
  final showTitle =
      title.isNotEmpty &&
      title.toLowerCase() != language?.toLowerCase() &&
      !(description && isDescriptionTitle(title));
  final parts = [
    language ?? 'Track $number',
    if (showTitle) title,
    ?channelsName(track),
    if (description) 'Audio description',
  ];
  return (written: parts.join(' · '), spoken: parts.join(', '));
}

/// What can be chosen for the subtitles.
sealed class SubtitleChoice {
  const SubtitleChoice();
}

/// No subtitles.
final class SubtitlesOff extends SubtitleChoice {
  const SubtitlesOff();
}

/// A subtitle track inside the media.
final class EmbeddedSubtitles extends SubtitleChoice {
  const EmbeddedSubtitles(this.track);

  final SubtitleTrack track;
}

/// A subtitle file next to the video, from the daemon.
final class ExternalSubtitles extends SubtitleChoice {
  const ExternalSubtitles(this.file);

  final SubtitleFile file;
}

/// The subtitles of the media that plays, as the panel shows them.
@immutable
class SubtitleTracks {
  const SubtitleTracks({
    this.embedded = const [],
    this.files = const [],
    this.selectedId,
    this.loaded = const {},
    this.failed = const {},
  });

  /// The tracks inside the media, without libmpv's `auto` and `no` nor the files of [loaded].
  final List<SubtitleTrack> embedded;

  /// The files next to the video, in the daemon's order.
  final List<SubtitleFile> files;

  /// libmpv's id of the subtitles shown (its `sid`); null: off.
  final String? selectedId;

  /// libmpv's id of each file already loaded, by file id: a file is loaded once, when it is chosen.
  final Map<int, String> loaded;

  /// The ids of the files that could not be loaded the last time they were chosen.
  final Set<int> failed;

  /// What is shown now.
  SubtitleChoice get selected {
    final id = selectedId;
    if (id == null) return const SubtitlesOff();
    for (final file in files) {
      if (loaded[file.id] == id) return ExternalSubtitles(file);
    }
    for (final track in embedded) {
      if (track.id == id) return EmbeddedSubtitles(track);
    }
    return const SubtitlesOff(); // not listed yet
  }
}

/// What the panel writes and the screen reader says of an embedded subtitle track, the [number]th of
/// the embedded ones: its language (else « Track 2 ») and its title, left out when it is the language
/// again.
({String written, String spoken}) describeEmbeddedSubtitles(
  SubtitleTrack track,
  int number,
) {
  final language = languageName(track.language);
  final title = track.title?.trim() ?? '';
  final parts = [
    language ?? 'Track $number',
    if (title.isNotEmpty && title.toLowerCase() != language?.toLowerCase())
      title,
  ];
  return (written: parts.join(' · '), spoken: parts.join(', '));
}

/// What the panel writes and the screen reader says of a subtitle [file]: its language (else its file
/// name), « External file », then « Forced » and « Hearing impaired » when the name says so.
({String written, String spoken}) describeSubtitleFile(SubtitleFile file) {
  final parts = [
    languageName(file.language) ?? file.fileName,
    'External file',
    if (file.forced) 'Forced',
    if (file.hearingImpaired) 'Hearing impaired',
  ];
  return (written: parts.join(' · '), spoken: parts.join(', '));
}

/// Opens the track panel over the player (T15): [builder] builds it, so it follows the tracks while it
/// is open. Back closes it, and the focus goes back to the button that opened it.
Future<void> showTrackPanel(BuildContext context, WidgetBuilder builder) =>
    showDialog<void>(
      context: context,
      // The `background` role at 70 % (ui-spec 6.11).
      barrierColor: Theme.of(context).scaffoldBackgroundColor
          .withValues(alpha: 0.7),
      builder: builder,
    );

/// « Subtitles and audio » (T15), in two columns. Subtitles: « Off », the tracks inside the media, then
/// the files next to the video. Audio: the audio tracks of the media. What plays is marked with a check.
/// A choice calls [onSubtitles] or [onAudio] and is announced (« Subtitles: English, External file »,
/// « Audio: English, Audio description »); the panel stays open. A file that could not be loaded is
/// announced so and marked on its row, and the check stays on what is shown. The focus starts on the
/// subtitles shown, « Off » when there are none. Below the columns, the subtitle delay of this video, a
/// value picker: Left and Right call [onDelay].
class TrackPanel extends StatelessWidget {
  const TrackPanel({
    super.key,
    required this.subtitles,
    required this.audio,
    required this.delay,
    required this.onSubtitles,
    required this.onAudio,
    required this.onDelay,
  });

  /// The tracks and what plays; the panel follows their changes.
  final ValueListenable<SubtitleTracks> subtitles;
  final ValueListenable<AudioTracks> audio;

  /// The subtitle delay of the video that plays.
  final ValueListenable<Duration> delay;

  /// Applies a choice. Answers false when its file could not be loaded, null when the player closed
  /// before the answer (nothing is announced).
  final Future<bool?> Function(SubtitleChoice) onSubtitles;
  final ValueChanged<AudioTrack> onAudio;
  final ValueChanged<Duration> onDelay;

  static const title = 'Subtitles and audio';
  static const _notLoaded = 'Could not be loaded';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Dialog(
      backgroundColor: colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_Measures.radius),
        side: BorderSide(color: colors.outline, width: _Measures.edge),
      ),
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: SizedBox(
          width: _Measures.width,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(_Measures.padding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The title names the panel, read first (ui-spec 6.11).
                Semantics(
                  header: true,
                  namesRoute: true,
                  child: Text(
                    title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: _Measures.sectionGap),
                // Reading order: the subtitles column, then the audio one.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ValueListenableBuilder<SubtitleTracks>(
                        valueListenable: subtitles,
                        builder: (context, subtitles, _) => _section(
                          'Subtitles',
                          _subtitleRows(context, subtitles),
                        ),
                      ),
                    ),
                    const SizedBox(width: _Measures.padding),
                    Expanded(
                      child: ValueListenableBuilder<AudioTracks>(
                        valueListenable: audio,
                        builder: (context, audio, _) =>
                            _section('Audio', _audioRows(context, audio)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: _Measures.sectionGap),
                ValueListenableBuilder<Duration>(
                  valueListenable: delay,
                  builder: (context, value, _) => _section('Subtitle delay', [
                    _DelayRow(
                      choices: PickerChoices<Duration>(
                        options: SubtitleStyle.delays,
                        value: value,
                        describe: (delay) => delayName(delay).written,
                        speak: (delay) => delayName(delay).spoken,
                        onChanged: (delay) {
                          onDelay(delay);
                          _announce(
                            View.of(context),
                            'Subtitle delay: ${delayName(delay).spoken}',
                          );
                        },
                      ),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String name, List<Widget> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Eyebrow(name),
      const SizedBox(height: _Measures.eyebrowGap),
      for (final (index, row) in rows.indexed) ...[
        if (index > 0) const SizedBox(height: _Measures.rowGap),
        row,
      ],
    ],
  );

  /// Polite: track changes do not interrupt (ui-spec 6.12).
  void _announce(FlutterView view, String message) =>
      SemanticsService.sendAnnouncement(view, message, TextDirection.ltr);

  /// Applies [choice], named [words], then announces what came of it, also when the panel was closed
  /// before a file was loaded.
  Future<void> _choose(
    FlutterView view,
    SubtitleChoice choice,
    String words,
  ) async {
    final applied = await onSubtitles(choice);
    if (applied == null) return;
    _announce(view, switch (choice) {
      _ when !applied => 'Subtitles could not be loaded: $words',
      SubtitlesOff() => 'Subtitles off',
      _ => 'Subtitles: $words',
    });
  }

  List<Widget> _subtitleRows(BuildContext context, SubtitleTracks subtitles) {
    final shown = subtitles.selected;
    final count = 1 + subtitles.embedded.length + subtitles.files.length;
    var position = 0;
    Widget row({
      required Key key,
      required ({String written, String spoken}) words,
      required bool selected,
      required SubtitleChoice choice,
      bool failed = false,
    }) {
      position++;
      return _TrackRow(
        key: key,
        text: failed ? '${words.written} · $_notLoaded' : words.written,
        // The position in the list, as in every list (ui-spec 10, « Semantics »).
        label:
            '${words.spoken}${failed ? ', $_notLoaded' : ''}, $position of $count',
        selected: selected,
        autofocus: selected,
        onPressed: () =>
            unawaited(_choose(View.of(context), choice, words.spoken)),
      );
    }

    return [
      row(
        key: const ValueKey('subtitles off'),
        words: (written: 'Off', spoken: 'Off'),
        selected: shown is SubtitlesOff,
        choice: const SubtitlesOff(),
      ),
      for (final (index, track) in subtitles.embedded.indexed)
        row(
          key: ValueKey('subtitles ${track.id}'),
          words: describeEmbeddedSubtitles(track, index + 1),
          selected: shown is EmbeddedSubtitles && shown.track.id == track.id,
          choice: EmbeddedSubtitles(track),
        ),
      for (final file in subtitles.files)
        row(
          key: ValueKey('subtitle file ${file.id}'),
          words: describeSubtitleFile(file),
          selected: shown is ExternalSubtitles && shown.file.id == file.id,
          choice: ExternalSubtitles(file),
          failed: subtitles.failed.contains(file.id),
        ),
    ];
  }

  List<Widget> _audioRows(BuildContext context, AudioTracks audio) {
    final tracks = audio.tracks;
    if (tracks.isEmpty) {
      return [
        Text(
          'This media has no audio track.',
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ];
    }
    return [
      for (final (index, track) in tracks.indexed)
        _audioRow(context, audio, track, index),
    ];
  }

  Widget _audioRow(
    BuildContext context,
    AudioTracks audio,
    AudioTrack track,
    int index,
  ) {
    final (:written, :spoken) = describeAudioTrack(
      track,
      index + 1,
      description: audio.isDescription(track),
    );
    return _TrackRow(
      key: ValueKey('audio ${track.id}'),
      text: written,
      label: '$spoken, ${index + 1} of ${audio.tracks.length}',
      selected: track.id == audio.selectedId,
      onPressed: () {
        onAudio(track);
        _announce(View.of(context), 'Audio: $spoken');
      },
    );
  }
}

/// A track of the panel: a check icon when it is [selected] (not the colour alone), then its [text].
/// Enter or a click chooses it; the focus is the ring around it.
class _TrackRow extends StatefulWidget {
  const _TrackRow({
    super.key,
    required this.text,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.autofocus = false,
  });

  final String text;

  /// The spoken name, with the position in the list.
  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  State<_TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends State<_TrackRow> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return FocusableActionDetector(
      autofocus: widget.autofocus,
      mouseCursor: SystemMouseCursors.click,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed();
            return null;
          },
        ),
      },
      onFocusChange: (focused) => setState(() => _focused = focused),
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.label,
        onTap: widget.onPressed,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: widget.onPressed,
          child: FocusRing(
            focused: _focused,
            radius: _Measures.rowRadius,
            child: Container(
              constraints: const BoxConstraints(minHeight: _Measures.rowHeight),
              padding: const EdgeInsets.symmetric(
                horizontal: ScreenMeasures.buttonPadding,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(_Measures.rowRadius),
              ),
              child: Row(
                children: [
                  // The room of the icon is kept, so the names stay aligned.
                  SizedBox.square(
                    dimension: _Measures.icon,
                    child: widget.selected
                        ? Icon(
                            Icons.check,
                            size: _Measures.icon,
                            color: colors.primary,
                          )
                        : null,
                  ),
                  const SizedBox(width: ScreenMeasures.buttonIconGap),
                  Expanded(
                    child: Text(
                      widget.text,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The subtitle delay of the video that plays: a value picker (ui-spec 6.8) in a row of the panel.
/// Left and Right change it by 0.1 s, for this video only; the profile keeps its own delay.
class _DelayRow extends StatefulWidget {
  const _DelayRow({required this.choices});

  final PickerChoices<Duration> choices;

  @override
  State<_DelayRow> createState() => _DelayRowState();
}

class _DelayRowState extends State<_DelayRow> {
  var _focused = false;

  static const name = 'For this video';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return FocusableActionDetector(
      shortcuts: adjustShortcuts,
      actions: widget.choices.actions,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: widget.choices.semantics(
        label: 'Subtitle delay, $name',
        hint: 'Later: the subtitles show after the speech.',
        child: FocusRing(
          focused: _focused,
          radius: _Measures.rowRadius,
          child: Container(
            constraints: const BoxConstraints(minHeight: _Measures.rowHeight),
            padding: const EdgeInsets.symmetric(
              horizontal: ScreenMeasures.buttonPadding,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(_Measures.rowRadius),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ValuePicker(choices: widget.choices),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

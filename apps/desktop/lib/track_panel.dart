import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack;

import 'components.dart';
import 'focus_style.dart';

/// Measures of the track panel (T15 in `docs/design/ui-spec.md`), in pixels of the design canvas: a
/// dialog of 6.11, its rows as the option rows of the profile menu (D1), the check icon of a list item.
// shortcut: not scaled to the screen yet, like the other dialogs; comes with the default theme (#174).
abstract final class _Measures {
  static const width = 980.0;
  static const padding = 48.0;
  static const radius = 18.0;
  static const edge = 2.0;
  static const sectionGap = 24.0; // between the title and the first section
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

/// « Subtitles and audio » (T15): the audio tracks of the media, the one that plays marked with a check.
/// Choosing a track calls [onAudio] and is announced (« Audio: English, Audio description »); the panel
/// stays open. The focus starts on the track that plays, else on the first one.
// shortcut: the audio part only; the subtitles come in the same panel with #376.
class TrackPanel extends StatelessWidget {
  const TrackPanel({super.key, required this.audio, required this.onAudio});

  /// The tracks and the one that plays; the panel follows their changes.
  final ValueListenable<AudioTracks> audio;
  final ValueChanged<AudioTrack> onAudio;

  static const title = 'Subtitles and audio';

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
            child: ValueListenableBuilder<AudioTracks>(
              valueListenable: audio,
              builder: (context, audio, _) => Column(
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
                  const Eyebrow('Audio'),
                  const SizedBox(height: _Measures.eyebrowGap),
                  ..._audioRows(context, audio),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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
    final playing = tracks.indexWhere((t) => t.id == audio.selectedId);
    return [
      for (final (index, track) in tracks.indexed) ...[
        if (index > 0) const SizedBox(height: _Measures.rowGap),
        _audioRow(context, audio, track, index, playing),
      ],
    ];
  }

  Widget _audioRow(
    BuildContext context,
    AudioTracks audio,
    AudioTrack track,
    int index,
    int playing,
  ) {
    final count = audio.tracks.length;
    final (:written, :spoken) = describeAudioTrack(
      track,
      index + 1,
      description: audio.isDescription(track),
    );
    return _TrackRow(
      key: ValueKey('audio ${track.id}'),
      text: written,
      // The position in the list, as in every list (ui-spec 10, « Semantics »).
      label: '$spoken, ${index + 1} of $count',
      selected: index == playing,
      autofocus: index == (playing < 0 ? 0 : playing),
      onPressed: () {
        onAudio(track);
        // Polite: track changes do not interrupt (ui-spec 6.12).
        SemanticsService.sendAnnouncement(
          View.of(context),
          'Audio: $spoken',
          TextDirection.ltr,
        );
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

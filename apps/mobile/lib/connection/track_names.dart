import 'package:api_client/export.dart' show Track;

// A copy of `languageName` of the desktop app (`track_panel.dart`): the two apps share no
// interface code, and a package for one table is not worth its setup.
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

/// What the list shows of [track], the [number]th of it: its language (else "Track 2"), then its
/// title, left out when it is the language again.
String trackName(Track track, int number) {
  final language = languageName(track.language);
  final title = track.title?.trim() ?? '';
  return [
    language ?? 'Track $number',
    if (title.isNotEmpty && title.toLowerCase() != language?.toLowerCase())
      title,
  ].join(' · ');
}

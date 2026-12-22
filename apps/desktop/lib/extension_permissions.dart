/// The permissions of an extension in plain words, all in this file: what the user reads before they
/// accept an installation (`docs/desktop/extensions.md`). Each sentence follows « It will be able to »
/// or « It will not be able to ». The permissions themselves are those of the manifest
/// (`docs/extensions/package-format.md`).
library;

const _network = 'network:';

/// The sentence of each permission but `network:<host>`, in the order they are shown when refused.
const _sentences = {
  'storage': 'Keep its own files on this computer',
  'library.read': 'See the titles of your library',
  'library.write': 'Change the information of your films and series',
  'library.add': 'Add videos to your library',
  'playback.read': 'Know what you play, and when',
  'player.control': 'Pause, stop and change the volume of what plays',
  'widget': 'Show a card on the home screen',
};

/// What no permission gives (ADR 0006, section 2).
const neverAllowed =
    'No extension can read your files, start programs or reach the other devices of the house.';

/// What [permission] allows. One this app does not know (of a newer daemon) is shown as it is written,
/// never hidden.
String permissionSentence(String permission) {
  if (permission.startsWith(_network)) {
    return 'Connect to ${permission.substring(_network.length)} on the internet';
  }
  return _sentences[permission] ??
      'Use « $permission », which this version of DVL does not know';
}

/// What an extension that asks for [permissions] is not allowed to do.
List<String> refusedSentences(List<String> permissions) => [
  permissions.any((p) => p.startsWith(_network))
      ? 'Connect to any other site'
      : 'Connect to the internet',
  for (final MapEntry(key: permission, value: sentence) in _sentences.entries)
    if (!permissions.contains(permission)) sentence,
];

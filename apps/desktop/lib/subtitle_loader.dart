import 'package:media_kit/media_kit.dart' show SubtitleTrack;

import 'daemon_client.dart' show SubtitleFile;
import 'track_panel.dart';

/// Applies the choices of the track panel to libmpv, and knows which subtitle files it loaded. Apart
/// from `PlayerPage` and libmpv, so it is tested.
///
/// A file is loaded once (`sub-add`), the first time it is chosen; then it is a track of libmpv. One that
/// could not be loaded (deleted since the index, share unreachable) is tried again when chosen again.
class SubtitleLoader {
  SubtitleLoader({
    required this.select,
    required this.read,
    required this.onChanged,
  });

  /// Shows a track, loading it first when it is a file (`Player.setSubtitleTrack`).
  final Future<void> Function(SubtitleTrack) select;

  /// Reads a property of libmpv (`NativePlayer.getProperty`).
  final Future<String> Function(String property) read;

  /// [loaded] or [failed] changed.
  final void Function() onChanged;

  /// libmpv's track id of each file loaded, by file id.
  final loaded = <int, String>{};

  /// The ids of the files that could not be loaded the last time they were chosen.
  final failed = <int>{};

  Future<void> _last = Future.value();
  var _closed = false;

  /// Applies [choice] once the ones before it are: a file chosen again while it loads is not added
  /// twice. False: its file could not be loaded, and what was shown stays. Null: [close] was called
  /// meanwhile.
  Future<bool?> choose(SubtitleChoice choice) {
    final applied = _last.then((_) => _apply(choice));
    _last = applied.then<void>((_) {}, onError: (_) {});
    return applied;
  }

  /// The player closes: it is not asked anything more.
  void close() => _closed = true;

  Future<bool?> _apply(SubtitleChoice choice) async {
    if (_closed) return null;
    switch (choice) {
      case SubtitlesOff():
        await select(SubtitleTrack.no());
      case EmbeddedSubtitles(:final track):
        await select(track);
      case ExternalSubtitles(:final file):
        if (loaded[file.id] case final id?) {
          await select(SubtitleTrack(id, file.fileName, file.language));
        } else {
          return _load(file);
        }
    }
    return _closed ? null : true;
  }

  Future<bool?> _load(SubtitleFile file) async {
    await select(
      SubtitleTrack.uri(
        file.url,
        title: file.fileName,
        language: file.language,
      ),
    );
    final id = await _trackFrom(file.url);
    if (_closed) return null;
    if (id == null) {
      failed.add(file.id);
    } else {
      failed.remove(file.id);
      loaded[file.id] = id;
    }
    onChanged();
    return id != null;
  }

  /// libmpv's id of the subtitle track that comes from [url]; null when it has none. media_kit does not
  /// tell when `sub-add` fails, and the selected track (`sid`) does not either: it is still the one
  /// before. Only the track list does.
  Future<String?> _trackFrom(String url) async {
    Future<String> property(String name) async =>
        _closed ? '' : await read('track-list/$name');
    final count = int.tryParse(await property('count')) ?? 0;
    for (var i = 0; i < count; i++) {
      if (await property('$i/type') == 'sub' &&
          await property('$i/external-filename') == url) {
        return property('$i/id');
      }
    }
    return null;
  }
}

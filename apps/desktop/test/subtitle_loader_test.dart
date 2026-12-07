import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show SubtitleTrack;
import 'package:salon_desktop/daemon_client.dart' show SubtitleFile;
import 'package:salon_desktop/subtitle_loader.dart';
import 'package:salon_desktop/track_panel.dart';

const german = SubtitleFile(
  id: 7,
  fileName: 'test5.de.srt',
  url: 'http://127.0.0.1:8000/sources/1/stream?path=/test5.de.srt',
  language: 'de',
);
const embedded = EmbeddedSubtitles(SubtitleTrack('3', null, 'ger'));

/// libmpv as it was seen to behave: `sub-add` adds a track even when the URL is already loaded, and one
/// that fails changes nothing, the track shown included.
class FakeMpv {
  final tracks = [
    {'type': 'video', 'id': '1'},
    {'type': 'audio', 'id': '1'},
    {'type': 'sub', 'id': '3'},
  ];
  String sid = 'no';

  /// The daemon cannot send the files (deleted, share unreachable).
  bool refusing = false;

  /// What each `sub-add` waits for.
  Future<void> answer = Future.value();

  Future<void> select(SubtitleTrack track) async {
    if (!track.uri) {
      sid = track.id;
      return;
    }
    await answer;
    if (refusing) return;
    sid = '${tracks.length + 1}';
    tracks.add({'type': 'sub', 'id': sid, 'external-filename': track.id});
  }

  Future<String> read(String property) async {
    final parts = property.split('/');
    expect(parts.first, 'track-list');
    return parts[1] == 'count'
        ? '${tracks.length}'
        : tracks[int.parse(parts[1])][parts[2]] ?? '';
  }
}

void main() {
  late FakeMpv mpv;
  late SubtitleLoader loader;
  late int changes;

  setUp(() {
    mpv = FakeMpv();
    changes = 0;
    loader = SubtitleLoader(
      select: mpv.select,
      read: mpv.read,
      onChanged: () => changes++,
    );
  });

  test('a file is loaded once, then selected by its track id', () async {
    expect(await loader.choose(const ExternalSubtitles(german)), isTrue);
    expect(loader.loaded, {7: '4'});
    expect(changes, 1);

    expect(await loader.choose(const SubtitlesOff()), isTrue);
    expect(mpv.sid, 'no');
    expect(await loader.choose(const ExternalSubtitles(german)), isTrue);
    expect(mpv.sid, '4');
    expect(mpv.tracks, hasLength(4)); // not added again
  });

  test(
    'a file that cannot be loaded is not taken for the track still shown',
    () async {
      await loader.choose(embedded);
      mpv.refusing = true;

      expect(await loader.choose(const ExternalSubtitles(german)), isFalse);
      expect(mpv.sid, '3');
      expect(loader.loaded, isEmpty); // the embedded track stays listed
      expect(loader.failed, {7});
      expect(changes, 1);

      // The share is back: chosen again, it is tried again.
      mpv.refusing = false;
      expect(await loader.choose(const ExternalSubtitles(german)), isTrue);
      expect(loader.loaded, {7: '4'});
      expect(loader.failed, isEmpty);
    },
  );

  test('a file chosen twice while it loads is added once', () async {
    final loading = Completer<void>();
    mpv.answer = loading.future;
    final first = loader.choose(const ExternalSubtitles(german));
    final second = loader.choose(const ExternalSubtitles(german));
    loading.complete();

    expect([await first, await second], [true, true]);
    expect(mpv.tracks, hasLength(4));
    expect(mpv.sid, loader.loaded[7]);
  });

  test('once closed, libmpv is not asked anything more', () async {
    final loading = Completer<void>();
    mpv.answer = loading.future;
    final pending = loader.choose(const ExternalSubtitles(german));
    final next = loader.choose(embedded);
    await Future<void>.delayed(Duration.zero);
    loader.close();
    loading.complete();

    expect([await pending, await next], [null, null]);
    expect(loader.loaded, isEmpty);
    expect(changes, 0);
    expect(mpv.sid, isNot('3'));
  });
}

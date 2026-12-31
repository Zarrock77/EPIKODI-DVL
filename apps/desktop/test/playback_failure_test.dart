import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart'
    show AudioTrack, PlayerState, Tracks, VideoTrack;
import 'package:salon_desktop/playback_failure.dart';

// No testWidgets in this file: the widget test binding replaces HttpClient with one that answers 400.
void main() {
  group('diagnosePlaybackFailure', () {
    late HttpServer server;
    late List<HttpRequest> requests;

    // A real server on the loopback interface: /<status> answers that status, /slow/<status> answers
    // it after 300 ms, /silent never answers.
    setUp(() async {
      requests = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requests.add(request);
        final status = int.tryParse(request.uri.pathSegments.last);
        if (request.uri.pathSegments.first == 'slow') {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        if (status != null) {
          request.response
            ..statusCode = status
            ..close();
        }
      });
    });
    tearDown(() => server.close(force: true));

    String url(String path) => 'http://127.0.0.1:${server.port}/$path';

    test('the status of the stream tells why it failed', () async {
      final causes = {
        for (final status in [206, 200, 401, 403, 404, 502, 504, 500, 416])
          status: await diagnosePlaybackFailure(url('$status')),
      };

      expect(causes, {
        206: PlaybackFailure.unsupported, // it is sent: the file is the problem
        200: PlaybackFailure.unsupported,
        401: PlaybackFailure.unauthorized,
        403: PlaybackFailure.unauthorized,
        404: PlaybackFailure.notFound,
        502: PlaybackFailure.shareUnreachable,
        504: PlaybackFailure.shareUnreachable,
        500: PlaybackFailure.failed,
        416: PlaybackFailure.failed,
      });
    });

    test('a website that does not answer is named, not a share', () async {
      final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();

      expect(
        await diagnosePlaybackFailure('https://127.0.0.1:$port/a.mp4'),
        PlaybackFailure.siteUnreachable,
      );
    });

    test('asks again for one byte, with the same headers', () async {
      await diagnosePlaybackFailure(
        url('206'),
        headers: {'Authorization': 'Bearer t0k'},
      );

      expect(requests.single.headers.value('authorization'), 'Bearer t0k');
      expect(requests.single.headers.value('range'), 'bytes=0-0');
    });

    test('no answer in time is a server that does not answer', () async {
      expect(
        await diagnosePlaybackFailure(
          url('silent'),
          answerTimeout: const Duration(milliseconds: 200),
        ),
        PlaybackFailure.serverUnreachable,
      );
    });

    test('waits longer for the answer than for the connection: the daemon is slow to say 502', () async {
      expect(
        await diagnosePlaybackFailure(
          url('slow/502'),
          connectTimeout: const Duration(milliseconds: 200),
          answerTimeout: const Duration(seconds: 5),
        ),
        PlaybackFailure.shareUnreachable,
      );
    });

    test('a URL that names no server is not a valid address', () async {
      expect(
        await diagnosePlaybackFailure('http://'),
        PlaybackFailure.invalidAddress,
      );
    });

    test('a refused connection is a server that does not answer', () async {
      final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();

      expect(
        await diagnosePlaybackFailure('http://127.0.0.1:$port/a.mkv'),
        PlaybackFailure.serverUnreachable,
      );
    });

    test('a file path, or a file URI, is looked up on the disk', () async {
      final dir = await Directory.systemTemp.createTemp('dvl_playback_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}${Platform.pathSeparator}film.mkv')
        ..writeAsStringSync('not a video');
      final gone = '${dir.path}${Platform.pathSeparator}gone.mkv';

      expect(
        await diagnosePlaybackFailure(file.path),
        PlaybackFailure.unsupported,
      );
      expect(
        await diagnosePlaybackFailure(file.uri.toString()),
        PlaybackFailure.unsupported,
      );
      expect(await diagnosePlaybackFailure(gone), PlaybackFailure.notFound);
      expect(
        await diagnosePlaybackFailure(Uri.file(gone).toString()),
        PlaybackFailure.notFound,
      );
    });
  });

  test('an error means the media cannot be opened only before libmpv listed its tracks or its duration', () {
    // Measured on Windows: every failure comes with neither (media_kit's `auto` and `no` only).
    expect(cannotOpen(const PlayerState()), isTrue);
    const opened = Tracks(
      video: [
        VideoTrack('auto', null, null),
        VideoTrack('no', null, null),
        VideoTrack('1', null, null),
      ],
      audio: [
        AudioTrack('auto', null, null),
        AudioTrack('no', null, null),
        AudioTrack('2', null, null),
      ],
    );
    // A VP8 video while libmpv tries the hardware decoders: opened, then played in software.
    expect(
      cannotOpen(
        const PlayerState(tracks: opened, duration: Duration(seconds: 150)),
      ),
      isFalse,
    );
    // The same WebM with no duration (as a browser records it), or with no usable sound device:
    // the tracks are listed before the error, the duration later or never.
    expect(cannotOpen(const PlayerState(tracks: opened)), isFalse);
    // A song: one audio track only.
    expect(
      cannotOpen(
        const PlayerState(
          tracks: Tracks(
            audio: [
              AudioTrack('auto', null, null),
              AudioTrack('no', null, null),
              AudioTrack('1', null, null),
            ],
          ),
        ),
      ),
      isFalse,
    );
  });

  test('each failure has its own short code for the daemon', () {
    final codes = PlaybackFailure.values.map((f) => f.code);
    expect(codes.toSet(), hasLength(PlaybackFailure.values.length));
    expect(codes.every((c) => c.isNotEmpty && c.length <= 64), isTrue);
  });
}

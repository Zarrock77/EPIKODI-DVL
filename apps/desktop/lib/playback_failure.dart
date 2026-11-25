import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart' show PlayerState;

/// Whether an error libmpv reports in this [state] means the media cannot be opened. libmpv reports
/// its errors through its log only, and also the ones it recovers from: on Windows a VP8 video logs
/// « Could not open codec. » while libmpv tries the hardware decoders, then plays in software. Its
/// demuxer gives the duration once it opened the file, so only an error before that means the media
/// cannot be opened (unreadable, missing, refused or unreachable).
bool cannotOpen(PlayerState state) => state.duration == Duration.zero;

/// Why a media cannot be played: what the player shows (what happened, what to do) and the `code` of
/// the `error` it reports to the daemon (the daemon's own error codes where one matches).
enum PlaybackFailure {
  /// The file can be read, but libmpv cannot play it.
  unsupported(
    'unsupported_format',
    'This media cannot be played',
    'Its format is not supported, or the file is damaged. Choose another media, or check the file '
        'on the computer or the share that holds it.',
  ),
  notFound(
    'not_found',
    'This media cannot be found',
    'It was moved or deleted after the library was scanned. To scan the library again, open '
        'Sources and come back to it.',
  ),
  unauthorized(
    'unauthorized',
    'The daemon refused to send this media',
    'It no longer recognises this app. Quit the app and start it again.',
  ),
  shareUnreachable(
    'source_unreachable',
    'The share that holds this media cannot be reached',
    'Check that the share is on and on the same network as this computer, then play the media '
        'again.',
  ),
  serverUnreachable(
    'unreachable',
    'The server that holds this media does not answer',
    'Check that it is on and on the same network as this computer, then play the media again.',
  ),
  failed(
    'failed',
    'This media cannot be played',
    'The server that holds it answered with an error. Try again later, or choose another media.',
  );

  const PlaybackFailure(this.code, this.title, this.advice);

  final String code;
  final String title;

  /// What happened and what to do.
  final String advice;
}

/// Why [url] could not be opened, once libmpv failed to: its errors are log lines that do not say
/// why (a 401 and a 404 read the same). A file path is looked up on the disk; an http URL is asked
/// again, for one byte, with the same [headers]. No answer within [timeout] is a server that does not
/// answer.
Future<PlaybackFailure> diagnosePlaybackFailure(
  String url, {
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    final path = uri != null && uri.isScheme('file') ? uri.toFilePath() : url;
    return await File(path).exists()
        ? PlaybackFailure.unsupported
        : PlaybackFailure.notFound;
  }
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    headers?.forEach(request.headers.set);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
    final response = await request.close().timeout(timeout);
    return switch (response.statusCode) {
      // The server sends it: the file itself is the problem.
      < 300 => PlaybackFailure.unsupported,
      401 || 403 => PlaybackFailure.unauthorized,
      404 || 410 => PlaybackFailure.notFound,
      // The daemon answers 502 when the share behind its stream route cannot be reached.
      502 || 503 || 504 => PlaybackFailure.shareUnreachable,
      _ => PlaybackFailure.failed,
    };
  } on IOException {
    return PlaybackFailure.serverUnreachable;
  } on TimeoutException {
    return PlaybackFailure.serverUnreachable;
  } finally {
    // The body is not read: a server that ignores the range would send the whole file.
    client.close(force: true);
  }
}

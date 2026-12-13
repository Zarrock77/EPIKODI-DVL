import 'dart:io';

import 'package:dio/dio.dart';

/// How the app reacts to a failed call to the daemon (ADR 0003 error codes).
enum AppErrorKind {
  /// `unauthorized` on an authenticated call: the token was revoked or is unknown. The shell goes
  /// back to pairing.
  unauthorized,

  /// `POST /pair` answered 401 or 403: the code is wrong, expired or already used.
  codeRefused,

  /// `too_many_attempts`: pairing is blocked for a while, see [AppError.retryAfter].
  tooManyAttempts,

  /// `player_not_connected`: no desktop app is registered as the player.
  playerNotConnected,

  /// `nothing_playing`: a playback command with nothing playing on the TV.
  nothingPlaying,

  /// `volume_unknown`: the player has not reported its volume yet.
  volumeUnknown,

  /// `source_unreachable`: a share or a provider behind the daemon did not answer.
  sourceUnreachable,

  /// No answer at all: network down, wrong address, timeout.
  unreachable,

  /// Any other answer, or a body that does not follow the schema.
  unexpected,
}

/// The only error the screens see: [AppError.from] maps whatever a call threw.
class AppError implements Exception {
  const AppError(this.kind, {this.code, this.retryAfter});

  /// Maps an HTTP failure or a [DioException] to an [AppError]; any other error is
  /// [AppErrorKind.unexpected].
  factory AppError.from(Object error) {
    if (error is AppError) return error;
    if (error is! DioException) return const AppError(AppErrorKind.unexpected);
    final response = error.response;
    if (response == null) {
      // Dio rethrows a socket error after the connection opened (reset, Wi-Fi lost) as
      // `unknown`; any other `unknown` without an answer is a body of the wrong type.
      final lost =
          error.error is SocketException || error.error is HttpException;
      return AppError(
        error.type == DioExceptionType.unknown && !lost
            ? AppErrorKind.unexpected
            : AppErrorKind.unreachable,
      );
    }
    final data = response.data;
    // The `code` of the body; a body without one (a proxy, a crash) falls back on the status.
    final code = data is Map && data['code'] is String
        ? data['code'] as String
        : _statusCodes[response.statusCode];
    final kind = switch (code) {
      'unauthorized' => AppErrorKind.unauthorized,
      'too_many_attempts' => AppErrorKind.tooManyAttempts,
      'player_not_connected' => AppErrorKind.playerNotConnected,
      'source_unreachable' => AppErrorKind.sourceUnreachable,
      'nothing_playing' => AppErrorKind.nothingPlaying,
      'volume_unknown' => AppErrorKind.volumeUnknown,
      _ => AppErrorKind.unexpected,
    };
    return AppError(
      kind,
      code: code,
      retryAfter: kind == AppErrorKind.tooManyAttempts
          ? _retryAfter(response)
          : null,
    );
  }

  final AppErrorKind kind;

  /// The `code` the daemon answered (or the one of its status), null without an answer.
  final String? code;

  /// Only for [AppErrorKind.tooManyAttempts], when the daemon sent `Retry-After`.
  final Duration? retryAfter;

  /// The default code of a status (`daemon/mediad/api/errors.py`), for the statuses the app tests.
  static const _statusCodes = {
    401: 'unauthorized',
    403: 'forbidden',
    429: 'too_many_attempts',
    502: 'source_unreachable',
  };

  // shortcut: only the delay-seconds form of Retry-After, not the HTTP-date form.
  static Duration? _retryAfter(Response<dynamic> response) {
    final seconds = int.tryParse(response.headers.value('retry-after') ?? '');
    return seconds == null || seconds <= 0 ? null : Duration(seconds: seconds);
  }

  /// A few words for the title of the alert.
  String get title => switch (kind) {
    AppErrorKind.unauthorized => 'Not paired any more',
    AppErrorKind.codeRefused => 'Code refused',
    AppErrorKind.tooManyAttempts => 'Pairing blocked',
    AppErrorKind.playerNotConnected => 'No player',
    AppErrorKind.sourceUnreachable => 'Source unreachable',
    AppErrorKind.nothingPlaying => 'Nothing playing',
    AppErrorKind.volumeUnknown => 'Volume unknown',
    AppErrorKind.unreachable => 'No answer',
    AppErrorKind.unexpected => 'Unexpected answer',
  };

  /// What happened and what to do, for the user.
  String get message => switch (kind) {
    AppErrorKind.unauthorized =>
      'This phone is no longer paired with this media center. '
          'Ask for a new code on the TV and pair again.',
    AppErrorKind.codeRefused =>
      'Code refused: it is wrong, expired (a code lasts 2 minutes) or '
          'already used. Check the code on the TV, or ask for a new one.',
    AppErrorKind.tooManyAttempts =>
      'Too many wrong codes: pairing is blocked ${_wait()}. '
          'Try again then, with a new code from the TV.',
    AppErrorKind.playerNotConnected =>
      'No player is connected: open DVL on the TV, then try again.',
    AppErrorKind.sourceUnreachable =>
      'A source of the media center does not answer. Check that it is on '
          'and on the same network, then try again.',
    AppErrorKind.nothingPlaying =>
      'Nothing is playing on the TV: start something, then try again.',
    AppErrorKind.volumeUnknown =>
      'The TV has not told its volume yet: try again in a moment.',
    AppErrorKind.unreachable =>
      'The media center does not answer. Check that it is on and that this '
          'phone is on the same Wi-Fi, then try again.',
    AppErrorKind.unexpected =>
      'The media center answered something unexpected. Try again; if it '
          'goes on, update the app and the media center.',
  };

  String _wait() {
    final wait = retryAfter;
    if (wait == null) return 'for a few minutes';
    final minutes = (wait.inSeconds / 60).ceil();
    return minutes <= 1 ? 'for about 1 minute' : 'for about $minutes minutes';
  }

  @override
  String toString() => 'AppError($kind, code: $code)';
}

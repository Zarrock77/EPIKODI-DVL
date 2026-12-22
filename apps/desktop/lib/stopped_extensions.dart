import 'dart:async';

import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'event_link.dart';
import 'theme.dart';

/// Why an extension was stopped, in plain words after « because » (the reasons of the daemon:
/// docs/daemon/extension-runtime.md, « Failures »).
String failureWords(String reason) => switch (reason) {
  'cannot_start' => 'it could not start',
  'crashed' => 'it crashed',
  'no_answer' => 'it did not answer',
  'invalid_messages' => 'it sent messages DVL cannot use',
  'too_much_memory' => 'it used too much memory',
  'too_much_cpu' => 'it slowed this computer down',
  _ => 'something went wrong in it', // of a newer daemon
};

/// The messages about the extensions stopped after a failure (#475), one per extension, kept until the
/// user closes them. [AppShell] shows them and reads them out, never over a film.
///
/// The extensions are read again each time [changes] says so: a failure is told once, whatever the
/// number of events or connections. One older than the app is not news: it is written in the Extensions
/// section only.
class StoppedExtensions extends ChangeNotifier {
  StoppedExtensions(
    this._client,
    Stream<DaemonChange> changes, {
    DateTime? since,
  }) : _since = since ?? DateTime.now() {
    _subscription = changes
        .where((change) => change == DaemonChange.extensions)
        .listen((_) => _read());
  }

  final DaemonClient _client;
  final DateTime _since;
  late final StreamSubscription<DaemonChange> _subscription;
  var _disposed = false;

  /// The failures told, by extension and time.
  final _told = <(String, DateTime)>{};
  final _messages = <String, String>{};
  final _unread = <String>[];

  /// The most extensions named at once: they may all stop together, and the content keeps its place.
  static const _most = 3;

  /// The sentences to show, the last failure at the end; empty when there is nothing to say.
  List<String> get messages => _sentences([..._messages.values]);

  /// The sentences about the failures not read out yet. Each failure is given once.
  List<String> takeUnread() {
    final unread = _sentences(_unread);
    _unread.clear();
    return unread;
  }

  static List<String> _sentences(List<String> failures) {
    if (failures.isEmpty) return const [];
    final others = failures.length - _most;
    return [
      if (others > 0)
        '$others other ${others == 1 ? 'extension was' : 'extensions were'} stopped: see Extensions.',
      ...failures.skip(others > 0 ? others : 0),
      'The rest of DVL still works.',
    ];
  }

  Future<void> _read() async {
    final List<InstalledExtension> extensions;
    try {
      extensions = await _client.extensions();
    } on DaemonException {
      return; // the daemon is going away: everything is read again after the next connection
    }
    if (_disposed) return;
    var news = false;
    for (final e in extensions) {
      final failure = e.failure;
      if (e.state != 'failed' ||
          failure == null ||
          !failure.at.isAfter(_since) ||
          !_told.add((e.id, failure.at))) {
        continue;
      }
      final message =
          '${e.name} was stopped because ${failureWords(failure.reason)}.';
      _messages
        ..remove(e.id) // a new failure of the same extension goes last
        ..[e.id] = message;
      _unread.add(message);
      news = true;
    }
    if (news) notifyListeners();
  }

  /// The user closed the messages.
  void close() {
    _messages.clear();
    _unread.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

/// The box of [StoppedExtensions], an alert (ui-spec 6.13, E03) that takes no focus: « Close » is reached
/// with the arrows. Not a live region: [AppShell] reads the messages out, once.
class StoppedExtensionsNotice extends StatelessWidget {
  const StoppedExtensionsNotice({
    super.key,
    required this.messages,
    required this.closeNode,
    required this.onClose,
  });

  final List<String> messages;
  final FocusNode closeNode;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    return Container(
      padding: const EdgeInsets.all(ScreenMeasures.alertPadding),
      decoration: BoxDecoration(
        color: color(ColorRole.surface),
        borderRadius: BorderRadius.circular(ScreenMeasures.alertRadius),
        border: Border.all(
          color: color(ColorRole.error),
          width: ScreenMeasures.alertEdge,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline,
            size: ScreenMeasures.alertIconSize,
            color: color(ColorRole.error),
          ),
          const SizedBox(width: ScreenMeasures.buttonIconGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final message in messages)
                  Text(message, style: DvlTheme.of(context).text.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: ScreenMeasures.alertGap),
          DvlButton(
            label: 'Close',
            semanticsLabel: 'Close the message',
            compact: true,
            node: closeNode,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/event_link.dart';

import 'player_link_test.dart' show FakeDaemon, until;

String event(String type, int seq) => jsonEncode({
  'type': type,
  'seq': seq,
  if (type == 'extension.changed' || type == 'widget.changed')
    'extension_id': 'org.dvl.weather',
});

void main() {
  late FakeDaemon daemon;
  late EventLink link;
  late List<DaemonChange> changes;

  setUp(() async => daemon = await FakeDaemon.start());
  tearDown(() async {
    await link.close();
    await daemon.stop();
  });

  void connect({String? token}) {
    link = EventLink(
      daemon.url,
      token: token,
      retryDelay: const Duration(milliseconds: 50),
    );
    changes = [];
    link.changes.listen(changes.add);
    link.start();
  }

  test(
    'connects to /ws/events with the token, and everything is to read',
    () async {
      daemon.serve(greeting: event('snapshot', 41));
      connect(token: 'abc');
      await until(() => changes.length == 2);
      expect(daemon.paths, ['/ws/events']);
      expect(daemon.authorizations, ['Bearer abc']);
      expect(changes, DaemonChange.values);
    },
  );

  test('an event says what to read, the others are ignored', () async {
    daemon.serve(greeting: event('snapshot', 41));
    connect();
    await until(() => changes.length == 2);
    changes.clear();
    daemon.sockets.single
      ..add(event('playback.position', 42))
      ..add('not json')
      ..add(jsonEncode({'type': 'extension.changed'})) // without its number
      ..add(event('widget.changed', 43))
      ..add(event('extension.changed', 44));
    await until(() => changes.length == 2);
    expect(changes, [DaemonChange.widgets, DaemonChange.extensions]);
  });

  test(
    'a gap in the numbers means that events were missed: everything is to read',
    () async {
      daemon.serve(greeting: event('snapshot', 41));
      connect();
      await until(() => changes.length == 2);
      changes.clear();
      daemon.sockets.single.add(event('playback.position', 50));
      await until(() => changes.length == 2);
      expect(changes, DaemonChange.values);

      changes.clear();
      daemon.sockets.single.add(event('widget.changed', 51)); // no gap any more
      await until(() => changes.isNotEmpty);
      expect(changes, [DaemonChange.widgets]);
    },
  );

  test(
    'a new connection means that events were missed, whatever its number',
    () async {
      // A daemon started again counts from zero: its number may be the one the app waits for.
      daemon.serve();
      connect();
      await until(() => daemon.sockets.length == 1);
      daemon.sockets.single.add(event('snapshot', 0));
      await until(() => changes.length == 2);
      changes.clear();
      await daemon.sockets.single.close();
      await until(() => daemon.sockets.length == 2);
      daemon.sockets.last.add(event('snapshot', 1));
      await until(() => changes.length == 2);
      expect(changes, DaemonChange.values);
    },
  );
}

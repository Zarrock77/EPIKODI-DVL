import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/screens/pairing_screen.dart';
import 'package:salon_mobile/screens/remote_shell.dart';
import 'package:salon_mobile/screens/settings_screen.dart';

import 'fakes.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeDaemon daemon, [
  FakeStore? store,
]) async {
  final connect = connector(daemon, store ?? FakeStore('saved'));
  final session = (await connect.stored(salon))!;
  await tester.pumpWidget(
    MaterialApp(
      home: RemoteShell(session: session, connector: connect),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the status line names the media center and the link', (
    tester,
  ) async {
    await _pump(tester, FakeDaemon());

    expect(find.text('Living room'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  testWidgets('each tab shows an empty state naming its story', (tester) async {
    await _pump(tester, FakeDaemon());

    for (final (tab, story) in [
      ('Remote', '#161'),
      ('Library', '#163'),
      ('Queue', '#163'),
      ('Send', '#164'),
    ]) {
      await tester.tap(find.widgetWithText(NavigationDestination, tab));
      await tester.pumpAndSettle();
      expect(find.textContaining(story), findsOneWidget, reason: tab);
    }
  });

  testWidgets('the tabs are labelled, selectable and at least 48 dp', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, FakeDaemon());

    expect(
      tester.getSemantics(find.widgetWithText(NavigationDestination, 'Remote')),
      isSemantics(label: 'Remote\nTab 1 of 4', isSelected: true),
    );
    for (final tab in find.byType(NavigationDestination).evaluate()) {
      final size = tester.getSize(find.byWidget(tab.widget));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    }
    final settings = tester.getSize(find.byTooltip('Settings'));
    expect(settings.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('settings list the sources of the media center', (tester) async {
    await _pump(tester, FakeDaemon());

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('NAS'), findsOneWidget);
    expect(find.text('http://nas.local/videos'), findsOneWidget);
    expect(find.text('Latency benchmark'), findsNothing);
  });

  testWidgets('a failing sources call shows a message and can be refreshed', (
    tester,
  ) async {
    final daemon = FakeDaemon();
    await _pump(tester, daemon);
    daemon.routes['GET /sources'] = (_) => failure(502, 'source_unreachable');

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('source of the media center'), findsOneWidget);

    daemon.routes['GET /sources'] = (_) => reply([sourceJson]);
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('NAS'), findsOneWidget);
  });

  testWidgets('a refused token drops it and goes back to pairing', (
    tester,
  ) async {
    final daemon = FakeDaemon();
    final store = FakeStore('saved');
    await _pump(tester, daemon, store);
    daemon.routes['GET /sources'] = (_) => failure(401, 'unauthorized');

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(store.tokens, isEmpty);
    expect(find.byType(PairingScreen), findsOneWidget);
    expect(find.textContaining('no longer paired'), findsOneWidget);
  });

  testWidgets('the developer tools show only when the build enables them', (
    tester,
  ) async {
    final session = DaemonSession(salon, 'saved', httpAdapter: FakeDaemon());
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(session: session, onForget: () {}, devTools: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Latency benchmark'), findsOneWidget);
  });
}

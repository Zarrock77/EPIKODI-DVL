import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/dev/latency_screen.dart';
import 'package:salon_mobile/main.dart';
import 'package:salon_mobile/screens/pairing_screen.dart';
import 'package:salon_mobile/screens/qr_scan_screen.dart';
import 'package:salon_mobile/screens/remote_shell.dart';
import 'package:salon_mobile/screens/settings_screen.dart';
import 'package:salon_mobile/theme/dvl_theme.dart';

import 'fakes.dart';

/// Each screen of the app, in the state that shows the most widgets.
final _screens = <String, Future<void> Function(WidgetTester)>{
  'discovery list': (tester) async {
    final discovery = FakeDiscovery();
    await tester.pumpWidget(
      RemoteApp(
        discovery: discovery,
        connector: connector(FakeDaemon(), FakeStore()),
      ),
    );
    await tester.pump(); // past the launch screen
    discovery.current.add([salon]);
    await tester.pumpAndSettle();
  },
  'discovery failed': (tester) async {
    final discovery = FakeDiscovery();
    await tester.pumpWidget(
      RemoteApp(
        discovery: discovery,
        connector: connector(FakeDaemon(), FakeStore()),
      ),
    );
    await tester.pump(); // past the launch screen
    discovery.current.addError(StateError('no wifi'));
    await tester.pumpAndSettle();
  },
  'address dialog': (tester) async {
    await tester.pumpWidget(
      RemoteApp(
        discovery: FakeDiscovery(),
        connector: connector(FakeDaemon(), FakeStore()),
      ),
    );
    await tester.pump(); // past the launch screen
    await tester.tap(find.text('Enter the address by hand'));
    await tester.pumpAndSettle();
  },
  'pairing form with an error': (tester) async {
    final daemon = FakeDaemon({
      'POST /pair': (_) => failure(401, 'unauthorized'),
    });
    await tester.pumpWidget(
      themed(
        PairingScreen(daemon: salon, connector: connector(daemon, FakeStore())),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextFormField, 'Pairing code');
    // At 200 % the form is taller than the screen: the field is built once scrolled to.
    await tester.dragUntilVisible(
      field,
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.enterText(field, '123456');
    await tester.ensureVisible(find.text('Pair'));
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();
  },
  'pairing retry': (tester) async {
    await tester.pumpWidget(
      themed(
        PairingScreen(
          daemon: salon,
          connector: connector(
            FakeDaemon()..offline = true,
            FakeStore('saved'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  },
  'remote shell': (tester) async {
    final session = DaemonSession(
      salon,
      'saved',
      httpAdapter: FakeDaemon(),
      openSocket: openFake,
    );
    await tester.pumpWidget(
      themed(
        RemoteShell(
          session: session,
          connector: connector(FakeDaemon(), FakeStore('saved')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  },
  'settings': (tester) async {
    final session = DaemonSession(salon, 'saved', httpAdapter: FakeDaemon());
    await tester.pumpWidget(
      themed(SettingsScreen(session: session, onForget: () {}, devTools: true)),
    );
    await tester.pumpAndSettle();
  },
  'launch, media center not found': (tester) async {
    final store = FakeStore('saved')..lastDaemon = salon;
    await tester.pumpWidget(
      RemoteApp(
        discovery: FakeDiscovery(),
        connector: connector(FakeDaemon()..offline = true, store),
        scanner: FakeScanner().call,
      ),
    );
    await tester.pumpAndSettle();
  },
  'QR code scan with an error': (tester) async {
    final scanner = FakeScanner();
    await tester.pumpWidget(themed(QrScanScreen(scanner: scanner.call)));
    await scanner.read(tester, 'hello');
  },
  'latency benchmark': (tester) async {
    final session = DaemonSession(salon, 'saved', httpAdapter: FakeDaemon());
    await tester.pumpWidget(themed(LatencyScreen(session: session)));
    await tester.pumpAndSettle();
  },
};

/// A 390 x 844 dp phone (ui-spec 9) with the system text size at [textScale].
void _phone(WidgetTester tester, {double textScale = 1}) {
  tester.view
    ..physicalSize = const Size(390 * 3, 844 * 3)
    ..devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
}

void main() {
  for (final MapEntry(key: name, value: pump) in _screens.entries) {
    testWidgets('$name: targets of 48 dp, labelled, text contrast', (
      tester,
    ) async {
      _phone(tester);
      final handle = tester.ensureSemantics();
      await pump(tester);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    testWidgets('$name: no text cut at 200 % system text size', (tester) async {
      _phone(tester, textScale: 2);
      await pump(tester);
      // A RenderFlex overflow would be reported here as an exception.
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the remote: each button has its name and a 48 dp target', (
    tester,
  ) async {
    _phone(tester);
    final handle = tester.ensureSemantics();
    await _screens['remote shell']!(tester);

    for (final name in [
      'Up',
      'Down',
      'Left',
      'Right',
      'OK',
      'Back',
      'Home',
      'Back 10 seconds',
      'Play or pause',
      'Forward 10 seconds',
      'Volume down',
      'Volume up',
      'Subtitles',
      'Audio',
    ]) {
      final button = find.bySemanticsLabel(name);
      expect(button, findsOneWidget, reason: name);
      expect(
        tester.getSemantics(button),
        isSemantics(isButton: true, hasTapAction: true),
        reason: name,
      );
      final size = tester.getSemantics(button).rect.size;
      expect(size.shortestSide, greaterThanOrEqualTo(48), reason: name);
    }
    handle.dispose();
  });

  test('the Veillée pairs used by the phone reach their contrast', () {
    const c = veillee;
    // Text: 4.5:1 (WCAG 1.4.3).
    for (final (fg, bg) in [
      (c.text, c.background),
      (c.text, c.surface),
      (c.text, c.surface2),
      (c.text, c.menuBackground),
      (c.textSecondary, c.background),
      (c.textSecondary, c.surface),
      (c.textSecondary, c.menuBackground),
      (c.onAccent, c.accent),
      (c.error, c.background),
      (c.error, c.surface),
    ]) {
      expect(_contrast(fg, bg), greaterThanOrEqualTo(4.5));
    }
    // Icons and edges: 3:1 (WCAG 1.4.11).
    expect(_contrast(c.success, c.surface), greaterThanOrEqualTo(3));
    expect(_contrast(c.error, c.surface), greaterThanOrEqualTo(3));
    expect(_contrast(c.accent, c.menuBackground), greaterThanOrEqualTo(3));
  });
}

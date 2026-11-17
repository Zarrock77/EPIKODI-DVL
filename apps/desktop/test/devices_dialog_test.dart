import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/devices_dialog.dart';

import 'home_page_test.dart' show FakeClient;

Future<void> openDialog(WidgetTester tester, FakeClient client) async {
  await tester.pumpWidget(MaterialApp(home: DevicesDialog(client: client)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists the phones, and a revocation needs a confirmation', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final client = FakeClient();
    await openDialog(tester, client);

    expect(find.text('Pixel 8'), findsOneWidget);
    expect(find.text('Galaxy'), findsOneWidget);
    expect(
      find.byTooltip('Revoke Pixel 8'),
      findsOneWidget,
    ); // spoken name of the button

    await tester.tap(find.byTooltip('Revoke Pixel 8'));
    await tester.pumpAndSettle();
    expect(find.text('Revoke Pixel 8?'), findsOneWidget);
    expect(Focus.of(tester.element(find.text('Cancel'))).hasFocus, isTrue);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(client.revoked, isEmpty);
    expect(find.text('Pixel 8'), findsOneWidget);

    await tester.tap(find.byTooltip('Revoke Pixel 8'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Revoke'));
    await tester.pumpAndSettle();

    expect(client.revoked, ['d1']);
    expect(find.text('Pixel 8'), findsNothing);
    expect(find.text('Galaxy'), findsOneWidget);
    expect(find.text('Pixel 8 was revoked.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('says when no phone is paired', (tester) async {
    await openDialog(tester, FakeClient()..paired = []);

    expect(find.text('No phone is paired.'), findsOneWidget);
  });

  testWidgets(
    'shows the reason when the daemon refuses, and Retry asks again',
    (tester) async {
      final client = FakeClient()
        ..devicesError = 'The daemon refused the local token.';
      await openDialog(tester, client);

      expect(find.textContaining('refused the local token'), findsOneWidget);

      client.devicesError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Pixel 8'), findsOneWidget);
    },
  );

  testWidgets('Close has the focus at start and its ring is visible', (
    tester,
  ) async {
    await openDialog(tester, FakeClient());

    expect(Focus.of(tester.element(find.text('Close'))).hasFocus, isTrue);
    final close = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Close'),
    );
    expect(close.style!.side!.resolve({WidgetState.focused})!.width, 4);
  });
}

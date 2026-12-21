import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/home_section.dart';
import 'package:salon_desktop/library_section.dart' show SourcesChanged;
import 'package:salon_desktop/theme.dart';
import 'package:salon_desktop/widget_band.dart';

import 'daemon_gate_test.dart' show recordAnnouncements;
import 'fake_client.dart';
import 'home_section_test.dart'
    show focusedLabel, focusedOn, homeClient, openHome, press, pressTimes;
import 'semantics_check.dart';
import 'theme_test.dart' show veillee;

const nextCity = WidgetBlock(
  type: 'action',
  actionId: 'next-city',
  label: 'Next city',
);

HomeWidget weather({String city = 'Lyon', bool stale = false}) => HomeWidget(
  extensionId: 'org.dvl.weather',
  name: 'Weather',
  stale: stale,
  blocks: [
    WidgetBlock(type: 'text', style: 'title', text: city),
    const WidgetBlock(type: 'icon', icon: 'sun', label: 'Sunny'),
    const WidgetBlock(
      type: 'value',
      label: 'Temperature',
      value: '14',
      unit: '°C',
    ),
    nextCity,
  ],
);

const news = HomeWidget(
  extensionId: 'org.dvl.news',
  name: 'News',
  blocks: [
    WidgetBlock(
      type: 'image',
      imageUrl: 'http://daemon/extensions/org.dvl.news/assets/logo.png',
      label: 'Logo of the channel',
    ),
    WidgetBlock(type: 'text', style: 'body', text: 'Three new videos'),
  ],
);

const weatherText = 'Weather, Lyon, Sunny, Temperature 14 °C';

FakeClient widgetsClient() => homeClient()..homeWidgets = [weather(), news];

Finder rowTitle(String title) =>
    find.descendant(of: find.byType(HomeSection), matching: find.text(title));

/// From the first poster of Home (Continue watching), down to the first card.
Future<void> downToCards(WidgetTester tester) =>
    pressTimes(tester, LogicalKeyboardKey.arrowDown, 2);

/// HomeSection alone, with [sourcesChanged] to read it again.
Future<void> pumpHome(
  WidgetTester tester,
  FakeClient client,
  SourcesChanged sourcesChanged, {
  DvlTheme? theme,
}) async {
  useTvScreen(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: (theme ?? DvlTheme.fromJson(veillee((_) {}))).data,
      home: Scaffold(
        body: HomeSection(
          client: client,
          profileId: 1,
          sourcesChanged: sourcesChanged,
          onPlay: (_, _, _) {},
          onOpenMovie: (_) {},
          onOpenSeries: (_) {},
          onOpenSection: (_) {},
          onLeftEdge: () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'without a card nothing is drawn, and Down goes from Recently added to Movies',
    (tester) async {
      await openHome(tester, homeClient());
      expect(find.byType(WidgetBand), findsNothing);
      await downToCards(tester);
      expect(focusedLabel(), 'Movies: poster 0');
    },
    variant: windows,
  );

  testWidgets(
    'the cards stand after Recently added, each block drawn, each card read as one text',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openHome(tester, widgetsClient());

      final top = tester.getTopLeft(find.text('Lyon')).dy;
      expect(
        top,
        greaterThan(tester.getTopLeft(rowTitle('Recently added')).dy),
      );
      expect(top, lessThan(tester.getTopLeft(rowTitle('Movies')).dy));
      expect(
        tester.getTopLeft(find.text('Three new videos')).dx,
        greaterThan(tester.getTopRight(find.text('Lyon')).dx),
      ); // side by side, in the order of the daemon
      expect(find.byIcon(Icons.wb_sunny_outlined), findsOne);
      expect(find.text('Temperature  14 °C', findRichText: true), findsOne);
      expect(find.byType(Image), findsOne);
      expect(
        find.widgetWithText(FocusableActionDetector, 'Next city'),
        findsOne,
      );
      expect(find.bySemanticsLabel(weatherText), findsOne);
      expect(
        find.bySemanticsLabel('News, Logo of the channel, Three new videos'),
        findsOne,
      );
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'the arrows: Down to the first card, Right to its button then to the next card, Up and Down between the rows',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openHome(tester, widgetsClient());

      await downToCards(tester);
      expect(focusedLabel(), 'Widget: org.dvl.weather');
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedOn(tester, 'Next city'), isTrue);
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedLabel(), 'Widget: org.dvl.news');
      await press(
        tester,
        LogicalKeyboardKey.arrowRight,
      ); // the last one: the focus stays
      expect(focusedLabel(), 'Widget: org.dvl.news');

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Movies: poster 0');
      await press(
        tester,
        LogicalKeyboardKey.arrowUp,
      ); // back on the card it left
      expect(focusedLabel(), 'Widget: org.dvl.news');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedLabel(), 'Recently added: poster 0');
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'Enter runs a button: the focus stays on it, the card is read again and read out',
    (tester) async {
      final announced = recordAnnouncements(tester);
      final client = widgetsClient();
      client.onAction = (_, _) =>
          client.homeWidgets = [weather(city: 'Paris'), news];
      await openHome(tester, client);
      await downToCards(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);

      await press(tester, LogicalKeyboardKey.enter);
      expect(client.ranActions, [('org.dvl.weather', 'next-city')]);
      expect(find.text('Paris'), findsOne);
      expect(focusedOn(tester, 'Next city'), isTrue);
      expect(announced.last, 'Weather, Paris, Sunny, Temperature 14 °C');
    },
    variant: windows,
  );

  testWidgets(
    'a failed action is written on the card and read out; the focus stays',
    (tester) async {
      final announced = recordAnnouncements(tester);
      final client = widgetsClient()
        ..actionRefusal = 'org.dvl.weather did not answer widget.action';
      await openHome(tester, client);
      await downToCards(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);

      await press(tester, LogicalKeyboardKey.enter);
      const failure =
          'Next city did not work: org.dvl.weather did not answer widget.action';
      expect(find.text(failure), findsOne);
      expect(find.byIcon(Icons.error_outline), findsOne); // not by colour alone
      expect(announced.last, failure);
      expect(focusedOn(tester, 'Next city'), isTrue);

      client.actionRefusal = null;
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text(failure), findsNothing);
    },
    variant: windows,
  );

  testWidgets(
    'an answer older than the cards shown does not bring the old ones back',
    (tester) async {
      final announced = recordAnnouncements(tester);
      final client = widgetsClient();
      client.onAction = (_, _) =>
          client.homeWidgets = [weather(city: 'Paris'), news];
      final sourcesChanged = SourcesChanged();
      addTearDown(sourcesChanged.dispose);
      await pumpHome(tester, client, sourcesChanged);
      await downToCards(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);

      final slow = client.widgetsHeld = Completer();
      sourcesChanged.notify(); // a reading that answers late, with Lyon
      await tester.pump();
      client.widgetsHeld = null;
      await press(tester, LogicalKeyboardKey.enter); // Next city
      expect(find.text('Paris'), findsOne);

      slow.complete();
      await tester.pumpAndSettle();
      expect(find.text('Paris'), findsOne);
      expect(find.text('Lyon'), findsNothing);
      expect(announced.last, 'Weather, Paris, Sunny, Temperature 14 °C');
    },
    variant: windows,
  );

  testWidgets('an action that fails once Home is closed changes nothing', (
    tester,
  ) async {
    final client = widgetsClient()..actionRefusal = 'stopped';
    final sourcesChanged = SourcesChanged();
    addTearDown(sourcesChanged.dispose);
    await pumpHome(tester, client, sourcesChanged);
    await downToCards(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);

    final answer = client.widgetsHeld = Completer();
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pumpWidget(const SizedBox()); // Home is disposed
    answer.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, variant: windows);

  test('a value without its label is read without a missing word', () {
    const card = HomeWidget(
      extensionId: 'org.dvl.weather',
      name: 'Weather',
      blocks: [WidgetBlock(type: 'value', value: '14', unit: '°C')],
    );
    expect(widgetSpoken(card), 'Weather, 14 °C');
  });

  testWidgets('a card out of date says so, in words', (tester) async {
    final semantics = tester.ensureSemantics();
    await openHome(tester, homeClient()..homeWidgets = [weather(stale: true)]);
    expect(find.text('Not up to date'), findsOne);
    expect(find.bySemanticsLabel('$weatherText, not up to date'), findsOne);
    semantics.dispose();
  }, variant: windows);

  testWidgets(
    'a refresh while a card has the focus keeps the focus on it and changes its blocks in place',
    (tester) async {
      final client = widgetsClient();
      final sourcesChanged = SourcesChanged();
      addTearDown(sourcesChanged.dispose);
      await pumpHome(tester, client, sourcesChanged);
      await downToCards(tester);
      expect(focusedLabel(), 'Widget: org.dvl.weather');

      client.homeWidgets = [weather(city: 'Paris'), news];
      final reads = client.widgetReads;
      sourcesChanged.notify(); // Home is read again
      await tester.pumpAndSettle();
      expect(client.widgetReads, reads + 1);
      expect(find.text('Paris'), findsOne);
      expect(focusedLabel(), 'Widget: org.dvl.weather');

      client.homeWidgets = [
        news,
      ]; // the focused card goes: the band keeps the focus
      sourcesChanged.notify();
      await tester.pumpAndSettle();
      expect(find.text('Paris'), findsNothing);
      expect(focusedLabel(), 'Widget: org.dvl.news');

      client.homeWidgets =
          []; // no card left: the band goes, a row takes the focus
      sourcesChanged.notify();
      await tester.pumpAndSettle();
      expect(find.byType(WidgetBand), findsNothing);
      expect(focusedLabel(), endsWith('poster 0'));
    },
    variant: windows,
  );

  testWidgets(
    'the cards are read again when Home is shown again: a removed extension has none',
    (tester) async {
      final client = widgetsClient();
      await openHome(tester, client);
      expect(find.text('Lyon'), findsOne);
      await press(tester, LogicalKeyboardKey.escape); // to the menu
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter); // Movies

      client.homeWidgets = [news]; // Weather was removed meanwhile
      await press(tester, LogicalKeyboardKey.escape);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.enter); // Home again
      expect(find.text('Lyon'), findsNothing);
      expect(find.text('Three new videos'), findsOne);
    },
    variant: windows,
  );

  testWidgets(
    'a theme that hides Recently added has the band first, before its first row',
    (tester) async {
      final sourcesChanged = SourcesChanged();
      addTearDown(sourcesChanged.dispose);
      final theme = DvlTheme.fromJson(
        veillee((json) => json['home']['rows'] = ['movies', 'series']),
      );
      await pumpHome(tester, widgetsClient(), sourcesChanged, theme: theme);
      expect(
        tester.getTopLeft(find.text('Lyon')).dy,
        lessThan(tester.getTopLeft(rowTitle('Movies')).dy),
      );
    },
    variant: windows,
  );

  testWidgets(
    'at 150 % text a card does not overflow: the lines that do not fit are left out but read, the button stays',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = tester.ensureSemantics();
      final long = HomeWidget(
        extensionId: 'org.dvl.long',
        name: 'Long',
        stale: true,
        blocks: [
          WidgetBlock(type: 'text', style: 'title', text: 'T' * 80),
          const WidgetBlock(type: 'text', style: 'body', text: 'Second line'),
          const WidgetBlock(
            type: 'value',
            label: 'Wind',
            value: '30',
            unit: 'km/h',
          ),
          const WidgetBlock(type: 'text', style: 'body', text: 'Last line'),
          const WidgetBlock(
            type: 'action',
            actionId: 'go',
            label: 'A very long label of forty characters!!',
          ),
        ],
      );
      await openHome(tester, homeClient()..homeWidgets = [long, weather()]);
      expect(tester.takeException(), isNull);
      // The weather example of ADR 0006 still fits whole, with its button.
      expect(find.text('Lyon'), findsOne);
      expect(find.text('Temperature  14 °C', findRichText: true), findsOne);
      expect(
        find.widgetWithText(FocusableActionDetector, 'Next city'),
        findsOne,
      );
      expect(find.text('Last line'), findsNothing); // left out of the picture
      expect(
        find.bySemanticsLabel(RegExp('Last line, not up to date\$')),
        findsOne,
      );
      expect(
        find.widgetWithText(
          FocusableActionDetector,
          'A very long label of forty characters!!',
        ),
        findsOne,
      );
      for (final text in tester.renderObjectList<RenderParagraph>(
        find.descendant(
          of: find.byType(WidgetBand),
          matching: find.byType(RichText),
        ),
      )) {
        expect(text.size.height, lessThanOrEqualTo(WidgetMeasures.inner));
      }
      semantics.dispose();
    },
    variant: windows,
  );
}

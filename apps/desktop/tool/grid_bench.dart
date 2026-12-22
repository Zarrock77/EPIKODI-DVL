// Grid benchmark (#290, with images #443): the Movies section with 1000 movies served from memory (no
// daemon, no file), full screen, each with a poster of its own asked over HTTP on this machine. The focus goes down the whole grid, then back up, at the repeat rate of a held arrow
// key, through the same action as a key press; the frame times, the memory and the pages asked are
// printed, then the app quits. Run it in profile mode, from apps/desktop/:
//   flutter run --profile -d windows -t tool/grid_bench.dart
// Without the posters: --dart-define=IMAGES=false.
// See docs/desktop/grid-measurements.md.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui show Image, ImageByteFormat;
import 'dart:ui' show FramePhase, PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show Uint8List, rootBundle;
import 'package:media_kit_video/media_kit_video.dart'
    show defaultEnterNativeFullscreen;
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/focus_navigation.dart';
import 'package:salon_desktop/library_section.dart';
import 'package:salon_desktop/theme.dart';

const _items = int.fromEnvironment('ITEMS', defaultValue: 1000);

/// Moves per second: Windows repeats a held key about 30 times a second with its default setting.
const _rate = int.fromEnvironment('RATE', defaultValue: 30);

/// Whether the movies have a poster.
const _images = bool.fromEnvironment('IMAGES', defaultValue: true);

/// The frame of the app shell around the content (ui-spec 3.2): menu 300 + 72, 96 on the right.
const _contentLeft = 372.0;
const _contentRight = 96.0;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ThemeCatalog.shipped = await ThemeCatalog.load(rootBundle);
  final client = _MemoryClient(_items, _images ? await _servePosters() : null);
  runApp(
    MaterialApp(
      theme: ThemeCatalog.shipped.defaultTheme.data,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => FocusNavigation(child: child!),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.only(
            left: _contentLeft,
            right: _contentRight,
          ),
          child: LibrarySection(
            client: client,
            kind: LibraryKind.movies,
            sourcesChanged: SourcesChanged(),
            onSourcesChanged: () {},
          ),
        ),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => defaultEnterNativeFullscreen(),
  );
  // Full screen and the first page take a moment; the grid focuses its first poster itself.
  await Future<void>.delayed(const Duration(seconds: 3));
  await _Bench(client).run();
  exit(exitCode);
}

/// Serves the posters from another isolate, as the daemon does from another process, and returns the
/// address. Every movie has a URL of its own, so an image of its own to fetch, decode and keep; the
/// bytes are one of 40 pictures of the size of a TMDB thumbnail (185 × 278).
Future<String> _servePosters() async {
  final pictures = <Uint8List>[];
  for (var i = 0; i < 40; i++) {
    final image = await _picture(math.Random(i));
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    pictures.add(png!.buffer.asUint8List());
    image.dispose();
  }
  final bytes = pictures.fold(0, (sum, png) => sum + png.length);
  print(
    '[grid] posters: PNG, ${bytes ~/ pictures.length ~/ 1024} KB on average',
  );
  final ready = ReceivePort();
  await Isolate.spawn(_serve, (ready.sendPort, pictures));
  return 'http://127.0.0.1:${await ready.first}';
}

Future<void> _serve((SendPort, List<Uint8List>) start) async {
  final (ready, pictures) = start;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  ready.send(server.port);
  await for (final request in server) {
    final id = int.parse(request.uri.pathSegments.last);
    request.response.headers.contentType = ContentType('image', 'png');
    request.response.add(pictures[id % pictures.length]);
    unawaited(request.response.close());
  }
}

/// Coloured discs on a gradient: no two pictures alike.
Future<ui.Image> _picture(math.Random random) {
  const size = Size(185, 278);
  Color color() => Color(0xFF000000 | random.nextInt(0xFFFFFF));
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(colors: [color(), color()])
            .createShader(Offset.zero & size),
    );
  for (var i = 0; i < 60; i++) {
    canvas.drawCircle(
      Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      ),
      4 + random.nextDouble() * 30,
      Paint()..color = color().withValues(alpha: 0.6),
    );
  }
  return recorder.endRecording().toImage(185, 278);
}

/// The end of the spoken label of a poster: « Movie 57, 2006, 57 of 1000 ».
final _position = RegExp(r'(\d+) of \d+$');

/// The index of the poster whose focus node is at [context], read from its spoken label: the debug
/// labels of the focus nodes are dropped outside debug mode. Null when it is not a poster.
int? _posterAt(BuildContext? context) {
  if (context is! Element) return null;
  int? index;
  void visit(Element element) {
    final widget = element.widget;
    final match = widget is Semantics
        ? _position.firstMatch(widget.properties.label ?? '')
        : null;
    if (match != null) {
      index = int.parse(match.group(1)!) - 1;
    } else if (index == null) {
      element.visitChildren(visit);
    }
  }

  context.visitChildren(visit);
  return index;
}

/// The index of the focused poster, or null when the focus is not on one.
int? _focusedPoster() => _posterAt(FocusManager.instance.primaryFocus?.context);

class _Bench {
  _Bench(this.client);

  final _MemoryClient client;
  final _frames = <FrameTiming>[];

  Future<void> run() async {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final size = view.physicalSize / view.devicePixelRatio;
    print(
      '[grid] window ${size.width.round()} x ${size.height.round()} logical px, '
      'pixel ratio ${view.devicePixelRatio}, display ${view.display.refreshRate.round()} Hz, '
      '$_items movies, $_rate moves per second',
    );
    // A window started from a terminal often does not get the system focus, or loses it: Flutter
    // then marks the app inactive and suspends its focus. A focus asked afterwards is applied, so
    // the bench gives it back (_refocus) and counts it.
    for (var attempt = 1; attempt <= 3 && _columns < 1; attempt++) {
      _last = 0;
      if (_focusedPoster() != 0 && !await _refocus()) continue;
      // Down from poster 0 lands on the first poster of the second row.
      _press(TraversalDirection.down);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final columns = _focusedPoster() ?? 0;
      _press(TraversalDirection.up);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (_focusedPoster() == 0) _columns = columns;
    }
    if (_columns < 1) {
      print('[grid] FAILED: the first moves did not land');
      exitCode = 1;
      return;
    }
    print('[grid] $_columns columns');

    // A window that gets or loses the system focus changes state, and Flutter then moves its focus.
    final lifecycle = AppLifecycleListener(
      onStateChange: (state) => print('[grid] the window is now ${state.name}'),
    );
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    final rss = {'start': ProcessInfo.currentRss};
    trips:
    for (final trip in [1, 2]) {
      for (final direction in [
        TraversalDirection.down,
        TraversalDirection.up,
      ]) {
        final moves = await _moveToTheEdge(direction);
        final where = direction == TraversalDirection.down ? 'bottom' : 'top';
        rss['trip $trip, $where'] = ProcessInfo.currentRss;
        final poster =
            _focusedPoster() ?? (await _refocus() ? _focusedPoster() : null);
        if (poster == null) {
          print(
            '[grid] FAILED: trip $trip, the focus left the posters after $moves moves',
          );
          exitCode = 1;
          break trips;
        }
        print(
          '[grid] trip $trip: $where, poster ${poster + 1}, in $moves moves',
        );
      }
    }
    await Future<void>.delayed(
      const Duration(milliseconds: 500),
    ); // the last scroll ends
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    lifecycle.dispose();

    print(
      '[grid] pages asked: ${client.asked.length} (${client.asked.join(', ')})',
    );
    _printFrames();
    print(
      '[grid] focus given back by the bench after a change of the window: $_refocused times',
    );
    String mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);
    print(
      '[grid] memory (resident, MB): ${[for (final e in rss.entries) '${e.key} ${mb(e.value)}'].join(', ')}, '
      'peak ${mb(ProcessInfo.maxRss)}',
    );
    final images = PaintingBinding.instance.imageCache;
    print(
      '[grid] image cache: ${images.currentSize} images, ${mb(images.currentSizeBytes)} MB '
      '(at most ${mb(images.maximumSizeBytes)})',
    );
  }

  var _columns = 0;

  /// When the last press of each trip was made, on the clock of the frame timings.
  final _tripEnds = <int>[];

  void _onTimings(List<FrameTiming> timings) => _frames.addAll(timings);

  /// Presses the key at [_rate] in [direction], as a held key does, until the focus is on the last
  /// row (Down) or the first one (Up); returns the number of presses.
  Future<int> _moveToTheEdge(TraversalDirection direction) async {
    final period = Duration(microseconds: 1000000 ~/ _rate);
    final lastRow = (_items - 1) ~/ _columns;
    bool atEdge() {
      final row = (_focusedPoster() ?? -1) ~/ _columns;
      return direction == TraversalDirection.down ? row == lastRow : row == 0;
    }

    var presses = 0;
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (!atEdge() && DateTime.now().isBefore(deadline)) {
      final poster = _focusedPoster();
      if (poster != null) {
        _last = poster;
      } else if (!await _refocus()) {
        break;
      }
      if (!_press(direction)) break;
      presses++;
      await Future<void>.delayed(period);
    }
    _tripEnds.add(Timeline.now);
    // The last press may still be moving: wait for it.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return presses;
  }

  /// The poster focused last, and how many times the bench gave the focus back to it.
  var _last = 0;
  var _refocused = 0;

  /// When the window loses the system focus, Flutter suspends the focus of the app (the grid is not
  /// at fault): gives it back to the poster focused last, as the window still draws. False when that
  /// poster is gone.
  Future<bool> _refocus() async {
    FocusManager.instance.rootScope.descendants
        .where((node) => _posterAt(node.context) == _last)
        .firstOrNull
        ?.requestFocus();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (_focusedPoster() == null) return false;
    _refocused++;
    return true;
  }

  /// What a press of the arrow key does: the action of the focused element. False without a focus.
  bool _press(TraversalDirection direction) {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    Actions.invoke(context, DirectionalFocusIntent(direction));
    return true;
  }

  void _printFrames() {
    if (_frames.length < 2) {
      print('[grid] not enough frames recorded');
      return;
    }
    double ms(Duration d) => d.inMicroseconds / 1000;
    String stats(String name, List<double> values) {
      final sorted = [...values]..sort();
      double at(double q) =>
          sorted[math.min(sorted.length - 1, (q * sorted.length).floor())];
      final average = sorted.reduce((a, b) => a + b) / sorted.length;
      return '[grid] $name (ms): average ${average.toStringAsFixed(2)}, '
          'median ${at(0.5).toStringAsFixed(2)}, 90 % ${at(0.9).toStringAsFixed(2)}, '
          '99 % ${at(0.99).toStringAsFixed(2)}, max ${sorted.last.toStringAsFixed(2)}';
    }

    // What the eye sees: the time between two frames on screen while the grid moves.
    final shown = [
      for (final f in _frames)
        f.timestampInMicroseconds(FramePhase.rasterFinish),
    ];
    final gaps = [
      for (var i = 1; i < shown.length; i++) (shown[i] - shown[i - 1]) / 1000,
    ];
    final seconds = (shown.last - shown.first) / 1e6;
    print(
      '[grid] ${_frames.length} frames in ${seconds.toStringAsFixed(1)} s '
      '(${(_frames.length / seconds).toStringAsFixed(1)} per second); gaps over 16.7 ms '
      '(a frame missed at 60 Hz): ${gaps.where((g) => g > 1000 / 60).length}, over 33.3 ms: '
      '${gaps.where((g) => g > 2000 / 60).length}',
    );
    // The bench stops pressing between two trips, and waits at the end: nothing moves there.
    String at(int frame) =>
        ((shown[frame] - shown.first) / 1e6).toStringAsFixed(1);
    print(
      '[grid] gaps over 33.3 ms: ${[for (final (i, gap) in gaps.indexed)
        if (gap > 2000 / 60) '${gap.round()} ms at ${at(i)} s'].join(', ')}; '
      'trips ended at ${_tripEnds.map((end) => ((end - shown.first) / 1e6).toStringAsFixed(1)).join(', ')} s',
    );
    print(stats('gap between frames', gaps));
    print(stats('build', [for (final f in _frames) ms(f.buildDuration)]));
    print(stats('raster', [for (final f in _frames) ms(f.rasterDuration)]));
  }
}

/// The catalogue of [count] movies, in memory: what the daemon would answer, page by page.
class _MemoryClient implements DaemonClient {
  _MemoryClient(this.count, this.posters);

  final int count;

  /// The address of the posters; null: the movies have none.
  final String? posters;

  /// The offset of each page asked, in order.
  final asked = <int>[];

  @override
  String get baseUrl => 'http://127.0.0.1:8000';

  @override
  Map<String, String> get authHeaders => const {};

  @override
  Future<CataloguePage> movies({
    required int offset,
    required int limit,
    bool newestFirst = false, // the grid lists by title
  }) async {
    asked.add(offset);
    return CataloguePage(
      [
        for (var i = offset; i < math.min(offset + limit, count); i++)
          CatalogueItem(
            id: i + 1,
            title: 'Movie ${i + 1}',
            year: 1950 + i % 70,
            mediaId: i + 1,
            streamUrl: '$baseUrl/sources/1/stream?path=/Movie.${i + 1}.mkv',
            poster: posters == null ? null : '$posters/images/${i + 1}',
          ),
      ],
      count,
      attribution: posters == null ? null : 'The TMDB notice.',
    );
  }

  @override
  Future<List<Source>> sources() async => const [Source('1', '/Movies')];

  @override
  Future<IndexProgress> indexProgress(String sourceId) async =>
      const IndexProgress('done');

  // The section asks nothing else.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

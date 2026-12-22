import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// The images the daemon serves, for `Image.network`: no request leaves the test.
class FakeImages {
  FakeImages._(this._bytes);

  /// Serves a white image at every URL while [body] runs, as a PNG of the size of a TMDB thumbnail
  /// (185 × 278).
  static Future<void> serve(
    WidgetTester tester,
    Future<void> Function(FakeImages images) body,
  ) async {
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xFFFFFFFF), BlendMode.src);
      final image = await recorder.endRecording().toImage(185, 278);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      return png!.buffer.asUint8List();
    });
    final images = FakeImages._(bytes!);
    debugNetworkImageHttpClientProvider = () => _Client(images);
    try {
      await body(images);
    } finally {
      // Checked by the test framework at the end of the test, before its tear downs.
      debugNetworkImageHttpClientProvider = null;
      imageCache
        ..clear()
        ..clearLiveImages();
    }
  }

  final List<int> _bytes;

  /// The daemon answers `404`: the image was never downloaded, or was evicted.
  bool missing = false;

  /// When set, the images are sent only once it completes.
  Completer<void>? held;

  /// Each URL asked, in order, and the headers of the last request.
  final asked = <String>[];
  final headers = <String, Object>{};

  /// Lets the images asked so far be answered and decoded, which the fake clock of a test does not
  /// do, then draws them.
  static Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }
}

class _Client extends Fake implements HttpClient {
  _Client(this.images);

  final FakeImages images;

  @override
  set autoUncompress(bool value) {}

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    images.asked.add('$url');
    return _Request(images);
  }
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.images);

  final FakeImages images;

  @override
  late final HttpHeaders headers = _Headers(images.headers);

  @override
  Future<HttpClientResponse> close() async {
    await images.held?.future;
    return _Response(images.missing ? null : images._bytes);
  }
}

class _Headers extends Fake implements HttpHeaders {
  _Headers(this.seen);

  final Map<String, Object> seen;

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) =>
      seen[name] = value;
}

/// A `200` with [bytes], or a `404` without.
class _Response extends Fake implements HttpClientResponse {
  _Response(this.bytes);

  final List<int>? bytes;

  @override
  int get statusCode => bytes == null ? HttpStatus.notFound : HttpStatus.ok;

  @override
  int get contentLength => bytes?.length ?? 0;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(bytes ?? const []).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

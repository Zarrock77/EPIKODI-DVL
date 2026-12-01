import 'dart:async';

import 'package:api_client/export.dart' as api;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'daemon_page.dart';
import 'discovery.dart';
import 'home_page.dart';
import 'pairing_client.dart';
import 'qr_scan.dart';
import 'token_store.dart';

/// `GET /health` of a daemon. Tests replace it with a fake.
abstract class DaemonProbe {
  /// The id of the daemon at that address, null when it gives none; throws when it does not answer.
  Future<String?> daemonId(DaemonEndpoint daemon);
}

class HttpDaemonProbe implements DaemonProbe {
  const HttpDaemonProbe();

  @override
  Future<String?> daemonId(DaemonEndpoint daemon) async {
    const timeout = Duration(seconds: 3);
    await api.RestClient(
      Dio(
        BaseOptions(
          baseUrl: daemon.baseUrl.toString(),
          connectTimeout: timeout,
          receiveTimeout: timeout,
        ),
      ),
    ).health.health();
    // shortcut: the generated `Health` has no id until #357 adds it; then return it here.
    return null;
  }
}

/// Finds the daemon paired last: its last address answers with the same id, or mDNS lists its id
/// at another address. Null when neither happens within [timeout], so the launch never hangs.
Future<DaemonEndpoint?> findLastDaemon(
  DaemonEndpoint last, {
  required DaemonProbe probe,
  required DaemonDiscovery discovery,
  Duration timeout = const Duration(seconds: 6),
}) async {
  final result = Completer<DaemonEndpoint?>();
  void finish(DaemonEndpoint? daemon) {
    if (!result.isCompleted) result.complete(daemon);
  }

  // Without an id, only the last address can be tried; an unknown id on either side is trusted.
  probe
      .daemonId(last)
      .then(
        (id) {
          if (id == null || last.id == null || id == last.id) finish(last);
        },
        onError: (Object _) {
          if (last.id == null) finish(null);
        },
      );
  final subscription = last.id == null
      ? null
      : discovery.daemons().listen((daemons) {
          final moved = daemons.where((d) => d.id == last.id).firstOrNull;
          if (moved != null) finish(moved);
        }, onError: (Object _) {});
  try {
    return await result.future.timeout(timeout, onTimeout: () => null);
  } finally {
    // Not awaited: the answer must not wait for the OS to stop the discovery.
    subscription?.cancel();
  }
}

/// First screen: reconnects to the daemon paired last and opens it, or shows the discovery list,
/// with a "not found" message when that daemon did not answer.
class LaunchPage extends StatefulWidget {
  const LaunchPage({
    super.key,
    required this.discovery,
    required this.pairingClient,
    required this.tokenStore,
    required this.probe,
    this.scanner = cameraScanner,
  });

  final DaemonDiscovery discovery;
  final PairingClient pairingClient;
  final TokenStore tokenStore;
  final DaemonProbe probe;
  final ScannerView scanner;

  @override
  State<LaunchPage> createState() => _LaunchPageState();
}

class _LaunchPageState extends State<LaunchPage> {
  bool _looking = true;
  // Set while looking, and when that daemon was not found.
  DaemonEndpoint? _last;
  bool _notFound = false;

  @override
  void initState() {
    super.initState();
    _reconnect();
  }

  Future<void> _reconnect() async {
    final store = widget.tokenStore;
    final last = await store.last();
    if (last == null) return _show(notFound: false);
    if (mounted) setState(() => _last = last);
    final found = await findLastDaemon(
      last,
      probe: widget.probe,
      discovery: widget.discovery,
    );
    if (found == null) return _show(notFound: true);
    // Remember a new address (or the id learnt from mDNS) for the next launch.
    final token = await store.read(last);
    if (token != null) await store.write(found, token);
    _show(notFound: false);
    if (!mounted) return;
    // A refused token is handled there: it is deleted and the pairing form comes back.
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DaemonPage(
          daemon: found,
          client: widget.pairingClient,
          store: store,
          scanner: widget.scanner,
        ),
      ),
    );
  }

  void _show({required bool notFound}) {
    if (!mounted) return;
    setState(() {
      _looking = false;
      _notFound = notFound;
    });
  }

  void _retry() {
    setState(() => _looking = true);
    _reconnect();
  }

  @override
  Widget build(BuildContext context) {
    final last = _last;
    if (_looking) {
      return Scaffold(
        appBar: AppBar(title: const Text('Media center remote')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  last == null ? 'Starting…' : 'Connecting to ${last.name}…',
                ),
              ),
            ],
          ),
        ),
      );
    }
    return HomePage(
      discovery: widget.discovery,
      pairingClient: widget.pairingClient,
      tokenStore: widget.tokenStore,
      scanner: widget.scanner,
      banner: _notFound && last != null ? _notFoundBanner(last) : null,
    );
  }

  Widget _notFoundBanner(DaemonEndpoint last) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            '${last.name} not found. Check that the media center is on and '
            'on the same Wi-Fi, or choose another one below.',
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(minTarget, minTarget),
          ),
          onPressed: _retry,
          child: Text('Reconnect to ${last.name}'),
        ),
      ],
    ),
  );
}

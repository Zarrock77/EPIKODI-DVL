import 'dart:async';

import 'package:flutter/material.dart';

import 'discovery.dart';
import 'daemon_page.dart';
import 'pairing_client.dart';
import 'token_store.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.discovery,
    required this.pairingClient,
    required this.tokenStore,
  });

  final DaemonDiscovery discovery;
  final PairingClient pairingClient;
  final TokenStore tokenStore;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  StreamSubscription<List<DaemonEndpoint>>? _subscription;
  List<DaemonEndpoint> _daemons = const [];
  bool _discoveryFailed = false;

  @override
  void initState() {
    super.initState();
    _startDiscovery();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _startDiscovery() {
    _subscription?.cancel();
    _discoveryFailed = false;
    _subscription = widget.discovery.daemons().listen(
      (daemons) => setState(() => _daemons = daemons),
      onError: (Object _) => setState(() => _discoveryFailed = true),
    );
  }

  void _open(DaemonEndpoint daemon) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DaemonPage(
          daemon: daemon,
          client: widget.pairingClient,
          store: widget.tokenStore,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Media center remote')),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (_discoveryFailed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('The network search failed. Check that Wi-Fi is on.'),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(minTarget, minTarget),
              ),
              onPressed: () => setState(_startDiscovery),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    if (_daemons.isEmpty) {
      return const Center(
        child: Text('Searching for a media center on the network…'),
      );
    }
    return ListView(
      children: [
        for (final daemon in _daemons)
          Semantics(
            button: true,
            label: 'Open ${daemon.name}, ${daemon.host} port ${daemon.port}',
            onTap: () => _open(daemon),
            excludeSemantics: true,
            child: ListTile(
              minTileHeight: minTarget,
              title: Text(daemon.name),
              subtitle: Text('${daemon.host}:${daemon.port}'),
              onTap: () => _open(daemon),
            ),
          ),
      ],
    );
  }
}

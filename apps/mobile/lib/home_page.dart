import 'dart:async';

import 'package:flutter/material.dart';

import 'discovery.dart';
import 'health_client.dart';

const _minTarget = 48.0;

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.discovery,
    required this.healthClient,
  });

  final DaemonDiscovery discovery;
  final HealthClient healthClient;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  StreamSubscription<List<DaemonEndpoint>>? _subscription;
  List<DaemonEndpoint> _daemons = const [];
  bool _discoveryFailed = false;
  String? _result;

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

  Future<void> _check(DaemonEndpoint daemon) async {
    setState(() => _result = 'Checking ${daemon.name}…');
    String result;
    try {
      result =
          '${daemon.name}: status ${await widget.healthClient.health(daemon)}';
    } on HealthException catch (error) {
      result = '${daemon.name}: ${error.message}';
    }
    if (mounted) setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Media center remote')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _body()),
            if (_result != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _result!,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
          ],
        ),
      ),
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
                minimumSize: const Size(_minTarget, _minTarget),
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
            label: 'Check ${daemon.name}, ${daemon.host} port ${daemon.port}',
            onTap: () => _check(daemon),
            excludeSemantics: true,
            child: ListTile(
              minTileHeight: _minTarget,
              title: Text(daemon.name),
              subtitle: Text('${daemon.host}:${daemon.port}'),
              onTap: () => _check(daemon),
            ),
          ),
      ],
    );
  }
}

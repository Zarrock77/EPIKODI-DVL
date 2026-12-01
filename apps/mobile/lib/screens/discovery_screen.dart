import 'dart:async';

import 'package:flutter/material.dart';

import '../connection/daemon_session.dart';
import '../connection/discovery.dart';
import 'pairing_screen.dart';
import 'qr_scan_screen.dart';

/// First screen: the daemons found on the network, and the address typed by hand.
class DiscoveryScreen extends StatefulWidget {
  const DiscoveryScreen({
    super.key,
    required this.discovery,
    required this.connector,
    this.scanner = cameraScanner,
    this.banner,
  });

  final DaemonDiscovery discovery;
  final DaemonConnector connector;
  final ScannerView scanner;

  /// Shown above the list, for example when the daemon paired last was not found at launch.
  final Widget? banner;

  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends State<DiscoveryScreen> {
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

  void _open(DaemonEndpoint daemon, {String? code}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PairingScreen(
          daemon: daemon,
          connector: widget.connector,
          scanner: widget.scanner,
          code: code,
        ),
      ),
    );
  }

  Future<void> _scan() async {
    final invite = await scanPairingQr(context, widget.scanner);
    if (invite != null && mounted) _open(invite.daemon, code: invite.code);
  }

  Future<void> _enterAddress() async {
    final daemon = await showDialog<DaemonEndpoint>(
      context: context,
      builder: (_) => const _AddressDialog(),
    );
    if (daemon != null && mounted) _open(daemon);
  }

  // The manual entry is always there: multicast is blocked on many networks and emulators.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Choose a media center')),
      body: SafeArea(
        child: Column(
          children: [
            ?widget.banner,
            Expanded(child: _body()),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(minTarget, minTarget),
                ),
                onPressed: _scan,
                child: const Text('Scan the QR code'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(minTarget, minTarget),
                ),
                onPressed: _enterAddress,
                child: const Text('Enter the address by hand'),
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

/// Asks for `host` or `host:port`; pops the matching [DaemonEndpoint].
class _AddressDialog extends StatefulWidget {
  const _AddressDialog();

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final _formKey = GlobalKey<FormState>();
  final _address = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      Navigator.of(context).pop(parseAddress(_address.text));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Media center address'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _address,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Address',
            helperText: 'For example 192.168.1.10:8000',
          ),
          validator: (value) => parseAddress(value ?? '') == null
              ? 'Type an address like 192.168.1.10:8000.'
              : null,
          onFieldSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(minTarget, minTarget),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(minTarget, minTarget),
          ),
          onPressed: _submit,
          child: const Text('Connect'),
        ),
      ],
    );
  }
}

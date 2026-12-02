import 'package:flutter/material.dart';

import '../connection/daemon_session.dart';
import '../connection/discovery.dart';
import '../connection/reconnect.dart';
import '../theme/dvl_theme.dart';
import '../widgets/alert_box.dart';
import '../widgets/dvl_button.dart';
import 'discovery_screen.dart';
import 'pairing_screen.dart';
import 'qr_scan_screen.dart';

/// First screen: reconnects to the daemon paired last and opens it, or shows the discovery list,
/// with a "not found" message when that daemon did not answer.
class LaunchScreen extends StatefulWidget {
  const LaunchScreen({
    super.key,
    required this.discovery,
    required this.connector,
    this.scanner = cameraScanner,
  });

  final DaemonDiscovery discovery;
  final DaemonConnector connector;
  final ScannerView scanner;

  @override
  State<LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends State<LaunchScreen> {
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
    final store = widget.connector.store;
    final last = await store.last();
    if (last == null) return _show(notFound: false);
    if (mounted) setState(() => _last = last);
    final found = await findLastDaemon(
      last,
      daemonId: widget.connector.daemonId,
      discovery: widget.discovery,
    );
    if (found == null) return _show(notFound: true);
    // Same address, id learnt from it: the token moves to the id. A new address is never trusted
    // here: the pairing screen asks the user to check it on the TV before sending the token.
    if (found != last && found.baseUrl.authority == last.baseUrl.authority) {
      final token = await store.read(last);
      if (token != null) await store.write(found, token);
    }
    _show(notFound: false);
    if (!mounted) return;
    // The pairing screen checks the token and opens the remote, or asks to pair again on a 401.
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PairingScreen(
          daemon: found,
          connector: widget.connector,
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
        appBar: AppBar(title: const Text('DVL')),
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
    return DiscoveryScreen(
      discovery: widget.discovery,
      connector: widget.connector,
      scanner: widget.scanner,
      banner: _notFound && last != null ? _notFoundBanner(last) : null,
      // Another media center opened: "not found" no longer applies to the list.
      onOpen: () => setState(() => _notFound = false),
    );
  }

  Widget _notFoundBanner(DaemonEndpoint last) => Padding(
    padding: const EdgeInsets.all(DvlSizes.sideMargin),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AlertBox(
          title: '${last.name} not found',
          message:
              'Check that the media center is on and on the same Wi-Fi, then '
              'reconnect, or choose another one below.',
        ),
        const SizedBox(height: DvlSizes.targetGap),
        DvlButton.primary(
          label: 'Reconnect to ${last.name}',
          onPressed: _retry,
        ),
      ],
    ),
  );
}

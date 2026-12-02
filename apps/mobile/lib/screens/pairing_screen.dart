import 'package:flutter/material.dart';

import '../connection/app_error.dart';
import '../connection/daemon_session.dart';
import '../connection/discovery.dart';
import '../theme/dvl_theme.dart';
import '../widgets/alert_box.dart';
import '../widgets/dvl_button.dart';
import 'qr_scan_screen.dart';
import 'remote_shell.dart';

/// Connects to one daemon: reuses the stored token, or shows the pairing form; then opens the
/// remote ([RemoteShell]) in its place.
class PairingScreen extends StatefulWidget {
  const PairingScreen({
    super.key,
    required this.daemon,
    required this.connector,
    this.notice,
    this.scanner = cameraScanner,
    this.code,
  });

  final DaemonEndpoint daemon;
  final DaemonConnector connector;
  final ScannerView scanner;

  /// The code read from the QR code: the form is filled, the user checks the address and pairs.
  final String? code;

  /// Shown on arrival, for example why the remote came back here.
  final AppError? notice;

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.code);
  final _name = TextEditingController(text: 'My phone');

  bool _loading = true;
  // Set when a token is stored but the daemon could not check it: Retry instead of the form.
  DaemonSession? _stored;
  AppError? _error;
  // Set when this phone paired the id of this daemon at another address: ask before sending.
  String? _pairedAt;

  @override
  void initState() {
    super.initState();
    _error = widget.notice;
    _resume();
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _resume() async {
    final session = await widget.connector.stored(widget.daemon);
    if (session != null) return _open(session);
    _pairedAt = await widget.connector.pairedElsewhere(widget.daemon);
    _show(error: _error);
  }

  Future<void> _confirmAddress() async {
    _pairedAt = null;
    _show(loading: true);
    final session = await widget.connector.confirmAddress(widget.daemon);
    if (session == null) return _show(error: _error);
    await _open(session);
  }

  /// Checks the token with a cheap authenticated call, then opens the remote.
  Future<void> _open(DaemonSession session) async {
    _show(loading: true);
    try {
      await session.call((rest) => rest.sources.listSources());
    } on AppError catch (error) {
      if (error.kind != AppErrorKind.unauthorized) {
        return _show(stored: session, error: error);
      }
      await widget.connector.forget(session.endpoint);
      return _show(error: error);
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RemoteShell(
          session: session,
          connector: widget.connector,
          scanner: widget.scanner,
        ),
      ),
    );
  }

  Future<void> _pair() async {
    if (!_formKey.currentState!.validate()) return;
    _show(loading: true);
    try {
      final session = await widget.connector.pair(
        widget.daemon,
        _code.text,
        _name.text.trim(),
      );
      _code.clear();
      await _open(session);
    } on AppError catch (error) {
      _show(error: error);
    }
  }

  // The QR code may name another daemon than this screen: open a screen for it.
  Future<void> _scan() async {
    final invite = await scanPairingQr(context, widget.scanner);
    if (invite == null || !mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PairingScreen(
          daemon: invite.daemon,
          connector: widget.connector,
          scanner: widget.scanner,
          code: invite.code,
        ),
      ),
    );
  }

  void _show({bool loading = false, DaemonSession? stored, AppError? error}) {
    if (!mounted) return;
    setState(() {
      _loading = loading;
      _stored = stored;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final stored = _stored;
    final pairedAt = _pairedAt;
    return Scaffold(
      appBar: AppBar(title: Text(widget.daemon.name)),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(DvlSizes.sideMargin),
                  child: Text(
                    'Connecting to the media center…',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : stored != null
            ? _retry(stored)
            : pairedAt != null
            ? _addressChanged(pairedAt)
            : _pairingForm(),
      ),
    );
  }

  Widget _retry(DaemonSession stored) => ListView(
    padding: const EdgeInsets.all(DvlSizes.sideMargin),
    children: [
      if (_error case final error?)
        AlertBox(title: error.title, message: error.message),
      const SizedBox(height: 16),
      DvlButton.primary(label: 'Retry', onPressed: () => _open(stored)),
    ],
  );

  Widget _addressChanged(String pairedAt) => ListView(
    padding: const EdgeInsets.all(DvlSizes.sideMargin),
    children: [
      _address(),
      const SizedBox(height: 16),
      AlertBox(
        title: 'New address',
        message:
            'This phone is paired with ${widget.daemon.name} at $pairedAt. '
            'Check that the address above is the one shown on the TV before '
            'using it: another device on the Wi-Fi could pretend to be this '
            'media center.',
      ),
      const SizedBox(height: 16),
      DvlButton.primary(label: 'Use this address', onPressed: _confirmAddress),
      const SizedBox(height: DvlSizes.targetGap),
      DvlButton.secondary(
        label: 'Pair again',
        onPressed: () => setState(() => _pairedAt = null),
      ),
    ],
  );

  Widget _address() => Semantics(
    label: 'Media center address ${widget.daemon.baseUrl.authority}',
    excludeSemantics: true,
    child: Text(
      widget.daemon.baseUrl.authority,
      style: DvlTheme.of(context).text.largeTitle,
    ),
  );

  Widget _pairingForm() {
    final error = _error;
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(DvlSizes.sideMargin),
        children: [
          _address(),
          const SizedBox(height: 8),
          const Text(
            'Compare this address with the one shown on the TV before typing '
            'the code: a fake service on the Wi-Fi could steal it.',
          ),
          const SizedBox(height: 8),
          if (widget.code == null)
            const Text('Enter the 6-digit code shown on the media center.')
          else
            Semantics(
              liveRegion: true,
              child: const Text(
                'QR code read: the code is filled in. Check the address, '
                'then pair.',
              ),
            ),
          if (error != null) ...[
            const SizedBox(height: 16),
            AlertBox(title: error.title, message: error.message),
          ],
          const SizedBox(height: 16),
          TextFormField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(labelText: 'Pairing code'),
            validator: (value) => RegExp(r'^\d{6}$').hasMatch(value ?? '')
                ? null
                : 'The code has 6 digits.',
          ),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Device name'),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? 'Give this phone a name.' : null,
          ),
          const SizedBox(height: 16),
          DvlButton.primary(label: 'Pair', onPressed: _pair),
          const SizedBox(height: DvlSizes.targetGap),
          DvlButton.secondary(label: 'Scan the QR code', onPressed: _scan),
        ],
      ),
    );
  }
}

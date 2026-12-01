import 'package:flutter/material.dart';

import '../connection/app_error.dart';
import '../connection/daemon_session.dart';
import '../connection/discovery.dart';
import 'qr_scan_screen.dart';
import 'remote_shell.dart';

/// Minimum touch target (dp), CLAUDE.md accessibility rule.
const minTarget = 48.0;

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
  final String? notice;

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
  String? _message;

  @override
  void initState() {
    super.initState();
    _message = widget.notice;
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
    if (session == null) return _show(message: _message);
    await _open(session);
  }

  /// Checks the token with a cheap authenticated call, then opens the remote.
  Future<void> _open(DaemonSession session) async {
    _show(loading: true);
    try {
      await session.call((rest) => rest.sources.listSources());
    } on AppError catch (error) {
      if (error.kind != AppErrorKind.unauthorized) {
        return _show(stored: session, message: error.message);
      }
      await widget.connector.forget(widget.daemon);
      return _show(message: error.message);
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) =>
            RemoteShell(session: session, connector: widget.connector),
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
      _show(message: error.message);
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

  void _show({bool loading = false, DaemonSession? stored, String? message}) {
    if (!mounted) return;
    setState(() {
      _loading = loading;
      _stored = stored;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final stored = _stored;
    return Scaffold(
      appBar: AppBar(title: Text(widget.daemon.name)),
      body: SafeArea(
        child: _loading
            ? const Center(child: Text('Connecting to the media center…'))
            : stored != null
            ? _retry(stored)
            : _pairingForm(),
      ),
    );
  }

  Widget _retry(DaemonSession stored) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _liveMessage(_message ?? ''),
      const SizedBox(height: 16),
      _button('Retry', () => _open(stored)),
    ],
  );

  Widget _pairingForm() {
    final message = _message;
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Semantics(
            label: 'Media center address ${widget.daemon.baseUrl.authority}',
            excludeSemantics: true,
            child: Text(
              widget.daemon.baseUrl.authority,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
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
          if (message != null) _liveMessage(message),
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
          _button('Pair', _pair),
          const SizedBox(height: 8),
          _button('Scan the QR code', _scan),
        ],
      ),
    );
  }

  // Errors are text in the error color, announced when they appear.
  Widget _liveMessage(String message) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );

  Widget _button(String label, VoidCallback onPressed) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: const Size(minTarget, minTarget),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}

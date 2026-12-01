import 'package:api_client/export.dart' show SourceOut;
import 'package:flutter/material.dart';

import 'discovery.dart';
import 'latency_page.dart';
import 'pairing_client.dart';
import 'qr_scan.dart';
import 'token_store.dart';

/// Minimum touch target (dp), CLAUDE.md accessibility rule.
const minTarget = 48.0;

/// One daemon: the pairing form while the phone holds no valid token, then its sources.
class DaemonPage extends StatefulWidget {
  const DaemonPage({
    super.key,
    required this.daemon,
    required this.client,
    required this.store,
    this.scanner = cameraScanner,
    this.code,
  });

  final DaemonEndpoint daemon;
  final PairingClient client;
  final TokenStore store;
  final ScannerView scanner;

  /// The code read from the QR code: the form is filled, the user checks the address and pairs.
  final String? code;

  @override
  State<DaemonPage> createState() => _DaemonPageState();
}

class _DaemonPageState extends State<DaemonPage> {
  final _formKey = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.code);
  final _name = TextEditingController(text: 'My phone');

  bool _loading = true;
  bool _paired = false;
  List<SourceOut> _sources = const [];
  // Shown above the form (pairing) or in place of the list (sources).
  String? _message;

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadSources() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    final token = await widget.store.read(widget.daemon);
    if (token == null) return _show(paired: false);
    try {
      final sources = await widget.client.sources(widget.daemon, token);
      if (mounted) setState(() => _sources = sources);
      _show(paired: true);
    } on PairingException catch (error) {
      if (error.failure == PairingFailure.tokenRejected) {
        await widget.store.delete(widget.daemon);
        _show(
          paired: false,
          message:
              'This phone is no longer paired with this media center. '
              'Ask for a new code on the TV and pair again.',
        );
      } else {
        _show(paired: true, message: _unavailable);
      }
    }
  }

  Future<void> _pair() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final token = await widget.client.pair(
        widget.daemon,
        _code.text,
        _name.text.trim(),
      );
      await widget.store.write(widget.daemon, token);
      _code.clear();
      await _loadSources();
    } on PairingException catch (error) {
      _show(paired: false, message: _pairingMessage(error));
    }
  }

  // The QR code may name another daemon than this page: open a page for it.
  Future<void> _scan() async {
    final invite = await scanPairingQr(context, widget.scanner);
    if (invite == null || !mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => DaemonPage(
          daemon: invite.daemon,
          client: widget.client,
          store: widget.store,
          scanner: widget.scanner,
          code: invite.code,
        ),
      ),
    );
  }

  // Only this phone forgets: the TV still lists it until it is revoked there.
  Future<void> _forget() async {
    await widget.store.delete(widget.daemon);
    if (mounted) Navigator.of(context).pop();
  }

  static String _pairingMessage(
    PairingException error,
  ) => switch (error.failure) {
    PairingFailure.codeRefused =>
      'Code refused: it is wrong, expired (a code lasts 2 minutes) or '
          'already used. Check the code on the TV, or ask for a new one.',
    PairingFailure.blocked =>
      'Too many wrong codes: pairing is blocked ${_wait(error.retryAfter)}. '
          'Try again then, with a new code from the TV.',
    _ => _unavailable,
  };

  static String _wait(Duration? retryAfter) {
    if (retryAfter == null) return 'for a few minutes';
    final minutes = (retryAfter.inSeconds / 60).ceil();
    return minutes <= 1 ? 'for about 1 minute' : 'for about $minutes minutes';
  }

  void _show({required bool paired, String? message}) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _paired = paired;
      _message = message;
    });
  }

  static const _unavailable =
      'The media center is unreachable or answered something unexpected.';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.daemon.name)),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _paired
            ? _sourceList()
            : _pairingForm(),
      ),
    );
  }

  Widget _sourceList() {
    final message = _message;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (message != null) _liveMessage(message),
        if (message == null && _sources.isEmpty)
          const Text(
            'Paired. No source is registered on the media center yet.',
          ),
        for (final source in _sources)
          ListTile(minTileHeight: minTarget, title: Text(source.url)),
        const SizedBox(height: 16),
        _button('Refresh', _loadSources),
        const SizedBox(height: 8),
        _button(
          'Latency benchmark',
          () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => LatencyPage(
                daemon: widget.daemon,
                client: widget.client,
                store: widget.store,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _button('Forget this media center', _forget),
      ],
    );
  }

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

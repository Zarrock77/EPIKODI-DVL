import 'package:flutter/material.dart';

import 'daemon_client.dart';
import 'pairing_dialog.dart' show focusRing;

/// Lists the phones paired with the daemon and revokes them one by one (ADR 0004).
class DevicesDialog extends StatefulWidget {
  const DevicesDialog({super.key, required this.client});

  final DaemonClient client;

  @override
  State<DevicesDialog> createState() => _DevicesDialogState();
}

class _DevicesDialogState extends State<DevicesDialog> {
  List<PairedDevice>? _devices;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final devices = await widget.client.devices();
      if (mounted) setState(() => _devices = devices);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _revoke(PairedDevice device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmRevoke(name: device.name),
    );
    if (confirmed != true) return;
    try {
      await widget.client.revokeDevice(device.id);
      _notice = '${device.name} was revoked.';
    } on DaemonException catch (e) {
      _notice = null;
      if (mounted) setState(() => _error = e.message);
      return;
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    return AlertDialog(
      title: Semantics(header: true, child: const Text('Paired phones')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_error != null)
                Row(
                  children: [
                    const Icon(Icons.error_outline),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!)),
                  ],
                )
              else if (devices == null)
                Semantics(
                  label: 'Loading the paired phones',
                  child: const CircularProgressIndicator(),
                )
              else if (devices.isEmpty)
                const Text('No phone is paired.')
              else
                for (final device in devices)
                  Row(
                    children: [
                      Expanded(child: Text(device.name)),
                      const SizedBox(width: 12),
                      Text(
                        device.id,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(width: 12),
                      Tooltip(
                        message: 'Revoke ${device.name}',
                        child: OutlinedButton.icon(
                          style: focusRing,
                          onPressed: () => _revoke(device),
                          icon: const Icon(Icons.phonelink_erase),
                          label: const Text('Revoke'),
                        ),
                      ),
                    ],
                  ),
              if (_notice != null && _error == null) ...[
                const SizedBox(height: 16),
                Semantics(liveRegion: true, child: Text(_notice!)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_error != null)
          FilledButton(
            style: focusRing,
            onPressed: _load,
            child: const Text('Retry'),
          ),
        TextButton(
          autofocus: true,
          style: focusRing,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// A revoked phone must pair again: the person confirms first. Cancel has the focus.
class _ConfirmRevoke extends StatelessWidget {
  const _ConfirmRevoke({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Semantics(header: true, child: Text('Revoke $name?')),
      content: const Text(
        'This phone will lose access and will have to pair again.',
      ),
      actions: [
        TextButton(
          autofocus: true,
          style: focusRing,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: focusRing,
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Revoke'),
        ),
      ],
    );
  }
}

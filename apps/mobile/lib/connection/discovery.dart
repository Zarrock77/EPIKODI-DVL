import 'dart:async';
import 'dart:convert';

import 'package:nsd/nsd.dart' as nsd;

/// Service type advertised by the daemon (`daemon/mediad/api/mdns.py`).
const serviceType = '_mediad._tcp';

/// A daemon found on the local network.
class DaemonEndpoint {
  const DaemonEndpoint({
    required this.name,
    required this.host,
    required this.port,
    this.id,
  });

  final String name;
  final String host;
  final int port;

  /// Stable id of the daemon (`id` of the mDNS TXT record, `daemon_id` of `GET /health`); null
  /// for a daemon too old to give one, or for a typed or scanned address until it is learnt.
  final String? id;

  /// The same daemon with the [id] learnt from `GET /health`, when this one has none.
  DaemonEndpoint withId(String? id) => this.id != null || id == null
      ? this
      : DaemonEndpoint(name: name, host: host, port: port, id: id);

  Uri get baseUrl => Uri(scheme: 'http', host: host, port: port);
}

/// Port of the daemon (`MEDIAD_PORT` default), used when an address is typed without one.
const defaultPort = 8000;

/// Reads `host` or `host:port` typed by the user; null when it is not one.
/// Only an IPv4 address or a name: no scheme, path or credentials.
DaemonEndpoint? parseAddress(String text) {
  final uri = Uri.tryParse('http://${text.trim()}');
  if (uri == null ||
      uri.host.isEmpty ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final port = uri.hasPort ? uri.port : defaultPort;
  if (port < 1 || port > 65535) return null;
  return DaemonEndpoint(name: uri.host, host: uri.host, port: port);
}

/// Source of the daemons found on the network. Tests replace it with a fake.
abstract class DaemonDiscovery {
  /// Emits the full list of daemons currently visible, each time it changes.
  /// Cancelling the subscription stops the discovery. Errors are surfaced as stream errors.
  Stream<List<DaemonEndpoint>> daemons();
}

/// mDNS discovery through the OS service discovery (`nsd`).
class NsdDaemonDiscovery implements DaemonDiscovery {
  @override
  Stream<List<DaemonEndpoint>> daemons() {
    nsd.Discovery? discovery;
    late final StreamController<List<DaemonEndpoint>> controller;

    void publish() => controller.add([
      for (final service in discovery!.services) ?endpointOf(service),
    ]);

    controller = StreamController<List<DaemonEndpoint>>(
      onListen: () async {
        try {
          discovery = await nsd.startDiscovery(
            serviceType,
            ipLookupType: nsd.IpLookupType.v4,
          );
          discovery!.addListener(publish);
          publish();
        } on Object catch (error) {
          controller.addError(error);
        }
      },
      onCancel: () async {
        final started = discovery;
        if (started == null) return;
        started.removeListener(publish);
        await nsd.stopDiscovery(started);
      },
    );
    return controller.stream;
  }
}

/// A service found by mDNS as a daemon, with the `id` of its TXT record; null until the OS has
/// resolved its address and port.
DaemonEndpoint? endpointOf(nsd.Service service) {
  final address = service.addresses?.firstOrNull?.address ?? service.host;
  final port = service.port;
  if (address == null || port == null) return null;
  final id = service.txt?['id'];
  return DaemonEndpoint(
    name: service.name ?? address,
    host: address,
    port: port,
    id: id == null || id.isEmpty ? null : utf8.decode(id, allowMalformed: true),
  );
}

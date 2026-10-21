import 'dart:async';

import 'package:nsd/nsd.dart' as nsd;

/// Service type advertised by the daemon (`daemon/mediad/mdns.py`).
const serviceType = '_epikodi._tcp';

/// A daemon found on the local network.
class DaemonEndpoint {
  const DaemonEndpoint({
    required this.name,
    required this.host,
    required this.port,
  });

  final String name;
  final String host;
  final int port;

  Uri get baseUrl => Uri(scheme: 'http', host: host, port: port);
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
      for (final service in discovery!.services) ?_endpoint(service),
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

  /// Services are skipped until the OS has resolved their address and port.
  DaemonEndpoint? _endpoint(nsd.Service service) {
    final address = service.addresses?.firstOrNull?.address ?? service.host;
    final port = service.port;
    if (address == null || port == null) return null;
    return DaemonEndpoint(
      name: service.name ?? address,
      host: address,
      port: port,
    );
  }
}

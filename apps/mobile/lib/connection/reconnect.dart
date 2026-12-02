import 'dart:async';

import 'discovery.dart';

/// Finds the daemon paired last: its last address answers [daemonId] with the same id, or mDNS
/// lists its id at another address. Null when neither happens within [timeout], so the launch
/// never hangs. [daemonId] is `DaemonConnector.daemonId` in the app.
Future<DaemonEndpoint?> findLastDaemon(
  DaemonEndpoint last, {
  required Future<String?> Function(DaemonEndpoint) daemonId,
  required DaemonDiscovery discovery,
  Duration timeout = const Duration(seconds: 6),
}) async {
  final result = Completer<DaemonEndpoint?>();
  void finish(DaemonEndpoint? daemon) {
    if (!result.isCompleted) result.complete(daemon);
  }

  // Without an id, only the last address can be tried; an unknown id on either side is trusted.
  daemonId(last).then(
    (id) {
      // The last daemon of an older version of the app has no id: it learns it here.
      if (id == null || last.id == null || id == last.id) {
        finish(last.withId(id));
      }
    },
    onError: (Object _) {
      if (last.id == null) finish(null);
    },
  );
  final subscription = last.id == null
      ? null
      : discovery.daemons().listen((daemons) {
          final moved = daemons.where((d) => d.id == last.id).firstOrNull;
          if (moved != null) finish(moved);
        }, onError: (Object _) {});
  try {
    return await result.future.timeout(timeout, onTimeout: () => null);
  } finally {
    // Not awaited: the answer must not wait for the OS to stop the discovery.
    subscription?.cancel();
  }
}

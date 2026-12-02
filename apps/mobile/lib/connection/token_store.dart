import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'discovery.dart';

/// Keeps the device token of each paired daemon, and the daemon paired or reached last so the
/// app reconnects to it at launch. Tests replace it with a fake.
///
/// A daemon id is public (mDNS TXT record, open `GET /health`): it finds a token, it never proves
/// who answers. So a token kept by id is only given for the address it was issued for, or one the
/// user confirmed ([confirmAddress]).
// shortcut: the user checks a new address by eye against the TV; a challenge the daemon signs with
// the token would prove it without sending the token, once the daemon has such a route.
abstract class TokenStore {
  /// The token of [daemon], null when none may be sent to its address.
  Future<String?> read(DaemonEndpoint daemon);

  /// Stores the token for [daemon] at its address and makes it the last daemon.
  Future<void> write(DaemonEndpoint daemon, String token);

  /// `host:port` the token of the id of [daemon] may be sent to; null when no token is kept for
  /// that id, or [daemon] has none.
  Future<String?> pairedAddress(DaemonEndpoint daemon);

  /// The user checked on the TV that the daemon of this id now answers at the address of [daemon].
  Future<void> confirmAddress(DaemonEndpoint daemon);

  /// Forgets the token, and the last daemon when it has the same address or the same id.
  Future<void> delete(DaemonEndpoint daemon);

  /// The daemon written last, or null.
  Future<DaemonEndpoint?> last();
}

/// Android Keystore-backed storage (`flutter_secure_storage`): the token is a secret.
class SecureTokenStore implements TokenStore {
  SecureTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _lastKey = 'last_daemon';

  // By id, so a moved daemon is recognised; by host:port only for a daemon too old to give an id.
  static String _key(DaemonEndpoint daemon) =>
      daemon.id == null ? _addressKey(daemon) : 'device_token@${daemon.id}';

  static String _addressKey(DaemonEndpoint daemon) =>
      'device_token@${daemon.host}:${daemon.port}';

  // Where the token kept for an id may go.
  static String _allowedKey(String id) => 'device_address@$id';

  @override
  Future<String?> read(DaemonEndpoint daemon) async {
    final token = await _storage.read(key: _key(daemon));
    final id = daemon.id;
    if (token == null || id == null) return token;
    final allowed = await _storage.read(key: _allowedKey(id));
    return allowed == daemon.baseUrl.authority ? token : null;
  }

  @override
  Future<void> write(DaemonEndpoint daemon, String token) async {
    await _storage.write(key: _key(daemon), value: token);
    final id = daemon.id;
    if (id != null) {
      await _storage.write(
        key: _allowedKey(id),
        value: daemon.baseUrl.authority,
      );
      // The id was learnt at this very address: its host:port token moves to the id.
      await _storage.delete(key: _addressKey(daemon));
    }
    await _storage.write(
      key: _lastKey,
      value: jsonEncode({
        'id': daemon.id,
        'name': daemon.name,
        'host': daemon.host,
        'port': daemon.port,
      }),
    );
  }

  @override
  Future<String?> pairedAddress(DaemonEndpoint daemon) async {
    final id = daemon.id;
    if (id == null || await _storage.read(key: _key(daemon)) == null) {
      return null;
    }
    return _storage.read(key: _allowedKey(id));
  }

  @override
  Future<void> confirmAddress(DaemonEndpoint daemon) async {
    if (daemon.id == null) return;
    final token = await _storage.read(key: _key(daemon));
    if (token != null) await write(daemon, token);
  }

  @override
  Future<void> delete(DaemonEndpoint daemon) async {
    await _storage.delete(key: _key(daemon));
    final id = daemon.id;
    if (id != null) await _storage.delete(key: _allowedKey(id));
    final last = await this.last();
    if (last != null &&
        (last.baseUrl.authority == daemon.baseUrl.authority ||
            (id != null && last.id == id))) {
      await _storage.delete(key: _lastKey);
    }
  }

  @override
  Future<DaemonEndpoint?> last() async {
    final text = await _storage.read(key: _lastKey);
    if (text == null) return null;
    try {
      if (jsonDecode(text) case {
        'id': final String? id,
        'name': final String name,
        'host': final String host,
        'port': final int port,
      }) {
        return DaemonEndpoint(id: id, name: name, host: host, port: port);
      }
    } on FormatException {
      // Not JSON: dropped below like a value with a missing or wrong field.
    }
    // A damaged or older value must not stop the launch: forget it, discovery takes over.
    await _storage.delete(key: _lastKey);
    return null;
  }
}

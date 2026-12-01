import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'discovery.dart';

/// Keeps the device token of each paired daemon, and the daemon paired or reached last so the
/// app reconnects to it at launch. Tests replace it with a fake.
abstract class TokenStore {
  Future<String?> read(DaemonEndpoint daemon);

  /// Stores the token and makes [daemon] (id, name, address) the last one.
  Future<void> write(DaemonEndpoint daemon, String token);

  /// Forgets the token, and the last daemon when it is this one.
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

  // shortcut: a daemon gives its id only once #357 is merged, and only through mDNS; until then,
  // and for a typed or scanned address, the token is keyed by host:port and a daemon whose IP
  // changes must be paired again. Upgrade: learn the id from GET /health after pairing.
  static String _key(DaemonEndpoint daemon) =>
      daemon.id == null ? _addressKey(daemon) : 'device_token@${daemon.id}';

  static String _addressKey(DaemonEndpoint daemon) =>
      'device_token@${daemon.host}:${daemon.port}';

  // A daemon paired by address before it was discovered with its id keeps its host:port token.
  @override
  Future<String?> read(DaemonEndpoint daemon) async =>
      await _storage.read(key: _key(daemon)) ??
      await _storage.read(key: _addressKey(daemon));

  @override
  Future<void> write(DaemonEndpoint daemon, String token) async {
    await _storage.write(key: _key(daemon), value: token);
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
  Future<void> delete(DaemonEndpoint daemon) async {
    await _storage.delete(key: _key(daemon));
    await _storage.delete(key: _addressKey(daemon));
    final last = await this.last();
    if (last != null && _key(last) == _key(daemon)) {
      await _storage.delete(key: _lastKey);
    }
  }

  @override
  Future<DaemonEndpoint?> last() async {
    final text = await _storage.read(key: _lastKey);
    if (text == null) return null;
    final json = jsonDecode(text) as Map<String, dynamic>;
    return DaemonEndpoint(
      id: json['id'] as String?,
      name: json['name'] as String,
      host: json['host'] as String,
      port: json['port'] as int,
    );
  }
}

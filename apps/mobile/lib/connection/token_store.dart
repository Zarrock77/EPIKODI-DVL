import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'discovery.dart';

/// Keeps the device token of each paired daemon. Tests replace it with a fake.
abstract class TokenStore {
  Future<String?> read(DaemonEndpoint daemon);
  Future<void> write(DaemonEndpoint daemon, String token);
  Future<void> delete(DaemonEndpoint daemon);
}

/// Android Keystore-backed storage (`flutter_secure_storage`): the token is a secret.
class SecureTokenStore implements TokenStore {
  SecureTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  // shortcut: keyed by host:port, so a daemon whose IP changes must be paired again.
  String _key(DaemonEndpoint daemon) =>
      'device_token@${daemon.host}:${daemon.port}';

  @override
  Future<String?> read(DaemonEndpoint daemon) =>
      _storage.read(key: _key(daemon));

  @override
  Future<void> write(DaemonEndpoint daemon, String token) =>
      _storage.write(key: _key(daemon), value: token);

  @override
  Future<void> delete(DaemonEndpoint daemon) =>
      _storage.delete(key: _key(daemon));
}

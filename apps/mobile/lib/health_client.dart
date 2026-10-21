import 'dart:convert';

import 'package:http/http.dart' as http;

import 'discovery.dart';

/// `GET /health` could not be completed. [message] is meant for the user.
class HealthException implements Exception {
  HealthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Asks a daemon whether it is alive. Tests replace it with a fake.
abstract class HealthClient {
  /// Returns the `status` reported by the daemon (`ok`), or throws [HealthException].
  Future<String> health(DaemonEndpoint daemon);
}

class HttpHealthClient implements HealthClient {
  HttpHealthClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<String> health(DaemonEndpoint daemon) async {
    try {
      final response = await _client
          .get(daemon.baseUrl.resolve('/health'))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) {
        throw HealthException(
          'The daemon answered HTTP ${response.statusCode}.',
        );
      }
      return (jsonDecode(response.body) as Map<String, dynamic>)['status']
          as String;
    } on HealthException {
      rethrow;
    } on Object {
      throw HealthException(
        'The daemon is unreachable or answered something unexpected.',
      );
    }
  }
}

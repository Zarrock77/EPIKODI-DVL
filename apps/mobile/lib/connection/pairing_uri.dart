import 'discovery.dart';

/// What the QR code of the TV gives (ADR 0004): the daemon and its one-time code.
typedef PairingInvite = ({DaemonEndpoint daemon, String code});

/// Thrown by [parsePairingUri]. [otherVersion] tells a QR code of a newer format apart from
/// one that is not a pairing QR code at all.
class PairingUriException implements Exception {
  const PairingUriException({this.otherVersion = false});

  final bool otherVersion;
}

/// Reads `mediad://pair?v=1&host=...&port=...&code=...`. The text comes from the camera, so it is
/// untrusted: host and port go through [parseAddress], like a typed address.
PairingInvite parsePairingUri(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null || uri.scheme != 'mediad' || uri.host != 'pair') {
    throw const PairingUriException();
  }
  final query = uri.queryParameters;
  final version = query['v'];
  if (version == null) throw const PairingUriException();
  if (version != '1') throw const PairingUriException(otherVersion: true);
  final host = query['host'];
  final port = query['port'];
  final code = query['code'];
  final daemon = host == null || port == null
      ? null
      : parseAddress('$host:$port');
  if (daemon == null || code == null || !RegExp(r'^\d{6}$').hasMatch(code)) {
    throw const PairingUriException();
  }
  return (daemon: daemon, code: code);
}

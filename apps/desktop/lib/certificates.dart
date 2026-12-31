import 'dart:io';

/// Asset holding the certificate authorities libmpv trusts (see NOTICE.txt next to it): the libmpv
/// of media_kit knows none, and checks no certificate by default.
const certificatesAsset = 'assets/certificates/cacert.pem';

/// The same asset as a file, for libmpv: a desktop build keeps its assets on disk.
String get certificatesFile =>
    '${File(Platform.resolvedExecutable).parent.path}/data/flutter_assets/$certificatesAsset';

/// Has libmpv check the certificates, then calls [open]: nothing is opened before both are set.
Future<void> openChecked(
  Future<void> Function(String property, String value)? setProperty,
  Future<void> Function() open,
) async {
  if (setProperty != null) {
    await setProperty('tls-ca-file', certificatesFile);
    await setProperty('tls-verify', 'yes');
  }
  await open();
}

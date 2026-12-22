import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/certificates.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Without it, libmpv refuses every https video.
  test('the certificate authorities are shipped with the app', () async {
    final text = await rootBundle.loadString(certificatesAsset);
    expect(text, contains('-----BEGIN CERTIFICATE-----'));
  });

  test('a media is opened only once libmpv checks the certificates', () async {
    final calls = <String>[];
    await openChecked(
      (property, value) async => calls.add('$property=$value'),
      () async => calls.add('open'),
    );
    expect(calls, ['tls-ca-file=$certificatesFile', 'tls-verify=yes', 'open']);
  });
}

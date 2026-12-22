import 'dart:io';

/// Asset holding the certificate authorities libmpv trusts (see NOTICE.txt next to it): the libmpv
/// of media_kit knows none, and checks no certificate by default.
const certificatesAsset = 'assets/certificates/cacert.pem';

/// The same asset as a file, for libmpv: a desktop build keeps its assets on disk.
String get certificatesFile =>
    '${File(Platform.resolvedExecutable).parent.path}/data/flutter_assets/$certificatesAsset';

import 'dart:async';
import 'dart:io';

import 'package:salon_desktop/theme.dart';

/// The theme files the app ships, read from the disk as path and content.
Map<String, String> themeFiles() => {
  for (final file in Directory(ThemeCatalog.folder).listSync())
    if (file is File && file.path.endsWith('.json'))
      '${ThemeCatalog.folder}${file.uri.pathSegments.last}': file
          .readAsStringSync(),
};

/// Run by `flutter test` before the tests of every file: the themes are loaded, as `main` does.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  ThemeCatalog.shipped = ThemeCatalog.parse(themeFiles());
  await testMain();
}

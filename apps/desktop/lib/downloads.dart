import 'dart:io';

/// The end of the name of an extension package (`docs/extensions/package-format.md`).
const packageSuffix = '.dvlx';

/// A `.dvlx` file found in a folder.
class PackageFile {
  const PackageFile(this.path, {required this.modified, required this.size});

  final String path;
  final DateTime modified;

  /// In bytes.
  final int size;

  String get name => path.split(RegExp(r'[/\\]')).last;
}

/// The packages of [folder], the most recent first.
class PackageList {
  const PackageList(this.folder, this.files);

  final String folder;
  final List<PackageFile> files;
}

/// The `.dvlx` files of the Downloads folder of the user, the most recent first; none when the folder
/// does not exist. Throws a [FileSystemException] when it cannot be read.
Future<PackageList> downloadedPackages([
  Map<String, String>? environment,
]) async {
  final folder = await downloadsFolder(environment ?? Platform.environment);
  final files = <PackageFile>[];
  if (await folder.exists()) {
    await for (final entry in folder.list()) {
      if (entry is! File || !entry.path.toLowerCase().endsWith(packageSuffix)) {
        continue;
      }
      final stat = await entry.stat();
      files.add(
        PackageFile(entry.path, modified: stat.modified, size: stat.size),
      );
    }
  }
  files.sort((a, b) => b.modified.compareTo(a.modified));
  return PackageList(folder.path, files);
}

/// `%USERPROFILE%\Downloads` on Windows; elsewhere the folder `user-dirs.dirs` gives (its name is in
/// the language of the system), by default `~/Downloads`.
///
/// shortcut: on Windows, a Downloads folder moved to another place is not followed. Choosing any file
/// comes with #146.
Future<Directory> downloadsFolder(Map<String, String> environment) async {
  if (Platform.isWindows) {
    return Directory('${environment['USERPROFILE']}\\Downloads');
  }
  final home = environment['HOME'] ?? '';
  final config = environment['XDG_CONFIG_HOME'] ?? '$home/.config';
  final file = File('$config/user-dirs.dirs');
  if (await file.exists()) {
    for (final line in await file.readAsLines()) {
      final folder = userDownloads(line, home);
      if (folder != null) return Directory(folder);
    }
  }
  return Directory('$home/Downloads');
}

/// The folder a line of `user-dirs.dirs` gives for the downloads; null for any other line.
String? userDownloads(String line, String home) =>
    RegExp(r'^\s*XDG_DOWNLOAD_DIR="(.+)"')
        .firstMatch(line)?[1]
        ?.replaceFirst(r'$HOME', home);

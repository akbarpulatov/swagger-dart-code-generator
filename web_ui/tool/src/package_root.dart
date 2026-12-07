import 'dart:io';

/// The `name:` in the pubspec.yaml of the package these tools belong to.
const packageName = 'swagger_dart_code_generator_web_ui';

/// Finds the root directory of the `web_ui` package.
///
/// Uses the directory above `tool/` when [Platform.script] is a `file:` URI of
/// a script in `tool/` (as with `dart run tool/build.dart` from anywhere),
/// otherwise the current directory. Either one must contain a pubspec.yaml
/// named [packageName]. Returns `null` when neither does.
Directory? findPackageRoot() {
  final script = Platform.script;
  if (script.scheme == 'file') {
    final toolDir = File.fromUri(script).absolute.parent;
    if (_baseName(toolDir.path) == 'tool' && isPackageRoot(toolDir.parent)) {
      return toolDir.parent;
    }
  }
  final current = Directory.current.absolute;
  if (isPackageRoot(current)) return current;
  return null;
}

/// Whether [dir] holds the pubspec.yaml of [packageName].
bool isPackageRoot(Directory dir) {
  final pubspec = File('${dir.path}${Platform.pathSeparator}pubspec.yaml');
  try {
    return RegExp(
      '^name:\\s*["\']?${RegExp.escape(packageName)}["\']?\\s*\$',
      multiLine: true,
    ).hasMatch(pubspec.readAsStringSync());
  } on FileSystemException {
    return false;
  }
}

/// The message to print when [findPackageRoot] returns `null`.
String get packageRootNotFound =>
    'Could not find the $packageName package. Run this script from the '
    'web_ui directory, e.g. `cd web_ui && dart run tool/build.dart`.';

String _baseName(String path) {
  final parts = path
      .split(Platform.isWindows ? RegExp(r'[\\/]') : RegExp('/'))
      .where((p) => p.isNotEmpty);
  return parts.isEmpty ? '' : parts.last;
}

/// Builds the static web page into `build/`.
///
/// Run `dart run tool/build.dart --help` for the options.
library;

import 'dart:io';

import 'src/package_root.dart';

const _usage = '''
Builds the web page into build/: copies the files of web/ (except Dart files)
and compiles web/main.dart to build/main.dart.js.

Usage: dart run tool/build.dart [--dev]

  (no options)  Release build: minified (-O2), no source maps.
  --dev         Development build: readable names (-O1) and source maps.
  -h, --help    Print this usage information.
''';

Future<void> main(List<String> args) async {
  var dev = false;
  var help = false;
  for (final arg in args) {
    switch (arg) {
      case '--dev':
        dev = true;
      case '-h' || '--help':
        help = true;
      default:
        stderr
          ..writeln('Unknown argument: $arg')
          ..writeln()
          ..write(_usage);
        exitCode = 64;
        return;
    }
  }
  if (help) {
    stdout.write(_usage);
    return;
  }

  final root = findPackageRoot();
  if (root == null) {
    stderr.writeln(packageRootNotFound);
    exitCode = 1;
    return;
  }
  final sep = Platform.pathSeparator;
  final web = Directory('${root.path}${sep}web');
  final entryPoint = File('${web.path}${sep}main.dart');
  final build = Directory('${root.path}${sep}build');
  final output = File('${build.path}${sep}main.dart.js');

  if (!entryPoint.existsSync()) {
    stderr.writeln('Missing ${entryPoint.path}');
    exitCode = 1;
    return;
  }

  // Start from an empty build/ (a symlink is removed, not followed).
  final existing = FileSystemEntity.typeSync(build.path, followLinks: false);
  if (existing == FileSystemEntityType.link) {
    Link(build.path).deleteSync();
  } else if (existing != FileSystemEntityType.notFound) {
    build.deleteSync(recursive: true);
  }
  build.createSync(recursive: true);

  final copied = _copyAssets(web, build);
  stdout.writeln('Copied $copied file(s) from web/ to build/.');

  final before = _filesIn(build);
  final compileArgs = [
    'compile',
    'js',
    if (dev) ...[
      // -O1: default optimizations without minification, so names stay
      // readable in stack traces and the debugger.
      '-O1',
    ] else ...[
      // -O2: minified and safe for all programs; no source maps in the
      // published output.
      '-O2',
      '--no-source-maps',
    ],
    // The page may be served with a Content-Security-Policy.
    '--csp',
    '-o',
    output.path,
    entryPoint.path,
  ];
  stdout.writeln('dart ${compileArgs.join(' ')}');
  final process = await Process.start(
    Platform.resolvedExecutable,
    compileArgs,
    workingDirectory: root.path,
    mode: ProcessStartMode.inheritStdio,
  );
  final compileExitCode = await process.exitCode;
  if (compileExitCode != 0 || !output.existsSync()) {
    stderr.writeln('dart compile js failed (exit code $compileExitCode).');
    exitCode = compileExitCode != 0 ? compileExitCode : 1;
    return;
  }

  // Remove what dart2js leaves next to main.dart.js that the page does not
  // load: main.dart.js.deps always, the source map in release builds.
  // Deferred-loading parts (*.part.js) are kept.
  for (final file in _filesIn(build).difference(before)) {
    final keep =
        file == output.path ||
        file.endsWith('.part.js') ||
        (dev && file.endsWith('.js.map'));
    if (!keep) File(file).deleteSync();
  }

  stdout
    ..writeln()
    ..writeln('${dev ? 'Development' : 'Release'} build done.')
    ..writeln('main.dart.js: ${output.lengthSync()} bytes')
    ..writeln('build/ total: ${_totalSize(build)} bytes');
}

/// Copies every file of [from] except Dart files and .DS_Store to [to],
/// keeping subfolders. Returns the number of files copied.
int _copyAssets(Directory from, Directory to) {
  var count = 0;
  final entities = from.listSync(recursive: true, followLinks: false)
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final entity in entities) {
    // Symlinks to files are copied as regular files; folders are created as
    // needed, so folders holding only Dart files are not copied.
    if (entity is! File && !FileSystemEntity.isFileSync(entity.path)) continue;
    final relative = entity.path.substring(from.path.length + 1);
    final name = relative.split(Platform.pathSeparator).last;
    if (name.endsWith('.dart') || name == '.DS_Store') continue;
    final target = File('${to.path}${Platform.pathSeparator}$relative');
    target.parent.createSync(recursive: true);
    File(entity.path).copySync(target.path);
    count++;
  }
  return count;
}

Set<String> _filesIn(Directory dir) => {
  for (final entity in dir.listSync(recursive: true, followLinks: false))
    if (entity is File) entity.path,
};

int _totalSize(Directory dir) {
  var total = 0;
  for (final entity in dir.listSync(recursive: true, followLinks: false)) {
    if (entity is File) total += entity.lengthSync();
  }
  return total;
}

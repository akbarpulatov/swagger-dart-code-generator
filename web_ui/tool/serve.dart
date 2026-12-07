/// Serves `build/` on http://localhost:8765/ for local testing.
///
/// Run `dart run tool/serve.dart --help` for the options.
library;

import 'dart:async';
import 'dart:io';

import 'src/package_root.dart';

const _defaultPort = 8765;

const _usage =
    '''
Serves build/ (made by `dart run tool/build.dart`) on the loopback interface.

Usage: dart run tool/serve.dart [port]

  port          TCP port, 1..65535 (default: $_defaultPort).
  -h, --help    Print this usage information.
''';

const _contentTypes = {
  'html': 'text/html; charset=utf-8',
  'htm': 'text/html; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'mjs': 'text/javascript; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'map': 'application/json',
  'json': 'application/json',
  'svg': 'image/svg+xml',
  'png': 'image/png',
  'ico': 'image/x-icon',
  'txt': 'text/plain; charset=utf-8',
  'wasm': 'application/wasm',
};

Future<void> main(List<String> args) async {
  if (args.length == 1 && (args.single == '-h' || args.single == '--help')) {
    stdout.write(_usage);
    return;
  }
  var port = _defaultPort;
  if (args.isNotEmpty) {
    final parsed = args.length == 1 ? int.tryParse(args.single) : null;
    if (parsed == null || parsed < 1 || parsed > 65535) {
      stderr
        ..writeln('Invalid arguments: ${args.join(' ')}')
        ..writeln()
        ..write(_usage);
      exitCode = 64;
      return;
    }
    port = parsed;
  }

  final root = findPackageRoot();
  if (root == null) {
    stderr.writeln(packageRootNotFound);
    exitCode = 1;
    return;
  }
  final build = Directory('${root.path}${Platform.pathSeparator}build');
  if (!build.existsSync()) {
    stderr.writeln('${build.path} does not exist.');
    stderr.writeln('Run `dart run tool/build.dart` first');
    exitCode = 1;
    return;
  }
  // Every served file must resolve (symlinks included) to a path below this.
  final buildRoot = build.resolveSymbolicLinksSync();

  final HttpServer server;
  try {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  } on SocketException catch (e) {
    stderr.writeln('Cannot listen on port $port: ${e.message}');
    exitCode = 1;
    return;
  }
  stdout.writeln(
    'Serving ${build.path} at http://localhost:$port/ (Ctrl+C to stop)',
  );

  final signals = <StreamSubscription<ProcessSignal>>[];
  Future<void> stop(ProcessSignal signal) async {
    stdout.writeln('\nStopping the server.');
    for (final s in signals) {
      await s.cancel();
    }
    await server.close(force: true);
  }

  signals.add(ProcessSignal.sigint.watch().listen(stop));
  if (!Platform.isWindows) {
    signals.add(ProcessSignal.sigterm.watch().listen(stop));
  }

  server.listen((request) async {
    try {
      await _handle(request, buildRoot);
    } catch (e) {
      stderr.writeln('Error while serving ${request.uri}: $e');
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {
        // The response may already be (partly) sent.
      }
    }
    stdout.writeln(
      '${request.method} ${request.uri.path} ${request.response.statusCode}',
    );
  });
}

Future<void> _handle(HttpRequest request, String buildRoot) async {
  final response = request.response;
  response.headers
    ..set(HttpHeaders.cacheControlHeader, 'no-store')
    ..set('X-Content-Type-Options', 'nosniff');

  final isHead = request.method == 'HEAD';
  if (request.method != 'GET' && !isHead) {
    response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
    return _sendError(response, HttpStatus.methodNotAllowed);
  }

  final segments = _decodePath(request.uri);
  if (segments == null) return _sendError(response, HttpStatus.badRequest);

  final sep = Platform.pathSeparator;
  var path = [buildRoot, ...segments].join(sep);
  var type = FileSystemEntity.typeSync(path);
  if (type == FileSystemEntityType.directory) {
    final rawPath = request.uri.path;
    if (rawPath.isNotEmpty && !rawPath.endsWith('/')) {
      // Redirect so that relative links in the index page resolve correctly.
      response.headers.set(HttpHeaders.locationHeader, '$rawPath/');
      return _sendError(response, HttpStatus.movedPermanently);
    }
    path = '$path${sep}index.html';
    type = FileSystemEntity.typeSync(path);
  }
  if (type != FileSystemEntityType.file) {
    return _sendError(response, HttpStatus.notFound);
  }

  // Do not follow symlinks that lead out of build/.
  final resolved = File(path).resolveSymbolicLinksSync();
  if (!resolved.startsWith('$buildRoot$sep')) {
    return _sendError(response, HttpStatus.notFound);
  }

  final file = File(resolved);
  final dot = resolved.lastIndexOf('.');
  final extension = dot > resolved.lastIndexOf(sep)
      ? resolved.substring(dot + 1).toLowerCase()
      : '';
  response.headers
    ..set(
      HttpHeaders.contentTypeHeader,
      _contentTypes[extension] ?? 'application/octet-stream',
    )
    ..contentLength = file.lengthSync();
  if (!isHead) await response.addStream(file.openRead());
  await response.close();
}

/// Decodes the path segments of [uri], or returns `null` when the path is not
/// a plain relative path below the root (`..`, `.`, backslashes, encoded
/// slashes, NUL bytes, drive letters or invalid percent-encoding).
List<String>? _decodePath(Uri uri) {
  final raw = uri.path;
  if (!raw.startsWith('/')) return null;
  final segments = <String>[];
  for (final encoded in raw.substring(1).split('/')) {
    final String segment;
    try {
      segment = Uri.decodeComponent(encoded);
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
    if (segment.isEmpty) continue;
    if (segment == '.' ||
        segment == '..' ||
        segment.contains('/') ||
        segment.contains(r'\') ||
        segment.contains(':') ||
        segment.contains('\u0000')) {
      return null;
    }
    segments.add(segment);
  }
  return segments;
}

Future<void> _sendError(HttpResponse response, int status) async {
  final body = '$status\n';
  response
    ..statusCode = status
    ..headers.contentType = ContentType.text
    ..headers.contentLength = body.length;
  response.write(body);
  await response.close();
}

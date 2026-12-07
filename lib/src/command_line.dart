import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:swagger_dart_code_generator/src/extensions/file_name_extensions.dart';
import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_files_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:yaml/yaml.dart';

const _usage = '''
Usage: dart run swagger_dart_code_generator [validate] [options]

Does what the swagger_dart_code_generator builder does, without build_runner.
The options are the options of the builder in build.yaml.

Commands:
  (none)               Generate the files into output_folder.
  validate             Check that every spec can be read and generated.
                       Writes nothing.

Options:
  -f, --config <path>  The build.yaml to read (default: build.yaml).
      --check          Write nothing, list the generated files that are
                       missing in output_folder or differ from it.
  -h, --help           Show this help.

Exit codes: 0 success, 1 failure or files that differ, 64 wrong arguments.
''';

/// Keys under which a build.yaml can configure this builder.
const _builderKeys = [
  'swagger_dart_code_generator',
  'swagger_dart_code_generator:swagger_dart_code_generator',
  'swagger_dart_code_generator|swagger_dart_code_generator',
];

/// Runs the command line tool and returns its exit code.
Future<int> runCommandLine(
  List<String> arguments, {
  StringSink? out,
  StringSink? err,
}) async {
  out ??= stdout;
  err ??= stderr;

  var configPath = 'build.yaml';
  var check = false;
  var validate = false;

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument == '-h' || argument == '--help') {
      out.write(_usage);
      return 0;
    } else if (argument == '--check') {
      check = true;
    } else if (argument == 'validate') {
      validate = true;
    } else if (argument == '-f' || argument == '--config') {
      i++;
      if (i == arguments.length) {
        return _usageError(err, '$argument needs the path of a build.yaml.');
      }
      configPath = arguments[i];
    } else {
      return _usageError(err, 'Unknown argument: $argument');
    }
  }

  if (check && validate) {
    return _usageError(err, '--check cannot be used with validate.');
  }

  try {
    final options = _readOptions(configPath);
    final root = p.dirname(configPath);
    final specs = await _readSpecs(options, root);

    if (validate) {
      return _validate(options, specs, out);
    }

    final files = _generate(options, specs, err);
    final outputFolder = p.normalize(p.join(root, options.outputFolder));

    if (check) {
      return _check(files, outputFolder, out);
    }

    _write(files, outputFolder, out);
    return 0;
  } on _Failure catch (failure) {
    err.writeln(failure.message);
    return 1;
  } on FileSystemException catch (e) {
    err.writeln(e);
    return 1;
  }
}

int _usageError(StringSink err, String message) {
  err.writeln(message);
  err.writeln();
  err.write(_usage);
  return 64;
}

/// A problem that stops the command. [message] is printed as it is.
class _Failure implements Exception {
  _Failure(this.message);

  final String message;
}

/// A spec to generate.
class _Spec {
  _Spec(this.source, this.fileName, this.contents);

  /// The path or URL of the spec, for messages.
  final String source;

  /// The file name the builder uses for the spec, see [getFileNameBase].
  final String fileName;

  final String contents;
}

/// Reads the options of the builder from the build.yaml at [path].
GeneratorOptions _readOptions(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    throw _Failure(
      '$path not found. Run the command in the folder of your build.yaml or '
      'pass its path with --config.',
    );
  }

  final Object? yaml;
  try {
    yaml = loadYaml(file.readAsStringSync());
  } on YamlException catch (e) {
    throw _Failure('$path: invalid YAML: ${_parserMessage(e)}');
  }

  final options = _findOptions(yaml);
  if (options == null) {
    throw _Failure(
      '$path has no options for swagger_dart_code_generator '
      '(targets: \$default: builders: swagger_dart_code_generator: options:).',
    );
  }

  for (final key in ['input_folder', 'output_folder']) {
    if (options[key] is! String) {
      throw _Failure(
        '$path: $key is not set in the options of '
        'swagger_dart_code_generator.',
      );
    }
  }

  try {
    return GeneratorOptions.fromJson(options.toMap());
  } catch (e) {
    throw _Failure(
      '$path: invalid options for swagger_dart_code_generator: ${_oneLine(e)}',
    );
  }
}

/// The `options` of this builder in the first target that has them.
YamlMap? _findOptions(Object? yaml) {
  final targets = yaml is YamlMap ? yaml['targets'] : null;
  if (targets is! YamlMap) {
    return null;
  }

  for (final target in targets.values) {
    final builders = target is YamlMap ? target['builders'] : null;
    if (builders is! YamlMap) {
      continue;
    }

    for (final key in _builderKeys) {
      final builder = builders[key];
      final options = builder is YamlMap ? builder['options'] : null;
      if (options is YamlMap) {
        return options;
      }
    }
  }

  return null;
}

/// The specs of input_folder, in the order of their paths, and of
/// input_urls.
Future<List<_Spec>> _readSpecs(GeneratorOptions options, String root) async {
  final inputFolder = p.join(root, options.inputFolder);

  final paths = [
    for (final file in Directory(inputFolder).listSync())
      if (inputFileExtensions.any(file.path.endsWith)) file.path,
  ]..sort();

  final specs = [
    for (final path in paths)
      _Spec(
        p.normalize(path),
        getFileNameBase(path),
        File(path).readAsStringSync(),
      ),
  ];

  for (final url in options.inputUrls) {
    final fileName = getFileNameBase(url.fileName ?? url.url);
    final contents = await _download(url.url);

    // The builder saves the download in input_folder, over a spec of the
    // same name.
    specs.removeWhere((spec) => spec.fileName == fileName);
    specs.add(_Spec(url.url, fileName, contents));
  }

  if (specs.isEmpty) {
    throw _Failure(
      'No specs: ${p.normalize(inputFolder)} has no .swagger, .json or .yaml '
      'files and input_urls is empty.',
    );
  }

  return specs;
}

Future<String> _download(String url) async {
  final http.Response response;
  try {
    response = await http.get(Uri.parse(url));
  } catch (e) {
    throw _Failure('$url: download failed: ${_oneLine(e)}');
  }

  if (response.statusCode != 200) {
    throw _Failure('$url: download failed: HTTP ${response.statusCode}');
  }

  return utf8.decode(response.bodyBytes);
}

/// Generates all files, keyed by their name in output_folder, as the builder
/// does. Throws a [_Failure] that lists the specs that cannot be generated.
Map<String, String> _generate(
  GeneratorOptions options,
  List<_Spec> specs,
  StringSink err,
) {
  final generator = SwaggerFilesGenerator(options, onWarning: err.writeln);

  // The builder lists a downloaded spec twice, as a file of input_folder
  // (where it saves downloads) and as a URL, so client_index.dart exports it
  // twice. Do the same to write the same file.
  final allFiles = [
    for (final spec in specs) spec.fileName,
    for (final url in options.inputUrls) url.fileName ?? url.url,
  ];

  final files = generator.generateAdditionalFiles(allFiles: allFiles);
  final problems = <String>[];

  for (final spec in specs) {
    try {
      files.addAll(_generateSpec(generator, spec, _decode(spec)));
    } on _Failure catch (failure) {
      problems.add(failure.message);
    }
  }

  if (problems.isNotEmpty) {
    throw _Failure(problems.join('\n'));
  }

  return files;
}

/// Decodes [spec] as the builder does: as YAML if its name ends with `.yaml`,
/// otherwise as JSON.
Map<String, dynamic> _decode(_Spec spec) {
  final isYaml = spec.fileName.endsWith('.yaml');
  try {
    return SwaggerFilesGenerator.decodeSpec(spec.contents, isYaml: isYaml);
  } on FormatException catch (e) {
    throw _Failure(
      '${spec.source}: invalid ${isYaml ? 'YAML' : 'JSON'}: '
      '${_parserMessage(e)}',
    );
  } on TypeError {
    throw _Failure(
      '${spec.source}: not a Swagger 2 or OpenAPI 3 document: the top level '
      'is not a map',
    );
  }
}

Map<String, String> _generateSpec(
  SwaggerFilesGenerator generator,
  _Spec spec,
  Map<String, dynamic> decoded,
) {
  try {
    return generator.generateSpecFiles(
      root: SwaggerRoot.fromJson(decoded),
      fileNameWithExtension: spec.fileName,
    );
  } catch (e) {
    throw _Failure('${spec.source}: the generator failed: ${_oneLine(e)}');
  }
}

void _write(Map<String, String> files, String outputFolder, StringSink out) {
  for (final file in files.entries) {
    final path = p.join(outputFolder, file.key);
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(file.value);
    out.writeln('wrote $path');
  }
}

/// Lists the [files] that are missing in [outputFolder] or differ from it.
/// Other files there, such as the `.g.dart` files of json_serializable, are
/// not looked at.
int _check(Map<String, String> files, String outputFolder, StringSink out) {
  var outdated = 0;

  for (final file in files.entries) {
    final path = p.join(outputFolder, file.key);
    final onDisk = File(path);
    if (!onDisk.existsSync()) {
      out.writeln('$path: missing');
      outdated++;
    } else if (onDisk.readAsStringSync() != file.value) {
      out.writeln('$path: differs');
      outdated++;
    }
  }

  if (outdated > 0) {
    out.writeln(
      '$outdated of ${files.length} generated files are missing or differ.',
    );
    return 1;
  }

  out.writeln('All ${files.length} generated files are up to date.');
  return 0;
}

/// Prints a line for every spec that cannot be read or generated.
int _validate(GeneratorOptions options, List<_Spec> specs, StringSink out) {
  var problems = 0;

  for (final spec in specs) {
    final problem = _validateSpec(options, spec);
    if (problem != null) {
      out.writeln(problem);
      problems++;
    }
  }

  if (problems > 0) {
    return 1;
  }

  out.writeln('No problems found, specs checked: ${specs.length}.');
  return 0;
}

String? _validateSpec(GeneratorOptions options, _Spec spec) {
  var formattingFailed = false;
  final generator = SwaggerFilesGenerator(
    options,
    onWarning: (_) => formattingFailed = true,
  );

  try {
    final decoded = _decode(spec);
    if (!decoded.containsKey('swagger') && !decoded.containsKey('openapi')) {
      return '${spec.source}: not a Swagger 2 or OpenAPI 3 document: it has '
          'no "swagger" or "openapi" key';
    }
    _generateSpec(generator, spec, decoded);
  } on _Failure catch (failure) {
    return failure.message;
  }

  if (formattingFailed) {
    return '${spec.source}: the generated code could not be formatted, it '
        'has a syntax error';
  }

  return null;
}

/// The first line of the message of a JSON or YAML parser, which says where
/// the problem is.
String _parserMessage(FormatException e) {
  return '$e'
      .split('\n')
      .first
      .replaceFirst(RegExp('^(FormatException: |Error on )'), '');
}

String _oneLine(Object e) => '$e'.replaceAll('\n', ' ');

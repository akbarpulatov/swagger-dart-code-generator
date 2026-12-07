import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:swagger_dart_code_generator/src/command_line.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_files_generator.dart';
import 'package:test/test.dart';

const _petJson = '''
{
  "swagger": "2.0",
  "info": {"title": "Pets", "version": "1"},
  "paths": {
    "/pets": {
      "get": {
        "operationId": "listPets",
        "responses": {
          "200": {"description": "ok", "schema": {"\$ref": "#/definitions/Pet"}}
        }
      }
    }
  },
  "definitions": {
    "Pet": {"type": "object", "properties": {"name": {"type": "string"}}}
  }
}
''';

const _storeYaml = '''
openapi: 3.0.0
info: {title: Store, version: '1'}
paths:
  /orders:
    get:
      operationId: listOrders
      responses:
        '200': {description: ok}
''';

String _buildYaml({
  String builderKey = 'swagger_dart_code_generator',
  String options = '',
}) =>
    '''
targets:
  \$default:
    builders:
      $builderKey:
        options:
          input_folder: input/
          output_folder: lib/generated/
$options''';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('swagger_command_line_');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  String path(String relative) => p.join(dir.path, relative);

  void writeFile(String relative, String contents) {
    File(path(relative))
      ..createSync(recursive: true)
      ..writeAsStringSync(contents);
  }

  String readFile(String relative) => File(path(relative)).readAsStringSync();

  Future<(int, String, String)> run(List<String> arguments) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final exitCode = await runCommandLine(
      ['-f', path('build.yaml'), ...arguments],
      out: out,
      err: err,
    );
    return (exitCode, '$out', '$err');
  }

  group('arguments', () {
    Future<(int, String, String)> runExactly(List<String> arguments) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final exitCode = await runCommandLine(arguments, out: out, err: err);
      return (exitCode, '$out', '$err');
    }

    test('--help prints the usage and exits with 0', () async {
      final (exitCode, out, err) = await runExactly(['--help']);

      expect(exitCode, 0);
      expect(out, startsWith('Usage: dart run swagger_dart_code_generator'));
      expect(err, isEmpty);
    });

    test('-h prints the usage too', () async {
      final (exitCode, out, _) = await runExactly(['-h']);

      expect(exitCode, 0);
      expect(out, contains('--check'));
    });

    test('an unknown argument prints the usage and exits with 64', () async {
      final (exitCode, out, err) = await runExactly(['--bogus']);

      expect(exitCode, 64);
      expect(out, isEmpty);
      expect(err, startsWith('Unknown argument: --bogus\n\nUsage:'));
    });

    test('--config without a path exits with 64', () async {
      final (exitCode, _, err) = await runExactly(['--config']);

      expect(exitCode, 64);
      expect(err, startsWith('--config needs the path of a build.yaml.'));
    });

    test('validate with --check exits with 64', () async {
      final (exitCode, _, err) = await runExactly(['validate', '--check']);

      expect(exitCode, 64);
      expect(err, startsWith('--check cannot be used with validate.'));
    });
  });

  group('build.yaml', () {
    test('a missing build.yaml is reported', () async {
      final (exitCode, out, err) = await run([]);

      expect(exitCode, 1);
      expect(out, isEmpty);
      expect(
        err,
        '${path('build.yaml')} not found. Run the command in the folder of '
        'your build.yaml or pass its path with --config.\n',
      );
    });

    test('invalid YAML is reported with its position', () async {
      writeFile('build.yaml', 'targets: [\n');

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 1);
      expect(err, startsWith('${path('build.yaml')}: invalid YAML: line 2'));
    });

    test('a build.yaml without options for the builder is reported', () async {
      writeFile('build.yaml', '''
targets:
  \$default:
    sources:
      - lib/**
''');

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 1);
      expect(
        err,
        '${path('build.yaml')} has no options for swagger_dart_code_generator '
        '(targets: \$default: builders: swagger_dart_code_generator: '
        'options:).\n',
      );
    });

    test('a build.yaml without targets is reported', () async {
      writeFile('build.yaml', 'global_options: {}\n');

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 1);
      expect(err, contains('has no options for swagger_dart_code_generator'));
    });

    test('the package:builder key form is read', () async {
      writeFile(
        'build.yaml',
        _buildYaml(
          builderKey: 'swagger_dart_code_generator:swagger_dart_code_generator',
        ),
      );
      writeFile('input/pet.json', _petJson);

      final (exitCode, _, _) = await run([]);

      expect(exitCode, 0);
      expect(File(path('lib/generated/pet.swagger.dart')).existsSync(), true);
    });

    test('the legacy package|builder key form is read', () async {
      writeFile(
        'build.yaml',
        _buildYaml(
          builderKey: 'swagger_dart_code_generator|swagger_dart_code_generator',
        ),
      );
      writeFile('input/pet.json', _petJson);

      final (exitCode, _, _) = await run([]);

      expect(exitCode, 0);
      expect(File(path('lib/generated/pet.swagger.dart')).existsSync(), true);
    });

    test('a target named after the package is read', () async {
      writeFile('build.yaml', _buildYaml().replaceFirst('\$default', 'my_app'));
      writeFile('input/pet.json', _petJson);

      final (exitCode, _, _) = await run([]);

      expect(exitCode, 0);
    });

    test('options of a builder that is switched off are read', () async {
      writeFile(
        'build.yaml',
        _buildYaml().replaceFirst(
          '      swagger_dart_code_generator:\n',
          '      swagger_dart_code_generator:\n        enabled: false\n',
        ),
      );
      writeFile('input/pet.json', _petJson);

      final (exitCode, _, _) = await run([]);

      expect(exitCode, 0);
    });

    test('a missing output_folder is reported', () async {
      writeFile('build.yaml', '''
targets:
  \$default:
    builders:
      swagger_dart_code_generator:
        options:
          input_folder: input/
''');

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 1);
      expect(
        err,
        '${path('build.yaml')}: output_folder is not set in the options of '
        'swagger_dart_code_generator.\n',
      );
    });

    test('an invalid option value is reported', () async {
      writeFile(
        'build.yaml',
        _buildYaml(options: '          http_client: grpc\n'),
      );

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 1);
      expect(
        err,
        startsWith(
          '${path('build.yaml')}: invalid options for '
          'swagger_dart_code_generator: Invalid argument',
        ),
      );
    });
  });

  group('specs', () {
    test('an empty input_folder is reported', () async {
      writeFile('build.yaml', _buildYaml());
      writeFile('input/notes.txt', 'not a spec');

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 1);
      expect(
        err,
        'No specs: ${path('input')} has no .swagger, .json or .yaml files and '
        'input_urls is empty.\n',
      );
    });

    test('a missing input_folder is reported', () async {
      writeFile('build.yaml', _buildYaml());

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 1);
      expect(err, contains('Directory listing failed'));
    });
  });

  group('generate', () {
    test('writes the files of all specs and prints their paths', () async {
      writeFile('build.yaml', _buildYaml());
      writeFile('input/pet.json', _petJson);
      writeFile('input/store.yaml', _storeYaml);

      final (exitCode, out, err) = await run([]);

      final generator = SwaggerFilesGenerator(
        GeneratorOptions(inputFolder: 'input/', outputFolder: 'lib/generated/'),
      );
      final expected = {
        ...generator.generateAdditionalFiles(
          allFiles: ['pet.json', 'store.yaml'],
        ),
        ...generator.generateSpecFiles(
          root: SwaggerFilesGenerator.parseSpec(_petJson, isYaml: false),
          fileNameWithExtension: 'pet.json',
        ),
        ...generator.generateSpecFiles(
          root: SwaggerFilesGenerator.parseSpec(_storeYaml, isYaml: true),
          fileNameWithExtension: 'store.yaml',
        ),
      };

      expect(exitCode, 0);
      expect(err, isEmpty);
      expect(
        out,
        expected.keys
            .map((name) => 'wrote ${path('lib/generated/$name')}\n')
            .join(),
      );
      for (final file in expected.entries) {
        expect(readFile('lib/generated/${file.key}'), file.value);
      }
      expect(
        readFile('lib/generated/client_index.dart'),
        "export 'pet.swagger.dart' show Pet;\n"
        "export 'store.swagger.dart' show Store;\n",
      );
    });

    test(
      'a spec that cannot be read stops it before anything is written',
      () async {
        writeFile('build.yaml', _buildYaml());
        writeFile('input/pet.json', _petJson);
        writeFile('input/broken.json', '{');

        final (exitCode, out, err) = await run([]);

        expect(exitCode, 1);
        expect(out, isEmpty);
        expect(
          err,
          '${path('input/broken.json')}: invalid JSON: Unexpected end of input '
          '(at character 2)\n',
        );
        expect(Directory(path('lib/generated')).existsSync(), false);
      },
    );

    test('a formatting failure is printed as a warning', () async {
      writeFile(
        'build.yaml',
        _buildYaml(options: "          import_paths: [\"broken.dart'\"]\n"),
      );
      writeFile('input/pet.json', _petJson);

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 0);
      expect(err, startsWith('[WARNING] Code formatting failed.'));
      expect(
        readFile('lib/generated/pet.swagger.dart'),
        contains("import 'broken.dart'';"),
      );
    });

    test('a file system error is reported', () async {
      writeFile('build.yaml', _buildYaml());
      writeFile('input/pet.json', _petJson);
      writeFile('lib/generated', 'a file where the folder should be');

      final (exitCode, out, err) = await run([]);

      expect(exitCode, 1);
      expect(out, isEmpty);
      expect(err, contains('FileSystemException'));
    });
  });

  group('--check', () {
    setUp(() async {
      writeFile('build.yaml', _buildYaml());
      writeFile('input/pet.json', _petJson);
      await run([]);
    });

    test('exits with 0 when the files are up to date', () async {
      final (exitCode, out, err) = await run(['--check']);

      expect(exitCode, 0);
      expect(out, 'All 4 generated files are up to date.\n');
      expect(err, isEmpty);
    });

    test('lists a changed file and does not write it', () async {
      writeFile('lib/generated/pet.swagger.dart', '// edited\n');

      final (exitCode, out, _) = await run(['--check']);

      expect(exitCode, 1);
      expect(
        out,
        '${path('lib/generated/pet.swagger.dart')}: differs\n'
        '1 of 4 generated files are missing or differ.\n',
      );
      expect(readFile('lib/generated/pet.swagger.dart'), '// edited\n');
    });

    test('lists a missing file and does not write it', () async {
      File(path('lib/generated/client_index.dart')).deleteSync();

      final (exitCode, out, _) = await run(['--check']);

      expect(exitCode, 1);
      expect(
        out,
        '${path('lib/generated/client_index.dart')}: missing\n'
        '1 of 4 generated files are missing or differ.\n',
      );
      expect(File(path('lib/generated/client_index.dart')).existsSync(), false);
    });

    test('ignores other files in output_folder', () async {
      writeFile('lib/generated/pet.swagger.g.dart', '// json_serializable\n');
      writeFile('lib/generated/old.swagger.dart', '// stale\n');

      final (exitCode, _, _) = await run(['--check']);

      expect(exitCode, 0);
    });
  });

  group('validate', () {
    setUp(() {
      writeFile('build.yaml', _buildYaml());
    });

    test('exits with 0 for specs that can be generated', () async {
      writeFile('input/pet.json', _petJson);
      writeFile('input/store.yaml', _storeYaml);

      final (exitCode, out, err) = await run(['validate']);

      expect(exitCode, 0);
      expect(out, 'No problems found, specs checked: 2.\n');
      expect(err, isEmpty);
      expect(Directory(path('lib')).existsSync(), false);
    });

    test('reports broken JSON with the message of the parser', () async {
      writeFile('input/pet.json', _petJson);
      writeFile('input/broken.json', '{\n  "swagger": "2.0",\n  oops\n}');

      final (exitCode, out, _) = await run(['validate']);

      expect(exitCode, 1);
      expect(
        out,
        '${path('input/broken.json')}: invalid JSON: Unexpected character '
        '(at line 3, character 3)\n',
      );
    });

    test('reports broken YAML with the message of the parser', () async {
      writeFile('input/broken.yaml', 'openapi: 3.0.0\npaths: [\n');

      final (exitCode, out, _) = await run(['validate']);

      expect(exitCode, 1);
      expect(
        out,
        startsWith('${path('input/broken.yaml')}: invalid YAML: line 3'),
      );
    });

    test('reports a spec that is not a map', () async {
      writeFile('input/list.yaml', '- a\n- b\n');

      final (exitCode, out, _) = await run(['validate']);

      expect(exitCode, 1);
      expect(
        out,
        '${path('input/list.yaml')}: not a Swagger 2 or OpenAPI 3 document: '
        'the top level is not a map\n',
      );
    });

    test('reports a map without a swagger or openapi key', () async {
      writeFile('input/other.json', '{"name": "not a spec"}');

      final (exitCode, out, _) = await run(['validate']);

      expect(exitCode, 1);
      expect(
        out,
        '${path('input/other.json')}: not a Swagger 2 or OpenAPI 3 document: '
        'it has no "swagger" or "openapi" key\n',
      );
    });

    test('reports a spec the generator fails on', () async {
      writeFile('input/bad.json', '{"openapi": "3.0.0", "paths": []}');

      final (exitCode, out, _) = await run(['validate']);

      expect(exitCode, 1);
      expect(
        out,
        startsWith('${path('input/bad.json')}: the generator failed: '),
      );
    });

    test('reports generated code that could not be formatted', () async {
      writeFile(
        'build.yaml',
        _buildYaml(options: "          import_paths: [\"broken.dart'\"]\n"),
      );
      writeFile('input/pet.json', _petJson);

      final (exitCode, out, _) = await run(['validate']);

      expect(exitCode, 1);
      expect(
        out,
        '${path('input/pet.json')}: the generated code could not be '
        'formatted, it has a syntax error\n',
      );
    });

    test('lists every spec with a problem', () async {
      writeFile('input/a.json', '{');
      writeFile('input/b.json', '[]');
      writeFile('input/pet.json', _petJson);

      final (exitCode, out, _) = await run(['validate']);

      expect(exitCode, 1);
      expect(out.split('\n').where((line) => line.isNotEmpty), hasLength(2));
    });
  });

  group('input_urls', () {
    late HttpServer server;
    late String baseUrl;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        if (request.uri.path == '/remote.yaml') {
          request.response.write(_storeYaml);
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        request.response.close();
      });
      baseUrl = 'http://127.0.0.1:${server.port}';
    });

    tearDown(() async {
      await server.close(force: true);
    });

    void writeBuildYaml(String url) {
      writeFile(
        'build.yaml',
        _buildYaml(
          options: '          input_urls:\n            - url: "$url"\n',
        ),
      );
    }

    test('downloaded specs are generated, not saved in input_folder', () async {
      writeBuildYaml('$baseUrl/remote.yaml');
      writeFile('input/pet.json', _petJson);

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 0);
      expect(err, isEmpty);
      expect(
        File(path('lib/generated/remote.swagger.dart')).existsSync(),
        true,
      );
      expect(File(path('input/remote.yaml')).existsSync(), false);
    });

    test('client_index.dart exports a downloaded spec once', () async {
      writeBuildYaml('$baseUrl/remote.yaml');
      writeFile('input/pet.json', _petJson);

      await run([]);

      expect(
        readFile('lib/generated/client_index.dart'),
        "export 'pet.swagger.dart' show Pet;\n"
        "export 'remote.swagger.dart' show Remote;\n",
      );
    });

    test(
      'client_index.dart exports a download that is in input_folder once',
      () async {
        writeBuildYaml('$baseUrl/remote.yaml');
        writeFile('input/remote.yaml', _storeYaml);

        await run([]);

        expect(
          readFile('lib/generated/client_index.dart'),
          "export 'remote.swagger.dart' show Remote;\n",
        );
      },
    );

    test(
      'a download replaces the spec of the same name in input_folder',
      () async {
        writeBuildYaml('$baseUrl/remote.yaml');
        writeFile('input/remote.yaml', 'broken: [');

        final (exitCode, _, _) = await run(['validate']);

        expect(exitCode, 0);
      },
    );

    test('an HTTP error is reported', () async {
      writeBuildYaml('$baseUrl/missing.yaml');
      writeFile('input/pet.json', _petJson);

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 1);
      expect(err, '$baseUrl/missing.yaml: download failed: HTTP 404\n');
    });

    test('a URL that cannot be fetched is reported', () async {
      writeBuildYaml('not a url');
      writeFile('input/pet.json', _petJson);

      final (exitCode, _, err) = await run([]);

      expect(exitCode, 1);
      expect(err, startsWith('not a url: download failed: '));
    });
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:build/build.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:swagger_dart_code_generator/swagger_dart_code_generator.dart';
import 'package:test/test.dart';

/// The parts of a [BuildStep] the builder uses: the input and the writes.
/// Like build_runner, it refuses to write the same asset twice.
class _FakeBuildStep implements BuildStep {
  _FakeBuildStep(String inputPath) : inputId = AssetId('app', inputPath);

  @override
  final AssetId inputId;

  final written = <AssetId, String>{};

  List<String> get writtenPaths => [for (final id in written.keys) id.path];

  String fileAt(String path) => written[AssetId('app', path)]!;

  @override
  Future<void> writeAsString(
    AssetId id,
    FutureOr<String> contents, {
    Encoding encoding = utf8,
  }) async {
    if (written.containsKey(id)) {
      throw StateError('$id is written twice');
    }
    written[id] = await contents;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Serves [specs] (URL path -> body) on the loopback interface until the end
/// of the test. Other paths get a 404 with the body `Not Found`.
Future<HttpServer> _serve(Map<String, String> specs) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));

  server.listen((request) {
    final spec = specs[request.uri.path];
    request.response.statusCode = spec == null ? 404 : 200;
    request.response.write(spec ?? 'Not Found');
    request.response.close();
  });

  return server;
}

String _url(HttpServer server, String path) =>
    'http://127.0.0.1:${server.port}/$path';

const _spec = r'''
{
  "openapi": "3.0.1",
  "info": {"title": "Pets", "version": "1.0.0"},
  "paths": {
    "/pets": {
      "get": {
        "operationId": "listPets",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Pet"}}}}}
      }
    }
  },
  "components": {
    "schemas": {
      "Pet": {
        "type": "object",
        "properties": {
          "name": {"type": "string"},
          "status": {"type": "string", "enum": ["available", "sold"]}
        }
      }
    }
  }
}
''';

const _yamlSpec = '''
openapi: 3.0.1
info:
  title: Pets
  version: 1.0.0
paths:
  /pets:
    get:
      operationId: listPets
      responses:
        200:
          description: ok
''';

const _out = 'lib/generated';

void main() {
  late Directory tempDir;
  late String inputFolder;

  setUp(() async {
    // Inside the package: the builder reads its input through a path relative
    // to the current directory, and an AssetId can not leave the package.
    tempDir = await Directory('.dart_tool').createTemp('builder_test_');
    inputFolder = '${tempDir.path}/input/';
    await Directory(inputFolder).create();
  });

  tearDown(() => tempDir.delete(recursive: true));

  String addSpec(String name, [String contents = _spec]) {
    final path = '$inputFolder$name';
    File(path).writeAsStringSync(contents);
    return path;
  }

  SwaggerDartCodeGenerator newBuilder([
    Map<String, dynamic> options = const {},
  ]) {
    return swaggerCodeBuilder(
      BuilderOptions({
        'input_folder': inputFolder,
        'output_folder': '$_out/',
        ...options,
      }),
    );
  }

  /// Builds [inputPath] after reading buildExtensions, as build_runner does.
  Future<_FakeBuildStep> runBuild(
    SwaggerDartCodeGenerator builder,
    String inputPath,
  ) async {
    expect(builder.buildExtensions.keys, contains(inputPath));

    final step = _FakeBuildStep(inputPath);
    await builder.build(step);
    return step;
  }

  group('normal', () {
    test('removes dot segments and double slashes', () {
      expect(normal('lib/./swaggers//pet.json'), 'lib/swaggers/pet.json');
    });

    test('turns backslashes into slashes', () {
      expect(normal(r'lib\swaggers\pet.json'), 'lib/swaggers/pet.json');
    });

    test('rejects an absolute path', () {
      expect(() => normal('/lib/pet.json'), throwsArgumentError);
    });

    test('rejects a path outside the package', () {
      expect(() => normal('../pet.json'), throwsArgumentError);
    });
  });

  group('swaggerCodeBuilder', () {
    test('reads the build options', () {
      final builder = newBuilder({'separate_models': true});

      expect(builder.options.inputFolder, inputFolder);
      expect(builder.options.outputFolder, '$_out/');
      expect(builder.options.separateModels, isTrue);
    });

    test('formats with page_width', () {
      expect(newBuilder({'page_width': 120}).formatter.pageWidth, 120);
    });
  });

  group('buildExtensions', () {
    test('maps a spec to its outputs and the index and mapping files', () {
      final pet = addSpec('pet.json');

      expect(newBuilder().buildExtensions, {
        pet: [
          '$_out/pet.swagger.dart',
          '$_out/pet.enums.swagger.dart',
          '$_out/pet.models.swagger.dart',
          '$_out/pet.responses.swagger.dart',
          '$_out/pet.metadata.swagger.dart',
          '$_out/client_index.dart',
          '$_out/client_mapping.dart',
        ],
      });
    });

    test('takes .swagger, .json and .yaml files and ignores others', () {
      final paths = [
        addSpec('pet.swagger'),
        addSpec('store.json'),
        addSpec('user.yaml', _yamlSpec),
      ];
      addSpec('notes.txt');

      expect(newBuilder().buildExtensions.keys, unorderedEquals(paths));
    });

    test('registers the index and mapping files on the first input only', () {
      final paths = [addSpec('pet.json'), addSpec('store.json')];
      final builder = newBuilder();

      final extensions = builder.buildExtensions;
      final first = builder.additionalResultPath;
      final other = paths.firstWhere((path) => path != first);

      expect(paths, contains(first));
      expect(
        extensions[first],
        containsAll(['$_out/client_index.dart', '$_out/client_mapping.dart']),
      );
      expect(extensions[other], isNot(contains('$_out/client_index.dart')));
      expect(extensions[other], isNot(contains('$_out/client_mapping.dart')));
    });

    test('turns dashes in the file name into underscores', () {
      final petStore = addSpec('pet-store.json');

      expect(
        newBuilder().buildExtensions[petStore],
        contains('$_out/pet_store.swagger.dart'),
      );
    });

    test('adds the inputs to allFiledList', () {
      final paths = [addSpec('pet.json'), addSpec('store.json')];
      final builder = newBuilder();

      builder.buildExtensions;

      expect(builder.allFiledList, unorderedEquals(paths));
    });

    test('is computed once', () {
      addSpec('pet.json');
      final builder = newBuilder();

      final first = builder.buildExtensions;
      addSpec('store.json');

      expect(builder.buildExtensions, same(first));
    });

    test('throws when the input folder has no specs and no input_urls', () {
      expect(() => newBuilder().buildExtensions, throwsStateError);
    });

    group('with input_urls', () {
      test('registers the outputs of an input url on the first input', () {
        final pet = addSpec('pet.json');

        final extensions = newBuilder({
          'input_urls': [
            {'url': 'http://127.0.0.1:1/specs/store.json'},
          ],
        }).buildExtensions;

        expect(extensions.keys, [pet]);
        expect(extensions[pet], [
          '$_out/pet.swagger.dart',
          '$_out/pet.enums.swagger.dart',
          '$_out/pet.models.swagger.dart',
          '$_out/pet.responses.swagger.dart',
          '$_out/pet.metadata.swagger.dart',
          '$_out/store.swagger.dart',
          '$_out/store.enums.swagger.dart',
          '$_out/store.models.swagger.dart',
          '$_out/store.responses.swagger.dart',
          '$_out/store.metadata.swagger.dart',
          '$_out/client_index.dart',
          '$_out/client_mapping.dart',
        ]);
      });

      test('names the outputs of an input url after its file_name', () {
        final pet = addSpec('pet.json');

        final extensions = newBuilder({
          'input_urls': [
            {'url': 'http://127.0.0.1:1/download', 'file_name': 'store.json'},
          ],
        }).buildExtensions;

        expect(extensions[pet], contains('$_out/store.swagger.dart'));
        expect(extensions[pet], isNot(contains('$_out/download.swagger.dart')));
      });

      test('leaves input urls already in the input folder to their files', () {
        final pet = addSpec('pet.json');
        final store = addSpec('store.json');

        final extensions = newBuilder({
          'input_urls': [
            {'url': 'http://127.0.0.1:1/specs/pet.json'},
            {'url': 'http://127.0.0.1:1/specs/store.json'},
          ],
        }).buildExtensions;

        expect(extensions[pet], isNot(contains('$_out/store.swagger.dart')));
        expect(extensions[store], isNot(contains('$_out/pet.swagger.dart')));
      });

      test('adds the file_name or the url to allFiledList', () {
        addSpec('pet.json');
        final builder = newBuilder({
          'input_urls': [
            {'url': 'http://127.0.0.1:1/specs/store.json'},
            {'url': 'http://127.0.0.1:1/download', 'file_name': 'user.json'},
          ],
        });

        builder.buildExtensions;

        expect(
          builder.allFiledList,
          containsAll(['http://127.0.0.1:1/specs/store.json', 'user.json']),
        );
      });

      test('leaves an input url already in the input folder to its file', () {
        final paths = [addSpec('pet.json'), addSpec('store.json')];
        final builder = newBuilder({
          'input_urls': [
            {'url': 'http://127.0.0.1:1/specs/store.json'},
          ],
        });

        builder.buildExtensions;

        expect(builder.allFiledList, unorderedEquals(paths));
      });

      test('creates an empty first input from the first url', () {
        final builder = newBuilder({
          'input_urls': [
            {'url': 'http://127.0.0.1:1/specs/pet.json'},
            {'url': 'http://127.0.0.1:1/specs/store.json'},
          ],
        });

        final extensions = builder.buildExtensions;

        final pet = '${inputFolder}pet.json';
        expect(builder.additionalResultPath, pet);
        expect(extensions.keys, [pet]);
        expect(File(pet).readAsStringSync(), isEmpty);
      });

      test('names the created first input after file_name', () {
        final builder = newBuilder({
          'input_urls': [
            {'url': 'http://127.0.0.1:1/download', 'file_name': 'pet.json'},
          ],
        });

        builder.buildExtensions;

        expect(builder.additionalResultPath, '${inputFolder}pet.json');
      });

      test('creates the first input inside an input_folder without a '
          'trailing slash', () {
        final builder = newBuilder({
          'input_folder': '${tempDir.path}/input',
          'input_urls': [
            {'url': 'http://127.0.0.1:1/specs/pet.json'},
          ],
        });

        builder.buildExtensions;

        expect(builder.additionalResultPath, '${inputFolder}pet.json');
        expect(File('${tempDir.path}/inputpet.json').existsSync(), isFalse);
      });
    });
  });

  group('build', () {
    test('an input other than the first writes only its own files', () async {
      final paths = [addSpec('pet.json'), addSpec('store.json')];
      final builder = newBuilder();
      builder.buildExtensions;
      final other = paths.firstWhere(
        (path) => path != builder.additionalResultPath,
      );
      final name = p.basenameWithoutExtension(other);

      final step = await runBuild(builder, other);

      expect(
        step.writtenPaths,
        unorderedEquals([
          '$_out/$name.swagger.dart',
          '$_out/$name.enums.swagger.dart',
          '$_out/$name.metadata.swagger.dart',
        ]),
      );
    });

    test('writes the service of the spec into the main file', () async {
      final pet = addSpec('pet.json');

      final step = await runBuild(newBuilder(), pet);

      expect(
        step.fileAt('$_out/pet.swagger.dart'),
        contains('abstract class Pet extends ChopperService'),
      );
    });

    test('writes the enums of the spec into the enums file', () async {
      final pet = addSpec('pet.json');

      final step = await runBuild(newBuilder(), pet);

      expect(
        step.fileAt('$_out/pet.enums.swagger.dart'),
        contains('enum PetStatus'),
      );
    });

    test('writes into the package of the input', () async {
      final pet = addSpec('pet.json');

      final step = await runBuild(newBuilder(), pet);

      expect(step.written.keys.map((id) => id.package).toSet(), {'app'});
    });

    test('reads a .yaml file as YAML', () async {
      final user = addSpec('user.yaml', _yamlSpec);

      final step = await runBuild(newBuilder(), user);

      expect(
        step.fileAt('$_out/user.swagger.dart'),
        contains('abstract class User extends ChopperService'),
      );
    });

    test('reads a .swagger file as JSON', () async {
      final order = addSpec('order.swagger');

      final step = await runBuild(newBuilder(), order);

      expect(
        step.fileAt('$_out/order.swagger.dart'),
        contains('abstract class Order extends ChopperService'),
      );
    });

    test('the first input also writes the index and mapping files', () async {
      final pet = addSpec('pet.json');

      final step = await runBuild(newBuilder(), pet);

      expect(
        step.writtenPaths,
        unorderedEquals([
          '$_out/client_index.dart',
          '$_out/client_mapping.dart',
          '$_out/pet.swagger.dart',
          '$_out/pet.enums.swagger.dart',
          '$_out/pet.metadata.swagger.dart',
        ]),
      );
    });

    test('the index exports the services of all inputs', () async {
      addSpec('pet.json');
      addSpec('store.json');
      final builder = newBuilder();
      builder.buildExtensions;

      final step = await runBuild(builder, builder.additionalResultPath);

      final index = step.fileAt('$_out/client_index.dart');
      expect(index, contains("export 'pet.swagger.dart' show Pet;"));
      expect(index, contains("export 'store.swagger.dart' show Store;"));
    });

    test('writes only outputs declared in buildExtensions', () async {
      final pet = addSpec('pet.json');
      final builder = newBuilder({'separate_models': true});

      final step = await runBuild(builder, pet);

      expect(builder.buildExtensions[pet], containsAll(step.writtenPaths));
    });

    test('separate_models writes a models file', () async {
      final pet = addSpec('pet.json');

      final step = await runBuild(newBuilder({'separate_models': true}), pet);

      expect(
        step.fileAt('$_out/pet.models.swagger.dart'),
        contains('class Pet {'),
      );
    });

    test('build_only_models writes no index and mapping files', () async {
      final pet = addSpec('pet.json');

      final step = await runBuild(newBuilder({'build_only_models': true}), pet);

      expect(
        step.writtenPaths,
        unorderedEquals([
          '$_out/pet.swagger.dart',
          '$_out/pet.enums.swagger.dart',
          '$_out/pet.metadata.swagger.dart',
        ]),
      );
    });

    test('throws a FormatException for a spec that is not JSON', () async {
      final pet = addSpec('pet.json', '{"openapi": ');

      await expectLater(runBuild(newBuilder(), pet), throwsFormatException);
    });

    test(
      'a second builder keeps the first input of the first builder',
      () async {
        final pet = addSpec('pet.json');
        final first = newBuilder();
        first.buildExtensions;

        final otherFolder = '${tempDir.path}/other/';
        await Directory(otherFolder).create();
        File('${otherFolder}store.json').writeAsStringSync(_spec);
        newBuilder({'input_folder': otherFolder}).buildExtensions;

        final step = await runBuild(first, pet);

        expect(step.writtenPaths, contains('$_out/client_index.dart'));
      },
    );

    test('the index leaves out the inputs of a second builder', () async {
      final pet = addSpec('pet.json');
      final first = newBuilder();
      first.buildExtensions;

      final otherFolder = '${tempDir.path}/other/';
      await Directory(otherFolder).create();
      File('${otherFolder}store.json').writeAsStringSync(_spec);
      newBuilder({'input_folder': otherFolder}).buildExtensions;

      final step = await runBuild(first, pet);

      expect(
        step.fileAt('$_out/client_index.dart'),
        isNot(contains('store.swagger.dart')),
      );
    });
  });

  group('build with input_urls', () {
    test('the first input downloads the input urls', () async {
      final pet = addSpec('pet.json');
      final server = await _serve({'/specs/store.yaml': _yamlSpec});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/store.yaml')},
        ],
      });

      await runBuild(builder, pet);

      expect(File('${inputFolder}store.yaml').readAsStringSync(), _yamlSpec);
    });

    test('a download is saved under its file_name', () async {
      final pet = addSpec('pet.json');
      final server = await _serve({'/download': _spec});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'download'), 'file_name': 'store.json'},
        ],
      });

      await runBuild(builder, pet);

      expect(File('${inputFolder}store.json').readAsStringSync(), _spec);
    });

    test('the first input writes the files of the input urls', () async {
      final pet = addSpec('pet.json');
      final server = await _serve({'/specs/store.json': _spec});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/store.json')},
        ],
      });

      final step = await runBuild(builder, pet);

      expect(step.writtenPaths, contains('$_out/store.swagger.dart'));
    });

    test(
      'the files of the input urls are declared on the first input',
      () async {
        final pet = addSpec('pet.json');
        final server = await _serve({'/specs/store.json': _spec});
        final builder = newBuilder({
          'input_urls': [
            {'url': _url(server, 'specs/store.json')},
          ],
        });

        final step = await runBuild(builder, pet);

        expect(builder.buildExtensions[pet], containsAll(step.writtenPaths));
      },
    );

    test('reads a downloaded .yaml spec as YAML', () async {
      final pet = addSpec('pet.json');
      final server = await _serve({'/specs/store.yaml': _yamlSpec});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/store.yaml')},
        ],
      });

      final step = await runBuild(builder, pet);

      expect(
        step.fileAt('$_out/store.swagger.dart'),
        contains('abstract class Store extends ChopperService'),
      );
    });

    test('an input url already in the input folder is left to its own '
        'input', () async {
      final paths = [addSpec('pet.json'), addSpec('store.json')];
      final server = await _serve({
        '/specs/pet.json': _spec,
        '/specs/store.json': _spec,
      });
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/pet.json')},
          {'url': _url(server, 'specs/store.json')},
        ],
      });
      builder.buildExtensions;
      final other = paths.firstWhere(
        (path) => path != builder.additionalResultPath,
      );
      final name = p.basenameWithoutExtension(other);

      final step = await runBuild(builder, builder.additionalResultPath);

      expect(step.writtenPaths, isNot(contains('$_out/$name.swagger.dart')));
    });

    test('the index exports the services of the input urls', () async {
      final pet = addSpec('pet.json');
      final server = await _serve({'/specs/store.json': _spec});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/store.json')},
        ],
      });

      final step = await runBuild(builder, pet);

      expect(
        step.fileAt('$_out/client_index.dart'),
        contains("export 'store.swagger.dart' show Store;"),
      );
    });

    test('the next build writes the same index, with each spec once', () async {
      final pet = addSpec('pet.json');
      final server = await _serve({'/specs/store.json': _spec});
      final options = {
        'input_urls': [
          {'url': _url(server, 'specs/store.json')},
        ],
      };
      final first = await runBuild(newBuilder(options), pet);

      // The download is in the input folder now, as on the next build.
      final next = newBuilder(options);
      next.buildExtensions;
      final second = await runBuild(next, next.additionalResultPath);

      const index =
          "export 'pet.swagger.dart' show Pet;\n"
          "export 'store.swagger.dart' show Store;\n";
      expect(first.fileAt('$_out/client_index.dart'), index);
      expect(second.fileAt('$_out/client_index.dart'), index);
    });

    test('other inputs download nothing', () async {
      final paths = [addSpec('pet.json'), addSpec('user.json')];
      final server = await _serve({'/specs/store.json': _spec});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/store.json')},
        ],
      });
      builder.buildExtensions;
      final other = paths.firstWhere(
        (path) => path != builder.additionalResultPath,
      );

      await runBuild(builder, other);

      expect(File('${inputFolder}store.json').existsSync(), isFalse);
    });

    test('builds the first url when the input folder is empty', () async {
      final server = await _serve({'/specs/pet.json': _spec});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/pet.json')},
        ],
      });

      final step = await runBuild(builder, '${inputFolder}pet.json');

      expect(
        step.fileAt('$_out/pet.swagger.dart'),
        contains('abstract class Pet extends ChopperService'),
      );
    });

    test('with an empty input folder the first url also writes the files of '
        'the other urls', () async {
      final server = await _serve({
        '/specs/pet.json': _spec,
        '/specs/store.json': _spec,
      });
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/pet.json')},
          {'url': _url(server, 'specs/store.json')},
        ],
      });

      final step = await runBuild(builder, '${inputFolder}pet.json');

      expect(
        step.writtenPaths,
        containsAll(['$_out/pet.swagger.dart', '$_out/store.swagger.dart']),
      );
    });

    test('builds the first url when its file_name has a dash', () async {
      final server = await _serve({'/download': _spec});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'download'), 'file_name': 'pet-store.json'},
        ],
      });

      final step = await runBuild(builder, '${inputFolder}pet_store.json');

      expect(step.writtenPaths, contains('$_out/pet_store.swagger.dart'));
    });

    test(
      'a failed download fails the build with the url and the status',
      () async {
        final pet = addSpec('pet.json');
        final server = await _serve({});
        final url = _url(server, 'specs/store.json');
        final builder = newBuilder({
          'input_urls': [
            {'url': url},
          ],
        });

        await expectLater(
          runBuild(builder, pet),
          throwsA(
            isA<Exception>().having(
              (e) => '$e',
              'message',
              'Exception: Could not download $url: HTTP status 404',
            ),
          ),
        );
      },
    );

    test('a failed download does not become the spec', () async {
      final pet = addSpec('pet.json');
      final server = await _serve({});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/store.json')},
        ],
      });

      try {
        await runBuild(builder, pet);
      } catch (_) {
        // Failing the build is fine, saving the error page as a spec is not.
      }

      expect(File('${inputFolder}store.json').existsSync(), isFalse);
    });

    test('a failed first url leaves its created input empty', () async {
      final server = await _serve({});
      final builder = newBuilder({
        'input_urls': [
          {'url': _url(server, 'specs/pet.json')},
        ],
      });

      try {
        await runBuild(builder, '${inputFolder}pet.json');
      } catch (_) {
        // The build fails, see above.
      }

      expect(File('${inputFolder}pet.json').readAsStringSync(), isEmpty);
    });

    test('throws a ClientException for an unreachable url', () async {
      final pet = addSpec('pet.json');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = server.port;
      await server.close();
      final builder = newBuilder({
        'input_urls': [
          {'url': 'http://127.0.0.1:$closedPort/specs/store.json'},
        ],
      });

      await expectLater(
        runBuild(builder, pet),
        throwsA(isA<http.ClientException>()),
      );
    });

    test(
      'an input_folder without a trailing slash builds the first url',
      () async {
        final server = await _serve({'/specs/pet.json': _spec});
        final builder = newBuilder({
          'input_folder': '${tempDir.path}/input',
          'input_urls': [
            {'url': _url(server, 'specs/pet.json')},
          ],
        });

        final step = await runBuild(builder, '${inputFolder}pet.json');

        expect(step.writtenPaths, contains('$_out/pet.swagger.dart'));
      },
    );
  });
}

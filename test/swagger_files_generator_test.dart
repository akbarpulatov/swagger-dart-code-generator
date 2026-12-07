import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_style/dart_style.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_unions_generator.dart';
import 'package:swagger_dart_code_generator/src/extensions/file_name_extensions.dart';
import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_files_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'generator_tests/unions_generator_test.dart' as unions;

/// The assembly `SwaggerDartCodeGenerator` did before it was moved to
/// [SwaggerFilesGenerator] (`build`, `_generateAndWriteFile`,
/// `_generateAdditionalFiles` and helpers on 7ce43b8), restated as the
/// oracle of the tests. `buildStep.writeAsString` adds to [specFiles] /
/// [additionalFiles] (keys relative to the output folder) and `print` adds
/// to [printed].
class _PreRefactoringBuilder {
  _PreRefactoringBuilder(this.options);

  final GeneratorOptions options;

  final additionalFiles = <String, String>{};
  final specFiles = <String, String>{};
  final printed = <String>[];

  DartFormatter? _formatter;

  DartFormatter get formatter {
    _formatter ??= DartFormatter(
      pageWidth: options.pageWidth,
      languageVersion: DartFormatter.latestLanguageVersion,
    );

    return _formatter!;
  }

  /// `build` for the input that also produces the additional files, with
  /// [allFiles] as `allFiledList`.
  void build(String inputPath, String contents, List<String> allFiles) {
    _generateAdditionalFiles(true, allFiles);

    Map<String, dynamic> contentMap;

    if (inputPath.endsWith('.yaml')) {
      final t = loadYaml(contents) as YamlMap;
      contentMap = t.toMap();
    } else {
      contentMap = jsonDecode(contents) as Map<String, dynamic>;
    }

    final SwaggerRoot parsed = SwaggerRoot.fromJson(contentMap);

    final fileNameWithExtension = getFileNameBase(inputPath);
    final fileNameWithoutExtension = removeFileExtension(fileNameWithExtension);

    _generateAndWriteFile(
      contents: parsed,
      fileNameWithExtension: fileNameWithExtension,
      fileNameWithoutExtension: fileNameWithoutExtension,
    );
  }

  void _generateAndWriteFile({
    required SwaggerRoot contents,
    required String fileNameWithoutExtension,
    required String fileNameWithExtension,
  }) {
    final codeGenerator = SwaggerCodeGenerator();

    final fileWithoutExtension = removeFileExtension(fileNameWithExtension);

    final allEnums = codeGenerator.generateAllEnums(
      root: contents,
      fileName: fileWithoutExtension,
      options: options,
    );

    final models = codeGenerator.generateModels(
      contents,
      fileWithoutExtension,
      options,
      allEnums,
    );

    final enums = codeGenerator.generateEnums(
      contents,
      fileWithoutExtension,
      allEnums,
      options,
    );

    final imports = codeGenerator.generateImportsContent(
      fileNameWithoutExtension,
      models.contains('@JsonSerializable'),
      options.buildOnlyModels,
      enums.isNotEmpty,
      options.separateModels,
      options,
    );

    final requests = codeGenerator.generateRequests(
      contents,
      getClassNameFromFileName(fileNameWithExtension),
      removeFileExtension(fileNameWithExtension),
      options,
      allEnums,
    );

    final metadata = codeGenerator.generateMetaData(options);

    final customDecoder = codeGenerator.generateCustomJsonConverter(
      removeFileExtension(fileNameWithExtension),
      options,
      hasValueUnions: models.contains(kValueUnionFromJsonSignature),
    );

    final dateToJson = codeGenerator.generateDateToJson(options);

    if (!options.separateModels || !options.buildOnlyModels) {
      specFiles['$fileNameWithoutExtension.swagger.dart'] =
          _generateFileContent(
            imports,
            requests,
            options.separateModels ? '' : models,
            customDecoder,
            options.separateModels ? '' : dateToJson,
          );
    }

    if (enums.isNotEmpty) {
      specFiles['$fileNameWithoutExtension.enums.swagger.dart'] =
          _tryFormatCode(enums);
    }

    if (options.separateModels) {
      specFiles['$fileNameWithoutExtension.models.swagger.dart'] =
          _tryFormatCode(
            _generateSeparateModelsFileContent(
              models,
              fileNameWithoutExtension,
              dateToJson,
              enums.isNotEmpty,
            ),
          );
    }

    specFiles['$fileNameWithoutExtension.metadata.swagger.dart'] =
        _tryFormatCode(_generateMetaDataFileContent(metadata));
  }

  String _generateFileContent(
    String imports,
    String requests,
    String models,
    String customDecoder,
    String dateToJson,
  ) {
    final result =
        """
$imports

${options.buildOnlyModels ? '' : requests}

$models

${options.buildOnlyModels ? '' : customDecoder}

$dateToJson
""";

    return _tryFormatCode(result);
  }

  String _tryFormatCode(String code) {
    try {
      final formattedResult = formatter.format(code);
      return formattedResult;
    } catch (e) {
      printed.add('''[WARNING] Code formatting failed.
          Please raise an issue on https://github.com/epam-cross-platform-lab/swagger-dart-code-generator/issues/
          Reason: $e''');
      return code;
    }
  }

  void _generateAdditionalFiles(bool hasModels, List<String> allFiles) {
    final codeGenerator = SwaggerCodeGenerator();

    final imports = codeGenerator.generateIndexes(allFiles, options);

    if (!options.buildOnlyModels) {
      additionalFiles['client_index.dart'] = formatter.format(imports);
    }

    if (options.withConverter && !options.buildOnlyModels) {
      final mapping = codeGenerator.generateConverterMappings(
        hasModels,
        options,
      );

      additionalFiles['client_mapping.dart'] = formatter.format(mapping);
    }
  }

  String _generateSeparateModelsFileContent(
    String models,
    String fileNameWithoutExtension,
    String dateToJson,
    bool hasEnums,
  ) {
    final enumsImport = hasEnums
        ? "import '$fileNameWithoutExtension.enums.swagger.dart' as enums;"
        : '';

    final overridenModels = options.overridenModels.isEmpty
        ? ''
        : options.overridenModels
              .map((e) => 'import \'${e.importUrl}\';')
              .join('\n');

    return '''
// coverage:ignore-file
// ignore_for_file: type=lint

import 'package:json_annotation/json_annotation.dart';
import 'package:collection/collection.dart';
import 'dart:convert';
${options.importPaths.map((e) => "import '$e';").join('\n')}
$enumsImport
$overridenModels

    part '$fileNameWithoutExtension.models.swagger.g.dart';

    $models

    $dateToJson
    ''';
  }

  String _generateMetaDataFileContent(String metadata) {
    return '''
// ignore_for_file: type=lint

$metadata
    ''';
  }
}

/// What the pre-refactoring builder writes for a build over the single
/// input [fileName], in the order [generateSwaggerFiles] promises: the spec
/// files followed by the additional files.
({Map<String, String> files, List<String> printed}) _oracle(
  String specContents,
  String fileName,
  GeneratorOptions options,
) {
  final builder = _PreRefactoringBuilder(options)
    ..build(fileName, specContents, [fileName]);

  return (
    files: {...builder.specFiles, ...builder.additionalFiles},
    printed: builder.printed,
  );
}

/// Runs [generateSwaggerFiles] and fails if it calls `print`.
Map<String, String> _generate(
  String specContents,
  String fileName,
  GeneratorOptions options, {
  SwaggerWarningCallback? onWarning,
}) {
  final printed = <String>[];

  final result = runZoned(
    () => generateSwaggerFiles(
      specContents: specContents,
      fileName: fileName,
      options: options,
      onWarning: onWarning,
    ),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) => printed.add(line),
    ),
  );

  expect(printed, isEmpty, reason: 'the core must not print');

  return result;
}

/// Expects [actual] to have [expectedNames] in this order and the content of
/// every file to be what the pre-refactoring builder wrote.
void _expectSameAsBuilder(
  Map<String, String> actual,
  Map<String, String> expected,
  List<String> expectedNames,
) {
  expect(actual.keys.toList(), expectedNames);
  expect(expected.keys.toList(), expectedNames);

  for (final name in expectedNames) {
    expect(actual[name], expected[name], reason: name);
  }
}

GeneratorOptions _options({
  HttpClientType httpClient = HttpClientType.chopper,
  bool separateModels = false,
  bool buildOnlyModels = false,
  bool withConverter = true,
  List<String> importPaths = const [],
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    httpClient: httpClient,
    separateModels: separateModels,
    buildOnlyModels: buildOnlyModels,
    withConverter: withConverter,
    importPaths: importPaths,
  );
}

/// `swagger_dart_code_generator.options` of `example/build.yaml`.
Map<String, dynamic> _exampleBuildYamlOptions() {
  final buildYaml =
      (loadYaml(File('example/build.yaml').readAsStringSync()) as YamlMap)
          .toMap();
  final targets = buildYaml['targets'] as Map<String, dynamic>;
  final builders =
      (targets[r'$default'] as Map<String, dynamic>)['builders'] as Map;

  return (builders['swagger_dart_code_generator']
          as Map<String, dynamic>)['options']
      as Map<String, dynamic>;
}

/// Swagger 2 pet store of the example, JSON.
final _petStoreJson = File(
  'example/input_folder/pet_service_json.json',
).readAsStringSync();

/// Swagger 2 pet store of the example, YAML.
final _petStoreYaml = File(
  'example/input_folder/pet_service_yaml.yaml',
).readAsStringSync();

/// OpenAPI 3 union whose JSON is a string or an integer (value union).
const _valueUnionSpec = r'''
{
  "openapi": "3.0.1",
  "info": {"title": "Ids", "version": "1.0.0"},
  "paths": {
    "/ids": {
      "get": {
        "operationId": "listIds",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Identifier"}}}}}}
      }
    }
  },
  "components": {
    "schemas": {
      "Identifier": {"oneOf": [{"type": "string"}, {"type": "integer"}]}
    }
  }
}
''';

/// OpenAPI 3 union of models only (sealed class, JSON always an object).
const _objectUnionSpec = r'''
{
  "openapi": "3.0.1",
  "info": {"title": "Animals", "version": "1.0.0"},
  "paths": {
    "/animals": {
      "get": {
        "operationId": "listAnimals",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Animal"}}}}}}
      }
    }
  },
  "components": {
    "schemas": {
      "Cat": {"type": "object", "properties": {"kind": {"type": "string"}}},
      "Dog": {"type": "object", "properties": {"kind": {"type": "string"}}},
      "Animal": {
        "oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}],
        "discriminator": {"propertyName": "kind"}
      }
    }
  }
}
''';

/// The same OpenAPI 3 spec as [_shopJson].
const _shopYaml = r'''
openapi: 3.0.1
info:
  title: Shop
  version: 1.0.0
paths:
  /orders/{id}:
    get:
      operationId: getOrder
      parameters:
        - name: id
          in: path
          required: true
          schema:
            type: integer
        - name: status
          in: query
          schema:
            $ref: '#/components/schemas/OrderStatus'
      responses:
        200:
          description: ok
          content:
            application/json:
              schema:
                $ref: '#/components/schemas/Order'
components:
  schemas:
    OrderStatus:
      type: string
      enum: [placed, approved, delivered]
    Order:
      type: object
      required: [id]
      properties:
        id:
          type: integer
        status:
          $ref: '#/components/schemas/OrderStatus'
        price:
          type: number
          format: double
        tags:
          type: array
          items:
            type: string
''';

/// The same OpenAPI 3 spec as [_shopYaml].
const _shopJson = r'''
{
  "openapi": "3.0.1",
  "info": {"title": "Shop", "version": "1.0.0"},
  "paths": {
    "/orders/{id}": {
      "get": {
        "operationId": "getOrder",
        "parameters": [
          {"name": "id", "in": "path", "required": true, "schema": {"type": "integer"}},
          {"name": "status", "in": "query", "schema": {"$ref": "#/components/schemas/OrderStatus"}}
        ],
        "responses": {
          "200": {
            "description": "ok",
            "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Order"}}}
          }
        }
      }
    }
  },
  "components": {
    "schemas": {
      "OrderStatus": {"type": "string", "enum": ["placed", "approved", "delivered"]},
      "Order": {
        "type": "object",
        "required": ["id"],
        "properties": {
          "id": {"type": "integer"},
          "status": {"$ref": "#/components/schemas/OrderStatus"},
          "price": {"type": "number", "format": "double"},
          "tags": {"type": "array", "items": {"type": "string"}}
        }
      }
    }
  }
}
''';

void main() {
  group('generateSwaggerFiles matches the pre-refactoring builder', () {
    final specs = <String, ({String contents, String fileName, String base})>{
      'Swagger 2 pet store': (
        contents: _petStoreJson,
        fileName: 'input_folder/pet_service_json.json',
        base: 'pet_service_json',
      ),
      'OpenAPI 3 unions service': (
        contents: unions.unionsSpec,
        fileName: 'unions_service.json',
        base: 'unions_service',
      ),
    };

    final optionSets = <String, GeneratorOptions Function(HttpClientType)>{
      'default options': (httpClient) => _options(httpClient: httpClient),
      'example/build.yaml options': (httpClient) => GeneratorOptions.fromJson({
        ..._exampleBuildYamlOptions(),
        'http_client': httpClient.name,
      }),
    };

    for (final spec in specs.entries) {
      for (final httpClient in HttpClientType.values) {
        for (final optionSet in optionSets.entries) {
          test('${spec.key}, ${httpClient.name}, ${optionSet.key}', () {
            final options = optionSet.value(httpClient);
            final base = spec.value.base;

            final actual = _generate(
              spec.value.contents,
              spec.value.fileName,
              options,
            );
            final expected = _oracle(
              spec.value.contents,
              spec.value.fileName,
              options,
            );

            // Both specs have enums.
            _expectSameAsBuilder(actual, expected.files, [
              '$base.swagger.dart',
              '$base.enums.swagger.dart',
              '$base.metadata.swagger.dart',
              'client_index.dart',
              'client_mapping.dart',
            ]);
            expect(expected.printed, isEmpty);

            final main = actual['$base.swagger.dart']!;
            if (httpClient == HttpClientType.dio) {
              expect(main, contains("import 'package:dio/dio.dart' as dio;"));
              expect(main, isNot(contains('ChopperService')));
            } else {
              expect(main, contains('extends ChopperService'));
            }
          });
        }
      }
    }
  });

  group('options', () {
    const fileName = 'pet_service_json.json';

    void expectOption(GeneratorOptions options, List<String> expectedNames) {
      final actual = _generate(_petStoreJson, fileName, options);
      final expected = _oracle(_petStoreJson, fileName, options);

      _expectSameAsBuilder(actual, expected.files, expectedNames);
    }

    test('separate_models writes the models to their own file', () {
      final options = _options(separateModels: true);

      expectOption(options, [
        'pet_service_json.swagger.dart',
        'pet_service_json.enums.swagger.dart',
        'pet_service_json.models.swagger.dart',
        'pet_service_json.metadata.swagger.dart',
        'client_index.dart',
        'client_mapping.dart',
      ]);

      final files = _generate(_petStoreJson, fileName, options);
      final main = files['pet_service_json.swagger.dart']!;
      final models = files['pet_service_json.models.swagger.dart']!;

      expect(main, isNot(contains('class Pet {')));
      expect(main, isNot(contains('@JsonSerializable')));
      expect(main, isNot(contains('_dateToJson')));
      expect(main, contains("export 'pet_service_json.models.swagger.dart';"));
      expect(main, contains('abstract class PetServiceJson extends'));

      expect(models, contains('class Pet {'));
      expect(models, contains('@JsonSerializable'));
      expect(
        models,
        contains("part 'pet_service_json.models.swagger.g.dart';"),
      );
    });

    test('separate_models with build_only_models writes no main file', () {
      expectOption(_options(separateModels: true, buildOnlyModels: true), [
        'pet_service_json.enums.swagger.dart',
        'pet_service_json.models.swagger.dart',
        'pet_service_json.metadata.swagger.dart',
      ]);
    });

    test('separate_models without models writes no part directive', () {
      const spec = '''
{
  "openapi": "3.0.1",
  "paths": {
    "/ping": {
      "get": {
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "string"}}}}}
      }
    }
  }
}
''';

      final files = _generate(
        spec,
        'ping.json',
        _options(separateModels: true),
      );

      expect(files['ping.models.swagger.dart'], isNot(contains('part ')));
    });

    test('build_only_models writes the main file without requests', () {
      final options = _options(buildOnlyModels: true);

      expectOption(options, [
        'pet_service_json.swagger.dart',
        'pet_service_json.enums.swagger.dart',
        'pet_service_json.metadata.swagger.dart',
      ]);

      final main = _generate(
        _petStoreJson,
        fileName,
        options,
      )['pet_service_json.swagger.dart']!;

      expect(main, contains('class Pet {'));
      expect(main, isNot(contains('ChopperService')));
      expect(main, isNot(contains('@ChopperApi')));
      expect(main, isNot(contains(r'$CustomJsonDecoder')));
    });

    test('with_converter: false writes no client_mapping.dart', () {
      final options = _options(withConverter: false);

      expectOption(options, [
        'pet_service_json.swagger.dart',
        'pet_service_json.enums.swagger.dart',
        'pet_service_json.metadata.swagger.dart',
        'client_index.dart',
      ]);

      final main = _generate(
        _petStoreJson,
        fileName,
        options,
      )['pet_service_json.swagger.dart']!;

      expect(main, isNot(contains(r'$JsonSerializableConverter')));
      expect(main, isNot(contains(r'$CustomJsonDecoder')));
    });

    test('a spec without enums writes no enums file', () {
      final options = _options();

      final actual = _generate(_valueUnionSpec, 'ids.json', options);
      final expected = _oracle(_valueUnionSpec, 'ids.json', options);

      _expectSameAsBuilder(actual, expected.files, [
        'ids.swagger.dart',
        'ids.metadata.swagger.dart',
        'client_index.dart',
        'client_mapping.dart',
      ]);
    });
  });

  group('value unions', () {
    // Text of the converter that only the hasValueUnions path generates.
    const decoderValueFactory = 'final valueFactory = factories[T];';
    const chopperValueFactory =
        r'final valueFactory = $jsonDecoder.factories[Item];';

    for (final httpClient in HttpClientType.values) {
      test(
        'string-or-integer oneOf adds value decoding (${httpClient.name})',
        () {
          final options = _options(httpClient: httpClient);

          final actual = _generate(_valueUnionSpec, 'ids.json', options);
          final expected = _oracle(_valueUnionSpec, 'ids.json', options);
          _expectSameAsBuilder(actual, expected.files, actual.keys.toList());

          final main = actual['ids.swagger.dart']!;

          expect(main, contains('Identifier$kValueUnionFromJsonSignature'));
          expect(main, contains(decoderValueFactory));
          expect(main, contains('List<T> _decodeList<T>(Iterable values) {'));
          expect(
            main,
            httpClient == HttpClientType.chopper
                ? contains(chopperValueFactory)
                : isNot(contains(chopperValueFactory)),
          );
        },
      );

      test(
        'model-only oneOf keeps the plain converter (${httpClient.name})',
        () {
          final options = _options(httpClient: httpClient);

          final actual = _generate(_objectUnionSpec, 'animals.json', options);
          final expected = _oracle(_objectUnionSpec, 'animals.json', options);
          _expectSameAsBuilder(actual, expected.files, actual.keys.toList());

          final main = actual['animals.swagger.dart']!;

          expect(main, contains('sealed class Animal {'));
          expect(main, isNot(contains(kValueUnionFromJsonSignature)));
          expect(main, isNot(contains(decoderValueFactory)));
          expect(main, isNot(contains(chopperValueFactory)));
          expect(main, contains('List<T> _decodeList<T>(Iterable values) =>'));
          expect(main, contains(r'$CustomJsonDecoder'));
        },
      );
    }
  });

  group('YAML and JSON', () {
    for (final httpClient in HttpClientType.values) {
      test('give the same files for the same spec (${httpClient.name})', () {
        final options = _options(httpClient: httpClient);

        final fromYaml = _generate(_shopYaml, 'specs/shop.yaml', options);
        final fromJson = _generate(_shopJson, 'specs/shop.json', options);

        expect(fromYaml.keys.toList(), [
          'shop.swagger.dart',
          'shop.enums.swagger.dart',
          'shop.metadata.swagger.dart',
          'client_index.dart',
          'client_mapping.dart',
        ]);
        expect(fromYaml, fromJson);
        // The index replaces both .yaml and .json with .swagger.
        expect(
          fromYaml['client_index.dart'],
          "export 'shop.swagger.dart' show Shop;\n",
        );

        _expectSameAsBuilder(
          fromYaml,
          _oracle(_shopYaml, 'specs/shop.yaml', options).files,
          fromYaml.keys.toList(),
        );
      });
    }

    test('the YAML pet store gives the same files as its JSON encoding', () {
      final options = _options();
      final asJson = jsonEncode(
        SwaggerFilesGenerator.decodeSpec(_petStoreYaml, isYaml: true),
      );

      final fromYaml = _generate(
        _petStoreYaml,
        'pet_service_yaml.yaml',
        options,
      );
      final fromJson = _generate(asJson, 'pet_service_yaml.json', options);

      expect(fromYaml.keys.toList(), [
        'pet_service_yaml.swagger.dart',
        'pet_service_yaml.enums.swagger.dart',
        'pet_service_yaml.metadata.swagger.dart',
        'client_index.dart',
        'client_mapping.dart',
      ]);
      expect(fromYaml, fromJson);
    });

    test('the file extension, not the content, selects the decoder', () {
      // JSON is valid YAML, so JSON text decodes as YAML too ...
      expect(
        SwaggerFilesGenerator.decodeSpec(_shopJson, isYaml: true),
        SwaggerFilesGenerator.decodeSpec(_shopJson, isYaml: false),
      );
      // ... but YAML text in a .json file is decoded as JSON.
      expect(
        () => generateSwaggerFiles(
          specContents: _shopYaml,
          fileName: 'shop.json',
          options: _options(),
        ),
        throwsFormatException,
      );
    });
  });

  group('determinism', () {
    test('the same input twice gives the same files', () {
      final options = _options();

      final first = _generate(_petStoreJson, 'pet.json', options);
      final second = _generate(_petStoreJson, 'pet.json', options);

      expect(second, first);
    });

    test('Chopper, then Dio, then Chopper gives the first output again', () {
      final chopper = _options();
      final dio = _options(httpClient: HttpClientType.dio);

      final first = _generate(_valueUnionSpec, 'ids.json', chopper);
      final firstPet = _generate(_petStoreJson, 'pet.json', chopper);
      final dioIds = _generate(_valueUnionSpec, 'ids.json', dio);
      final dioPet = _generate(_petStoreJson, 'pet.json', dio);
      final third = _generate(_valueUnionSpec, 'ids.json', chopper);
      final thirdPet = _generate(_petStoreJson, 'pet.json', chopper);

      expect(dioIds, isNot(first));
      expect(dioPet, isNot(firstPet));
      expect(third, first);
      expect(thirdPet, firstPet);
    });

    test('generateSpecFiles twice with the same parsed root', () {
      final root = SwaggerFilesGenerator.parseSpec(
        _petStoreJson,
        isYaml: false,
      );
      final generator = SwaggerFilesGenerator(_options());

      final first = generator.generateSpecFiles(
        root: root,
        fileNameWithExtension: 'p.json',
      );
      SwaggerFilesGenerator(
        _options(httpClient: HttpClientType.dio),
      ).generateSpecFiles(root: root, fileNameWithExtension: 'p.json');
      final second = generator.generateSpecFiles(
        root: root,
        fileNameWithExtension: 'p.json',
      );

      expect(second, first);
    });

    test('formatter is created once', () {
      final generator = SwaggerFilesGenerator(_options());

      expect(identical(generator.formatter, generator.formatter), isTrue);
    });
  });

  group('errors', () {
    test('malformed JSON throws FormatException', () {
      expect(
        () => SwaggerFilesGenerator.decodeSpec('{"openapi": ', isYaml: false),
        throwsA(
          isA<FormatException>().having(
            (e) => e is YamlException,
            'is YamlException',
            isFalse,
          ),
        ),
      );
    });

    test('malformed YAML throws YamlException, a FormatException', () {
      expect(
        () => SwaggerFilesGenerator.decodeSpec('openapi: [3', isYaml: true),
        throwsA(
          isA<YamlException>().having(
            (e) => e,
            'exception',
            isA<FormatException>(),
          ),
        ),
      );
    });

    test('a top level that is not a map throws TypeError', () {
      expect(
        () => SwaggerFilesGenerator.decodeSpec('[1, 2]', isYaml: false),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => SwaggerFilesGenerator.decodeSpec('"spec"', isYaml: false),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => SwaggerFilesGenerator.decodeSpec('- a\n- b', isYaml: true),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => SwaggerFilesGenerator.decodeSpec('spec', isYaml: true),
        throwsA(isA<TypeError>()),
      );
      // Empty YAML is null, empty JSON is malformed.
      expect(
        () => SwaggerFilesGenerator.decodeSpec('', isYaml: true),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => SwaggerFilesGenerator.decodeSpec('', isYaml: false),
        throwsFormatException,
      );
    });

    test('a map that is not a Swagger document gives an empty service', () {
      for (final spec in ['{}', '{"foo": 1}']) {
        final files = _generate(spec, 'x.json', _options());

        expect(files.keys.toList(), [
          'x.swagger.dart',
          'x.metadata.swagger.dart',
          'client_index.dart',
          'client_mapping.dart',
        ]);
        expect(
          files['x.swagger.dart'],
          contains('abstract class X extends ChopperService {'),
        );
        expect(files['x.swagger.dart'], isNot(contains('@JsonSerializable')));
      }
    });

    test('dio with with_converter: false throws ArgumentError', () {
      final options = _options(
        httpClient: HttpClientType.dio,
        withConverter: false,
      );
      final matcher = throwsA(
        isA<ArgumentError>()
            .having((e) => e.name, 'name', 'with_converter')
            .having(
              (e) => e.message,
              'message',
              contains('"http_client: dio" requires "with_converter: true"'),
            ),
      );

      expect(() => _generate(_petStoreJson, 'pet.json', options), matcher);
      expect(
        () => SwaggerFilesGenerator(options).generateSpecFiles(
          root: SwaggerFilesGenerator.parseSpec(_petStoreJson, isYaml: false),
          fileNameWithExtension: 'pet.json',
        ),
        matcher,
      );
      // Only requests generation checks it.
      expect(
        SwaggerFilesGenerator(
          options,
        ).generateAdditionalFiles(allFiles: ['pet.json']).keys,
        ['client_index.dart'],
      );
    });

    test('a formatting error in the additional files propagates', () {
      // The class name of the index is not a valid identifier.
      expect(
        () => SwaggerFilesGenerator(
          _options(),
        ).generateAdditionalFiles(allFiles: ['my spec.json']),
        throwsA(isA<FormatterException>()),
      );
      expect(
        () => _generate('{}', 'my spec.json', _options()),
        throwsA(isA<FormatterException>()),
      );
    });
  });

  group('warnings', () {
    // Not a valid import directive, so the files that list import_paths
    // can not be formatted.
    final brokenImport = _options(importPaths: ["broken.dart'"]);

    test('formatting failure calls onWarning and keeps the unformatted text', () {
      final warnings = <String>[];

      final actual = _generate(
        _petStoreJson,
        'pet.json',
        brokenImport,
        onWarning: warnings.add,
      );
      final expected = _oracle(_petStoreJson, 'pet.json', brokenImport);

      _expectSameAsBuilder(actual, expected.files, [
        'pet.swagger.dart',
        'pet.enums.swagger.dart',
        'pet.metadata.swagger.dart',
        'client_index.dart',
        'client_mapping.dart',
      ]);

      // Only the main file lists import_paths.
      expect(warnings, hasLength(1));
      expect(warnings, expected.printed);
      expect(
        warnings.single,
        startsWith(
          '[WARNING] Code formatting failed.\n'
          '          Please raise an issue on https://github.com/epam-cross-platform-lab/swagger-dart-code-generator/issues/\n'
          '          Reason: ',
        ),
      );

      final main = actual['pet.swagger.dart']!;
      expect(main, contains("import 'broken.dart'';"));
      // Unformatted: the raw template still has its blank lines.
      expect(main, contains('\n\n\n'));
    });

    test('separate models file warns too', () {
      final warnings = <String>[];
      final options = GeneratorOptions(
        inputFolder: '',
        outputFolder: '',
        separateModels: true,
        importPaths: ["broken.dart'"],
      );

      final actual = _generate(
        _petStoreJson,
        'pet.json',
        options,
        onWarning: warnings.add,
      );
      final expected = _oracle(_petStoreJson, 'pet.json', options);

      _expectSameAsBuilder(
        actual,
        expected.files,
        expected.files.keys.toList(),
      );
      expect(warnings, hasLength(2));
      expect(warnings, expected.printed);
    });

    test('without onWarning nothing is printed', () {
      // _generate fails the test if the core prints.
      final actual = _generate(_petStoreJson, 'pet.json', brokenImport);

      expect(actual['pet.swagger.dart'], contains("import 'broken.dart'';"));
    });
  });
}

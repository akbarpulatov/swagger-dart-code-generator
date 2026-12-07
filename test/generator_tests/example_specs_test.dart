import 'dart:io';

import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

const _openApi3Spec = '''
{
  "openapi": "3.0.0",
  "paths": {},
  "definitions": {
    "Legacy": { "type": "object", "properties": { "id": { "type": "integer" } } }
  },
  "components": {
    "schemas": {
      "Order": { "type": "object", "properties": { "id": { "type": "integer" } } }
    }
  }
}
''';

String _readExample(String fileName) =>
    File('example/input_folder/$fileName').readAsStringSync();

void main() {
  final options = GeneratorOptions(
    inputFolder: 'example/input_folder/',
    outputFolder: 'lib/swagger_generated_code/',
  );
  final generator = SwaggerCodeGenerator();

  group('Swagger 2 petstore example', () {
    final root = SwaggerRoot.parse(_readExample('pet_service_json.json'));
    final allEnums = generator.generateAllEnums(
      root: root,
      fileName: 'pet_service_json',
      options: options,
    );

    test('Should read the YAML petstore like the JSON petstore', () {
      final yaml = loadYaml(_readExample('pet_service_yaml.yaml')) as YamlMap;

      final yamlRoot = SwaggerRoot.fromJson(yaml.toMap());

      expect(yamlRoot.paths.keys, root.paths.keys);
      expect(yamlRoot.definitions.keys, root.definitions.keys);
      expect(yamlRoot.tags.map((e) => e.name), ['pet', 'store', 'user']);
      expect(
        yamlRoot.paths['/pet']!.requests['post']!.parameters.single.schema?.ref,
        '#/definitions/Pet',
      );
    });

    test('Should collect enums of definitions and parameters', () {
      expect(
        allEnums.map((e) => e.name),
        containsAll(['OrderStatus', 'PetStatus', 'PetFindByStatusGetStatus']),
      );
    });

    test('Should generate enums', () {
      final enums = generator.generateEnums(
        root,
        'pet_service_json',
        allEnums,
        options,
      );

      expect(enums, contains('enum PetStatus {'));
      expect(enums, contains("@JsonValue('available')"));
    });

    test('Should generate models of the definitions', () {
      final models = generator.generateModels(
        SwaggerRoot.parse(_readExample('pet_service_json.json')),
        'pet_service_json',
        options,
        allEnums,
      );

      expect(models, contains('class Pet{'));
      expect(models, contains('class Order{'));
      expect(models, contains('final List<String> photoUrls;'));
      expect(models, contains('final enums.PetStatus? status;'));
    });

    test('Should generate a Chopper service', () {
      final requests = generator.generateRequests(
        root,
        'PetServiceJson',
        'pet_service_json',
        options,
        allEnums,
      );

      expect(requests, contains('@ChopperApi()'));
      expect(
        requests,
        contains('abstract class PetServiceJson extends ChopperService'),
      );
      expect(requests, contains("@GET(path: '/pet/findByStatus')"));
      expect(requests, contains("Uri.parse('http://petstore.swagger.io/v2')"));
    });

    test('Should generate imports of the service file', () {
      final imports = generator.generateImportsContent(
        'pet_service_json',
        true,
        false,
        true,
        false,
        options,
      );

      expect(
        imports,
        contains("import 'pet_service_json.enums.swagger.dart' as enums;"),
      );
      expect(
        imports,
        contains("part 'pet_service_json.swagger.chopper.dart';"),
      );
      expect(imports, contains("part 'pet_service_json.swagger.g.dart';"));
    });

    test('Should generate the index of all services', () {
      final index = generator.generateIndexes([
        'example/input_folder/pet_service_yaml.yaml',
        'example/input_folder/pet_service_json.json',
        'example/input_folder/pet-service.swagger',
      ], options);

      expect(
        index,
        "export 'pet_service.swagger.dart' show PetService;\n"
        "export 'pet_service_json.swagger.dart' show PetServiceJson;\n"
        "export 'pet_service_yaml.swagger.dart' show PetServiceYaml;",
      );
    });

    test('Should generate an empty converter mapping', () {
      final mapping = generator.generateConverterMappings(true, options);

      expect(
        mapping,
        contains(
          'final Map<Type, Object Function(Map<String, dynamic>)> '
          'generatedMapping = {};',
        ),
      );
    });

    test('Should generate the metadata class', () {
      expect(
        generator.generateMetaData(options),
        contains('class SwaggerMetaData'),
      );
    });

    test('Should generate the JSON converter', () {
      final converter = generator.generateCustomJsonConverter(
        'pet_service_json',
        options,
      );

      expect(converter, contains(r'class $JsonSerializableConverter'));
      expect(converter, isNot(contains('valueFactory')));
    });

    test('Should hand non-object values to union factories when asked', () {
      final converter = generator.generateCustomJsonConverter(
        'pet_service_json',
        options,
        hasValueUnions: true,
      );

      expect(
        converter,
        contains(r'final valueFactory = $jsonDecoder.factories[Item];'),
      );
      expect(converter, contains('final valueFactory = factories[T];'));
    });

    test('Should generate the date helper', () {
      expect(
        generator.generateDateToJson(options),
        contains('String? _dateToJson(DateTime? date)'),
      );
    });
  });

  group('API version', () {
    test('Should build OpenAPI 3 models from definitions and components', () {
      final models = generator.generateModels(
        SwaggerRoot.parse(_openApi3Spec),
        'orders',
        options,
        [],
      );

      expect(models, contains('class Order{'));
      expect(models, contains('class Legacy{'));
    });

    test('Should build Swagger 2 models from definitions only', () {
      final models = generator.generateModels(
        SwaggerRoot.parse(
          _openApi3Spec.replaceFirst('"openapi": "3.0.0"', '"swagger": "2.0"'),
        ),
        'orders',
        options,
        [],
      );

      expect(models, contains('class Legacy{'));
      expect(models, isNot(contains('class Order{')));
    });

    test('Should generate enums with the generator of the version', () {
      final root = SwaggerRoot.parse('''
{
  "openapi": "3.0.0",
  "components": {
    "schemas": { "Color": { "type": "string", "enum": ["red"] } }
  }
}
''');

      final allEnums = generator.generateAllEnums(
        root: root,
        fileName: 'colors',
        options: options,
      );

      expect(
        generator.generateEnums(root, 'colors', allEnums, options),
        contains('enum Color {'),
      );
    });
  });
}

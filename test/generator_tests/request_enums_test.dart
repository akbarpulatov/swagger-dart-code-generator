import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_models_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/models/swagger_enum.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

const _spec = '''
{
  "openapi": "3.0.0",
  "paths": {
    "/pets": {
      "get": {
        "parameters": [
          {
            "name": "status",
            "in": "query",
            "schema": { "type": "string", "enum": ["available", "sold"], "default": "available" }
          },
          { "name": "level", "in": "query", "schema": { "type": "integer", "enum": [1, 2] } },
          { "name": "name", "in": "query", "schema": { "type": "string" } }
        ],
        "responses": { "200": { "description": "ok" } }
      },
      "put": {
        "parameters": [
          { "name": "status", "in": "query", "schema": { "type": "string", "enum": ["a"] } }
        ],
        "responses": { "200": { "description": "ok" } }
      }
    },
    "/pets/{id}": {
      "delete": { "responses": { "204": { "description": "no content" } } }
    }
  }
}
''';

void main() {
  final generator = SwaggerModelsGeneratorV3(
    GeneratorOptions(inputFolder: '', outputFolder: ''),
  );

  group('Enums of request parameters', () {
    test('Should collect enum parameters with their type and default', () {
      final enums = generator.getEnumsFromRequests(SwaggerRoot.parse(_spec));

      expect(enums, [
        const SwaggerEnum(
          name: 'PetsGetStatus',
          isInteger: false,
          defaultValue: 'available',
        ),
        const SwaggerEnum(
          name: 'PetsGetLevel',
          isInteger: true,
          defaultValue: null,
        ),
        const SwaggerEnum(
          name: 'PetsPutStatus',
          isInteger: false,
          defaultValue: null,
        ),
      ]);
    });

    test('Should list request enums as list enum names', () {
      final names = generator.getAllListEnumNames(SwaggerRoot.parse(_spec));

      expect(names, containsAll(['enums.PetsGetStatus', 'enums.PetsGetLevel']));
    });
  });

  group('SwaggerEnum', () {
    test('Should read name, integer type and default from a schema', () {
      final result = SwaggerEnum.fromSchema({
        'name': 'Level',
        'type': 'integer',
        'default': 2,
      });

      expect(
        result,
        const SwaggerEnum(name: 'Level', isInteger: true, defaultValue: 2),
      );
      expect(
        SwaggerEnum.fromSchema({'name': 'Color', 'type': 'string'}).isInteger,
        isFalse,
      );
    });

    test('Should compare list defaults by content', () {
      const first = SwaggerEnum(
        name: 'Tags',
        isInteger: false,
        defaultValue: ['a'],
      );
      const second = SwaggerEnum(
        name: 'Tags',
        isInteger: false,
        defaultValue: ['a'],
      );
      const other = SwaggerEnum(
        name: 'Tags',
        isInteger: false,
        defaultValue: ['b'],
      );

      expect(first == second, isTrue);
      expect(first == other, isFalse);
      expect(
        const SwaggerEnum(name: 'A', isInteger: true, defaultValue: 1).hashCode,
        const SwaggerEnum(name: 'A', isInteger: true, defaultValue: 1).hashCode,
      );
    });

    test('Should describe itself', () {
      const value = SwaggerEnum(
        name: 'Level',
        isInteger: true,
        defaultValue: 2,
      );

      expect(
        value.toString(),
        'SwaggerEnum{name: Level, isInteger: true, defaultValue: 2}',
      );
    });
  });
}

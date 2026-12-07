import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_enums_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v2/swagger_enums_generator_v2.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_enums_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

const _swagger2Spec = '''
{
  "swagger": "2.0",
  "parameters": {
    "SortOrder": { "name": "sort", "in": "query", "type": "string", "enum": ["asc", "desc"] },
    "Fields": {
      "name": "fields",
      "in": "query",
      "type": "array",
      "items": { "type": "string", "enum": ["id", "name"] }
    }
  },
  "paths": {
    "/pets/{kind}": {
      "parameters": [
        { "name": "kind", "in": "path", "required": true, "type": "string", "enum": ["cat", "dog"] }
      ],
      "get": {
        "parameters": [
          { "\$ref": "#/parameters/SortOrder" },
          {
            "name": "status",
            "in": "query",
            "type": "array",
            "items": { "type": "string", "enum": ["available", "sold"] }
          },
          { "name": "size", "in": "query", "type": "integer", "enum": [1, 2] },
          { "name": "plain", "in": "query", "type": "string" }
        ],
        "responses": {
          "200": {
            "description": "ok",
            "schema": {
              "type": "object",
              "properties": { "state": { "type": "string", "enum": ["on", "off"] } }
            }
          }
        }
      }
    }
  },
  "definitions": {
    "Pet": {
      "type": "object",
      "properties": {
        "status": { "type": "string", "enum": ["available", "sold"] },
        "tags": { "type": "array", "items": { "type": "string", "enum": ["a", "b"] } },
        "owner": {
          "type": "object",
          "properties": { "role": { "type": "string", "enum": ["admin", "user"] } }
        },
        "toys": {
          "type": "array",
          "items": {
            "type": "object",
            "properties": { "kind": { "type": "string", "enum": ["ball"] } }
          }
        },
        "name": { "type": "string" }
      }
    },
    "Level": { "type": "integer", "enum": [1, 2, 3] },
    "Levels": { "type": "array", "items": { "type": "integer", "enum": [1, 2] } },
    "Rows": {
      "type": "array",
      "items": {
        "type": "object",
        "properties": { "mode": { "type": "string", "enum": ["r", "w"] } }
      }
    },
    "Matrix": {
      "type": "array",
      "items": { "type": "array", "items": { "type": "string", "enum": ["x"] } }
    },
    "Names": { "type": "array", "items": { "type": "string" } },
    "Base": {
      "type": "object",
      "properties": { "color": { "type": "string", "enum": ["red"] } }
    },
    "Middle": {
      "allOf": [
        { "\$ref": "#/definitions/Base" },
        { "type": "object", "properties": { "shape": { "type": "string", "enum": ["round"] } } }
      ]
    },
    "Child": {
      "allOf": [
        { "\$ref": "#/definitions/Middle" },
        { "type": "object", "properties": { "size": { "type": "string", "enum": ["big"] } } }
      ]
    },
    "OnlyRef": { "allOf": [{ "\$ref": "#/definitions/Base" }] },
    "Empty": { "allOf": [{ "type": "object" }] }
  }
}
''';

const _openApi3Spec = '''
{
  "openapi": "3.0.0",
  "paths": {
    "/orders/{state}": {
      "post": {
        "parameters": [
          {
            "name": "state",
            "in": "path",
            "required": true,
            "schema": { "type": "string", "enum": ["new", "done"] }
          },
          { "\$ref": "#/components/parameters/Priority" }
        ],
        "requestBody": {
          "content": {
            "application/json": {
              "schema": {
                "type": "object",
                "properties": { "channel": { "type": "string", "enum": ["web", "app"] } }
              }
            }
          }
        },
        "responses": { "204": { "description": "no content" } }
      }
    }
  },
  "components": {
    "parameters": {
      "Priority": {
        "name": "priority",
        "in": "query",
        "schema": { "type": "integer", "enum": [1, 2], "x-enumNames": ["Low", "High"] }
      },
      "Currency": {
        "name": "currency",
        "in": "query",
        "schema": { "\$ref": "#/components/schemas/Currency" }
      }
    },
    "requestBodies": {
      "Payment": {
        "content": {
          "application/json": {
            "schema": {
              "type": "object",
              "properties": { "method": { "type": "string", "enum": ["card", "cash"] } }
            }
          }
        }
      }
    },
    "responses": {
      "Problem": {
        "description": "problem",
        "content": {
          "application/json": {
            "schema": {
              "type": "object",
              "properties": { "severity": { "type": "string", "enum": ["low", "high"] } }
            }
          }
        }
      }
    },
    "schemas": {
      "Currency": { "type": "string", "enum": ["EUR", "USD"] },
      "Priority": { "type": "integer", "enum": [1, 2] }
    }
  }
}
''';

GeneratorOptions _options() =>
    GeneratorOptions(inputFolder: '', outputFolder: '');

Map<String, EnumModel> _enumsByName(List<EnumModel> enums) => {
  for (final e in enums) e.name: e,
};

void main() {
  group('Enums from a Swagger 2 spec', () {
    final enums = _enumsByName(
      SwaggerEnumsGeneratorV2(_options()).generateAllEnums(
        root: SwaggerRoot.parse(_swagger2Spec),
        fileName: 'pets',
      ),
    );

    test('Should collect enums of model properties', () {
      expect(enums['PetStatus']?.values, ['available', 'sold']);
      expect(enums['PetStatus']?.isInteger, isFalse);
      expect(enums['PetTags']?.values, ['a', 'b']);
      expect(enums.keys, isNot(contains('PetName')));
    });

    test('Should collect enums of nested object and list item properties', () {
      expect(enums[r'Pet$OwnerRole']?.values, ['admin', 'user']);
      expect(enums[r'Pet$Toys$ItemKind']?.values, ['ball']);
    });

    test('Should collect integer enum definitions', () {
      expect(enums['Level']?.values, ['1', '2', '3']);
      expect(enums['Level']?.isInteger, isTrue);
    });

    test('Should collect enums of array definitions', () {
      expect(enums['Levels']?.values, ['1', '2']);
      expect(enums['Levels']?.isInteger, isTrue);
      expect(enums[r'Rows$ItemMode']?.values, ['r', 'w']);
      expect(enums['Matrix']?.values, ['x']);
      expect(enums.keys, isNot(contains('Names')));
    });

    test('Should collect enums of properties inherited with allOf', () {
      expect(enums['MiddleColor']?.values, ['red']);
      expect(enums['MiddleShape']?.values, ['round']);
      expect(enums['ChildSize']?.values, ['big']);
      expect(enums['ChildColor']?.values, ['red']);
      expect(enums['OnlyRefColor']?.values, ['red']);
    });

    test(
      'Should collect enums of properties inherited through a nested allOf',
      () {
        // The Child model gets a `shape` property typed `enums.ChildShape`.
        expect(enums['ChildShape']?.values, ['round']);
      },
      skip:
          'bug: the enum of an inline allOf property of a parent model is '
          'not generated when the parent lists its \$ref first',
    );

    test('Should collect enums of global parameters', () {
      expect(enums['SortOrder']?.values, ['asc', 'desc']);
      expect(enums['Fields']?.values, ['id', 'name']);
    });

    test('Should collect enums of path and operation parameters', () {
      expect(enums['PetsKindGetKind']?.values, ['cat', 'dog']);
      expect(enums['PetsKindGetStatus']?.values, ['available', 'sold']);
      expect(enums['PetsKindGetSize']?.values, ['1', '2']);
      expect(enums.keys, isNot(contains('PetsKindGetPlain')));
    });

    test('Should collect enums of inline response schemas', () {
      expect(enums[r'PetsKindGet$ResponseState']?.values, ['on', 'off']);
    });

    test('Should generate an enums file with every enum', () {
      final generator = SwaggerEnumsGeneratorV2(_options());
      final root = SwaggerRoot.parse(_swagger2Spec);

      final result = generator.generate(
        root: root,
        fileName: 'pets',
        allEnums: generator.generateAllEnums(root: root, fileName: 'pets'),
      );

      expect(
        result,
        contains("import 'package:json_annotation/json_annotation.dart';"),
      );
      expect(result, contains('enum PetStatus {'));
      expect(result, contains('enum Level {'));
      expect(result, contains('enum PetsKindGetKind {'));
    });
  });

  group('Enums from an OpenAPI 3 spec', () {
    final enums = _enumsByName(
      SwaggerEnumsGeneratorV3(_options()).generateAllEnums(
        root: SwaggerRoot.parse(_openApi3Spec),
        fileName: 'orders',
      ),
    );

    test('Should not collect a component parameter named like a schema', () {
      // The schema of the same name already is the enum.
      expect(enums['Priority']?.enumNames, isEmpty);
      expect(enums['Priority']?.isInteger, isTrue);
    });

    test('Should collect enums of path parameters with a schema', () {
      expect(enums['OrdersStatePostState']?.values, ['new', 'done']);
    });

    test('Should collect enums of inline request bodies', () {
      expect(enums[r'OrdersStatePost$RequestBodyChannel']?.values, [
        'web',
        'app',
      ]);
    });

    test('Should collect enums of component request bodies and responses', () {
      expect(enums[r'Payment$RequestBodyMethod']?.values, ['card', 'cash']);
      expect(enums[r'Problem$ResponseSeverity']?.values, ['low', 'high']);
    });

    test('Should keep each enum once', () {
      final generator = SwaggerEnumsGeneratorV3(_options());

      final all = generator.generateAllEnums(
        root: SwaggerRoot.parse(_openApi3Spec),
        fileName: 'orders',
      );

      expect(all.map((e) => e.name).toSet().length, all.length);
    });

    test('Should generate an enums file with every enum', () {
      final generator = SwaggerEnumsGeneratorV3(_options());
      final root = SwaggerRoot.parse(_openApi3Spec);

      final result = generator.generate(
        root: root,
        fileName: 'orders',
        allEnums: generator.generateAllEnums(root: root, fileName: 'orders'),
      );

      expect(result, contains('enum Currency {'));
      expect(result, contains('enum Payment\$RequestBodyMethod {'));
    });

    test('Should generate nothing without enums', () {
      final result = SwaggerEnumsGeneratorV3(_options()).generate(
        root: SwaggerRoot.parse('{"openapi": "3.0.0"}'),
        fileName: 'empty',
        allEnums: [],
      );

      expect(result, isEmpty);
    });
  });

  group('Component parameter enums', () {
    test('Should take values and names from the parameter schema', () {
      final enums = _enumsByName(
        SwaggerEnumsGeneratorV3(_options()).generateAllEnums(
          root: SwaggerRoot.parse('''
{
  "openapi": "3.0.0",
  "components": {
    "parameters": {
      "Priority": {
        "name": "priority",
        "in": "query",
        "schema": { "type": "integer", "enum": [1, 2], "x-enumNames": ["Low", "High"] }
      }
    }
  }
}
'''),
          fileName: 'orders',
        ),
      );

      expect(enums['Priority']?.values, ['1', '2']);
      expect(enums['Priority']?.enumNames, ['Low', 'High']);
      expect(enums['Priority']?.isInteger, isTrue);
    });
  });

  group('Unique extension', () {
    test('Should keep the first of equal elements', () {
      expect([3, 1, 3, 2, 1].unique(), [3, 1, 2]);
    });

    test('Should compare by the given id', () {
      expect(['a', 'bb', 'c'].unique((e) => e.length), ['a', 'bb']);
    });
  });
}

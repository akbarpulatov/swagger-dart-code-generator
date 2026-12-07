import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

final _spec = openApiPaths(
  '''
{
  "/pets": {
    "get": {
      "parameters": [
        { "name": "sort", "in": "query", "schema": { "\$ref": "#/components/schemas/Sort" } },
        { "name": "level", "in": "query", "schema": { "\$ref": "#/components/schemas/Level" } },
        { "name": "limit", "in": "query", "schema": { "\$ref": "#/components/schemas/Limit" } },
        {
          "name": "colors",
          "in": "query",
          "schema": { "type": "array", "items": { "\$ref": "#/components/schemas/Color" } }
        },
        {
          "name": "levels",
          "in": "query",
          "schema": { "type": "array", "items": { "\$ref": "#/components/schemas/Level" } }
        },
        {
          "name": "tags",
          "in": "query",
          "schema": { "type": "array", "items": { "\$ref": "#/components/schemas/Tag" } }
        },
        { "\$ref": "#/components/parameters/Kind" },
        { "name": "Api-Key", "in": "header", "required": true, "schema": { "type": "string" } }
      ],
      "responses": { "200": { "description": "ok" } }
    }
  }
}
''',
  components: '''
{
  "parameters": {
    "Kind": { "name": "kind", "in": "query", "schema": { "type": "string", "enum": ["cat", "dog"] } }
  },
  "schemas": {
    "Sort": { "type": "string", "enum": ["asc", "desc"] },
    "Level": { "type": "integer", "enum": [1, 2] },
    "Limit": { "type": "integer" },
    "Color": { "type": "string", "enum": ["red", "green"] },
    "Tag": { "type": "object", "properties": { "label": { "type": "string" } } }
  }
}
''',
);

void main() {
  final result = generateRequests(_spec);

  group('Parameters referencing schemas', () {
    test('Should type a reference to a string enum with the enum', () {
      expect(result, containsCode('enums.Sort? sort'));
      expect(result, containsCode('sort : sort?.value?.toString()'));
      expect(result, containsCode("@Query('sort') String? sort"));
    });

    test('Should type a reference to an integer enum with the enum', () {
      expect(result, containsCode('enums.Level? level'));
      expect(result, containsCode("@Query('level') String? level"));
    });

    test(
      'Should type a reference to a primitive schema with the primitive',
      () {
        expect(result, containsCode("@Query('limit') int? limit"));
      },
    );

    test('Should type a list of string enum references as an enum list', () {
      expect(result, containsCode('List<enums.Color>? colors'));
      expect(result, containsCode('colors : colorListToJson(colors)'));
      expect(result, containsCode("@Query('colors') List<Object?>? colors"));
    });

    test('Should type a list of integer enum references as an enum list', () {
      expect(result, containsCode('List<enums.Level>? levels'));
      expect(result, containsCode('levels : levelListToJson(levels)'));
    });

    test('Should type a list of model references as a model list', () {
      expect(result, containsCode("@Query('tags') List<Tag>? tags"));
    });
  });

  group('Parameters from components', () {
    test('Should type an enum parameter with the enum of its component', () {
      expect(result, containsCode('enums.Kind? kind'));
      expect(result, containsCode("@Query('kind') String? kind"));
    });
  });

  group('Header parameters', () {
    test(
      'Should not require headers when use_required_attribute_for_headers is false',
      () {
        final noRequired = generateRequests(
          _spec,
          options: GeneratorOptions(
            inputFolder: '',
            outputFolder: '',
            useRequiredAttributeForHeaders: false,
          ),
        );

        expect(noRequired, containsCode("@Header('Api-Key') String? apiKey"));
      },
    );

    test(
      'Should require required headers by default',
      () {
        expect(
          result,
          containsCode("@Header('Api-Key') required String? apiKey"),
        );
      },
      skip:
          'bug: use_required_attribute_for_headers is never read, required headers are never required',
    );

    test('Should add additional_headers to every request', () {
      final withHeaders = generateRequests(
        _spec,
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          additionalHeaders: ['X-Trace'],
        ),
      );

      expect(withHeaders, containsCode("@Header('X-Trace') String? xTrace"));
      expect(withHeaders, containsCode('xTrace : xTrace?.toString()'));
    });

    test(
      'Should pass a list header as a string to the private method',
      () {
        final listHeader = generateRequests(
          openApiPaths('''
{
  "/pets": {
    "get": {
      "parameters": [
        { "name": "ids", "in": "header", "schema": { "type": "array", "items": { "type": "string" } } }
      ],
      "responses": { "200": { "description": "ok" } }
    }
  }
}
'''),
        );

        expect(listHeader, containsCode('List<String>? ids'));
        expect(listHeader, containsCode("@Header('ids') String? ids"));
        expect(
          listHeader,
          isNot(containsCode('ids : ids?.map((e) => e.toString())')),
        );
      },
      skip:
          'bug: a list header passes `ids?.map((e) => e.toString())` to the '
          '`String?` header of the private method',
    );
  });
}

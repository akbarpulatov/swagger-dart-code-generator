import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _schemas = '''
{
  "Mood": { "type": "string", "enum": ["happy", "sad"], "default": "happy" },
  "Limit": { "type": "integer", "default": 10 },
  "Filter": {
    "type": "object",
    "properties": { "color": { "type": "string" } },
    "default": { "color": "red" }
  }
}
''';

const _componentParameters = '''
{
  "PageSize": { "name": "size", "in": "query", "schema": { "type": "integer", "default": 5 } }
}
''';

/// OpenAPI 3 spec with one `GET /pets` operation with [parameters].
String _v3(String parameters) => openApiPaths(
  '''
{
  "/pets": {
    "get": {
      "parameters": [$parameters],
      "responses": { "200": { "description": "ok" } }
    }
  }
}''',
  components: '{ "schemas": $_schemas, "parameters": $_componentParameters }',
);

/// Swagger 2 spec with one `POST /pets` operation with [parameters].
String _v2(String parameters) => swaggerPaths('''
{
  "/pets": {
    "post": {
      "consumes": ["application/x-www-form-urlencoded"],
      "parameters": [$parameters],
      "responses": { "200": { "description": "ok" } }
    }
  }
}''');

/// The parameters of the public method (`petsGet` or `petsPost`).
String _publicParameters(String result) {
  final start = result.indexOf(RegExp(r'> pets\w+\(\{'));

  return result.substring(start, result.indexOf('})', start));
}

void main() {
  test('Should read use_parameter_default_values, off by default', () {
    final json = {'input_folder': '', 'output_folder': ''};

    expect(GeneratorOptions.fromJson(json).useParameterDefaultValues, false);
    expect(
      GeneratorOptions.fromJson({
        ...json,
        'use_parameter_default_values': true,
      }).useParameterDefaultValues,
      true,
    );
  });

  test('Should parse parameter defaults of any JSON type', () {
    for (final value in <Object>[
      20,
      1.5,
      false,
      'name',
      ['a', 'b'],
      {'a': 1},
    ]) {
      final parameter = SwaggerRequestParameter.fromJson({
        'name': 'a',
        'in': 'query',
        'default': value,
      });

      expect(parameter.defaultValue, value);
      expect(parameter.toJson(), containsPair('default', value));
    }
  });

  for (final client in HttpClientType.values) {
    String generate(
      String spec, {
      bool useParameterDefaultValues = true,
      List<DefaultHeaderValueMap> defaultHeaderValuesMap = const [],
    }) => generateRequests(
      spec,
      options: GeneratorOptions(
        inputFolder: '',
        outputFolder: '',
        httpClient: client,
        useParameterDefaultValues: useParameterDefaultValues,
        defaultHeaderValuesMap: defaultHeaderValuesMap,
      ),
    );

    group('${client.name}: use_parameter_default_values: false', () {
      test('Should generate the same code as without defaults', () {
        const withDefaults = r'''
          { "name": "limit", "in": "query", "schema": { "type": "integer", "default": 20 } },
          { "name": "mood", "in": "query", "schema": { "$ref": "#/components/schemas/Mood" } },
          { "name": "tags", "in": "query", "schema": { "type": "array", "items": { "type": "string" }, "default": ["a"] } },
          { "name": "X-Mode", "in": "header", "schema": { "type": "string", "default": "fast" } }
        ''';
        final withoutDefaults = withDefaults
            .replaceAll(', "default": 20', '')
            .replaceAll(', "default": ["a"]', '')
            .replaceAll(', "default": "fast"', '');

        expect(
          generate(_v3(withDefaults), useParameterDefaultValues: false),
          generate(_v3(withoutDefaults), useParameterDefaultValues: false),
        );
      });

      test('Should ignore Swagger 2 defaults', () {
        final result = generate(
          _v2(
            '{ "name": "limit", "in": "query", "type": "integer", "default": 20 }',
          ),
          useParameterDefaultValues: false,
        );

        expect(_publicParameters(result), contains('int? limit'));
        expect(result, isNot(contains('limit = 20')));
      });
    });

    group('${client.name}: OpenAPI 3', () {
      test('Should use an integer default', () {
        final result = generate(
          _v3(
            '{ "name": "limit", "in": "query", "schema": { "type": "integer", "default": 20 } }',
          ),
        );

        expect(_publicParameters(result), contains('int? limit = 20'));
      });

      test('Should keep the private method without defaults', () {
        final result = generate(
          _v3(r'''
            { "name": "limit", "in": "query", "schema": { "type": "integer", "default": 20 } },
            { "name": "mood", "in": "query", "schema": { "$ref": "#/components/schemas/Mood" } }
          '''),
        );

        expect(result, containsCode('int? limit,'));
        expect(result, containsCode('String? mood,'));
        expect('limit = 20'.allMatches(result), hasLength(1));
      });

      test('Should use a string default', () {
        final result = generate(
          _v3(
            '{ "name": "sort", "in": "query", "schema": { "type": "string", "default": "name" } }',
          ),
        );

        expect(_publicParameters(result), contains("String? sort = 'name'"));
      });

      test('Should escape quotes and dollars in a string default', () {
        final result = generate(
          _v3(
            r'''{ "name": "sort", "in": "query", "schema": { "type": "string", "default": "it's $5" } }''',
          ),
        );

        expect(
          _publicParameters(result),
          contains(r"String? sort = 'it\'s \$5'"),
        );
      });

      test('Should use a boolean default', () {
        final result = generate(
          _v3(
            '{ "name": "desc", "in": "query", "schema": { "type": "boolean", "default": false } }',
          ),
        );

        expect(_publicParameters(result), contains('bool? desc = false'));
      });

      test('Should use a number default as written', () {
        final result = generate(
          _v3('''
            { "name": "ratio", "in": "query", "schema": { "type": "number", "default": 1 } },
            { "name": "scale", "in": "query", "schema": { "type": "number", "default": 1.5 } }
          '''),
        );

        expect(_publicParameters(result), contains('num? ratio = 1'));
        expect(_publicParameters(result), contains('num? scale = 1.5'));
      });

      test('Should use the default of a referenced enum schema', () {
        final result = generate(
          _v3(
            r'{ "name": "mood", "in": "query", "schema": { "$ref": "#/components/schemas/Mood" } }',
          ),
        );

        expect(
          _publicParameters(result),
          contains('enums.Mood? mood = enums.Mood.happy'),
        );
      });

      test('Should prefer a default written next to the \$ref', () {
        final result = generate(
          _v3(
            r'{ "name": "mood", "in": "query", "schema": { "$ref": "#/components/schemas/Mood", "default": "sad" } }',
          ),
        );

        expect(
          _publicParameters(result),
          contains('enums.Mood? mood = enums.Mood.sad'),
        );
      });

      test('Should use the default of an inline enum', () {
        final result = generate(
          _v3(
            '{ "name": "kind", "in": "query", "schema": { "type": "string", "enum": ["cat", "dog"], "default": "dog" } }',
          ),
        );

        expect(
          _publicParameters(result),
          contains('enums.PetsGetKind? kind = enums.PetsGetKind.dog'),
        );
      });

      test('Should use the Dart name of the enum value', () {
        final result = generate(
          _v3('''
            { "name": "state", "in": "query", "schema": { "type": "string", "enum": ["in progress", "done"], "default": "in progress" } },
            { "name": "phase", "in": "query", "schema": { "type": "string", "enum": ["a", "b"], "x-enum-varnames": ["Started", "Finished"], "default": "b" } },
            { "name": "level", "in": "query", "schema": { "type": "integer", "enum": [1, 2], "default": 2 } }
          '''),
        );

        expect(
          _publicParameters(result),
          contains('state = enums.PetsGetState.inProgress'),
        );
        expect(
          _publicParameters(result),
          contains('phase = enums.PetsGetPhase.finished'),
        );
        expect(
          _publicParameters(result),
          contains('level = enums.PetsGetLevel.value_2'),
        );
      });

      test('Should use an array default', () {
        final result = generate(
          _v3(
            '{ "name": "tags", "in": "query", "schema": { "type": "array", "items": { "type": "string" }, "default": ["a", "b"] } }',
          ),
        );

        expect(
          _publicParameters(result),
          contains("List<String>? tags = const <String>['a', 'b']"),
        );
      });

      test('Should use the default of an array of enums', () {
        final result = generate(
          _v3(
            r'{ "name": "moods", "in": "query", "schema": { "type": "array", "items": { "$ref": "#/components/schemas/Mood" }, "default": ["sad"] } }',
          ),
        );

        expect(
          _publicParameters(result),
          contains(
            'List<enums.Mood>? moods = const <enums.Mood>[enums.Mood.sad]',
          ),
        );
      });

      test('Should use the default of a parameter with a style', () {
        final result = generate(
          _v3(
            '{ "name": "tags", "in": "query", "style": "pipeDelimited", "explode": false, "schema": { "type": "array", "items": { "type": "string" }, "default": ["a"] } }',
          ),
        );

        expect(
          _publicParameters(result),
          contains("List<String>? tags = const <String>['a']"),
        );
      });

      test('Should use header and cookie defaults', () {
        final result = generate(
          _v3('''
            { "name": "X-Mode", "in": "header", "schema": { "type": "string", "default": "fast" } },
            { "name": "session", "in": "cookie", "schema": { "type": "string", "default": "guest" } }
          '''),
        );

        expect(_publicParameters(result), contains("String? xMode = 'fast'"));
        expect(
          _publicParameters(result),
          contains("String? session = 'guest'"),
        );
      });

      test('Should use the default of a referenced schema', () {
        final result = generate(
          _v3(
            r'{ "name": "limit", "in": "query", "schema": { "$ref": "#/components/schemas/Limit" } }',
          ),
        );

        expect(_publicParameters(result), contains('int? limit = 10'));
      });

      test('Should use the default of a parameter from components', () {
        final result = generate(
          _v3(r'{ "$ref": "#/components/parameters/PageSize" }'),
        );

        expect(_publicParameters(result), contains('int? size = 5'));
      });

      test('Should ignore a default that does not fit the type', () {
        final result = generate(
          _v3('''
            { "name": "limit", "in": "query", "schema": { "type": "integer", "default": "x" } },
            { "name": "count", "in": "query", "schema": { "type": "integer", "default": 1.5 } },
            { "name": "sort", "in": "query", "schema": { "type": "string", "default": 1 } },
            { "name": "desc", "in": "query", "schema": { "type": "boolean", "default": "yes" } },
            { "name": "tags", "in": "query", "schema": { "type": "array", "items": { "type": "string" }, "default": "a" } },
            { "name": "ids", "in": "query", "schema": { "type": "array", "items": { "type": "string" }, "default": ["a", 1] } },
            { "name": "kind", "in": "query", "schema": { "type": "string", "enum": ["cat", "dog"], "default": "cow" } },
            { "name": "kinds", "in": "query", "schema": { "type": "array", "items": { "type": "string", "enum": ["cat"] }, "default": [null] } }
          '''),
        );

        expect(_publicParameters(result), contains('int? limit'));
        expect(_publicParameters(result), contains('enums.PetsGetKind? kind'));
        expect(_publicParameters(result), isNot(contains(' = ')));
      });

      test('Should not take the null member of an enum for a default', () {
        final result = generate(
          _v3(
            '{ "name": "kind", "in": "query", "schema": { "type": "string", "enum": ["cat", null] } }',
          ),
        );

        expect(_publicParameters(result), contains('enums.PetsGetKind? kind'));
        expect(_publicParameters(result), isNot(contains(' = ')));
      });

      test('Should ignore date-time and object defaults', () {
        final result = generate(
          _v3(r'''
            { "name": "since", "in": "query", "schema": { "type": "string", "format": "date-time", "default": "2020-01-01T00:00:00Z" } },
            { "name": "filter", "in": "query", "schema": { "$ref": "#/components/schemas/Filter" } }
          '''),
        );

        expect(_publicParameters(result), contains('DateTime? since'));
        expect(_publicParameters(result), contains('Filter? filter'));
        expect(_publicParameters(result), isNot(contains(' = ')));
      });

      test('Should ignore the default of a required parameter', () {
        final result = generate(
          _v3(
            '{ "name": "page", "in": "query", "required": true, "schema": { "type": "integer", "default": 1 } }',
          ),
        );

        expect(_publicParameters(result), contains('required int? page'));
        expect(_publicParameters(result), isNot(contains(' = ')));
      });

      test('Should keep default_header_values_map over the spec default', () {
        final result = generate(
          _v3(
            '{ "name": "X-Mode", "in": "header", "schema": { "type": "string", "default": "fast" } }',
          ),
          defaultHeaderValuesMap: [
            DefaultHeaderValueMap(headerName: 'X-Mode', defaultValue: 'slow'),
          ],
        );

        expect(_publicParameters(result), contains("String? xMode = 'slow'"));
        expect(result, isNot(contains("'fast'")));
      });

      test('Should ignore defaults of request body properties', () {
        final result = generate(
          openApiPaths('''
{
  "/pets": {
    "post": {
      "requestBody": {
        "content": {
          "multipart/form-data": {
            "schema": {
              "type": "object",
              "properties": { "note": { "type": "string", "default": "hello" } }
            }
          }
        }
      },
      "responses": { "200": { "description": "ok" } }
    }
  }
}'''),
        );

        expect(_publicParameters(result), contains('String? note'));
        expect(_publicParameters(result), isNot(contains(' = ')));
      });
    });

    group('${client.name}: Swagger 2', () {
      test('Should use the default written on the parameter', () {
        final result = generate(
          _v2('''
            { "name": "limit", "in": "query", "type": "integer", "default": 20 },
            { "name": "sort", "in": "query", "type": "string", "default": "name" },
            { "name": "X-Mode", "in": "header", "type": "string", "default": "fast" }
          '''),
        );

        expect(_publicParameters(result), contains('int? limit = 20'));
        expect(_publicParameters(result), contains("String? sort = 'name'"));
        expect(_publicParameters(result), contains("String? xMode = 'fast'"));
      });

      test('Should use the default of an inline enum', () {
        final result = generate(
          _v2(
            '{ "name": "kind", "in": "query", "type": "string", "enum": ["cat", "dog"], "default": "dog" }',
          ),
        );

        expect(
          _publicParameters(result),
          contains('enums.PetsPostKind? kind = enums.PetsPostKind.dog'),
        );
      });

      test('Should use an array default', () {
        final result = generate(
          _v2(
            '{ "name": "tags", "in": "query", "type": "array", "items": { "type": "string" }, "default": ["a", "b"] }',
          ),
        );

        expect(
          _publicParameters(result),
          contains("List<String>? tags = const <String>['a', 'b']"),
        );
      });

      test('Should not use the default of the array items', () {
        final result = generate(
          _v2(
            '{ "name": "status", "in": "query", "type": "array", "items": { "type": "string", "enum": ["available", "sold"], "default": "available" } }',
          ),
        );

        expect(
          _publicParameters(result),
          contains('List<enums.PetsPostStatus>? status'),
        );
        expect(_publicParameters(result), isNot(contains(' = ')));
      });

      test('Should use the default of a formData parameter', () {
        final result = generate(
          _v2(
            '{ "name": "note", "in": "formData", "type": "string", "default": "hello" }',
          ),
        );

        expect(_publicParameters(result), contains("String? note = 'hello'"));
      });

      test('Should ignore the default of a body parameter', () {
        final result = generate(
          _v2(
            '{ "name": "body", "in": "body", "schema": { "type": "string", "default": "x" } }',
          ),
        );

        expect(_publicParameters(result), contains('String? body'));
        expect(_publicParameters(result), isNot(contains(' = ')));
      });
    });
  }
}

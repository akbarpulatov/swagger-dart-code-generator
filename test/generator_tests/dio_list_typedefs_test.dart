import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _schemas = r'''
{
  "Prices": { "type": "array", "items": { "type": "number" } },
  "Names": { "type": "array", "items": { "type": "string" } },
  "Color": { "type": "string", "enum": ["red", "green"] },
  "Colors": { "type": "array", "items": { "$ref": "#/components/schemas/Color" } },
  "Level": { "type": "integer", "enum": [1, 2] },
  "Levels": { "type": "array", "items": { "$ref": "#/components/schemas/Level" } },
  "Tag": { "type": "object", "properties": { "label": { "type": "string" } } },
  "TagList": { "type": "array", "items": { "$ref": "#/components/schemas/Tag" } },
  "MaybeTags": {
    "type": "array",
    "nullable": true,
    "items": { "$ref": "#/components/schemas/Tag" }
  },
  "Rows": {
    "type": "array",
    "items": { "type": "object", "properties": { "cell": { "type": "string" } } }
  },
  "Untyped": { "type": "array", "items": {} },
  "Matrix": {
    "type": "array",
    "items": { "type": "array", "items": { "type": "number" } }
  },
  "Scores": { "type": "object", "additionalProperties": { "type": "integer" } }
}
''';

GeneratorOptions _options({
  String modelPostfix = '',
  String customReturnType = '',
}) => GeneratorOptions(
  inputFolder: '',
  outputFolder: '',
  httpClient: HttpClientType.dio,
  modelPostfix: modelPostfix,
  customReturnType: customReturnType,
  typedAdditionalProperties: true,
);

/// A GET operation at /[path] that returns [schema].
String _get(String path, String schema) =>
    '''
"/$path": {
  "get": {
    "responses": {
      "200": {
        "description": "ok",
        "content": { "application/json": { "schema": $schema } }
      }
    }
  }
}''';

/// The `Pets` service of a GET /[path] operation that returns the [schema]
/// component.
String _getSchema(String path, String schema, {GeneratorOptions? options}) {
  return generateRequests(
    openApiPaths(
      '{ ${_get(path, '{ "\$ref": "#/components/schemas/$schema" }')} }',
      components: '{ "schemas": $_schemas }',
    ),
    options: options ?? _options(),
  );
}

void main() {
  group('Dio responses of list typedefs', () {
    test('Should decode the items of a list of numbers as Object', () {
      final result = _getSchema('prices', 'Prices');

      expect(result, containsCode('Future<dio.Response<Prices>> pricesGet('));
      expect(
        result,
        containsCode(r'_dioDecodeResponse<Prices, Object>($response)'),
      );
    });

    test('Should decode the items of a list of strings as Object', () {
      final result = _getSchema('names', 'Names');

      expect(
        result,
        containsCode(r'_dioDecodeResponse<Names, Object>($response)'),
      );
    });

    test('Should decode the items of a list of enums as their values', () {
      expect(
        _getSchema('colors', 'Colors'),
        containsCode(r'_dioDecodeResponse<Colors, String>($response)'),
      );
      expect(
        _getSchema('levels', 'Levels'),
        containsCode(r'_dioDecodeResponse<Levels, int>($response)'),
      );
    });

    test('Should decode the items of a list of models as the model', () {
      final result = _getSchema('tags', 'TagList');

      expect(result, containsCode('Future<dio.Response<TagList>> tagsGet('));
      expect(
        result,
        containsCode(r'_dioDecodeResponse<TagList, Tag>($response)'),
      );
    });

    test('Should decode the items of a nullable list', () {
      final result = _getSchema('tags', 'MaybeTags');

      expect(result, containsCode('Future<dio.Response<MaybeTags?>> tagsGet('));
      expect(
        result,
        containsCode(r'_dioDecodeResponse<MaybeTags?, Tag>($response)'),
      );
    });

    test('Should decode the items of a list of inline objects', () {
      expect(
        _getSchema('rows', 'Rows'),
        containsCode(r'_dioDecodeResponse<Rows, Rows$Item>($response)'),
      );
    });

    test('Should decode untyped and nested items as Object', () {
      expect(
        _getSchema('untyped', 'Untyped'),
        containsCode(r'_dioDecodeResponse<Untyped, Object>($response)'),
      );
      expect(
        _getSchema('matrix', 'Matrix'),
        containsCode(r'_dioDecodeResponse<Matrix, Object>($response)'),
      );
    });

    test('Should decode Swagger 2 list typedefs', () {
      final result = generateRequests(
        swaggerPaths(
          '''
{
  "/tags": {
    "get": {
      "responses": {
        "200": { "description": "ok", "schema": { "\$ref": "#/definitions/TagList" } }
      }
    }
  },
  "/rows": {
    "get": {
      "responses": {
        "200": { "description": "ok", "schema": { "\$ref": "#/definitions/Rows" } }
      }
    }
  }
}
''',
          definitions: _schemas.replaceAll(
            '#/components/schemas/',
            '#/definitions/',
          ),
        ),
        options: _options(),
      );

      expect(
        result,
        containsCode(r'_dioDecodeResponse<TagList, Tag>($response)'),
      );
      expect(
        result,
        containsCode(r'_dioDecodeResponse<Rows, Rows$Item>($response)'),
      );
    });

    test('Should keep the item type of other results', () {
      final result = generateRequests(
        openApiPaths('''
{
  ${_get('tag', '{ "\$ref": "#/components/schemas/Tag" }')},
  ${_get('scores', '{ "\$ref": "#/components/schemas/Scores" }')},
  ${_get('tag-items', '{ "type": "array", "items": { "\$ref": "#/components/schemas/Tag" } }')}
}
''', components: '{ "schemas": $_schemas }'),
        options: _options(),
      );

      expect(result, containsCode(r'_dioDecodeResponse<Tag, Tag>($response)'));
      expect(
        result,
        containsCode(r'_dioDecodeResponse<Scores, Scores>($response)'),
      );
      expect(
        result,
        containsCode(r'_dioDecodeResponse<List<Tag>, Tag>($response)'),
      );
    });

    test('Should decode the items with custom_return_type Future', () {
      final result = _getSchema(
        'tags',
        'TagList',
        options: _options(customReturnType: 'Future'),
      );

      expect(result, containsCode('Future<TagList> tagsGet('));
      expect(
        result,
        containsCode(
          r'return _dioDecodeResponse<TagList, Tag>($response).data as TagList;',
        ),
      );
    });

    test('Should add model_postfix to item classes', () {
      final options = _options(modelPostfix: 'Dto');

      expect(
        _getSchema('tags', 'TagList', options: options),
        containsCode(r', TagDto>($response)'),
      );
      expect(
        _getSchema('rows', 'Rows', options: options),
        containsCode(r', Rows$ItemDto>($response)'),
      );
      expect(
        _getSchema('colors', 'Colors', options: options),
        containsCode(r', String>($response)'),
      );
    });
  });
}

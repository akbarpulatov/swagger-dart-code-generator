import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _components = '''
{
  "schemas": {
    "Pet": { "type": "object", "properties": { "name": { "type": "string" } } },
    "Rows": {
      "type": "array",
      "items": { "type": "object", "properties": { "cell": { "type": "string" } } }
    }
  }
}
''';

/// The `Pets` service of a POST /pets request with the given request body.
String _bodyRequest(String requestBody, {GeneratorOptions? options}) {
  return generateRequests(
    openApiPaths('''
{
  "/pets": {
    "post": {
      "requestBody": $requestBody,
      "responses": { "200": { "description": "ok" } }
    }
  }
}
''', components: _components),
    options: options,
  );
}

String _jsonBody(String schema) =>
    '{ "content": { "application/json": { "schema": $schema } } }';

String _multipartBody(String schema) =>
    '{ "content": { "multipart/form-data": { "schema": $schema } } }';

void main() {
  group('JSON request bodies', () {
    test('Should type a single oneOf reference with the model', () {
      final result = _bodyRequest(
        _jsonBody('{ "oneOf": [{ "\$ref": "#/components/schemas/Pet" }] }'),
      );

      expect(result, containsCode('petsPost({required Pet? body})'));
    });

    test('Should type a single allOf reference with the model', () {
      final result = _bodyRequest(
        _jsonBody('{ "allOf": [{ "\$ref": "#/components/schemas/Pet" }] }'),
      );

      expect(result, containsCode('petsPost({required Pet? body})'));
    });

    test('Should type a binary body as an object', () {
      final result = _bodyRequest(
        '{ "content": { "application/octet-stream": '
        '{ "schema": { "type": "string", "format": "binary" } } } }',
      );

      expect(result, containsCode('@Body() required Object? body'));
    });

    test('Should type a list of primitives with the primitive list', () {
      final result = _bodyRequest(
        _jsonBody('{ "type": "array", "items": { "type": "integer" } }'),
      );

      expect(result, containsCode('@Body() required List<int>? body'));
    });

    test('Should type an inline object with the request body class', () {
      final result = _bodyRequest(
        _jsonBody(
          '{ "type": "object", "properties": { "name": { "type": "string" } } }',
        ),
      );

      expect(
        result,
        containsCode(r'@Body() required PetsPost$RequestBody? body'),
      );
    });

    test('Should type a primitive body with the primitive', () {
      final result = _bodyRequest(_jsonBody('{ "type": "string" }'));

      expect(result, containsCode('@Body() required String? body'));
    });
  });

  group('Multipart request bodies', () {
    test('Should send a single file when the schema has no properties', () {
      final result = _bodyRequest(_multipartBody('{ "type": "object" }'));

      expect(result, containsCode('@PartFile() required List<int> file'));
      expect(result, containsCode('@Multipart()'));
    });

    test('Should make optional file parts nullable', () {
      final result = _bodyRequest(
        _multipartBody('''
{
  "type": "object",
  "required": ["photo"],
  "properties": {
    "photo": { "type": "string", "format": "binary" },
    "thumbnail": { "type": "string", "format": "binary" },
    "legacy": { "type": "file" }
  }
}
'''),
      );

      expect(result, containsCode('@PartFile() required List<int> photo'));
      expect(result, containsCode('@PartFile() List<int>? thumbnail'));
      expect(result, containsCode('@PartFile() List<int>? legacy'));
    });

    test('Should use multipart_file_type for file parts', () {
      final result = _bodyRequest(
        _multipartBody('{ "type": "object" }'),
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          multipartFileType: 'MultipartFile',
        ),
      );

      expect(result, containsCode('@PartFile() required MultipartFile file'));
    });

    test('Should type a referenced schema with model_postfix', () {
      final options = GeneratorOptions(
        inputFolder: '',
        outputFolder: '',
        modelPostfix: 'Dto',
      );

      final model = _bodyRequest(
        _multipartBody('{ "\$ref": "#/components/schemas/Pet" }'),
        options: options,
      );
      final alias = _bodyRequest(
        _multipartBody('{ "\$ref": "#/components/schemas/Rows" }'),
        options: options,
      );

      expect(model, containsCode('@Part() required PetDto body'));
      expect(alias, containsCode('@Part() required RowsDto body'));
    });

    test('Should type a referenced schema without model_postfix', () {
      final result = _bodyRequest(
        _multipartBody('{ "\$ref": "#/components/schemas/Rows" }'),
      );

      expect(result, containsCode('@Part() required Rows body'));
    });
  });

  group('Form url encoded request bodies', () {
    final body =
        '{ "content": { "application/x-www-form-urlencoded": '
        '{ "schema": { "\$ref": "#/components/schemas/Pet" } } } }';

    test('Should send a referenced schema as a form map', () {
      final result = _bodyRequest(body);

      expect(result, containsCode('@Body() required Map<String, String> body'));
      expect(
        result,
        containsCode(
          '@FactoryConverter(request: FormUrlEncodedConverter.requestFactory)',
        ),
      );
    });

    test('Should use urlencoded_file_type for the form body', () {
      final result = _bodyRequest(
        body,
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          urlencodedFileType: 'Map<String, dynamic>',
        ),
      );

      expect(
        result,
        containsCode('@Body() required Map<String, dynamic> body'),
      );
    });
  });
}

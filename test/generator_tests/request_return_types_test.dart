import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _components = '''
{
  "responses": {
    "PetResponse": {
      "description": "ok",
      "content": {
        "application/json": {
          "schema": { "type": "object", "properties": { "name": { "type": "string" } } }
        }
      }
    }
  },
  "schemas": {
    "Pet": { "type": "object", "properties": { "name": { "type": "string" } } },
    "MaybePet": { "type": "object", "nullable": true, "properties": { "name": { "type": "string" } } },
    "Color": { "type": "string", "enum": ["red", "green"] },
    "Level": { "type": "integer", "enum": [1, 2] },
    "Mood": { "enum": ["calm", 1] },
    "Name": { "type": "string" }
  }
}
''';

/// The `Pets` service of a GET /pets request with the given 200 response.
String _getWithResponse(String response) {
  return generateRequests(
    openApiPaths('''
{
  "/pets": {
    "get": { "responses": { "200": $response } }
  }
}
''', components: _components),
  );
}

String _jsonResponse(String schema) =>
    '{ "description": "ok", "content": { "application/json": { "schema": $schema } } }';

void main() {
  group('OpenAPI 3 responses', () {
    test('Should return the model of a referenced component response', () {
      final result = _getWithResponse(
        '{ "\$ref": "#/components/responses/PetResponse" }',
      );

      expect(
        result,
        containsCode(
          r'Future<chopper.Response<PetResponse$Response>> petsGet(',
        ),
      );
    });

    test('Should return a nullable model for a nullable schema', () {
      final result = _getWithResponse(
        _jsonResponse('{ "\$ref": "#/components/schemas/MaybePet" }'),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<MaybePet?>> petsGet('),
      );
    });

    test('Should return an object for a reference to a missing schema', () {
      final result = _getWithResponse(
        _jsonResponse('{ "\$ref": "#/components/schemas/Missing" }'),
      );

      expect(result, containsCode('Future<chopper.Response<Object>> petsGet('));
    });

    test('Should return the title of an allOf schema', () {
      final result = _getWithResponse(
        _jsonResponse(
          '{ "title": "PetWithOwner", "allOf": [{ "\$ref": "#/components/schemas/Pet" }] }',
        ),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<PetWithOwner>> petsGet('),
      );
    });

    test('Should return a list of lists for nested arrays of models', () {
      final result = _getWithResponse(
        _jsonResponse('''
{
  "type": "array",
  "items": { "type": "array", "items": { "\$ref": "#/components/schemas/Pet" } }
}
'''),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<List<List<Pet>>>> petsGet('),
      );
    });

    test(
      'Should return a list of lists for nested arrays of primitives',
      () {
        final result = _getWithResponse(
          _jsonResponse('''
{
  "type": "array",
  "items": { "type": "array", "items": { "type": "string" } }
}
'''),
        );

        expect(
          result,
          containsCode('Future<chopper.Response<List<List<String>>>> petsGet('),
        );
      },
      skip:
          'bug: a response with an array of arrays of primitives returns `List<List<>>`',
    );

    test('Should return the response class of an inline object', () {
      final result = _getWithResponse(
        _jsonResponse(
          '{ "type": "object", "properties": { "name": { "type": "string" } } }',
        ),
      );

      expect(
        result,
        containsCode(r'Future<chopper.Response<PetsGet$Response>> petsGet('),
      );
    });

    test('Should return the response alias of an array of inline objects', () {
      final result = _getWithResponse(
        _jsonResponse('''
{
  "type": "array",
  "items": { "type": "object", "properties": { "name": { "type": "string" } } }
}
'''),
      );

      expect(
        result,
        containsCode(r'Future<chopper.Response<PetsGet$Response>> petsGet('),
      );
    });

    test('Should return a list of strings for an array of string enums', () {
      final result = _getWithResponse(
        _jsonResponse(
          '{ "type": "array", "items": { "\$ref": "#/components/schemas/Color" } }',
        ),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<List<String>>> petsGet('),
      );
    });

    test('Should return a list of integers for an array of integer enums', () {
      final result = _getWithResponse(
        _jsonResponse(
          '{ "type": "array", "items": { "\$ref": "#/components/schemas/Level" } }',
        ),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<List<int>>> petsGet('),
      );
    });

    test('Should return a list of objects for an array of untyped enums', () {
      final result = _getWithResponse(
        _jsonResponse(
          '{ "type": "array", "items": { "\$ref": "#/components/schemas/Mood" } }',
        ),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<List<Object>>> petsGet('),
      );
    });

    test('Should return a list of strings for an array of string schemas', () {
      final result = _getWithResponse(
        _jsonResponse(
          '{ "type": "array", "items": { "\$ref": "#/components/schemas/Name" } }',
        ),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<List<String>>> petsGet('),
      );
    });

    test('Should return a date for a date-time string', () {
      final result = _getWithResponse(
        _jsonResponse('{ "type": "string", "format": "date-time" }'),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<DateTime>> petsGet('),
      );
    });
  });

  group('Swagger 2 responses', () {
    String arrayResponse(String itemsType) => generateRequests(
      swaggerPaths('''
{
  "/pets/names": {
    "get": {
      "responses": {
        "200": {
          "description": "ok",
          "schema": { "type": "array", "items": { "type": "$itemsType" } }
        }
      }
    }
  }
}
'''),
    );

    test('Should return a list of integers for an array of integers', () {
      expect(
        arrayResponse('integer'),
        containsCode('Future<chopper.Response<List<int>>> petsNamesGet('),
      );
    });

    test('Should return a list of strings for an array of strings', () {
      expect(
        arrayResponse('string'),
        containsCode('Future<chopper.Response<List<String>>> petsNamesGet('),
      );
    });

    test('Should keep a list of dynamic for an array of objects', () {
      expect(
        arrayResponse('object'),
        containsCode('Future<chopper.Response<List<dynamic>>> petsNamesGet('),
      );
    });

    test('Should return a list of strings for an array of enum references', () {
      final result = generateRequests(
        swaggerPaths(
          '''
{
  "/pets/colors": {
    "get": {
      "responses": {
        "200": {
          "description": "ok",
          "schema": { "type": "array", "items": { "\$ref": "#/definitions/Color" } }
        }
      }
    }
  }
}
''',
          definitions:
              '{ "Color": { "type": "string", "enum": ["red", "green"] } }',
        ),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<List<String>>> petsColorsGet('),
      );
    });

    test('Should keep a list of models for an array of model references', () {
      final result = generateRequests(
        swaggerPaths(
          '''
{
  "/pets": {
    "get": {
      "responses": {
        "200": {
          "description": "ok",
          "schema": { "type": "array", "items": { "\$ref": "#/definitions/Pet" } }
        }
      }
    }
  }
}
''',
          definitions:
              '{ "Pet": { "type": "object", "properties": { "name": { "type": "string" } } } }',
        ),
      );

      expect(
        result,
        containsCode('Future<chopper.Response<List<Pet>>> petsGet('),
      );
    });
  });
}

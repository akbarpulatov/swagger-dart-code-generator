import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _openApiSpec = '''
{
  "openapi": "3.0.0",
  "security": [{ "bearerAuth": [] }],
  "paths": {
    "/pets": {
      "get": { "operationId": "listPets", "responses": { "200": { "description": "ok" } } },
      "post": {
        "operationId": "addPet",
        "security": [{ "apiKey": [] }],
        "responses": { "200": { "description": "ok" } }
      },
      "delete": {
        "operationId": "deletePets",
        "security": [],
        "responses": { "200": { "description": "ok" } }
      }
    }
  },
  "components": {
    "securitySchemes": {
      "bearerAuth": { "type": "http", "scheme": "bearer" },
      "apiKey": { "type": "apiKey", "in": "header", "name": "X-Api-Key" }
    }
  }
}
''';

const _swaggerSpec = '''
{
  "swagger": "2.0",
  "security": [{ "api_key": [] }],
  "securityDefinitions": {
    "api_key": { "type": "apiKey", "name": "api_key", "in": "header" }
  },
  "paths": {
    "/pets": {
      "get": { "operationId": "listPets", "responses": { "200": { "description": "ok" } } },
      "post": {
        "operationId": "addPet",
        "security": [{ "api_key": [] }],
        "responses": { "200": { "description": "ok" } }
      }
    }
  }
}
''';

/// The generated metadata of [operationId] starts with these fields.
Matcher _hasSecurity(String operationId, String security) => containsCode(
  "operationId: '$operationId', consumes: [], produces: [], security: $security,",
);

void main() {
  group('Security of OpenAPI 3 operations', () {
    final result = generateRequests(_openApiSpec);

    test('Should use the global security without own security', () {
      expect(result, _hasSecurity('listPets', '["bearerAuth"]'));
    });

    test('Should keep the security of an operation', () {
      expect(result, _hasSecurity('addPet', '["apiKey"]'));
    });

    test('Should keep an empty security of an operation', () {
      expect(result, _hasSecurity('deletePets', '[]'));
    });

    test('Should use the global security in Dio metadata', () {
      final result = generateRequests(
        _openApiSpec,
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          httpClient: HttpClientType.dio,
        ),
      );

      expect(result, _hasSecurity('listPets', '["bearerAuth"]'));
    });

    test('Should have no security without a global one', () {
      final result = generateRequests(
        openApiPaths('''
{
  "/pets": {
    "get": { "operationId": "listPets", "responses": { "200": { "description": "ok" } } }
  }
}
'''),
      );

      expect(result, _hasSecurity('listPets', '[]'));
    });
  });

  group('Security of Swagger 2 operations', () {
    final result = generateRequests(_swaggerSpec);

    test('Should use the global security without own security', () {
      expect(result, _hasSecurity('listPets', '["api_key"]'));
    });

    test('Should not add parameters for the global security', () {
      expect(result, containsCode('Future<chopper.Response> petsGet() {'));
    });

    test('Should add parameters for the security of the operation', () {
      expect(
        result,
        containsCode("_petsPost({@Header('api_key') String? apiKey,"),
      );
    });
  });

  group('Parsed security', () {
    final root = SwaggerRoot.parse(_openApiSpec);

    test('Should tell a missing security from an empty one', () {
      expect(root.paths['/pets']!.requests['get']!.security, isNull);
      expect(root.paths['/pets']!.requests['delete']!.security, isEmpty);
    });

    test('Should read the global security', () {
      expect(root.security, ['bearerAuth']);
      expect(SwaggerRoot.parse(openApiPaths('{}')).security, isEmpty);
    });
  });
}

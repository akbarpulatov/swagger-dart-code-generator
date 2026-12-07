import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

final _spec = openApiPaths('''
{
  "/pets": {
    "options": {
      "operationId": "petsOptions",
      "responses": {
        "200": {
          "description": "ok",
          "content": {
            "application/json": {
              "schema": { "type": "object", "properties": { "allow": { "type": "string" } } }
            }
          }
        }
      }
    },
    "trace": { "operationId": "petsTrace", "responses": { "200": { "description": "ok" } } }
  }
}
''');

final _dioOptions = GeneratorOptions(
  inputFolder: '',
  outputFolder: '',
  httpClient: HttpClientType.dio,
);

void main() {
  group('OPTIONS operations', () {
    test('Should generate an OPTIONS method for Chopper', () {
      final result = generateRequests(_spec);

      expect(result, containsCode("@OPTIONS(path: '/pets')"));
      expect(
        result,
        containsCode(
          'Future<chopper.Response<PetsOptions\$Response>> petsOptions()',
        ),
      );
    });

    test('Should generate an OPTIONS method for Dio', () {
      final result = generateRequests(_spec, options: _dioOptions);

      expect(
        result,
        containsCode(
          'Future<dio.Response<PetsOptions\$Response>> petsOptions({',
        ),
      );
      expect(result, containsCode("method: 'OPTIONS'"));
    });

    test('Should generate the model of an inline OPTIONS response', () {
      final result = generateModels(_spec);

      expect(result, contains('class PetsOptions\$Response'));
    });
  });

  group('TRACE operations', () {
    test('Should generate a TRACE method for Dio', () {
      final result = generateRequests(_spec, options: _dioOptions);

      expect(result, containsCode('Future<dio.Response<dynamic>> petsTrace({'));
      expect(result, containsCode("'/pets', cancelToken: cancelToken,"));
      expect(result, containsCode("method: 'TRACE'"));
    });

    test('Should skip TRACE operations for Chopper', () {
      final result = generateRequests(_spec);

      expect(result, isNot(contains('petsTrace')));
      expect(result, isNot(contains('TRACE')));
    });
  });
}

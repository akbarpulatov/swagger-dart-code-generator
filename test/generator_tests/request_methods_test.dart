import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

final _spec = openApiPaths(
  '''
{
  "/pets": {
    "get": {
      "operationId": "listPets",
      "deprecated": true,
      "description": "Lists pets.\\nOne page at a time.",
      "parameters": [{ "name": "page", "in": "query", "schema": { "type": "integer" } }],
      "responses": {
        "200": {
          "description": "ok",
          "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Pet" } } }
        },
        "203": {
          "description": "cached",
          "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Pet" } } }
        }
      }
    },
    "delete": {
      "operationId": "deletePets",
      "responses": { "204": { "description": "deleted" } }
    }
  }
}
''',
  components: '''
{
  "schemas": {
    "Pet": { "type": "object", "properties": { "name": { "type": "string" } } }
  }
}
''',
);

GeneratorOptions _options({
  bool usePathForRequestNames = true,
  bool generateFirstSucceedResponse = true,
  String customReturnType = '',
  bool includeNullQueryVars = false,
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    usePathForRequestNames: usePathForRequestNames,
    generateFirstSucceedResponse: generateFirstSucceedResponse,
    customReturnType: customReturnType,
    includeNullQueryVars: includeNullQueryVars,
  );
}

void main() {
  group('Method names', () {
    test('Should name methods by path and method by default', () {
      final result = generateRequests(_spec);

      expect(result, containsCode('petsGet({int? page})'));
      expect(result, isNot(contains('listPets(')));
    });

    test(
      'Should name methods by operationId without use_path_for_request_names',
      () {
        final result = generateRequests(
          _spec,
          options: _options(usePathForRequestNames: false),
        );

        expect(result, containsCode('listPets({int? page})'));
        expect(result, containsCode('_listPets({@Query(\'page\') int? page,'));
        expect(result, containsCode('deletePets()'));
      },
    );
  });

  group('Return types', () {
    test('Should return the first success response by default', () {
      expect(
        generateRequests(_spec),
        containsCode('Future<chopper.Response<Pet>> petsGet('),
      );
    });

    test('Should return a plain response for several success responses', () {
      final result = generateRequests(
        _spec,
        options: _options(generateFirstSucceedResponse: false),
      );

      expect(result, containsCode('Future<chopper.Response> petsGet('));
    });

    test('Should wrap the response type in custom_return_type', () {
      final result = generateRequests(
        _spec,
        options: _options(customReturnType: 'Future'),
      );

      expect(result, containsCode('Future<Pet> petsGet('));
    });

    test(
      'Should use dynamic in custom_return_type without a response type',
      () {
        final result = generateRequests(
          _spec,
          options: _options(customReturnType: 'Future'),
        );

        expect(result, containsCode('Future<dynamic> petsDelete('));
      },
    );
  });

  group('Method annotations', () {
    test('Should mark deprecated operations on both methods', () {
      final result = generateRequests(_spec);

      expect(
        result,
        containsCode('@deprecated Future<chopper.Response<Pet>> petsGet('),
      );
      expect(
        result,
        containsCode(
          "@deprecated @GET(path: '/pets') Future<chopper.Response<Pet>> _petsGet(",
        ),
      );
    });

    test('Should send null query parameters with include_null_query_vars', () {
      final result = generateRequests(
        _spec,
        options: _options(includeNullQueryVars: true),
      );

      expect(
        result,
        containsCode("@GET(path: '/pets', includeNullQueryVars: true, )"),
      );
    });

    test('Should escape a dollar sign in the path for chopper_generator', () {
      final result = generateRequests(
        openApiPaths(
          r'{ "/odata/$count": { "get": { "responses": { "200": { "description": "ok" } } } } }',
        ),
      );

      // The path value is `/odata/\$count`, chopper_generator copies it into
      // `Uri.parse('/odata/\$count')`.
      expect(result, contains(r"@GET(path: '/odata/\\\$count')"));
    });

    test('Should send a dollar sign in the path as it is with Dio', () {
      final result = generateRequests(
        openApiPaths(
          r'{ "/odata/$count": { "get": { "responses": { "200": { "description": "ok" } } } } }',
        ),
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          httpClient: HttpClientType.dio,
        ),
      );

      expect(result, contains(r"request<dynamic>('/odata/\$count', "));
    });

    test('Should start a new comment line at a lone carriage return', () {
      final result = generateRequests(
        openApiPaths(
          r'{ "/pets": { "get": { "summary": "One\rTwo", "responses": { "200": { "description": "ok" } } } } }',
        ),
      );

      expect(result, contains('///One\n///Two\n'));
    });

    test('Should keep a multiline description in a raw multiline string', () {
      final result = generateRequests(_spec);

      expect(
        result,
        contains("description: '''Lists pets.\nOne page at a time.''',"),
      );
    });
  });
}

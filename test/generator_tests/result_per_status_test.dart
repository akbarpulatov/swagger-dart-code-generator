import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_files_generator.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _schemas = '''
{
  "schemas": {
    "Pet": { "type": "object", "properties": { "name": { "type": "string" } } },
    "Ticket": { "type": "object", "properties": { "token": { "type": "string" } } },
    "Problem": { "type": "object", "properties": { "title": { "type": "string" } } },
    "MaybePet": { "type": "object", "nullable": true, "properties": { "name": { "type": "string" } } },
    "PetList": { "type": "array", "items": { "\$ref": "#/components/schemas/Pet" } },
    "Shape": {
      "oneOf": [{ "\$ref": "#/components/schemas/Pet" }, { "\$ref": "#/components/schemas/Ticket" }]
    }
  },
  "responses": {
    "NotFound": {
      "description": "not found",
      "content": {
        "application/json": {
          "schema": { "type": "object", "properties": { "reason": { "type": "string" } } }
        }
      }
    },
    "PetFound": {
      "description": "the pet",
      "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Pet" } } }
    },
    "Unauthorized": {
      "description": "not signed in",
      "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Problem" } } }
    },
    "Problems": {
      "description": "problems",
      "content": {
        "application/json": {
          "schema": { "type": "array", "items": { "\$ref": "#/components/schemas/Problem" } }
        }
      }
    },
    "Rows": {
      "description": "rows",
      "content": {
        "application/json": {
          "schema": { "type": "array", "items": { "type": "object", "properties": { "id": { "type": "string" } } } }
        }
      }
    },
    "Count": {
      "description": "count",
      "content": { "application/json": { "schema": { "type": "integer" } } }
    },
    "Gone": { "description": "gone" }
  }
}
''';

String _shared(String name) => '{ "\$ref": "#/components/responses/$name" }';

GeneratorOptions _options({
  bool resultPerStatus = true,
  HttpClientType httpClient = HttpClientType.chopper,
  bool withConverter = true,
  bool generateFirstSucceedResponse = true,
  bool generateDocComments = false,
  bool servicePerTag = false,
  String modelPostfix = '',
  String customReturnType = '',
  List<String> includeTags = const [],
  List<ResponseOverrideValueMap> responseOverrideValueMap = const [],
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    resultPerStatus: resultPerStatus,
    httpClient: httpClient,
    withConverter: withConverter,
    generateFirstSucceedResponse: generateFirstSucceedResponse,
    generateDocComments: generateDocComments,
    servicePerTag: servicePerTag,
    modelPostfix: modelPostfix,
    customReturnType: customReturnType,
    includeTags: includeTags,
    responseOverrideValueMap: responseOverrideValueMap,
  );
}

String _json(String schema) =>
    '{ "description": "ok", "content": { "application/json": { "schema": $schema } } }';

String _ref(String name) => _json('{ "\$ref": "#/components/schemas/$name" }');

/// The `Pets` service of a GET /pets operation with the given responses.
String _getPets(String responses, {GeneratorOptions? options}) {
  return generateRequests(
    openApiPaths('''
{
  "/pets": {
    "get": { "responses": $responses }
  }
}
''', components: _schemas),
    options: options ?? _options(),
  );
}

void main() {
  group('Without result_per_status', () {
    test('Should return the response of the success type', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "404": ${_ref('Problem')} }',
        options: _options(resultPerStatus: false),
      );

      expect(result, containsCode('Future<chopper.Response<Pet>> petsGet() {'));
      expect(result, isNot(contains(r'$Result')));
      expect(result, isNot(contains('_chopperDecodeBody')));
    });

    test('Should read the option from build.yaml', () {
      final options = GeneratorOptions.fromJson({
        'input_folder': '',
        'output_folder': '',
        'result_per_status': true,
      });

      expect(options.resultPerStatus, isTrue);
      expect(options.toJson()['result_per_status'], isTrue);
    });
  });

  group('Result classes', () {
    test('Should generate a sealed result with a variant per status', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "404": ${_ref('Problem')} }',
      );

      expect(
        result,
        containsCode(r'''
sealed class PetsGet$Result {
  const PetsGet$Result(this.response);

  final chopper.Response response;
}

final class PetsGet$200 extends PetsGet$Result {
  const PetsGet$200(super.response, this.value);

  final Pet value;
}

final class PetsGet$404 extends PetsGet$Result {
  const PetsGet$404(super.response, this.value);

  final Problem value;
}
'''),
      );
    });

    test('Should give a response without a body no value', () {
      final result = _getPets('{ "204": { "description": "deleted" } }');

      expect(
        result,
        containsCode(r'''
final class PetsGet$204 extends PetsGet$Result {
  const PetsGet$204(super.response);
}
'''),
      );
    });

    test('Should add a Default variant without a value', () {
      final result = _getPets('{ "200": ${_ref('Pet')} }');

      expect(
        result,
        containsCode(r'''
final class PetsGet$Default extends PetsGet$Result {
  const PetsGet$Default(super.response);
}
'''),
      );
    });

    test('Should give the Default variant the body of a declared default', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "default": ${_ref('Problem')} }',
      );

      // Null when the body does not fit.
      expect(
        result,
        containsCode(r'''
final class PetsGet$Default extends PetsGet$Result {
  const PetsGet$Default(super.response, this.value);

  final Problem? value;
}
'''),
      );
    });

    test('Should not make a nullable default value nullable again', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "default": ${_ref('MaybePet')} }',
      );

      expect(result, containsCode('final MaybePet? value;'));
      expect(result, isNot(contains('MaybePet??')));
    });

    test('Should match exact codes first, then ranges, then the rest', () {
      final result = _getPets(
        '{ "default": ${_ref('Problem')}, "4xx": ${_ref('Problem')}, "404": ${_ref('Problem')} }',
      );

      expect(
        result,
        containsCode(r'''
return switch ($response.statusCode) {
  404 => PetsGet$404($response, await _chopperDecodeBody<Problem, Problem>(this.client, $response)),
  >= 400 && < 500 => PetsGet$4XX($response, await _chopperDecodeBody<Problem, Problem>(this.client, $response)),
  _ => PetsGet$Default($response, await _chopperDecodeBody<Problem, Problem>(this.client, $response)),
};
'''),
      );
    });

    test('Should give keys that are no status no variant', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "2000": ${_ref('Problem')} }',
      );

      expect(result, isNot(contains(r'PetsGet$2000')));
    });

    test('Should write the description of a response as doc comment', () {
      final result = _getPets(
        '{ "404": { "description": "No such pet" } }',
        options: _options(generateDocComments: true),
      );

      expect(
        result,
        containsCode(r'''
/// No such pet
final class PetsGet$404 extends PetsGet$Result {
'''),
      );
    });

    test('Should name the classes like the inline response class', () {
      final result = generateRequests(
        openApiPaths('''
{
  "/pets/{id}": {
    "get": {
      "responses": {
        "200": ${_json('{ "type": "object", "properties": { "name": { "type": "string" } } }')}
      }
    }
  }
}
'''),
        options: _options(),
      );

      expect(result, containsCode(r'final PetsIdGet$Response value;'));
      expect(result, containsCode(r'Future<PetsIdGet$Result> petsIdGet('));
    });
  });

  group('Chopper methods', () {
    test('Should return the result from an async public method', () {
      final result = _getPets('{ "200": ${_ref('Pet')} }');

      expect(
        result,
        containsCode(r'''
Future<PetsGet$Result> petsGet() async {
  generatedMapping.putIfAbsent(Pet, () => Pet.fromJsonFactory);

  final $response = await _petsGet();
'''),
      );
    });

    test('Should keep the private method on the response of any type', () {
      final result = _getPets('{ "200": ${_ref('Pet')} }');

      expect(result, containsCode('Future<chopper.Response> _petsGet('));
    });

    test('Should decode a body with the converter of the client', () {
      final result = _getPets('{ "200": ${_ref('Pet')} }');

      expect(
        result,
        containsCode(
          r'200 => PetsGet$200($response, await _chopperDecodeBody<Pet, Pet>(this.client, $response)),',
        ),
      );
    });

    test('Should write the decode helper once', () {
      final result = generateRequests(
        openApiPaths('''
{
  "/pets": {
    "get": { "responses": { "200": ${_ref('Pet')} } },
    "post": { "responses": { "201": ${_ref('Pet')} } }
  }
}
''', components: _schemas),
        options: _options(),
      );

      expect(
        'Future<ResultType> _chopperDecodeBody'.allMatches(result),
        hasLength(1),
      );
    });

    test('Should pass serialized parameters to the private method', () {
      final result = generateRequests(
        openApiPaths('''
{
  "/pets": {
    "get": {
      "parameters": [{ "name": "session", "in": "cookie", "schema": { "type": "string" } }],
      "responses": { "204": { "description": "ok" } }
    }
  }
}
'''),
        options: _options(),
      );

      expect(
        result,
        containsCode(
          r"final $response = await _petsGet(cookie: _$cookieHeader(",
        ),
      );
      expect(result, containsCode(r'204 => PetsGet$204($response),'));
    });

    test('Should decode with the given converter without with_converter', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')} }',
        options: _options(withConverter: false),
      );

      expect(result, isNot(contains('generatedMapping')));
      expect(
        result,
        containsCode(
          'await _chopperDecodeBody<Pet, Pet>(this.client, \$response)',
        ),
      );
    });

    test('Should ignore custom_return_type', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')} }',
        options: _options(customReturnType: 'MyResult'),
      );

      expect(result, containsCode(r'Future<PetsGet$Result> petsGet() async {'));
      expect(result, containsCode('Future<chopper.Response> _petsGet('));
    });
  });

  group('Dio methods', () {
    final dio = _options(httpClient: HttpClientType.dio);

    test('Should decode the body of the status in the public method', () {
      final result = _getPets('{ "200": ${_ref('Pet')} }', options: dio);

      expect(
        result,
        containsCode(r'''
final $response = await _petsGet(cancelToken: cancelToken, options: options);

// A body that does not fit the type declared for its status gives
// PetsGet$Default, as an undeclared status does.
try {
  return switch ($response.statusCode) {
    200 => PetsGet$200($response, _dioDecodeBody<Pet, Pet>($response)),
    _ => PetsGet$Default($response),
  };
} catch (_) {
  return PetsGet$Default($response);
}
'''),
      );
    });

    test('Should return the response of any status from the private method', () {
      final result = _getPets('{ "200": ${_ref('Pet')} }', options: dio);

      expect(result, containsCode('Future<dio.Response<dynamic>> _petsGet('));
      expect(
        result,
        containsCode(
          "return _dioResponseOfAnyStatus(this.client.request<dynamic>('/pets',",
        ),
      );
    });

    test('Should match a range on the nullable status code', () {
      final result = _getPets('{ "5XX": ${_ref('Problem')} }', options: dio);

      expect(result, containsCode(r'int() && >= 500 && < 600 => PetsGet$5XX('));
    });

    test('Should give the result the Dio response', () {
      final result = _getPets('{ "200": ${_ref('Pet')} }', options: dio);

      expect(result, containsCode('final dio.Response response;'));
    });

    test('Should write the helpers of the results', () {
      final result = _getPets('{ "200": ${_ref('Pet')} }', options: dio);

      expect(
        result,
        contains('Future<dio.Response<dynamic>> _dioResponseOfAnyStatus('),
      );
      expect(result, contains('ResultType _dioDecodeBody<ResultType, Item>('));
      expect(
        result,
        contains(
          'dio.Response<ResultType> _dioDecodeResponse<ResultType, Item>(',
        ),
      );
    });

    test('Should keep the response type of the return type', () {
      final result = _getPets(
        '{ "200": ${_json('{ "type": "string" }')}, "404": ${_ref('Problem')} }',
        options: dio,
      );

      expect(result, contains('responseType: dio.ResponseType.plain'));
      expect(
        result,
        containsCode(
          r'404 => PetsGet$404($response, _dioDecodeBody<Problem, Problem>($response)),',
        ),
      );
    });

    test('Should ignore custom_return_type', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')} }',
        options: _options(
          httpClient: HttpClientType.dio,
          customReturnType: 'Future',
        ),
      );

      expect(result, containsCode(r'Future<PetsGet$Result> petsGet('));
      expect(result, containsCode('Future<dio.Response<dynamic>> _petsGet('));
    });
  });

  group('Value types', () {
    test('Should type a list of models with its item type', () {
      final result = _getPets(
        '{ "404": ${_json('{ "type": "array", "items": { "\$ref": "#/components/schemas/Pet" } }')} }',
      );

      expect(result, containsCode('final List<Pet> value;'));
      expect(result, containsCode('_chopperDecodeBody<List<Pet>, Pet>('));
    });

    test('Should decode a list typedef with its item type', () {
      final result = _getPets(
        '{ "200": ${_ref('Problem')}, "404": ${_ref('PetList')} }',
      );

      expect(result, containsCode('final PetList value;'));
      expect(result, containsCode('_chopperDecodeBody<PetList, Pet>('));
    });

    test('Should type a basic type', () {
      final result = _getPets('{ "503": ${_json('{ "type": "string" }')} }');

      expect(result, containsCode('final String value;'));
      expect(result, containsCode('_chopperDecodeBody<String, String>('));
    });

    test('Should type a nullable schema as nullable', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "404": ${_ref('MaybePet')} }',
      );

      expect(result, containsCode('final MaybePet? value;'));
    });

    test('Should type a union', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "409": ${_ref('Shape')} }',
      );

      expect(result, containsCode('final Shape value;'));
      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(Shape, () => Shape.fromJsonFactory);',
        ),
      );
    });

    test('Should type a component response with its class', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "404": { "\$ref": "#/components/responses/NotFound" } }',
      );

      expect(result, containsCode(r'final NotFound$Response value;'));
    });

    test('Should keep the inline class of the return type', () {
      final result = _getPets(
        '{ "200": ${_json('{ "type": "object", "properties": { "name": { "type": "string" } } }')} }',
      );

      expect(result, containsCode(r'final PetsGet$Response value;'));
    });

    test('Should type an inline object of another status as decoded JSON', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "409": ${_json('{ "type": "object", "properties": { "reason": { "type": "string" } } }')} }',
      );

      expect(result, containsCode('final Map<String, dynamic> value;'));
      expect(result, isNot(contains('putIfAbsent(Map')));
    });

    test(
      'Should type an inline array of objects of another status as decoded JSON',
      () {
        final result = _getPets(
          '{ "200": ${_ref('Pet')}, "409": ${_json('{ "type": "array", "items": { "type": "object", "properties": { "id": { "type": "string" } } } }')} }',
        );

        expect(result, containsCode('final List<Map<String, dynamic>> value;'));
        expect(
          result,
          containsCode(
            '_chopperDecodeBody<List<Map<String, dynamic>>, Map<String, dynamic>>(',
          ),
        );
        expect(result, isNot(contains(r'$Item')));
      },
    );

    test('Should type an allOf with a title of another status as decoded JSON', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "409": ${_json('{ "title": "Conflict", "allOf": [{ "\$ref": "#/components/schemas/Problem" }] }')} }',
      );

      expect(
        result,
        containsCode(
          r'PetsGet$409($response, await _chopperDecodeBody<Map<String, dynamic>,',
        ),
      );
    });
  });

  group('Swagger 2', () {
    String getPets(String responses) {
      return generateRequests(
        swaggerPaths(
          '''
{
  "/pets": {
    "get": { "responses": $responses }
  }
}
''',
          definitions:
              '{ "Pet": { "type": "object", "properties": { "name": { "type": "string" } } } }',
        ),
        options: _options(),
      );
    }

    test('Should type the schema of an error response', () {
      final result = getPets(
        '{ "200": { "description": "ok" }, "404": { "description": "no", "schema": { "\$ref": "#/definitions/Pet" } } }',
      );

      expect(result, containsCode(r'final Pet value;'));
      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(Pet, () => Pet.fromJsonFactory);',
        ),
      );
    });

    test('Should type an inline object of another status as decoded JSON', () {
      final result = getPets(
        '{ "200": { "description": "ok", "schema": { "\$ref": "#/definitions/Pet" } }, "410": { "description": "gone", "schema": { "type": "object", "properties": { "since": { "type": "string" } } } } }',
      );

      expect(
        result,
        containsCode(
          r'PetsGet$410($response, await _chopperDecodeBody<Map<String, dynamic>,',
        ),
      );
    });

    test('Should give the variant of a success description the return type', () {
      final result = getPets(
        '{ "default": { "description": "default response", "schema": { "\$ref": "#/definitions/Pet" } } }',
      );

      expect(
        result,
        containsCode(
          r'_ => PetsGet$Default($response, await _chopperDecodeBody<Pet, Pet>(',
        ),
      );
    });
  });

  group('Shared responses', () {
    test('Should type a shared response like its body', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "401": ${_shared('Unauthorized')} }',
      );

      expect(result, containsCode('final Problem value;'));
      expect(
        result,
        containsCode(
          r'401 => PetsGet$401($response, await _chopperDecodeBody<Problem, Problem>(this.client, $response)),',
        ),
      );
      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(Problem, () => Problem.fromJsonFactory);',
        ),
      );
    });

    test('Should type a shared list response with its item type', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "409": ${_shared('Problems')} }',
      );

      expect(result, containsCode('final List<Problem> value;'));
      expect(
        result,
        containsCode('_chopperDecodeBody<List<Problem>, Problem>('),
      );
      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(Problem, () => Problem.fromJsonFactory);',
        ),
      );
    });

    test('Should type a shared response of a basic type', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "429": ${_shared('Count')} }',
      );

      expect(result, containsCode('final int value;'));
    });

    test('Should type an object in a shared response with its class', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "404": ${_shared('NotFound')} }',
      );

      expect(result, containsCode(r'final NotFound$Response value;'));
      expect(
        result,
        containsCode(
          r'generatedMapping.putIfAbsent(NotFound$Response, () => NotFound$Response.fromJsonFactory);',
        ),
      );
    });

    test('Should type an array of objects in a shared response as JSON', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "409": ${_shared('Rows')} }',
      );

      expect(result, containsCode('final List<Map<String, dynamic>> value;'));
      expect(result, isNot(contains(r'$Item')));
    });

    test('Should give a shared response without a body no value', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "410": ${_shared('Gone')}, "418": ${_shared('Missing')} }',
      );

      expect(result, containsCode(r'const PetsGet$410(super.response);'));
      expect(result, containsCode(r'const PetsGet$418(super.response);'));
    });

    test('Should type a shared response of the return type like its body', () {
      final result = _getPets(
        '{ "200": ${_shared('PetFound')}, "401": ${_shared('Unauthorized')} }',
      );

      expect(result, containsCode('final Pet value;'));
      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(Pet, () => Pet.fromJsonFactory);',
        ),
      );
    });

    test('Should keep an overridden type of a shared response', () {
      final result = _getPets(
        '{ "200": ${_shared('PetFound')} }',
        options: _options(
          responseOverrideValueMap: [
            ResponseOverrideValueMap(
              url: '/pets',
              method: 'get',
              overriddenValue: 'Map<String, int>',
            ),
          ],
        ),
      );

      expect(result, containsCode('final Map<String, int> value;'));
    });

    test('Should decode a shared response with Dio', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "401": ${_shared('Unauthorized')} }',
        options: _options(httpClient: HttpClientType.dio),
      );

      expect(
        result,
        containsCode(
          r'401 => PetsGet$401($response, _dioDecodeBody<Problem, Problem>($response)),',
        ),
      );
    });

    group('Swagger 2', () {
      String getPets(String responses, {bool resultPerStatus = true}) {
        return generateRequests('''
{
  "swagger": "2.0",
  "paths": {
    "/pets": {
      "get": { "responses": $responses }
    }
  },
  "responses": {
    "Broken": { "description": "broken", "schema": { "\$ref": "#/definitions/Pet" } },
    "Pets": { "description": "pets", "schema": { "type": "array", "items": { "\$ref": "#/definitions/Pet" } } },
    "Gone": { "description": "gone", "schema": { "type": "object", "properties": { "since": { "type": "string" } } } },
    "NotFound": { "description": "not found" }
  },
  "definitions": {
    "Pet": { "type": "object", "properties": { "name": { "type": "string" } } }
  }
}
''', options: _options(resultPerStatus: resultPerStatus));
      }

      test('Should type a shared response like its schema', () {
        final result = getPets(
          '{ "200": { "description": "ok" }, "500": { "\$ref": "#/responses/Broken" } }',
        );

        expect(result, containsCode('final Pet value;'));
        expect(
          result,
          contains(
            'generatedMapping.putIfAbsent(Pet, () => Pet.fromJsonFactory);',
          ),
        );
      });

      test('Should type a shared list response with its item type', () {
        final result = getPets('{ "200": { "\$ref": "#/responses/Pets" } }');

        expect(result, containsCode('final List<Pet> value;'));
        expect(result, containsCode('_chopperDecodeBody<List<Pet>, Pet>('));
      });

      test('Should type an object in a shared response as decoded JSON', () {
        final result = getPets(
          '{ "200": { "description": "ok" }, "410": { "\$ref": "#/responses/Gone" } }',
        );

        expect(
          result,
          containsCode(
            r'PetsGet$410($response, await _chopperDecodeBody<Map<String, dynamic>,',
          ),
        );
      });

      test('Should give a shared response without a schema no value', () {
        final result = getPets(
          '{ "200": { "description": "ok" }, "404": { "\$ref": "#/responses/NotFound" }, "418": { "\$ref": "#/responses/Missing" } }',
        );

        expect(result, containsCode(r'const PetsGet$404(super.response);'));
        expect(result, containsCode(r'const PetsGet$418(super.response);'));
      });

      test('Should not change the output without result_per_status', () {
        final result = getPets(
          '{ "200": { "\$ref": "#/responses/Broken" } }',
          resultPerStatus: false,
        );

        expect(
          result,
          containsCode('Future<chopper.Response<Object>> petsGet()'),
        );
      });
    });

    group('Pruning', () {
      Map<String, String> generate({required bool resultPerStatus}) {
        return generateSwaggerFiles(
          specContents: '''
{
  "swagger": "2.0",
  "paths": {
    "/pets": {
      "get": { "responses": { "200": { "description": "ok" }, "500": { "\$ref": "#/responses/Broken" } } }
    }
  },
  "responses": {
    "Broken": { "description": "broken", "schema": { "\$ref": "#/definitions/Problem" } }
  },
  "definitions": {
    "Problem": { "type": "object", "properties": { "title": { "type": "string" } } }
  }
}
''',
          fileName: 'pets.json',
          options: GeneratorOptions(
            inputFolder: '',
            outputFolder: '',
            resultPerStatus: resultPerStatus,
            pruneUnusedModels: true,
          ),
        );
      }

      test('Should keep the model of a Swagger 2 shared response', () {
        final files = generate(resultPerStatus: true);

        expect(files['pets.swagger.dart'], contains('class Problem {'));
      });

      test('Should prune it as before without result_per_status', () {
        final files = generate(resultPerStatus: false);

        expect(files['pets.swagger.dart'], isNot(contains('class Problem {')));
      });
    });
  });

  group('Bodies that do not fit', () {
    test('Should give the Default variant without a value', () {
      final result = _getPets('{ "200": ${_ref('Pet')} }');

      expect(
        result,
        containsCode(r'''
try {
  return switch ($response.statusCode) {
    200 => PetsGet$200($response, await _chopperDecodeBody<Pet, Pet>(this.client, $response)),
    _ => PetsGet$Default($response),
  };
} catch (_) {
  return PetsGet$Default($response);
}
'''),
      );
    });

    test('Should give a declared Default variant a null value', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "default": ${_ref('Problem')} }',
      );

      expect(
        result,
        containsCode(r'''
} catch (_) {
  return PetsGet$Default($response, null);
}
'''),
      );
    });

    test('Should not catch when no variant decodes a body', () {
      final result = _getPets(
        '{ "204": { "description": "deleted" }, "404": { "description": "no" } }',
      );

      expect(result, isNot(contains('try {')));
      expect(
        result,
        containsCode(r'''
final $response = await _petsGet();

return switch ($response.statusCode) {
'''),
      );
    });

    test('Should keep a dynamic default value as it is', () {
      final result = generateRequests(
        swaggerPaths('''
{
  "/pets": {
    "get": {
      "responses": {
        "default": { "description": "default response", "schema": { "type": "string" } }
      }
    }
  }
}
'''),
        options: _options(
          responseOverrideValueMap: [
            ResponseOverrideValueMap(
              url: '/pets',
              method: 'get',
              overriddenValue: 'dynamic',
            ),
          ],
        ),
      );

      expect(result, containsCode('final dynamic value;'));
    });
  });

  group('With other options', () {
    test('Should type every success without generate_first_succeed_response', () {
      final result = _getPets(
        '{ "200": ${_json('{ "type": "object", "properties": { "name": { "type": "string" } } }')}, "202": ${_ref('Ticket')} }',
        options: _options(generateFirstSucceedResponse: false),
      );

      expect(
        result,
        containsCode(
          r'PetsGet$200($response, await _chopperDecodeBody<Map<String, dynamic>,',
        ),
      );
      expect(
        result,
        containsCode(
          r'PetsGet$202($response, await _chopperDecodeBody<Ticket, Ticket>(',
        ),
      );
    });

    test(
      'Should give the overridden type to the response of the return type',
      () {
        final result = _getPets(
          '{ "200": ${_ref('Pet')}, "404": ${_ref('Problem')} }',
          options: _options(
            responseOverrideValueMap: [
              ResponseOverrideValueMap(
                url: '/pets',
                method: 'get',
                overriddenValue: 'Map<String, int>',
              ),
            ],
          ),
        );

        expect(result, containsCode('final Map<String, int> value;'));
        expect(result, containsCode('final Problem value;'));
      },
    );

    test('Should not use an overridden type without a success response', () {
      final result = _getPets(
        '{ "404": ${_ref('Problem')} }',
        options: _options(
          responseOverrideValueMap: [
            ResponseOverrideValueMap(
              url: '/pets',
              method: 'get',
              overriddenValue: 'Map<String, int>',
            ),
          ],
        ),
      );

      expect(result, isNot(contains('Map<String, int>')));
      expect(result, containsCode('final Problem value;'));
    });

    test('Should add model_postfix to the value types', () {
      final result = _getPets(
        '{ "200": ${_ref('Pet')}, "404": ${_ref('Problem')} }',
        options: _options(modelPostfix: 'Dto'),
      );

      expect(result, containsCode('final PetDto value;'));
      expect(result, containsCode('final ProblemDto value;'));
      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(ProblemDto, () => ProblemDto.fromJsonFactory);',
        ),
      );
    });

    test('Should write the result classes once with service_per_tag', () {
      final result = generateRequests(
        openApiPaths('''
{
  "/pets": {
    "get": { "tags": ["pets"], "responses": { "200": ${_ref('Pet')} } }
  },
  "/stores": {
    "get": { "responses": { "204": { "description": "ok" } } }
  }
}
''', components: _schemas),
        options: _options(servicePerTag: true),
      );

      expect(
        result,
        containsCode(r'abstract class PetsPets extends ChopperService'),
      );
      expect(r'sealed class PetsGet$Result'.allMatches(result), hasLength(1));
      expect(r'sealed class StoresGet$Result'.allMatches(result), hasLength(1));
    });

    test('Should write no result of an operation left out by include_tags', () {
      final result = generateRequests(
        openApiPaths('''
{
  "/pets": {
    "get": { "tags": ["pets"], "responses": { "200": ${_ref('Pet')} } }
  },
  "/stores": {
    "get": { "tags": ["stores"], "responses": { "204": { "description": "ok" } } }
  }
}
''', components: _schemas),
        options: _options(includeTags: ['pets']),
      );

      expect(result, contains(r'sealed class PetsGet$Result'));
      expect(result, isNot(contains(r'StoresGet$Result')));
    });

    test('Should write the results into the file of the service', () {
      final files = generateSwaggerFiles(
        specContents: openApiPaths(
          '{ "/pets": { "get": { "responses": { "200": ${_ref('Pet')} } } } }',
          components: _schemas,
        ),
        fileName: 'pets.json',
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          resultPerStatus: true,
          separateModels: true,
        ),
      );

      expect(
        files['pets.swagger.dart'],
        contains(r'sealed class PetsGet$Result'),
      );
      expect(files['pets.models.swagger.dart'], isNot(contains(r'$Result')));
    });

    test('Should keep a model that only an error response uses when pruning', () {
      final files = generateSwaggerFiles(
        specContents: openApiPaths(
          '{ "/pets": { "get": { "responses": { "200": ${_ref('Pet')}, "404": ${_ref('Problem')} } } } }',
          components: _schemas,
        ),
        fileName: 'pets.json',
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          resultPerStatus: true,
          pruneUnusedModels: true,
        ),
      );

      expect(files['pets.swagger.dart'], contains('class Problem {'));
      expect(files['pets.swagger.dart'], isNot(contains('class MaybePet {')));
    });
  });
}

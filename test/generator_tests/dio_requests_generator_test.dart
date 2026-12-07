import 'package:swagger_dart_code_generator/src/code_generators/swagger_additions_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

const _openApi3Service = '''
{
  "openapi": "3.0.0",
  "info": { "title": "Pets", "version": "1.0.0" },
  "paths": {
    "/pets/{pet-id}": {
      "get": {
        "operationId": "getPet",
        "tags": ["pets"],
        "parameters": [
          { "name": "pet-id", "in": "path", "required": true, "schema": { "type": "integer" } },
          { "name": "since", "in": "query", "schema": { "type": "string", "format": "date-time" } },
          { "name": "X-Trace", "in": "header", "schema": { "type": "string" } }
        ],
        "responses": {
          "200": {
            "description": "ok",
            "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Pet" } } }
          }
        }
      },
      "put": {
        "operationId": "updatePet",
        "parameters": [
          { "name": "pet-id", "in": "path", "required": true, "schema": { "type": "integer" } }
        ],
        "requestBody": {
          "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Pet" } } }
        },
        "responses": { "204": { "description": "no content" } }
      }
    },
    "/pets": {
      "get": {
        "operationId": "listPets",
        "responses": {
          "200": {
            "description": "ok",
            "content": {
              "application/json": {
                "schema": { "type": "array", "items": { "\$ref": "#/components/schemas/Pet" } }
              }
            }
          }
        }
      },
      "post": {
        "operationId": "uploadPets",
        "requestBody": {
          "content": {
            "multipart/form-data": {
              "schema": {
                "type": "object",
                "required": ["cover"],
                "properties": {
                  "files": { "type": "array", "items": { "type": "string", "format": "binary" } },
                  "cover": { "type": "string", "format": "binary" },
                  "title": { "type": "string" }
                }
              }
            }
          }
        },
        "responses": { "204": { "description": "no content" } }
      }
    },
    "/pets/model": {
      "post": {
        "operationId": "uploadModel",
        "requestBody": {
          "content": { "multipart/form-data": { "schema": { "\$ref": "#/components/schemas/Pet" } } }
        },
        "responses": { "204": { "description": "no content" } }
      }
    },
    "/login": {
      "post": {
        "operationId": "login",
        "requestBody": {
          "content": {
            "application/x-www-form-urlencoded": {
              "schema": { "type": "object", "properties": { "user": { "type": "string" } } }
            }
          }
        },
        "responses": {
          "200": { "description": "ok", "content": { "text/plain": { "schema": { "type": "string" } } } }
        }
      }
    },
    "/time": {
      "get": {
        "operationId": "getTime",
        "responses": {
          "200": {
            "description": "ok",
            "content": { "application/json": { "schema": { "type": "string", "format": "date-time" } } }
          }
        }
      }
    },
    "/numbers": {
      "get": {
        "operationId": "getNumbers",
        "responses": {
          "200": {
            "description": "ok",
            "content": {
              "application/json": { "schema": { "type": "array", "items": { "type": "integer" } } }
            }
          }
        }
      }
    },
    "/conflicts": {
      "get": {
        "operationId": "conflicts",
        "parameters": [
          { "name": "options", "in": "query", "schema": { "type": "string" } },
          { "name": "cancelToken", "in": "query", "schema": { "type": "string" } },
          { "name": "dio", "in": "query", "schema": { "type": "string" } }
        ],
        "responses": { "204": { "description": "no content" } }
      }
    }
  },
  "components": {
    "schemas": {
      "Pet": {
        "type": "object",
        "properties": { "id": { "type": "integer" }, "name": { "type": "string" } }
      }
    }
  }
}
''';

const _swagger2FormDataService = '''
{
  "swagger": "2.0",
  "info": { "title": "Forms", "version": "1.0.0" },
  "host": "example.com",
  "basePath": "/v1",
  "paths": {
    "/upload": {
      "post": {
        "operationId": "upload",
        "consumes": ["multipart/form-data"],
        "parameters": [
          { "name": "file", "in": "formData", "type": "file" },
          { "name": "note", "in": "formData", "type": "string" }
        ],
        "responses": { "200": { "description": "ok" } }
      }
    },
    "/form": {
      "post": {
        "operationId": "form",
        "consumes": ["application/x-www-form-urlencoded"],
        "parameters": [{ "name": "name", "in": "formData", "type": "string" }],
        "responses": { "200": { "description": "ok" } }
      }
    },
    "/json-form": {
      "post": {
        "operationId": "jsonForm",
        "parameters": [{ "name": "name", "in": "formData", "type": "string" }],
        "responses": { "200": { "description": "ok" } }
      }
    }
  }
}
''';

GeneratorOptions _dioOptions({
  bool includeNullQueryVars = false,
  bool withBaseUrl = true,
  bool addBasePathToRequests = false,
  bool withConverter = true,
  bool buildOnlyModels = false,
  bool overrideToString = true,
  String customReturnType = '',
}) => GeneratorOptions(
  inputFolder: '',
  outputFolder: '',
  httpClient: HttpClientType.dio,
  includeNullQueryVars: includeNullQueryVars,
  withBaseUrl: withBaseUrl,
  addBasePathToRequests: addBasePathToRequests,
  withConverter: withConverter,
  buildOnlyModels: buildOnlyModels,
  overrideToString: overrideToString,
  customReturnType: customReturnType,
);

String _generate(
  GeneratorOptions options, {
  String spec = _openApi3Service,
  String className = 'PetsService',
}) {
  final result = SwaggerRequestsGenerator(options).generate(
    swaggerRoot: SwaggerRoot.parse(spec),
    className: className,
    fileName: 'pets_service',
    allEnums: [],
  );

  // The builder formats the code later, compare without whitespace.
  return _compact(result);
}

String _compact(String code) => code.replaceAll(RegExp(r'\s+'), '');

Matcher containsCode(String code) => contains(_compact(code));

void main() {
  group('http_client option', () {
    test('Should default to chopper', () {
      final options = GeneratorOptions.fromJson({
        'input_folder': '',
        'output_folder': '',
      });

      expect(options.httpClient, HttpClientType.chopper);
    });

    test('Should parse chopper and dio', () {
      for (final type in HttpClientType.values) {
        final options = GeneratorOptions.fromJson({
          'input_folder': '',
          'output_folder': '',
          'http_client': type.name,
        });

        expect(options.httpClient, type);
        expect(options.toJson()['http_client'], type.name);
      }
    });

    test('Should fail on unsupported value', () {
      expect(
        () => GeneratorOptions.fromJson({
          'input_folder': '',
          'output_folder': '',
          'http_client': 'retrofit',
        }),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'http_client')
              .having((e) => e.message, 'message', contains('chopper, dio')),
        ),
      );
    });
  });

  group('Dio requests generator', () {
    test('Should generate concrete class with create method', () {
      final result = _generate(_dioOptions());

      expect(result, containsCode('// SwaggerDioGenerator'));
      expect(result, containsCode('class PetsService {'));
      expect(result, containsCode('PetsService(this.client);'));
      expect(result, containsCode('final dio.Dio client;'));
      expect(
        result,
        containsCode(
          'static PetsService create({ dio.Dio? client, Uri? baseUrl, '
          'List<dio.Interceptor>? interceptors, })',
        ),
      );
      expect(result, containsCode('return PetsService(client);'));
      expect(
        result,
        containsCode(
          "dio.Dio(dio.BaseOptions(baseUrl: (baseUrl ?? Uri.parse('http://')).toString()));",
        ),
      );
      expect(
        result,
        containsCode(
          'newClient.interceptors.addAll(interceptors ?? const []);',
        ),
      );
      expect(result, isNot(containsCode('ChopperApi')));
      expect(result, isNot(containsCode('ChopperService')));
      expect(result, isNot(containsCode('@GET')));
      expect(result, isNot(containsCode('chopper.')));
    });

    test('Should use baseUrl parameter only without with_base_url', () {
      final result = _generate(_dioOptions(withBaseUrl: false));

      expect(
        result,
        containsCode("dio.BaseOptions(baseUrl: baseUrl?.toString() ?? '')"),
      );
    });

    test('Should return dio responses', () {
      final result = _generate(_dioOptions());

      expect(result, containsCode('Future<dio.Response<Pet>> petsPetIdGet('));
      expect(result, containsCode('Future<dio.Response<Pet>> _petsPetIdGet('));
      expect(
        result,
        containsCode('Future<dio.Response<dynamic>> petsPetIdPut('),
      );
      expect(result, containsCode('Future<dio.Response<List<Pet>>> petsGet('));
      expect(
        result,
        containsCode('_dioDecodeResponse<List<Pet>, Pet>(\$response)'),
      );
      expect(result, containsCode('_dioDecodeResponse<Pet, Pet>(\$response)'));
      expect(
        result,
        containsCode('_dioDecodeResponse<dynamic, dynamic>(\$response)'),
      );
    });

    test('Should request plain text and bytes when needed', () {
      final result = _generate(_dioOptions());

      expect(result, containsCode('Future<dio.Response<String>> loginPost('));
      expect(
        result,
        containsCode(
          "contentType: 'application/x-www-form-urlencoded', "
          'responseType: dio.ResponseType.plain',
        ),
      );
      expect(result, containsCode('Future<dio.Response<DateTime>> timeGet('));
      expect(
        result,
        containsCode('_dioDecodeResponse<DateTime, DateTime>(\$response)'),
      );
      expect(
        result,
        containsCode('Future<dio.Response<List<int>>> numbersGet('),
      );
      expect(result, containsCode('responseType: dio.ResponseType.bytes'));
      expect(
        result,
        containsCode('_dioDecodeResponse<List<int>, int>(\$response)'),
      );
    });

    test('Should unwrap data with custom_return_type Future', () {
      final result = _generate(_dioOptions(customReturnType: 'Future'));

      expect(result, containsCode('Future<Pet> petsPetIdGet('));
      expect(result, containsCode('Future<List<Pet>> petsGet('));
      expect(result, containsCode('Future<dynamic> petsPetIdPut('));
      expect(
        result,
        containsCode(
          'return _dioDecodeResponse<Pet, Pet>(\$response).data as Pet;',
        ),
      );
      expect(result, isNot(containsCode('Future<dio.Response')));
    });

    test(
      'Should add cancelToken and options to public and private methods',
      () {
        final result = _generate(_dioOptions());

        expect(
          result,
          containsCode(
            'Future<dio.Response<Pet>> petsPetIdGet({ required int? petId, '
            'DateTime? since, String? xTrace, dio.CancelToken? cancelToken, '
            'dio.Options? options, })',
          ),
        );
        expect(
          result,
          containsCode(
            'return _petsPetIdGet(petId : petId, since : since, '
            'xTrace : xTrace?.toString(), cancelToken : cancelToken, '
            'options : options);',
          ),
        );
        expect(
          result,
          containsCode(
            'Future<dio.Response<Pet>> _petsPetIdGet({ required int? petId, '
            'DateTime? since, String? xTrace, dio.CancelToken? cancelToken, '
            'dio.Options? options, SwaggerMetaData swaggerMetaData = '
            'const SwaggerMetaData(',
          ),
        );
        expect(result, containsCode('}) async {'));
        expect(
          result,
          containsCode(
            'generatedMapping.putIfAbsent(Pet, () => Pet.fromJsonFactory);',
          ),
        );
      },
    );

    test('Should rename generated parameters on conflicts', () {
      final result = _generate(_dioOptions());

      expect(
        result,
        containsCode(
          'conflictsGet({ String? options, String? cancelToken, '
          'String? dio\$, dio.CancelToken? cancelToken\$, '
          'dio.Options? options\$, })',
        ),
      );
      expect(result, containsCode("'options': _dioParameterValue(options)"));
      expect(result, containsCode("'dio': _dioParameterValue(dio\$)"));
      expect(result, containsCode('cancelToken: cancelToken\$,'));
      expect(result, containsCode('_dioRequestOptions(options\$,'));
    });

    test('Should emit path, query, header and metadata', () {
      final result = _generate(_dioOptions());

      expect(
        result,
        containsCode(
          "final \$response = await this.client.request<dynamic>("
          "'/pets/\${Uri.encodeComponent(petId.toString())}', "
          "queryParameters: <String, dynamic>{"
          "if (since != null) 'since': _dioParameterValue(since),}, "
          'cancelToken: cancelToken, '
          "options: _dioRequestOptions(options, method: 'GET', "
          "headers: <String, Object?>{if (xTrace != null) 'X-Trace': xTrace,}, "
          "extra: <String, Object?>{'swaggerMetaData': swaggerMetaData},),);",
        ),
      );
    });

    test('Should keep path placeholders without a parameter', () {
      final result = _generate(
        _dioOptions(),
        spec: '''
{
  "openapi": "3.0.0",
  "paths": {
    "/pets/{petId}": {
      "get": { "operationId": "getPet", "responses": { "200": { "description": "ok" } } }
    }
  }
}
''',
      );

      expect(
        result,
        containsCode("this.client.request<dynamic>('/pets/{petId}',"),
      );
    });

    test('Should keep null query values with include_null_query_vars', () {
      final result = _generate(_dioOptions(includeNullQueryVars: true));

      expect(result, containsCode("'since': _dioParameterValue(since) ?? '',"));
      expect(result, isNot(containsCode('if (since != null)')));
    });

    test('Should send JSON bodies with an explicit content type', () {
      final result = _generate(_dioOptions());

      expect(result, containsCode('data: _dioJsonBody(body),'));
      expect(
        result,
        containsCode(
          "method: 'PUT', headers: <String, Object?>{}, "
          "extra: <String, Object?>{'swaggerMetaData': swaggerMetaData}, "
          "contentType: 'application/json',),",
        ),
      );
    });

    test('Should send form-urlencoded bodies', () {
      final result = _generate(_dioOptions());

      expect(result, containsCode('required Map<String, String> body,'));
      expect(result, containsCode("'/login', data: body,"));
    });

    test('Should build FormData for multipart bodies', () {
      final result = _generate(_dioOptions());

      expect(result, containsCode('final \$formData = dio.FormData();'));
      expect(
        result,
        containsCode("await _dioAddFile(\$formData, 'files', files);"),
      );
      expect(
        result,
        containsCode("await _dioAddFile(\$formData, 'cover', cover);"),
      );
      expect(result, containsCode("_dioAddField(\$formData, 'title', title);"));
      expect(result, containsCode('_dioAddJsonFields(\$formData, body);'));
      expect(result, containsCode('data: \$formData,'));
    });

    test('Should handle Swagger 2 formData by consumes', () {
      final result = _generate(
        _dioOptions(addBasePathToRequests: true),
        spec: _swagger2FormDataService,
        className: 'FormsService',
      );

      expect(result, containsCode("'/v1/upload', data: \$formData,"));
      expect(
        result,
        containsCode("await _dioAddFile(\$formData, 'file', file);"),
      );
      expect(result, containsCode("_dioAddField(\$formData, 'note', note);"));
      expect(
        result,
        containsCode(
          "'/v1/form', data: <String, dynamic>{"
          "if (name != null) 'name': _dioParameterValue(name),},",
        ),
      );
      expect(
        result,
        containsCode("contentType: 'application/x-www-form-urlencoded'"),
      );
      expect(
        result,
        containsCode(
          "'/v1/json-form', data: <String, dynamic>{if (name != null) 'name': name,},",
        ),
      );
      expect(result, containsCode("Uri.parse('http://example.com/v1')"));
    });

    test('Should emit helpers once', () {
      final result = _generate(_dioOptions());

      for (final helper in [
        'dio.Options _dioRequestOptions(',
        'dio.Response<ResultType> _dioDecodeResponse<ResultType, Item>(',
        'Object? _dioParameterValue(',
        'Object? _dioJsonBody(',
        'Future<void> _dioAddFile(',
        'void _dioAddField(',
        'void _dioAddJsonFields(',
      ]) {
        expect(_compact(helper).allMatches(result).length, 1, reason: helper);
      }
      expect(result, containsCode("extra['rawData'] = data;"));
      expect(result, containsCode(r'$jsonDecoder.decode<Item>(data)'));
      expect(result, containsCode('value.toUtc().toIso8601String()'));
    });

    test('Should decode JSON sent without a JSON content type', () {
      final result = _generate(_dioOptions());

      // Dio leaves such payloads as a String, typed results still need JSON.
      expect(
        result,
        containsCode('try { data = jsonDecode(data); } on FormatException {'),
      );
      // Plain text and untyped results must stay untouched.
      expect(
        result,
        containsCode('data is String && isTypeOf<String, ResultType>()'),
      );
    });

    test('Should fail without converter', () {
      expect(
        () => _generate(_dioOptions(withConverter: false)),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'with_converter')
              .having(
                (e) => e.message,
                'message',
                contains('http_client: dio'),
              ),
        ),
      );
    });

    test('Should not fail without converter when building only models', () {
      expect(
        () =>
            _generate(_dioOptions(withConverter: false, buildOnlyModels: true)),
        returnsNormally,
      );
    });

    test('Should fail on unsupported custom_return_type', () {
      expect(
        () => _generate(_dioOptions(customReturnType: 'Single')),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'custom_return_type')
              .having((e) => e.message, 'message', contains('"Future"')),
        ),
      );
    });
  });

  group('Dio additions generator', () {
    test('Should import dio instead of chopper', () {
      final result = SwaggerAdditionsGenerator(
        _dioOptions(),
      ).generateImportsContent('pets_service', true, false, true, false);

      expect(result, contains("import 'package:dio/dio.dart' as dio;"));
      expect(
        result,
        contains("import 'package:dio/dio.dart' show MultipartFile;"),
      );
      expect(result, contains("import 'client_mapping.dart';"));
      expect(result, contains("import 'pets_service.metadata.swagger.dart';"));
      expect(result, contains("part 'pets_service.swagger.g.dart';"));
      expect(result, isNot(contains('chopper')));
      expect(result, isNot(contains('package:http/')));
    });

    test('Should import dart:convert once', () {
      final withToString = SwaggerAdditionsGenerator(
        _dioOptions(),
      ).generateImportsContent('pets_service', true, false, false, false);
      final withoutToString = SwaggerAdditionsGenerator(
        _dioOptions(overrideToString: false),
      ).generateImportsContent('pets_service', true, false, false, false);

      expect("import 'dart:convert';".allMatches(withToString).length, 1);
      expect("import 'dart:convert';".allMatches(withoutToString).length, 1);
    });

    test('Should not import dio when building only models', () {
      final result = SwaggerAdditionsGenerator(
        _dioOptions(buildOnlyModels: true),
      ).generateImportsContent('pets_service', true, true, false, false);

      expect(result, isNot(contains('package:dio')));
      expect(result, isNot(contains('client_mapping.dart')));
    });

    test('Should generate decoder without Chopper converter', () {
      final result = SwaggerAdditionsGenerator(
        _dioOptions(),
      ).generateCustomJsonConverter('pets_service');

      expect(result, contains(r'class $CustomJsonDecoder {'));
      expect(result, contains(r'typedef $JsonFactory<T>'));
      expect(
        result,
        contains(r'final $jsonDecoder = $CustomJsonDecoder(generatedMapping);'),
      );
      expect(result, contains('bool isTypeOf<ThisType, OfType>()'));
      expect(result, isNot(contains(r'$JsonSerializableConverter')));
      expect(result, isNot(contains('chopper.')));
    });

    test('Should keep Chopper converter in chopper mode', () {
      final result = SwaggerAdditionsGenerator(
        GeneratorOptions(inputFolder: '', outputFolder: ''),
      ).generateCustomJsonConverter('pets_service');

      expect(result, contains(r'class $CustomJsonDecoder {'));
      expect(
        result,
        contains(
          r'class $JsonSerializableConverter extends chopper.JsonConverter {',
        ),
      );
      expect(result, isNot(contains('bool isTypeOf')));
    });
  });
}

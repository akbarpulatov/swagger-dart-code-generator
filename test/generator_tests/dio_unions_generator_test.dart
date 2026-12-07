import 'package:swagger_dart_code_generator/src/code_generators/swagger_additions_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

/// Union types (`oneOf` / `anyOf` / `discriminator`) with `http_client: dio`.
const _unionsService = r'''
{
  "openapi": "3.0.1",
  "info": {"title": "Unions", "version": "1.0.0"},
  "paths": {
    "/animals": {
      "get": {
        "operationId": "listAnimals",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Animal"}}}}}}
      },
      "post": {
        "operationId": "createAnimal",
        "requestBody": {"content": {"application/json": {"schema": {"$ref": "#/components/schemas/Animal"}}}},
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Animal"}}}}}
      }
    },
    "/identifiers": {
      "get": {
        "operationId": "listIdentifiers",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Identifier"}}}}}}
      }
    },
    "/forest": {
      "put": {
        "operationId": "putForest",
        "requestBody": {"content": {"application/json": {"schema": {"$ref": "#/components/schemas/Forest"}}}},
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Forest"}}}}}
      }
    },
    "/lookup/{ident}": {
      "get": {
        "operationId": "lookup",
        "parameters": [
          {"name": "ident", "in": "path", "required": true, "schema": {"$ref": "#/components/schemas/Identifier"}},
          {"name": "other", "in": "query", "schema": {"$ref": "#/components/schemas/Identifier"}},
          {"name": "many", "in": "query", "schema": {"type": "array", "items": {"$ref": "#/components/schemas/Identifier"}}}
        ],
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Identifier"}}}}}
      }
    },
    "/animals/{animal}/{cat}": {
      "get": {
        "operationId": "getByModel",
        "parameters": [
          {"name": "animal", "in": "path", "required": true, "schema": {"$ref": "#/components/schemas/Animal"}},
          {"name": "cat", "in": "path", "required": true, "schema": {"$ref": "#/components/schemas/Cat"}},
          {"name": "filter", "in": "query", "schema": {"$ref": "#/components/schemas/Animal"}}
        ],
        "responses": {"204": {"description": "no content"}}
      }
    }
  },
  "components": {
    "schemas": {
      "Cat": {"type": "object", "properties": {"kind": {"type": "string"}}},
      "Dog": {"type": "object", "properties": {"kind": {"type": "string"}}},
      "Animal": {
        "oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}],
        "discriminator": {"propertyName": "kind"}
      },
      "Identifier": {"oneOf": [{"type": "string"}, {"type": "integer"}]},
      "Tree": {"type": "object", "properties": {"name": {"type": "string"}}},
      "TreeList": {"type": "array", "items": {"$ref": "#/components/schemas/Tree"}},
      "Forest": {
        "oneOf": [{"$ref": "#/components/schemas/TreeList"}, {"$ref": "#/components/schemas/Tree"}]
      }
    }
  }
}
''';

GeneratorOptions _dioOptions({bool includeNullQueryVars = false}) =>
    GeneratorOptions(
      inputFolder: '',
      outputFolder: '',
      httpClient: HttpClientType.dio,
      includeNullQueryVars: includeNullQueryVars,
    );

String _generate(GeneratorOptions options) {
  final result = SwaggerRequestsGenerator(options).generate(
    swaggerRoot: SwaggerRoot.parse(_unionsService),
    className: 'UnionsService',
    fileName: 'unions_service',
    allEnums: [],
  );

  // The builder formats the code later, compare without whitespace.
  return _compact(result);
}

String _compact(String code) => code.replaceAll(RegExp(r'\s+'), '');

Matcher containsCode(String code) => contains(_compact(code));

void main() {
  group('Dio requests with unions', () {
    test('Should decode union responses and send union bodies', () {
      final result = _generate(_dioOptions());

      expect(
        result,
        containsCode('Future<dio.Response<List<Animal>>> animalsGet('),
      );
      expect(
        result,
        containsCode('_dioDecodeResponse<List<Animal>, Animal>(\$response)'),
      );
      expect(
        result,
        containsCode(
          'generatedMapping.putIfAbsent(Animal, () => Animal.fromJsonFactory);',
        ),
      );
      expect(
        result,
        containsCode(
          'Future<dio.Response<Animal>> animalsPost({ required Animal? body,',
        ),
      );
      expect(
        result,
        containsCode(
          '_dioDecodeResponse<List<Identifier>, Identifier>(\$response)',
        ),
      );
      expect(
        result,
        containsCode(
          'generatedMapping.putIfAbsent(Identifier, () => Identifier.fromJsonFactory);',
        ),
      );
      expect(
        result,
        containsCode(
          'Future<dio.Response<Forest>> forestPut({ required Forest? body,',
        ),
      );
      expect(
        result,
        containsCode('_dioDecodeResponse<Forest, Forest>(\$response)'),
      );
      expect(result, containsCode("'/forest', data: _dioJsonBody(body),"));
    });

    test('Should hand single value union responses to the union factory', () {
      final result = _generate(_dioOptions());

      // `oneOf: [string, integer]` or a union that can be a JSON array itself:
      // an array body is the union, not a list of unions.
      expect(
        result,
        containsCode(
          'final factory = \$jsonDecoder.factories[Item]; '
          'final valueFactory = ResultType == Item && '
          'factory is Item Function(Object?) ? factory : null;',
        ),
      );
      expect(
        result,
        containsCode(
          'data = valueFactory != null ? valueFactory(data) '
          ': \$jsonDecoder.decode<Item>(data);',
        ),
      );
    });

    test('Should not decode a JSON string value of a union twice', () {
      final result = _generate(_dioOptions());

      // The JSON text `"42"` is the String 42 once Dio has decoded it.
      expect(
        result,
        containsCode(
          'if (data is String && '
          '!(valueFactory != null && _dioIsJsonResponse(response))) {',
        ),
      );
      // JSON sent without a JSON content type is still decoded.
      expect(
        result,
        containsCode('try { data = jsonDecode(data); } on FormatException {'),
      );
      expect(
        result,
        containsCode(
          'bool _dioIsJsonResponse(dio.Response<dynamic> response) => '
          'response.requestOptions.responseType == dio.ResponseType.json && '
          'dio.Transformer.isJsonMimeType('
          'response.headers[dio.Headers.contentTypeHeader]?.first, );',
        ),
      );
      expect('bool_dioIsJsonResponse('.allMatches(result).length, 1);
    });

    test('Should send the raw JSON of union path and query parameters', () {
      final result = _generate(_dioOptions());

      expect(
        result,
        containsCode(
          "'/lookup/\${Uri.encodeComponent(_dioParameterValue(ident?.toJson()).toString())}'",
        ),
      );
      expect(
        result,
        containsCode(
          "if (other != null) 'other': _dioParameterValue(other.toJson()),",
        ),
      );
      expect(
        result,
        containsCode(
          "if (many != null) 'many': "
          '_dioParameterValue(many.map((e) => e.toJson()).toList()),',
        ),
      );
      // Public method passes the union values on unchanged.
      expect(
        result,
        containsCode(
          'return _lookupIdentGet(ident : ident, other : other, many : many,',
        ),
      );
    });

    test('Should keep null union query values with include_null_query_vars', () {
      final result = _generate(_dioOptions(includeNullQueryVars: true));

      expect(
        result,
        containsCode("'other': _dioParameterValue(other?.toJson()) ?? '',"),
      );
      expect(
        result,
        containsCode(
          "'many': _dioParameterValue(many?.map((e) => e.toJson()).toList()) ?? '',",
        ),
      );
    });

    test('Should not unwrap discriminated unions and models', () {
      final result = _generate(_dioOptions());

      expect(
        result,
        containsCode(
          "'/animals/\${Uri.encodeComponent(animal.toString())}/"
          "\${Uri.encodeComponent(cat.toString())}'",
        ),
      );
      expect(
        result,
        containsCode(
          "if (filter != null) 'filter': _dioParameterValue(filter),",
        ),
      );
    });

    test('Should leave Chopper requests unchanged', () {
      final result = _compact(
        SwaggerRequestsGenerator(
          GeneratorOptions(inputFolder: '', outputFolder: ''),
        ).generate(
          swaggerRoot: SwaggerRoot.parse(_unionsService),
          className: 'UnionsService',
          fileName: 'unions_service',
          allEnums: [],
        ),
      );

      expect(
        result,
        containsCode("@Path('ident') required Identifier? ident,"),
      );
      expect(result, containsCode("@Query('other') Identifier? other,"));
      expect(result, isNot(containsCode('toJson()')));
      expect(result, isNot(containsCode('_dio')));
    });
  });

  group('Dio additions generator with unions', () {
    test('Should decode value unions in Dio mode', () {
      final result = _compact(
        SwaggerAdditionsGenerator(
          _dioOptions(),
        ).generateCustomJsonConverter('unions_service', hasValueUnions: true),
      );

      expect(
        result,
        containsCode(
          'final valueFactory = factories[T]; '
          'if (valueFactory is T Function(Object?)) '
          '{ return valueFactory(entity); } return entity;',
        ),
      );
      expect(
        result,
        containsCode(
          'List<T> _decodeList<T>(Iterable values) { '
          'final valueFactory = factories[T]; '
          'if (valueFactory is T Function(Object?)) { '
          'return values.where((v) => v != null).map<T>(valueFactory).toList(); }',
        ),
      );
      expect(result, containsCode('bool isTypeOf<ThisType, OfType>()'));
      expect(
        result,
        containsCode(
          'final \$jsonDecoder = \$CustomJsonDecoder(generatedMapping);',
        ),
      );
      // Dio responses are decoded by _dioDecodeResponse, not by a converter.
      expect(result, isNot(containsCode(r'$JsonSerializableConverter')));
      expect(result, isNot(containsCode('chopper.')));
      expect(result, isNot(containsCode('jsonRes')));
    });

    test('Should keep the Dio decoder unchanged without value unions', () {
      final generator = SwaggerAdditionsGenerator(_dioOptions());

      final withoutValueUnions = generator.generateCustomJsonConverter(
        'unions_service',
      );

      expect(withoutValueUnions, isNot(contains('valueFactory')));
      expect(
        _compact(withoutValueUnions),
        containsCode(
          'List<T> _decodeList<T>(Iterable values) => '
          'values.where((v) => v != null).map<T>((v) => decode<T>(v) as T).toList();',
        ),
      );
      expect(
        generator.generateCustomJsonConverter(
          'unions_service',
          hasValueUnions: false,
        ),
        withoutValueUnions,
      );
    });

    test('Should share the decoder between Chopper and Dio output', () {
      for (final hasValueUnions in [false, true]) {
        final dio = SwaggerAdditionsGenerator(
          _dioOptions(),
        ).generateCustomJsonConverter('s', hasValueUnions: hasValueUnions);
        final chopper = SwaggerAdditionsGenerator(
          GeneratorOptions(inputFolder: '', outputFolder: ''),
        ).generateCustomJsonConverter('s', hasValueUnions: hasValueUnions);

        final decoder = chopper.substring(
          0,
          chopper.indexOf(r'class $JsonSerializableConverter'),
        );

        expect(decoder, contains(r'class $CustomJsonDecoder {'));
        expect(
          dio,
          startsWith(decoder),
          reason: 'hasValueUnions: $hasValueUnions',
        );
      }
    });
  });
}

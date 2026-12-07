import 'dart:convert';

import 'package:swagger_dart_code_generator/src/code_generators/swagger_dio_requests_helper.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

const _schemas = r'''
{
  "Filter": {
    "type": "object",
    "properties": { "color": { "type": "string" }, "size": { "type": "integer" } }
  },
  "Status": { "type": "string", "enum": ["available", "sold"] }
}
''';

/// OpenAPI 3 spec with one `GET /items{suffix}` operation.
String _v3(
  String parameters, {
  String path = '/items',
  String schemas = _schemas,
}) =>
    '''
{
  "openapi": "3.0.0",
  "info": { "title": "Items", "version": "1.0.0" },
  "paths": {
    "$path": {
      "get": {
        "operationId": "getItems",
        "parameters": [$parameters],
        "responses": { "200": { "description": "ok" } }
      }
    }
  },
  "components": { "schemas": $schemas }
}
''';

/// Swagger 2 spec with one `GET /items` operation.
String _v2(String parameters, {String path = '/items'}) =>
    '''
{
  "swagger": "2.0",
  "info": { "title": "Items", "version": "1.0.0" },
  "host": "example.com",
  "paths": {
    "$path": {
      "get": {
        "operationId": "getItems",
        "parameters": [$parameters],
        "responses": { "200": { "description": "ok" } }
      }
    }
  }
}
''';

const _intArray = '{ "type": "array", "items": { "type": "integer" } }';

String _generate(
  String spec, {
  bool dio = false,
  bool includeNullQueryVars = false,
  bool ignoreHeaders = false,
  List<String> additionalHeaders = const [],
}) {
  final result =
      SwaggerRequestsGenerator(
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          httpClient: dio ? HttpClientType.dio : HttpClientType.chopper,
          includeNullQueryVars: includeNullQueryVars,
          ignoreHeaders: ignoreHeaders,
          additionalHeaders: additionalHeaders,
        ),
      ).generate(
        swaggerRoot: SwaggerRoot.parse(spec),
        className: 'ItemsService',
        fileName: 'items_service',
        allEnums: [],
      );

  // The builder formats the code later, compare without whitespace.
  return _compact(result);
}

String _compact(String code) => code.replaceAll(RegExp(r'\s+'), '');

Matcher containsCode(String code) => contains(_compact(code));

/// Names of the run-time helpers this feature adds.
const _newHelpers = [
  r'_$parameterText',
  r'_$parameterJson',
  r'_$parameterItems',
  r'_$parameterList',
  r'_$pathParameter',
  r'_$queryObject',
  r'_$cookieHeader',
  '_dioQueryList',
  '_dioQueryObject',
  '_dioCookieHeader',
];

void _expectNoNewCode(String result) {
  for (final helper in _newHelpers) {
    expect(result, isNot(contains(helper)), reason: helper);
  }
  expect(result, isNot(containsCode('@QueryMap(')));
  expect(result, isNot(containsCode("@Header('Cookie')")));
  expect(result, isNot(containsCode('Cookie(')));
}

void main() {
  group('Parameter model', () {
    SwaggerRequestParameter parse(Map<String, dynamic> json) =>
        SwaggerRequestParameter.fromJson({'name': 'a', 'in': 'query', ...json});

    test('Should parse style and explode', () {
      final parameter = parse({'style': 'deepObject', 'explode': false});

      expect(parameter.style, 'deepObject');
      expect(parameter.explode, false);
      expect(parameter.toJson(), containsPair('style', 'deepObject'));
      expect(parameter.toJson(), containsPair('explode', false));
    });

    test('Should leave style and explode null when not stated', () {
      final parameter = parse({});

      expect(parameter.style, isNull);
      expect(parameter.explode, isNull);
      expect(parameter.collectionFormat, '');
    });

    test('Should accept explode as a string', () {
      expect(parse({'explode': 'true'}).explode, true);
      expect(parse({'explode': 'false'}).explode, false);
    });

    test('Should ignore unusable values instead of failing', () {
      for (final json in <Map<String, dynamic>>[
        {'style': 5, 'explode': 'yes'},
        {'style': '', 'explode': 1},
        {'style': null, 'explode': null},
        {
          'style': ['form'],
          'explode': <String, dynamic>{},
        },
      ]) {
        final parameter = parse(json);

        expect(parameter.style, isNull, reason: '$json');
        expect(parameter.explode, isNull, reason: '$json');
      }
    });

    test('Should parse specs with sloppy values', () {
      final spec = _v3(
        '{ "name": "ids", "in": "query", "style": 7, "explode": "maybe", "schema": $_intArray }',
      );

      for (final dio in [false, true]) {
        final result = _generate(spec, dio: dio);

        _expectNoNewCode(result);
      }
    });
  });

  group('Query arrays', () {
    String query(String extra) =>
        _v3('{ "name": "ids", "in": "query", $extra "schema": $_intArray }');

    void expectJoined(String spec, String delimiter, String dioFormat) {
      final chopper = _generate(spec);
      expect(chopper, containsCode("@Query('ids') String? ids"));
      expect(
        chopper,
        containsCode("ids : _\$parameterList(ids, '$delimiter')"),
      );
      expect(chopper, isNot(containsCode('keepNulls: true')));

      final dio = _generate(spec, dio: true);
      expect(dio, containsCode('List<int>? ids,'));
      expect(
        dio,
        containsCode(
          "..._dioQueryList('ids', ids, dio.ListFormat.$dioFormat),",
        ),
      );
      expect(dio, isNot(containsCode("'ids': _dioParameterValue(ids)")));
    }

    void expectUnchanged(String spec) {
      final chopper = _generate(spec);
      expect(chopper, containsCode("@Query('ids') List<int>? ids"));
      expect(chopper, containsCode('ids : ids'));

      final dio = _generate(spec, dio: true);
      expect(
        dio,
        containsCode("if (ids != null) 'ids': _dioParameterValue(ids),"),
      );

      _expectNoNewCode(chopper);
      _expectNoNewCode(dio);
    }

    test('Should join form arrays without explode', () {
      expectJoined(query('"style": "form", "explode": false,'), ',', 'csv');
      expectJoined(query('"explode": false,'), ',', 'csv');
    });

    test('Should join spaceDelimited and pipeDelimited arrays', () {
      expectJoined(query('"style": "spaceDelimited",'), ' ', 'ssv');
      expectJoined(
        query('"style": "pipeDelimited", "explode": false,'),
        '|',
        'pipes',
      );
    });

    test('Should join Swagger 2 collection formats', () {
      for (final format in {
        'csv': ',',
        'ssv': ' ',
        'tsv': r'\t',
        'pipes': '|',
      }.entries) {
        final spec = _v2(
          '{ "name": "ids", "in": "query", "type": "array", '
          '"items": { "type": "integer" }, "collectionFormat": "${format.key}" }',
        );

        expectJoined(spec, format.value, format.key);
      }
    });

    test('Should keep repeated keys for exploded arrays', () {
      expectUnchanged(query(''));
      expectUnchanged(query('"style": "form", "explode": true,'));
      expectUnchanged(query('"explode": true,'));
      expectUnchanged(query('"style": "deepObject",'));
      expectUnchanged(query('"style": "spaceDelimited", "explode": true,'));
      expectUnchanged(query('"style": "pipeDelimited", "explode": true,'));
      expectUnchanged(
        _v2(
          '{ "name": "ids", "in": "query", "type": "array", '
          '"items": { "type": "integer" }, "collectionFormat": "multi" }',
        ),
      );
    });

    test('Should not change arrays with an unknown style', () {
      expectUnchanged(query('"style": "weird", "explode": false,'));
    });

    test('Should convert enum arrays before joining', () {
      final spec = _v3(
        '{ "name": "status", "in": "query", "explode": false, "schema": '
        '{ "type": "array", "items": { "\$ref": "#/components/schemas/Status" } } }',
      );

      final chopper = _generate(spec);
      expect(
        chopper,
        containsCode(
          "status : _\$parameterList("
          "status == null ? null : statusListToJson(status), ',')",
        ),
      );
      expect(chopper, containsCode("@Query('status') String? status"));

      final dio = _generate(spec, dio: true);
      expect(
        dio,
        containsCode(
          'status : status == null ? null : statusListToJson(status)',
        ),
      );
      expect(dio, containsCode('List<Object?>? status,'));
      expect(
        dio,
        containsCode("..._dioQueryList('status', status, dio.ListFormat.csv),"),
      );
    });

    test('Should not change primitive query parameters', () {
      final spec = _v3(
        '{ "name": "q", "in": "query", "style": "pipeDelimited", "explode": false, '
        '"schema": { "type": "string" } }',
      );

      _expectNoNewCode(_generate(spec));
      _expectNoNewCode(_generate(spec, dio: true));
    });
  });

  group('Query objects', () {
    const filter = '"schema": { "\$ref": "#/components/schemas/Filter" }';
    const paging =
        '"schema": { "type": "object", "properties": { "limit": { "type": "integer" } } }';

    test('Should send deepObject properties as name[property]', () {
      final spec = _v3(
        '{ "name": "filter", "in": "query", "style": "deepObject", $filter }',
      );

      final chopper = _generate(spec);
      expect(chopper, containsCode('itemsGet({Filter? filter})'));
      expect(
        chopper,
        containsCode('@QueryMap() Map<String, dynamic>? queryMap,'),
      );
      expect(
        chopper,
        containsCode(
          r"queryMap : <String, dynamic>{..._$queryObject(filter, name: 'filter')}",
        ),
      );
      expect(chopper, isNot(containsCode("@Query('filter')")));

      final dio = _generate(spec, dio: true);
      expect(dio, containsCode("..._dioQueryObject('filter', filter),"));
      expect(dio, isNot(containsCode('QueryMap')));
    });

    test('Should send exploded form objects as one key per property', () {
      for (final extra in [
        '"style": "form",',
        '"explode": true,',
        '"style": "form", "explode": true,',
      ]) {
        final spec = _v3('{ "name": "paging", "in": "query", $extra $paging }');

        final chopper = _generate(spec);
        expect(
          chopper,
          containsCode('itemsGet({Map<String, dynamic>? paging})'),
          reason: extra,
        );
        expect(
          chopper,
          containsCode(
            r'queryMap : <String, dynamic>{..._$queryObject(paging)}',
          ),
          reason: extra,
        );

        final dio = _generate(spec, dio: true);
        expect(
          dio,
          containsCode('Map<String, dynamic>? paging,'),
          reason: extra,
        );
        expect(
          dio,
          containsCode('..._dioQueryObject(null, paging),'),
          reason: extra,
        );
      }
    });

    test('Should join non-exploded objects', () {
      final form = _v3(
        '{ "name": "page", "in": "query", "explode": false, $paging }',
      );

      expect(
        _generate(form),
        containsCode(r"page : _$parameterList(page, ',')"),
      );
      expect(_generate(form), containsCode("@Query('page') String? page"));
      expect(
        _generate(form, dio: true),
        containsCode("..._dioQueryList('page', page, dio.ListFormat.csv),"),
      );

      final pipes = _v3(
        '{ "name": "page", "in": "query", "style": "pipeDelimited", $paging }',
      );

      expect(
        _generate(pipes),
        containsCode(r"page : _$parameterList(page, '|')"),
      );
      expect(
        _generate(pipes, dio: true),
        containsCode("..._dioQueryList('page', page, dio.ListFormat.pipes),"),
      );
    });

    test('Should use one QueryMap with a unique name', () {
      final spec = _v3(
        '{ "name": "queryMap", "in": "query", "schema": { "type": "string" } }, '
        '{ "name": "filter", "in": "query", "style": "deepObject", $filter }, '
        '{ "name": "paging", "in": "query", "style": "form", $paging }',
      );

      final result = _generate(spec);
      expect(result, containsCode("@Query('queryMap') String? queryMap,"));
      expect(
        result,
        containsCode(r'@QueryMap() Map<String, dynamic>? queryMap$,'),
      );
      expect(
        result,
        containsCode(
          r'queryMap : queryMap, queryMap$ : <String, dynamic>{'
          r"..._$queryObject(filter, name: 'filter'), ..._$queryObject(paging)}",
        ),
      );
      expect('@QueryMap('.allMatches(result).length, 1);
    });

    test('Should not change objects without a stated style', () {
      for (final schema in [filter, paging]) {
        final spec = _v3('{ "name": "filter", "in": "query", $schema }');

        final chopper = _generate(spec);
        expect(chopper, containsCode("@Query('filter')"));
        _expectNoNewCode(chopper);
        _expectNoNewCode(_generate(spec, dio: true));
      }

      expect(
        _generate(_v3('{ "name": "paging", "in": "query", $paging }')),
        containsCode('Object? paging'),
      );
    });

    test('Should not treat unions as objects', () {
      final spec = _v3(
        '{ "name": "id", "in": "query", "style": "deepObject", "schema": '
        '{ "oneOf": [{ "type": "string" }, { "type": "integer" }] } }',
      );

      _expectNoNewCode(_generate(spec));
      _expectNoNewCode(_generate(spec, dio: true));
    });

    const allOfSchemas = r'''
{
  "Filter": { "type": "object", "properties": { "color": { "type": "string" } } },
  "Status": { "type": "string", "enum": ["available", "sold"] },
  "Wrapped": { "allOf": [ { "$ref": "#/components/schemas/Status" } ] },
  "WrappedFilter": { "allOf": [ { "$ref": "#/components/schemas/Filter" } ] }
}
''';

    test('Should not treat an allOf around an enum as an object', () {
      final spec = _v3(
        '{ "name": "w", "in": "query", "style": "deepObject", '
        '"schema": { "\$ref": "#/components/schemas/Wrapped" } }, '
        '{ "name": "w2", "in": "query", "explode": false, '
        '"schema": { "\$ref": "#/components/schemas/Wrapped" } }',
        schemas: allOfSchemas,
      );

      final chopper = _generate(spec);
      expect(
        chopper,
        containsCode("@Query('w') Wrapped? w, @Query('w2') Wrapped? w2"),
      );
      _expectNoNewCode(chopper);
      _expectNoNewCode(_generate(spec, dio: true));
    });

    test('Should treat an allOf around an object as an object', () {
      final spec = _v3(
        '{ "name": "f", "in": "query", "style": "deepObject", '
        '"schema": { "\$ref": "#/components/schemas/WrappedFilter" } }',
        schemas: allOfSchemas,
      );

      expect(_generate(spec), containsCode(r"..._$queryObject(f, name: 'f')"));
      expect(
        _generate(spec, dio: true),
        containsCode("..._dioQueryObject('f', f),"),
      );
    });
  });

  group('Path parameters', () {
    String path(String parameter) => _v3(parameter, path: '/items/{id}');

    void expectPath(String spec, String call) {
      final chopper = _generate(spec);
      expect(chopper, containsCode("@Path('id') required String? id"));
      expect(chopper, containsCode('id : $call'));

      final dio = _generate(spec, dio: true);
      expect(dio, containsCode("'/items/\${$call}'"));
    }

    test('Should write arrays in simple style when nothing is stated', () {
      final spec = path(
        '{ "name": "id", "in": "path", "required": true, "schema": $_intArray }',
      );

      expectPath(spec, r"_$pathParameter('id', id)");
      expect(
        _generate(spec),
        containsCode('itemsIdGet({required List<int>? id})'),
      );
      expect(
        _generate(spec, dio: true),
        containsCode('required List<int>? id,'),
      );
    });

    test('Should write label and matrix arrays', () {
      for (final style in ['label', 'matrix']) {
        expectPath(
          path(
            '{ "name": "id", "in": "path", "required": true, "style": "$style", '
            '"schema": $_intArray }',
          ),
          "_\$pathParameter('id', id, style: '$style')",
        );
        expectPath(
          path(
            '{ "name": "id", "in": "path", "required": true, "style": "$style", '
            '"explode": true, "schema": $_intArray }',
          ),
          "_\$pathParameter('id', id, style: '$style', explode: true)",
        );
      }
    });

    test('Should write label and matrix primitives', () {
      for (final style in ['label', 'matrix']) {
        final spec = path(
          '{ "name": "id", "in": "path", "required": true, "style": "$style", '
          '"explode": true, "schema": { "type": "integer" } }',
        );

        expectPath(spec, "_\$pathParameter('id', id, style: '$style')");
        expect(_generate(spec), containsCode('itemsIdGet({required int? id})'));
      }
    });

    test('Should write objects only with a stated style', () {
      final exploded = path(
        '{ "name": "id", "in": "path", "required": true, "explode": true, '
        '"schema": { "\$ref": "#/components/schemas/Filter" } }',
      );

      expectPath(exploded, r"_$pathParameter('id', id, explode: true)");

      final notStated = path(
        '{ "name": "id", "in": "path", "required": true, '
        '"schema": { "\$ref": "#/components/schemas/Filter" } }',
      );

      _expectNoNewCode(_generate(notStated));
      _expectNoNewCode(_generate(notStated, dio: true));
    });

    test('Should use Swagger 2 delimiters for path arrays', () {
      for (final format in {
        'csv': '',
        'ssv': ", delimiter: '%20'",
        'tsv': ", delimiter: '%09'",
        'pipes': ", delimiter: '%7C'",
        'multi': '',
      }.entries) {
        final spec = _v2(
          '{ "name": "id", "in": "path", "required": true, "type": "array", '
          '"items": { "type": "integer" }, "collectionFormat": "${format.key}" }',
          path: '/items/{id}',
        );

        expectPath(spec, "_\$pathParameter('id', id${format.value})");
      }
    });

    test('Should not change simple primitives', () {
      final spec = path(
        '{ "name": "id", "in": "path", "required": true, "style": "simple", '
        '"schema": { "type": "integer" } }',
      );

      expect(_generate(spec), containsCode("@Path('id') required int? id"));
      expect(
        _generate(spec, dio: true),
        containsCode(r"'/items/${Uri.encodeComponent(id.toString())}'"),
      );
      _expectNoNewCode(_generate(spec));
      _expectNoNewCode(_generate(spec, dio: true));
    });
  });

  group('Header parameters', () {
    test('Should join header arrays', () {
      final spec = _v3(
        '{ "name": "X-Ids", "in": "header", "schema": $_intArray }',
      );

      final chopper = _generate(spec);
      expect(chopper, containsCode('itemsGet({List<int>? xIds})'));
      expect(chopper, containsCode("@Header('X-Ids') String? xIds"));
      expect(chopper, containsCode(r"xIds : _$parameterList(xIds, ',')"));
      expect(chopper, isNot(containsCode('xIds?.map(')));

      final dio = _generate(spec, dio: true);
      expect(dio, containsCode('xIds : xIds,'));
      expect(
        dio,
        containsCode('List<int>? xIds, dio.CancelToken? cancelToken,'),
      );
      expect(
        dio,
        containsCode(r"if (xIds != null) 'X-Ids': _$parameterList(xIds, ','),"),
      );
    });

    test('Should use Swagger 2 delimiters for header arrays', () {
      final spec = _v2(
        '{ "name": "X-Ids", "in": "header", "type": "array", '
        '"items": { "type": "integer" }, "collectionFormat": "pipes" }',
      );

      expect(
        _generate(spec),
        containsCode(r"xIds : _$parameterList(xIds, '|')"),
      );
      expect(
        _generate(spec, dio: true),
        containsCode(r"if (xIds != null) 'X-Ids': _$parameterList(xIds, '|'),"),
      );
    });

    test('Should join header objects with a stated style', () {
      final spec = _v3(
        '{ "name": "X-Filter", "in": "header", "explode": true, '
        '"schema": { "\$ref": "#/components/schemas/Filter" } }',
      );

      expect(
        _generate(spec),
        containsCode(r"xFilter : _$parameterList(xFilter, ',', explode: true)"),
      );
      expect(
        _generate(spec, dio: true),
        containsCode(
          r"if (xFilter != null) 'X-Filter': _$parameterList(xFilter, ',', explode: true),",
        ),
      );
    });

    test('Should not change header primitives', () {
      final spec = _v3(
        '{ "name": "X-Trace", "in": "header", "style": "simple", "explode": true, '
        '"schema": { "type": "string" } }',
      );

      expect(_generate(spec), containsCode('xTrace : xTrace?.toString()'));
      _expectNoNewCode(_generate(spec));
      _expectNoNewCode(_generate(spec, dio: true));
    });

    test('Should convert enum arrays in headers and cookies null-safely', () {
      const statuses =
          '{ "type": "array", "items": { "\$ref": "#/components/schemas/Status" } }';
      final spec = _v3(
        '{ "name": "X-S", "in": "header", "schema": $statuses }, '
        '{ "name": "st", "in": "cookie", "schema": $statuses }',
      );

      // statusListToJson(null) is [], an empty header or cookie.
      final chopper = _generate(spec);
      expect(
        chopper,
        containsCode(
          r"xs : _$parameterList(xs == null ? null : statusListToJson(xs), ',')",
        ),
      );
      expect(
        chopper,
        containsCode(
          r"cookie : _$cookieHeader(<String, Object?>{'st': st == null ? null : statusListToJson(st)})",
        ),
      );

      final dio = _generate(spec, dio: true);
      expect(
        dio,
        containsCode(
          'xs : xs == null ? null : statusListToJson(xs), '
          'st : st == null ? null : statusListToJson(st)',
        ),
      );
      expect(
        dio,
        containsCode(r"if (xs != null) 'X-S': _$parameterList(xs, ','),"),
      );
      expect(
        dio,
        containsCode(
          "..._dioCookieHeader(<String, Object?>{'st': st}, "
          '[this.client.options.headers, options?.headers])',
        ),
      );

      for (final result in [chopper, dio]) {
        expect(
          result,
          isNot(containsCode(r'_$parameterList(statusListToJson(')),
        );
        expect(result, isNot(containsCode("'st': statusListToJson(")));
      }
    });
  });

  group('Cookie parameters', () {
    const cookies =
        '{ "name": "session", "in": "cookie", "required": true, "schema": { "type": "string" } }, '
        '{ "name": "theme", "in": "cookie", "schema": { "type": "string", "enum": ["dark", "light"] } }, '
        '{ "name": "prefs", "in": "cookie", "schema": $_intArray }';

    test('Should send cookies in one Cookie header with Chopper', () {
      final result = _generate(_v3(cookies));

      expect(
        result,
        containsCode(
          'itemsGet({ required String? session, enums.ItemsGetTheme? theme, List<int>? prefs, })',
        ),
      );
      expect(
        result,
        containsCode(
          r"return _itemsGet(cookie : _$cookieHeader(<String, Object?>{'session': session, "
          r"'theme': theme?.value?.toString(), 'prefs': prefs}));",
        ),
      );
      expect(
        result,
        containsCode(
          "_itemsGet({ @Header('Cookie') String? cookie, @chopper.Tag()",
        ),
      );
      expect(result, isNot(containsCode('Cookie(')));
    });

    test('Should send cookies in one Cookie header with Dio', () {
      final result = _generate(_v3(cookies), dio: true);

      expect(
        result,
        containsCode(
          '_itemsGet({ required String? session, String? theme, List<int>? prefs, '
          'dio.CancelToken? cancelToken, dio.Options? options,',
        ),
      );
      expect(
        result,
        containsCode(
          "headers: <String, Object?>{..._dioCookieHeader(<String, Object?>{'session': session, "
          "'theme': theme, 'prefs': prefs}, [this.client.options.headers, options?.headers]),}",
        ),
      );
    });

    test('Should merge cookies into a Cookie header parameter', () {
      final spec = _v3(
        '{ "name": "Cookie", "in": "header", "schema": { "type": "string" } }, '
        '{ "name": "session", "in": "cookie", "schema": { "type": "string" } }',
      );

      final chopper = _generate(spec);
      expect(
        chopper,
        containsCode(
          r"cookie : _$cookieHeader(<String, Object?>{'session': session}, cookie?.toString())",
        ),
      );
      expect("@Header('Cookie')".allMatches(chopper).length, 1);

      final dio = _generate(spec, dio: true);
      expect(
        dio,
        containsCode(
          "..._dioCookieHeader(<String, Object?>{'session': session}, "
          "[this.client.options.headers, options?.headers, <String, dynamic>{'cookie': cookie}]),",
        ),
      );
      expect(dio, isNot(containsCode("'Cookie': cookie")));
    });

    test('Should merge cookies into the last of two Cookie headers', () {
      final spec = _v3(
        '{ "name": "Cookie", "in": "header", "schema": { "type": "string" } }, '
        '{ "name": "cookie", "in": "header", "schema": { "type": "string" } }, '
        '{ "name": "s", "in": "cookie", "schema": { "type": "string" } }',
      );

      final chopper = _generate(spec);
      expect(
        chopper,
        containsCode(
          r"return _itemsGet(cookie : cookie?.toString(), cookie$ : _$cookieHeader("
          r"<String, Object?>{'s': s}, (cookie$?.toString()) ?? (cookie?.toString())));",
        ),
      );
      expect(
        chopper,
        containsCode(
          r"@Header('Cookie') String? cookie, @Header('cookie') String? cookie$,",
        ),
      );
      expect('@Header('.allMatches(chopper).length, 2);

      final dio = _generate(spec, dio: true);
      expect(
        dio,
        containsCode(
          "..._dioCookieHeader(<String, Object?>{'s': s}, "
          '[this.client.options.headers, options?.headers, '
          "<String, dynamic>{'cookie': cookie}, "
          r"<String, dynamic>{'cookie': cookie$}]),",
        ),
      );
      expect(dio, isNot(containsCode('if (cookie != null)')));
      expect(dio, isNot(containsCode(r'if (cookie$ != null)')));
    });

    test('Should send the first of two cookies with the same name', () {
      final spec = _v3(
        '{ "name": "a", "in": "cookie", "schema": { "type": "string" } }, '
        '{ "name": "a", "in": "cookie", "schema": { "type": "integer" } }, '
        '{ "name": "A", "in": "cookie", "schema": { "type": "integer" } }',
      );

      // Cookie names are case-sensitive, A is another cookie.
      const cookies = r"<String, Object?>{'a': (a) ?? (a$), 'A': a$$}";
      expect(
        _generate(spec),
        containsCode(r'itemsGet({String? a, int? a$, int? a$$, })'),
      );
      expect(_generate(spec), containsCode('_\$cookieHeader($cookies)'));
      expect(
        _generate(spec, dio: true),
        containsCode('..._dioCookieHeader($cookies, '),
      );
    });

    test('Should merge cookies into a Cookie header of additional_headers', () {
      final spec = _v3(
        '{ "name": "session", "in": "cookie", "schema": { "type": "string" } }',
      );

      final chopper = _generate(spec, additionalHeaders: ['Cookie']);
      expect(
        chopper,
        containsCode(
          r"cookie : _$cookieHeader(<String, Object?>{'session': session}, cookie?.toString())",
        ),
      );
      expect("@Header('Cookie')".allMatches(chopper).length, 1);

      expect(
        _generate(spec, dio: true, additionalHeaders: ['Cookie']),
        containsCode("<String, dynamic>{'cookie': cookie}]),"),
      );
    });

    test('Should keep cookies with ignore_headers', () {
      final spec = _v3(cookies);

      expect(
        _generate(spec, ignoreHeaders: true),
        containsCode(
          r"cookie : _$cookieHeader(<String, Object?>{'session': session,",
        ),
      );
      expect(
        _generate(spec, dio: true, ignoreHeaders: true),
        containsCode(
          r"..._dioCookieHeader(<String, Object?>{'session': session,",
        ),
      );
    });

    test('Should give the added Cookie parameter a unique name', () {
      final spec = _v3(
        '{ "name": "cookie", "in": "query", "schema": { "type": "string" } }, '
        '{ "name": "session", "in": "cookie", "schema": { "type": "string" } }',
      );

      final result = _generate(spec);
      expect(
        result,
        containsCode(
          r"@Query('cookie') String? cookie, @Header('Cookie') String? cookie$,",
        ),
      );
      expect(
        result,
        containsCode(
          r"cookie : cookie, cookie$ : _$cookieHeader(<String, Object?>{'session': session})",
        ),
      );
    });

    test('Should read the Cookie header of renamed Dio options', () {
      final spec = _v3(
        '{ "name": "options", "in": "query", "schema": { "type": "string" } }, '
        '{ "name": "session", "in": "cookie", "schema": { "type": "string" } }',
      );

      expect(
        _generate(spec, dio: true),
        containsCode(r"[this.client.options.headers, options$?.headers]),"),
      );
    });

    test('Should type inline cookie objects as maps', () {
      final spec = _v3(
        '{ "name": "prefs", "in": "cookie", "schema": { "type": "object", '
        '"properties": { "a": { "type": "string" } } } }',
      );

      expect(_generate(spec), containsCode('Map<String, dynamic>? prefs'));
      expect(
        _generate(spec, dio: true),
        containsCode('Map<String, dynamic>? prefs'),
      );
    });
  });

  group('include_null_query_vars', () {
    final spec =
        _v3(
          '{ "name": "ids", "in": "query", "explode": false, "schema": $_intArray }, '
          '{ "name": "filter", "in": "query", "style": "deepObject", '
          '"schema": { "\$ref": "#/components/schemas/Filter" } }, '
          '{ "name": "X-Ids", "in": "header", "schema": $_intArray }, '
          '{ "name": "session", "in": "cookie", "schema": { "type": "string" } }',
          path: '/items/{id}',
        ).replaceFirst(
          '"parameters": [',
          '"parameters": [{ "name": "id", "in": "path", "required": true, "schema": $_intArray }, ',
        );

    test('Should keep null query items only with the option', () {
      final chopper = _generate(spec, includeNullQueryVars: true);
      expect(
        chopper,
        containsCode(r"ids : _$parameterList(ids, ',', keepNulls: true)"),
      );
      expect(
        chopper,
        containsCode(
          r"..._$queryObject(filter, name: 'filter', keepNulls: true)",
        ),
      );
      expect(chopper, containsCode(r"xIds : _$parameterList(xIds, ',')"));
      expect(chopper, containsCode(r"id : _$pathParameter('id', id)"));
      expect(chopper, containsCode('includeNullQueryVars: true'));

      final dio = _generate(spec, dio: true, includeNullQueryVars: true);
      expect(
        dio,
        containsCode(
          "..._dioQueryList('ids', ids, dio.ListFormat.csv, keepNulls: true),",
        ),
      );
      expect(
        dio,
        containsCode("..._dioQueryObject('filter', filter, keepNulls: true),"),
      );
      expect(
        dio,
        containsCode(r"if (xIds != null) 'X-Ids': _$parameterList(xIds, ','),"),
      );

      for (final dio in [false, true]) {
        expect(
          _generate(spec, dio: dio),
          isNot(containsCode('keepNulls: true')),
        );
      }
    });
  });

  group('Run-time helpers', () {
    test('Should emit only used helpers once after the service', () {
      final spec = _v3(
        '{ "name": "id", "in": "path", "required": true, "style": "label", '
        '"schema": { "type": "integer" } }',
        path: '/items/{id}',
      );

      for (final dio in [false, true]) {
        final result = _generate(spec, dio: dio);

        for (final helper in [
          r'String _$parameterText(',
          r'Object? _$parameterJson(',
          r'List<String> _$parameterItems(',
          r'String _$pathParameter(',
        ]) {
          expect(_compact(helper).allMatches(result).length, 1, reason: helper);
        }
        for (final helper in [
          r'_$parameterList',
          r'_$queryObject',
          r'_$cookieHeader',
          '_dioQueryList',
          '_dioQueryObject',
          '_dioCookieHeader',
        ]) {
          expect(result, isNot(contains(helper)), reason: helper);
        }
        // After the last method of the service.
        expect(
          result.indexOf(_compact(r'String _$parameterText(')),
          greaterThan(result.lastIndexOf("operationId:'getItems'")),
        );
      }
    });

    test('Should keep the Dio helpers unchanged and add new ones after them', () {
      final spec = _v3(
        '{ "name": "ids", "in": "query", "explode": false, "schema": $_intArray }, '
        '{ "name": "filter", "in": "query", "style": "deepObject", '
        '"schema": { "\$ref": "#/components/schemas/Filter" } }, '
        '{ "name": "session", "in": "cookie", "schema": { "type": "string" } }',
      );

      final raw =
          SwaggerRequestsGenerator(
            GeneratorOptions(
              inputFolder: '',
              outputFolder: '',
              httpClient: HttpClientType.dio,
            ),
          ).generate(
            swaggerRoot: SwaggerRoot.parse(spec),
            className: 'ItemsService',
            fileName: 'items_service',
            allEnums: [],
          );

      expect(raw, contains('\n${SwaggerDioRequestsHelper.helpers}\n'));
      final dioHelpers = raw.indexOf(SwaggerDioRequestsHelper.helpers);
      final names = [
        r'String _$parameterText(',
        r'Object? _$parameterJson(',
        r'List<String> _$parameterItems(',
        r'String? _$cookieHeader(',
        'Map<String, dynamic> _dioQueryList(',
        'Map<String, dynamic> _dioQueryObject(',
        'Map<String, Object?> _dioCookieHeader(',
      ];
      var previous = dioHelpers;
      for (final name in names) {
        final index = raw.indexOf('// ignore: unused_element\n$name');
        expect(index, greaterThan(previous), reason: name);
        expect(name.allMatches(raw).length, 1, reason: name);
        previous = index;
      }
      expect(raw, isNot(contains(r'_$queryObject')));
      expect(raw, isNot(contains(r'_$pathParameter')));
    });

    test('Should not emit Dio helpers with Chopper', () {
      final spec = _v3(
        '{ "name": "ids", "in": "query", "explode": false, "schema": $_intArray }, '
        '{ "name": "session", "in": "cookie", "schema": { "type": "string" } }',
      );

      final result = _generate(spec);
      expect(result, contains(r'_$parameterList('));
      expect(result, contains(r'_$cookieHeader('));
      expect(result, isNot(contains('_dio')));
    });
  });

  group('Specs without these features', () {
    const plainSpec =
        '''
{
  "openapi": "3.0.0",
  "info": { "title": "Items", "version": "1.0.0" },
  "paths": {
    "/items/{id}": {
      "get": {
        "operationId": "getItem",
        "parameters": [
          { "name": "id", "in": "path", "required": true, "schema": { "type": "integer" } },
          { "name": "ids", "in": "query", "schema": $_intArray },
          { "name": "q", "in": "query", "schema": { "type": "string" } },
          { "name": "filter", "in": "query", "schema": { "\$ref": "#/components/schemas/Filter" } },
          { "name": "status", "in": "query", "schema": { "\$ref": "#/components/schemas/Status" } },
          { "name": "X-Trace", "in": "header", "schema": { "type": "string" } }
        ],
        "responses": { "200": { "description": "ok" } }
      }
    }
  },
  "components": { "schemas": $_schemas }
}
''';

    test('Should not contain the new helpers or parameters', () {
      for (final dio in [false, true]) {
        for (final includeNullQueryVars in [false, true]) {
          _expectNoNewCode(
            _generate(
              plainSpec,
              dio: dio,
              includeNullQueryVars: includeNullQueryVars,
            ),
          );
        }
      }
    });

    test('Should generate the same code for explicit defaults', () {
      String withKeywords(
        String spec,
        Map<String, Map<String, dynamic>> keywords,
      ) {
        final json = jsonDecode(spec) as Map<String, dynamic>;
        final operation =
            json['paths'].values.first['get'] as Map<String, dynamic>;
        for (final parameter in operation['parameters'] as List) {
          parameter.addAll(keywords[parameter['name']] ?? const {});
        }
        return jsonEncode(json);
      }

      final v3Pairs = [
        {
          'ids': {'style': 'form', 'explode': true},
          'id': {'style': 'simple'},
          'q': {'style': 'form'},
          'X-Trace': {'style': 'simple', 'explode': false},
        },
        {
          'ids': {'explode': true},
          'id': {'style': 'simple', 'explode': false},
          'q': {'style': 'form', 'explode': true},
          'status': {'style': 'form', 'explode': false},
        },
        {
          'ids': {'style': 'deepObject'},
          'q': {'style': 'spaceDelimited'},
        },
      ];

      final v2Spec = _v2(
        '{ "name": "id", "in": "path", "required": true, "type": "integer" }, '
        '{ "name": "ids", "in": "query", "type": "array", "items": { "type": "integer" } }, '
        '{ "name": "q", "in": "query", "type": "string" }, '
        '{ "name": "X-Trace", "in": "header", "type": "string" }',
        path: '/items/{id}',
      );
      final v2Pairs = [
        {
          'ids': {'collectionFormat': 'multi'},
          'q': {'collectionFormat': 'csv'},
          'X-Trace': {'collectionFormat': 'csv'},
        },
      ];

      for (final dio in [false, true]) {
        for (final includeNullQueryVars in [false, true]) {
          String generate(String spec) => _generate(
            spec,
            dio: dio,
            includeNullQueryVars: includeNullQueryVars,
          );

          for (final (spec, pairs) in [
            (plainSpec, v3Pairs),
            (v2Spec, v2Pairs),
          ]) {
            final expected = generate(spec);
            for (final keywords in pairs) {
              expect(
                generate(withKeywords(spec, keywords)),
                expected,
                reason: 'dio: $dio, $keywords',
              );
            }
          }
        }
      }
    });
  });
}

import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_server.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _paths = '''
{
  "/pets": {
    "get": { "operationId": "listPets", "responses": { "200": { "description": "ok" } } }
  }
}
''';

String _openApiSpec(String servers) =>
    '''
{
  "openapi": "3.0.0",
  "servers": $servers,
  "paths": $_paths
}
''';

String _swaggerSpec(String hostAndBasePath) =>
    '''
{
  "swagger": "2.0",
  $hostAndBasePath
  "paths": $_paths
}
''';

GeneratorOptions _options({
  HttpClientType httpClient = HttpClientType.chopper,
  bool withBaseUrl = true,
  bool addBasePathToRequests = false,
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    httpClient: httpClient,
    withBaseUrl: withBaseUrl,
    addBasePathToRequests: addBasePathToRequests,
  );
}

void main() {
  group('Default base URL from OpenAPI 3 servers', () {
    test('Should use an absolute server URL as it is', () {
      final result = generateRequests(
        _openApiSpec('[{ "url": "https://api.example.com/v1" }]'),
      );

      expect(
        result,
        containsCode(
          "baseUrl: baseUrl ?? Uri.parse('https://api.example.com/v1')",
        ),
      );
    });

    test('Should use the first of several servers', () {
      final result = generateRequests(
        _openApiSpec('''
[
  { "url": "https://api.example.com/v1" },
  { "url": "https://staging.example.com/v1" }
]
'''),
      );

      expect(result, containsCode("Uri.parse('https://api.example.com/v1')"));
      expect(result, isNot(contains('staging')));
    });

    test('Should replace server variables by their default values', () {
      final result = generateRequests(
        _openApiSpec('''
[
  {
    "url": "{scheme}://{env}.example.com:{port}/v1",
    "variables": {
      "scheme": { "default": "https", "enum": ["https", "http"] },
      "env": { "default": "prod" },
      "port": { "default": 443 }
    }
  }
]
'''),
      );

      expect(
        result,
        containsCode("Uri.parse('https://prod.example.com:443/v1')"),
      );
    });

    test('Should put http:// in front of a relative server URL', () {
      final result = generateRequests(_openApiSpec('[{ "url": "/api/v3" }]'));

      expect(result, containsCode("Uri.parse('http:///api/v3')"));
    });

    test(
      'Should keep http:// without a host for an OpenAPI 3 spec without servers',
      () {
        final result = generateRequests(_openApiSpec('[]'));

        expect(
          result,
          containsCode("baseUrl: baseUrl ?? Uri.parse('http://')"),
        );
      },
    );

    test(
      'Should not add the server path to request paths with add_base_path_to_requests',
      () {
        final result = generateRequests(
          _openApiSpec('[{ "url": "https://api.example.com/v1" }]'),
          options: _options(addBasePathToRequests: true),
        );

        expect(result, containsCode("@GET(path: '/pets')"));
        expect(result, containsCode("Uri.parse('https://api.example.com/v1')"));
      },
    );

    test('Should use only the baseUrl parameter without with_base_url', () {
      final result = generateRequests(
        _openApiSpec('[{ "url": "https://api.example.com/v1" }]'),
        options: _options(withBaseUrl: false),
      );

      expect(
        result,
        containsCode('errorConverter: errorConverter, baseUrl: baseUrl);'),
      );
      expect(result, isNot(contains('api.example.com')));
    });

    test('Should use the server URL in the Dio client', () {
      final result = generateRequests(
        _openApiSpec('[{ "url": "https://api.example.com/v1" }]'),
        options: _options(httpClient: HttpClientType.dio),
      );

      expect(
        result,
        containsCode(
          "dio.BaseOptions(baseUrl: (baseUrl ?? Uri.parse('https://api.example.com/v1')).toString())",
        ),
      );
    });

    test(
      'Should use only the baseUrl parameter in the Dio client without with_base_url',
      () {
        final result = generateRequests(
          _openApiSpec('[{ "url": "https://api.example.com/v1" }]'),
          options: _options(httpClient: HttpClientType.dio, withBaseUrl: false),
        );

        expect(
          result,
          containsCode("dio.BaseOptions(baseUrl: baseUrl?.toString() ?? '')"),
        );
        expect(result, isNot(contains('api.example.com')));
      },
    );

    test('Should escape a dollar sign and a quote in the server URL', () {
      final result = generateRequests(
        _openApiSpec(r'''[{ "url": "https://api.example.com/$web/it's" }]'''),
      );

      expect(
        result,
        containsCode(r"Uri.parse('https://api.example.com/\$web/it\'s')"),
      );
    });

    test('Should escape a dollar sign in the server URL of the Dio client', () {
      final result = generateRequests(
        _openApiSpec(r'[{ "url": "https://api.example.com/$web" }]'),
        options: _options(httpClient: HttpClientType.dio),
      );

      expect(
        result,
        containsCode(r"Uri.parse('https://api.example.com/\$web')"),
      );
    });

    test('Should write a server back as JSON', () {
      final server = SwaggerServer.fromJson({
        'url': 'https://{env}.example.com',
        'variables': {
          'env': {'default': 'prod'},
        },
      });

      expect(server.toJson()['url'], 'https://{env}.example.com');
      expect(server.variables['env']?.toJson(), {'default': 'prod'});
    });
  });

  group('Default base URL of Swagger 2 specs', () {
    test('Should use http://, host and basePath', () {
      final result = generateRequests(
        _swaggerSpec(
          '"host": "api.example.com", "basePath": "/v1", "schemes": ["https"],',
        ),
      );

      expect(result, containsCode("Uri.parse('http://api.example.com/v1')"));
    });

    test('Should write a basePath without host like a relative server URL', () {
      final result = generateRequests(_swaggerSpec('"basePath": "/api/v3",'));

      expect(result, containsCode("Uri.parse('http:///api/v3')"));
    });
  });
}

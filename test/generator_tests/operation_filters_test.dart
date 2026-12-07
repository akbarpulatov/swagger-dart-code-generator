import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

final _spec = openApiPaths('''
{
  "/animals": {
    "get": {
      "tags": ["animals"],
      "parameters": [{ "name": "kind", "in": "query", "schema": { "type": "string", "enum": ["cat", "dog"] } }],
      "responses": {
        "200": {
          "description": "ok",
          "content": { "application/json": { "schema": { "type": "object", "properties": { "count": { "type": "integer" } } } } }
        }
      }
    }
  },
  "/owners": {
    "get": {
      "tags": ["owners"],
      "parameters": [{ "name": "sort", "in": "query", "schema": { "type": "string", "enum": ["name", "age"] } }],
      "responses": {
        "200": {
          "description": "ok",
          "content": {
            "application/json": {
              "schema": { "type": "object", "properties": { "order": { "type": "string", "enum": ["asc", "desc"] } } }
            }
          }
        }
      }
    },
    "post": {
      "tags": ["owners", "admin"],
      "requestBody": {
        "content": { "application/json": { "schema": { "type": "object", "properties": { "name": { "type": "string" } } } } }
      },
      "responses": {
        "201": {
          "description": "created",
          "content": { "application/json": { "schema": { "type": "object", "properties": { "id": { "type": "string" } } } } }
        }
      }
    }
  },
  "/health": {
    "get": {
      "responses": {
        "200": {
          "description": "ok",
          "content": { "application/json": { "schema": { "type": "object", "properties": { "up": { "type": "boolean" } } } } }
        }
      }
    }
  }
}
''');

final _swagger2Spec = swaggerPaths('''
{
  "/pets": {
    "get": {
      "tags": ["pets"],
      "responses": {
        "200": { "description": "ok", "schema": { "type": "object", "properties": { "name": { "type": "string" } } } }
      }
    }
  },
  "/stores": {
    "get": {
      "tags": ["stores"],
      "parameters": [{ "name": "city", "in": "query", "type": "string", "enum": ["rome", "oslo"] }],
      "responses": {
        "200": { "description": "ok", "schema": { "type": "object", "properties": { "open": { "type": "boolean" } } } }
      }
    }
  }
}
''');

GeneratorOptions _options({
  List<String> includePaths = const [],
  List<String> excludePaths = const [],
  List<String> includeTags = const [],
  List<String> excludeTags = const [],
  HttpClientType httpClient = HttpClientType.chopper,
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    includePaths: includePaths,
    excludePaths: excludePaths,
    includeTags: includeTags,
    excludeTags: excludeTags,
    httpClient: httpClient,
  );
}

/// Names of the public service methods generated for [spec].
List<String> _methodNames(String spec, GeneratorOptions options) {
  final requests = generateRequests(spec, options: options);
  final matches = RegExp(r'>> ([a-z]\w*)\(').allMatches(requests);

  return matches.map((match) => match.group(1)!).toList();
}

List<String> _enumNames(String spec, GeneratorOptions options) {
  final enums = SwaggerCodeGenerator().generateAllEnums(
    root: SwaggerRoot.parse(spec),
    fileName: 'pets',
    options: options,
  );

  return enums.map((e) => e.name).toList();
}

void main() {
  group('include_paths and exclude_paths', () {
    test('Should not generate the response models of excluded paths', () {
      final models = generateModels(
        _spec,
        options: _options(excludePaths: ['^/owners']),
      );

      expect(models, isNot(contains(r'OwnersGet$Response')));
      expect(models, isNot(contains(r'OwnersPost$Response')));
      expect(models, containsCode(r'class AnimalsGet$Response{'));
    });

    test('Should generate the response models of included paths', () {
      final models = generateModels(
        _spec,
        options: _options(includePaths: ['^/owners']),
      );

      expect(models, containsCode(r'class OwnersGet$Response{'));
      expect(models, containsCode(r'class OwnersPost$Response{'));
      expect(models, containsCode(r'class OwnersPost$RequestBody{'));
      expect(models, isNot(contains(r'AnimalsGet$Response')));
    });

    test(
      'Should keep the models of GET operations when a path regexp matches "get"',
      () {
        final models = generateModels(
          _spec,
          options: _options(excludePaths: ['get']),
        );

        expect(models, containsCode(r'class AnimalsGet$Response{'));
        expect(models, containsCode(r'class HealthGet$Response{'));
      },
    );

    test('Should not generate the request body models of excluded paths', () {
      final models = generateModels(
        _spec,
        options: _options(excludePaths: ['^/owners']),
      );

      expect(models, isNot(contains(r'OwnersPost$RequestBody')));
    });

    test('Should not generate the enums of excluded paths', () {
      final names = _enumNames(_spec, _options(excludePaths: ['^/owners']));

      expect(names, ['AnimalsGetKind']);
    });

    test('Should generate the enums of every path without filters', () {
      final names = _enumNames(_spec, _options());

      expect(names, [
        'AnimalsGetKind',
        r'OwnersGet$ResponseOrder',
        'OwnersGetSort',
      ]);
    });
  });

  group('include_tags and exclude_tags', () {
    test('Should generate every operation without tag filters', () {
      final names = _methodNames(_spec, _options());

      expect(names, ['animalsGet', 'ownersGet', 'ownersPost', 'healthGet']);
    });

    test('Should generate only operations with an included tag', () {
      final names = _methodNames(_spec, _options(includeTags: ['owners']));

      expect(names, ['ownersGet', 'ownersPost']);
    });

    test('Should skip operations with an excluded tag', () {
      final names = _methodNames(_spec, _options(excludeTags: ['owners']));

      expect(names, ['animalsGet', 'healthGet']);
    });

    test('Should include an operation when one of its tags is included', () {
      final names = _methodNames(_spec, _options(includeTags: ['admin']));

      expect(names, ['ownersPost']);
    });

    test('Should skip an operation when one of its tags is excluded', () {
      final names = _methodNames(
        _spec,
        _options(includeTags: ['owners'], excludeTags: ['admin']),
      );

      expect(names, ['ownersGet']);
    });

    test('Should skip untagged operations when include_tags is set', () {
      final names = _methodNames(
        _spec,
        _options(includeTags: ['animals', 'owners']),
      );

      expect(names, ['animalsGet', 'ownersGet', 'ownersPost']);
    });

    test('Should match tag names exactly', () {
      final names = _methodNames(
        _spec,
        _options(includeTags: ['Owners', 'own.*']),
      );

      expect(names, isEmpty);
    });

    test('Should apply include_paths together with tags', () {
      final names = _methodNames(
        _spec,
        _options(includePaths: ['^/owners'], excludeTags: ['admin']),
      );

      expect(names, ['ownersGet']);
    });

    test('Should apply exclude_paths together with tags', () {
      final names = _methodNames(
        _spec,
        _options(
          excludePaths: ['^/animals'],
          includeTags: ['animals', 'owners'],
        ),
      );

      expect(names, ['ownersGet', 'ownersPost']);
    });

    test('Should filter Dio services by tag', () {
      final names = _methodNames(
        _spec,
        _options(includeTags: ['owners'], httpClient: HttpClientType.dio),
      );

      expect(names, ['ownersGet', 'ownersPost']);
    });

    test('Should leave no mapping or metadata of a skipped operation', () {
      final requests = generateRequests(
        _spec,
        options: _options(excludeTags: ['owners']),
      );

      expect(requests, isNot(contains('Owners')));
      expect(requests, isNot(contains('"owners"')));
      expect(requests, contains('"animals"'));
    });

    test('Should not generate the models of skipped operations', () {
      final models = generateModels(
        _spec,
        options: _options(excludeTags: ['owners']),
      );

      expect(models, isNot(contains('Owners')));
      expect(models, containsCode(r'class AnimalsGet$Response{'));
      expect(models, containsCode(r'class HealthGet$Response{'));
    });

    test('Should not generate the enums of skipped operations', () {
      final names = _enumNames(_spec, _options(includeTags: ['animals']));

      expect(names, ['AnimalsGetKind']);
    });

    test('Should filter Swagger 2 operations by tag', () {
      final options = _options(includeTags: ['stores']);

      expect(_methodNames(_swagger2Spec, options), ['storesGet']);
      expect(_enumNames(_swagger2Spec, options), ['StoresGetCity']);
    });

    test(
      'Should not generate models and enums of skipped Swagger 2 operations',
      () {
        final options = _options(includeTags: ['pets']);
        final models = generateModels(_swagger2Spec, options: options);

        expect(models, containsCode(r'class PetsGet$Response{'));
        expect(models, isNot(contains('Stores')));
        expect(_enumNames(_swagger2Spec, options), isEmpty);
      },
    );
  });
}

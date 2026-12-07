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

GeneratorOptions _options({
  List<String> includePaths = const [],
  List<String> excludePaths = const [],
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    includePaths: includePaths,
    excludePaths: excludePaths,
  );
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
}

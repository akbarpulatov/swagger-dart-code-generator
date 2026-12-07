import 'dart:io';

import 'package:swagger_dart_code_generator/src/code_generators/unused_models.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_files_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

/// Paths with one `GET /pets` operation that returns [schema].
String _getPets(String schema) =>
    '''
{
  "/pets": {
    "get": {
      "responses": {
        "200": { "description": "ok", "content": { "application/json": { "schema": $schema } } }
      }
    }
  }
}
''';

final _returnsPet = _getPets(r'{ "$ref": "#/components/schemas/Pet" }');

/// Paths with `GET /owners` (tag `owners`), which returns `Owner`, and
/// `GET /stores` (tag `stores`), which returns `Store`.
const _ownersAndStores = r'''
{
  "/owners": {
    "get": {
      "tags": ["owners"],
      "responses": {
        "200": { "description": "ok", "content": { "application/json": { "schema": { "$ref": "#/components/schemas/Owner" } } } }
      }
    }
  },
  "/stores": {
    "get": {
      "tags": ["stores"],
      "responses": {
        "200": { "description": "ok", "content": { "application/json": { "schema": { "$ref": "#/components/schemas/Store" } } } }
      }
    }
  }
}
''';

const _ownerAndStoreSchemas = r'''
{
  "schemas": {
    "Owner": { "type": "object", "properties": { "name": { "type": "string" } } },
    "Store": { "type": "object", "properties": { "city": { "type": "string" } } }
  }
}
''';

GeneratorOptions _options({
  bool pruneUnusedModels = true,
  List<String> keepModels = const [],
  List<String> includeTags = const [],
  List<String> excludePaths = const [],
  bool buildOnlyModels = false,
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    pruneUnusedModels: pruneUnusedModels,
    keepModels: keepModels,
    includeTags: includeTags,
    excludePaths: excludePaths,
    buildOnlyModels: buildOnlyModels,
  );
}

SwaggerRoot _pruned(String spec, GeneratorOptions options) {
  final root = SwaggerRoot.parse(spec);
  removeUnusedModels(root, options);
  return root;
}

/// Names of the models of `components.schemas` and `definitions` that are
/// left after pruning.
List<String> _keptSchemas(String spec, [GeneratorOptions? options]) {
  final root = _pruned(spec, options ?? _options());

  return [...root.definitions.keys, ...?root.components?.schemas.keys];
}

void main() {
  group('removeUnusedModels', () {
    test('Should keep every schema when prune_unused_models is off', () {
      final spec = openApiPaths(
        _returnsPet,
        components:
            '{ "schemas": { "Pet": { "type": "object" }, "Unused": { "type": "object" } } }',
      );

      expect(_keptSchemas(spec, _options(pruneUnusedModels: false)), [
        'Pet',
        'Unused',
      ]);
    });

    test('Should remove the schemas that no operation uses', () {
      final spec = openApiPaths(
        _returnsPet,
        components:
            '{ "schemas": { "Pet": { "type": "object" }, "Unused": { "type": "object" } } }',
      );

      expect(_keptSchemas(spec), ['Pet']);
    });

    test('Should keep the schemas of error responses', () {
      final spec = openApiPaths(
        r'''
{
  "/pets": {
    "get": {
      "responses": {
        "200": { "description": "ok" },
        "404": { "description": "missing", "content": { "application/json": { "schema": { "$ref": "#/components/schemas/ApiError" } } } }
      }
    }
  }
}
''',
        components:
            '{ "schemas": { "ApiError": { "type": "object" }, "Unused": { "type": "object" } } }',
      );

      expect(_keptSchemas(spec), ['ApiError']);
    });

    test('Should keep the used components.responses and their schemas', () {
      final spec = openApiPaths(
        r'''
{
  "/pets": {
    "get": {
      "responses": {
        "404": { "$ref": "#/components/responses/NotFound" }
      }
    }
  }
}
''',
        components: r'''
{
  "responses": {
    "NotFound": { "description": "missing", "content": { "application/json": { "schema": { "$ref": "#/components/schemas/ApiError" } } } },
    "Gone": { "description": "gone", "content": { "application/json": { "schema": { "$ref": "#/components/schemas/Unused" } } } }
  },
  "schemas": { "ApiError": { "type": "object" }, "Unused": { "type": "object" } }
}
''',
      );

      final root = _pruned(spec, _options());

      expect(root.components!.responses.keys, ['NotFound']);
      expect(root.components!.schemas.keys, ['ApiError']);
    });

    test('Should keep the schema of a response content ref', () {
      final spec = openApiPaths(
        r'''
{
  "/pets": {
    "get": {
      "responses": {
        "200": { "description": "ok", "content": { "application/json": { "ref": "#/components/schemas/Pet" } } }
      }
    }
  }
}
''',
        components:
            '{ "schemas": { "Pet": { "type": "object" }, "Unused": { "type": "object" } } }',
      );

      expect(_keptSchemas(spec), ['Pet']);
    });

    test('Should keep the schemas of inline request bodies', () {
      final spec = openApiPaths(
        r'''
{
  "/pets": {
    "post": {
      "requestBody": { "content": { "application/json": { "schema": { "$ref": "#/components/schemas/NewPet" } } } },
      "responses": { "201": { "description": "created" } }
    }
  }
}
''',
        components:
            '{ "schemas": { "NewPet": { "type": "object" }, "Unused": { "type": "object" } } }',
      );

      expect(_keptSchemas(spec), ['NewPet']);
    });

    test('Should keep the used components.requestBodies and their schemas', () {
      final spec = openApiPaths(
        r'''
{
  "/pets": {
    "put": {
      "requestBody": { "$ref": "#/components/requestBodies/PetBody" },
      "responses": { "200": { "description": "ok" } }
    }
  }
}
''',
        components: r'''
{
  "requestBodies": {
    "PetBody": { "content": { "application/json": { "schema": { "$ref": "#/components/schemas/Pet" } } } },
    "OtherBody": { "content": { "application/json": { "schema": { "$ref": "#/components/schemas/Unused" } } } }
  },
  "schemas": { "Pet": { "type": "object" }, "Unused": { "type": "object" } }
}
''',
      );

      final root = _pruned(spec, _options());

      expect(root.components!.requestBodies.keys, ['PetBody']);
      expect(root.components!.schemas.keys, ['Pet']);
    });

    test('Should keep the schemas of operation and path parameters', () {
      final spec = openApiPaths(
        r'''
{
  "/pets/{id}": {
    "parameters": [{ "name": "id", "in": "path", "required": true, "schema": { "$ref": "#/components/schemas/PetId" } }],
    "get": {
      "parameters": [{ "name": "sort", "in": "query", "schema": { "$ref": "#/components/schemas/Sort" } }],
      "responses": { "200": { "description": "ok" } }
    }
  }
}
''',
        components:
            '{ "schemas": { "PetId": { "type": "string" }, "Sort": { "type": "string", "enum": ["asc", "desc"] }, "Unused": { "type": "object" } } }',
      );

      expect(_keptSchemas(spec), ['PetId', 'Sort']);
    });

    test('Should keep the schemas of parameters from components', () {
      final spec = openApiPaths(
        r'''
{
  "/pets": {
    "get": {
      "parameters": [{ "$ref": "#/components/parameters/sort" }],
      "responses": { "200": { "description": "ok" } }
    }
  }
}
''',
        components: r'''
{
  "parameters": { "sort": { "name": "sort", "in": "query", "schema": { "$ref": "#/components/schemas/Sort" } } },
  "schemas": { "Sort": { "type": "string", "enum": ["asc", "desc"] }, "Unused": { "type": "object" } }
}
''',
      );

      expect(_keptSchemas(spec), ['Sort']);
    });

    final references = {
      'properties':
          r'{ "type": "object", "properties": { "child": { "$ref": "#/components/schemas/Child" } } }',
      'nested properties':
          r'{ "type": "object", "properties": { "a": { "type": "object", "properties": { "b": { "$ref": "#/components/schemas/Child" } } } } }',
      'items':
          r'{ "type": "array", "items": { "$ref": "#/components/schemas/Child" } }',
      'additionalProperties':
          r'{ "type": "object", "additionalProperties": { "$ref": "#/components/schemas/Child" } }',
      'allOf': r'{ "allOf": [{ "$ref": "#/components/schemas/Child" }] }',
      'oneOf': r'{ "oneOf": [{ "$ref": "#/components/schemas/Child" }] }',
      'anyOf': r'{ "anyOf": [{ "$ref": "#/components/schemas/Child" }] }',
      'discriminator.mapping with a reference':
          r'{ "type": "object", "discriminator": { "propertyName": "kind", "mapping": { "child": "#/components/schemas/Child" } } }',
      'discriminator.mapping with a name':
          r'{ "type": "object", "discriminator": { "propertyName": "kind", "mapping": { "child": "Child" } } }',
    };

    references.forEach((kind, petSchema) {
      test('Should keep the schemas a used schema refers to in $kind', () {
        final spec = openApiPaths(
          _returnsPet,
          components:
              '{ "schemas": { "Pet": $petSchema, "Child": { "type": "object" }, "Unused": { "type": "object" } } }',
        );

        expect(_keptSchemas(spec), ['Pet', 'Child']);
      });
    });

    test('Should remove a subtype that only extends a used schema', () {
      final spec = openApiPaths(
        _returnsPet,
        components: r'''
{
  "schemas": {
    "Pet": { "type": "object", "properties": { "name": { "type": "string" } } },
    "Dog": { "allOf": [{ "$ref": "#/components/schemas/Pet" }, { "type": "object", "properties": { "breed": { "type": "string" } } }] }
  }
}
''',
      );

      expect(_keptSchemas(spec), ['Pet']);
    });

    test('Should keep a schema that refers to itself', () {
      final spec = openApiPaths(
        _returnsPet,
        components: r'''
{
  "schemas": {
    "Pet": { "type": "object", "properties": { "parent": { "$ref": "#/components/schemas/Pet" } } },
    "Unused": { "type": "object" }
  }
}
''',
      );

      expect(_keptSchemas(spec), ['Pet']);
    });

    test('Should keep schemas that refer to each other', () {
      final spec = openApiPaths(
        _returnsPet,
        components: r'''
{
  "schemas": {
    "Pet": { "type": "object", "properties": { "owner": { "$ref": "#/components/schemas/Owner" } } },
    "Owner": { "type": "object", "properties": { "pets": { "type": "array", "items": { "$ref": "#/components/schemas/Pet" } } } },
    "Unused": { "type": "object", "properties": { "pet": { "$ref": "#/components/schemas/Pet" } } }
  }
}
''',
      );

      expect(_keptSchemas(spec), ['Pet', 'Owner']);
    });

    test('Should remove the schemas that only excluded operations use', () {
      final spec = openApiPaths(
        _ownersAndStores,
        components: _ownerAndStoreSchemas,
      );

      expect(_keptSchemas(spec, _options(includeTags: ['owners'])), ['Owner']);
      expect(_keptSchemas(spec, _options(excludePaths: ['^/owners'])), [
        'Store',
      ]);
    });

    test('Should keep the schemas of keep_models and what they use', () {
      final spec = openApiPaths(
        _returnsPet,
        components: r'''
{
  "schemas": {
    "Pet": { "type": "object" },
    "Extra": { "type": "object", "properties": { "part": { "$ref": "#/components/schemas/Part" } } },
    "Part": { "type": "object" },
    "Unused": { "type": "object" }
  }
}
''',
      );

      expect(_keptSchemas(spec, _options(keepModels: ['Extra'])), [
        'Pet',
        'Extra',
        'Part',
      ]);
    });

    test('Should ignore keep_models names that do not match exactly', () {
      final spec = openApiPaths(
        _returnsPet,
        components:
            '{ "schemas": { "Pet": { "type": "object" }, "Extra": { "type": "object" } } }',
      );

      final options = _options(keepModels: ['extra', 'Ext.*', 'Missing']);

      expect(_keptSchemas(spec, options), ['Pet']);
    });

    test('Should keep every schema with build_only_models', () {
      final spec = openApiPaths(
        _returnsPet,
        components:
            '{ "schemas": { "Pet": { "type": "object" }, "Unused": { "type": "object" } } }',
      );

      expect(_keptSchemas(spec, _options(buildOnlyModels: true)), [
        'Pet',
        'Unused',
      ]);
    });

    test('Should keep only keep_models in a spec without operations', () {
      final spec = openApiSchemas(
        '{ "Pet": { "type": "object" }, "Unused": { "type": "object" } }',
      );

      expect(_keptSchemas(spec), isEmpty);
      expect(_keptSchemas(spec, _options(keepModels: ['Pet'])), ['Pet']);
    });
  });

  group('removeUnusedModels for Swagger 2', () {
    test('Should keep the definitions of responses and body parameters', () {
      final spec = swaggerPaths(
        r'''
{
  "/pets": {
    "get": {
      "responses": { "200": { "description": "ok", "schema": { "$ref": "#/definitions/Pet" } } }
    },
    "post": {
      "parameters": [{ "name": "body", "in": "body", "schema": { "$ref": "#/definitions/NewPet" } }],
      "responses": { "201": { "description": "created" } }
    }
  }
}
''',
        definitions:
            '{ "Pet": { "type": "object" }, "NewPet": { "type": "object" }, "Unused": { "type": "object" } }',
      );

      expect(_keptSchemas(spec), ['Pet', 'NewPet']);
    });

    test('Should keep the definitions that used definitions refer to', () {
      final spec = swaggerPaths(
        r'''
{
  "/pets": {
    "get": {
      "responses": { "200": { "description": "ok", "schema": { "$ref": "#/definitions/Pet" } } }
    }
  }
}
''',
        definitions: r'''
{
  "Pet": { "type": "object", "properties": { "toys": { "type": "array", "items": { "$ref": "#/definitions/Toy" } } } },
  "Toy": { "type": "object" },
  "Unused": { "type": "object" }
}
''',
      );

      expect(_keptSchemas(spec), ['Pet', 'Toy']);
    });

    test('Should follow originalRef', () {
      final spec = swaggerPaths(
        r'''
{
  "/pets": {
    "get": {
      "responses": { "200": { "description": "ok", "schema": { "originalRef": "Pet" } } }
    }
  }
}
''',
        definitions:
            '{ "Pet": { "type": "object" }, "Unused": { "type": "object" } }',
      );

      expect(_keptSchemas(spec), ['Pet']);
    });

    test('Should keep the definitions of parameters from the root', () {
      const spec = r'''
{
  "swagger": "2.0",
  "parameters": {
    "petBody": { "name": "body", "in": "body", "schema": { "$ref": "#/definitions/Pet" } }
  },
  "paths": {
    "/pets": {
      "post": {
        "parameters": [{ "$ref": "#/parameters/petBody" }],
        "responses": { "201": { "description": "created" } }
      }
    }
  },
  "definitions": { "Pet": { "type": "object" }, "Unused": { "type": "object" } }
}
''';

      expect(_keptSchemas(spec), ['Pet']);
    });

    test('Should keep the definition that parameter items refer to', () {
      final spec = swaggerPaths(
        r'''
{
  "/pets": {
    "get": {
      "parameters": [{ "name": "ids", "in": "query", "type": "array", "items": { "$ref": "#/definitions/PetId" } }],
      "responses": { "200": { "description": "ok" } }
    }
  }
}
''',
        definitions:
            '{ "PetId": { "type": "string" }, "Unused": { "type": "object" } }',
      );

      expect(_keptSchemas(spec), ['PetId']);
    });
  });

  group('prune_unused_models in the generated files', () {
    test('Should leave out the classes and enums of unused schemas', () {
      final files = _generateZoo(_options());

      final main = files['zoo.swagger.dart']!;
      final enums = files['zoo.enums.swagger.dart']!;

      expect(main, contains('class Owner {'));
      expect(main, contains('sealed class Animal {'));
      expect(main, contains('class Dog implements Animal {'));
      expect(main, isNot(contains('Puppy')));
      expect(enums, contains('enum Mood {'));
      expect(enums, isNot(contains('Color')));
    });

    test('Should leave out the models of excluded operations', () {
      final files = _generateZoo(_options(includeTags: ['animals']));

      final main = files['zoo.swagger.dart']!;

      expect(main, contains('sealed class Animal {'));
      expect(main, contains('putIfAbsent(Animal,'));
      expect(main, isNot(contains('class Owner')));
      expect(files.keys, isNot(contains('zoo.enums.swagger.dart')));
    });

    test('Should leave the unused models out of the separate models file', () {
      final files = _generateZoo(
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          separateModels: true,
          pruneUnusedModels: true,
        ),
      );

      final models = files['zoo.models.swagger.dart']!;

      expect(models, contains('class Owner {'));
      expect(models, isNot(contains('Puppy')));
    });

    test('Should generate the models of keep_models', () {
      final files = _generateZoo(_options(keepModels: ['Puppy']));

      expect(files['zoo.swagger.dart'], contains('class Puppy {'));
    });

    test('Should change nothing with keep_models alone', () {
      final pruneOff = _options(pruneUnusedModels: false, keepModels: ['Dog']);

      expect(
        _generateZoo(pruneOff),
        _generateZoo(_options(pruneUnusedModels: false)),
      );
    });

    test('Should give the same files for the same parsed root twice', () {
      final root = SwaggerRoot.parse(_zooSpec);
      final generator = SwaggerFilesGenerator(_options());

      final first = generator.generateSpecFiles(
        root: root,
        fileNameWithExtension: 'zoo.json',
      );
      final second = generator.generateSpecFiles(
        root: root,
        fileNameWithExtension: 'zoo.json',
      );

      expect(second, first);
    });

    test('Should leave out the unused definitions of a Swagger 2 spec', () {
      final files = generateSwaggerFiles(
        specContents: _petStore,
        fileName: 'pets.json',
        options: _options(includeTags: ['store']),
      );

      final main = files['pets.swagger.dart']!;

      expect(main, contains('class Order {'));
      expect(main, isNot(contains('class Pet {')));
      expect(main, isNot(contains('class User {')));
    });

    test('Should give the same files for the same Swagger 2 root twice', () {
      final root = SwaggerRoot.parse(_petStore);
      final generator = SwaggerFilesGenerator(_options(includeTags: ['store']));

      final first = generator.generateSpecFiles(
        root: root,
        fileNameWithExtension: 'pets.json',
      );
      final second = generator.generateSpecFiles(
        root: root,
        fileNameWithExtension: 'pets.json',
      );

      expect(second, first);
    });
  });
}

/// Swagger 2 pet store of the example.
final _petStore = File(
  'example/input_folder/pet_service_json.json',
).readAsStringSync();

Map<String, String> _generateZoo(GeneratorOptions options) {
  return generateSwaggerFiles(
    specContents: _zooSpec,
    fileName: 'zoo.json',
    options: options,
  );
}

/// `GET /owners` (tag `owners`) uses `Owner` and its enum `Mood`,
/// `GET /animals` (tag `animals`) uses the union `Animal` of `Cat` and `Dog`.
/// `Puppy` (a subtype of `Dog`) and the enum `Color` are not used.
const _zooSpec = r'''
{
  "openapi": "3.0.1",
  "info": { "title": "Zoo", "version": "1.0.0" },
  "paths": {
    "/owners": {
      "get": {
        "tags": ["owners"],
        "responses": {
          "200": { "description": "ok", "content": { "application/json": { "schema": { "$ref": "#/components/schemas/Owner" } } } }
        }
      }
    },
    "/animals": {
      "get": {
        "tags": ["animals"],
        "responses": {
          "200": { "description": "ok", "content": { "application/json": { "schema": { "type": "array", "items": { "$ref": "#/components/schemas/Animal" } } } } }
        }
      }
    }
  },
  "components": {
    "schemas": {
      "Owner": { "type": "object", "properties": { "name": { "type": "string" }, "mood": { "$ref": "#/components/schemas/Mood" } } },
      "Mood": { "type": "string", "enum": ["happy", "sad"] },
      "Animal": {
        "oneOf": [{ "$ref": "#/components/schemas/Cat" }, { "$ref": "#/components/schemas/Dog" }],
        "discriminator": { "propertyName": "kind" }
      },
      "Cat": { "type": "object", "properties": { "kind": { "type": "string" } } },
      "Dog": { "type": "object", "properties": { "kind": { "type": "string" } } },
      "Puppy": { "allOf": [{ "$ref": "#/components/schemas/Dog" }, { "type": "object", "properties": { "age": { "type": "integer" } } }] },
      "Color": { "type": "string", "enum": ["red", "blue"] }
    }
  }
}
''';

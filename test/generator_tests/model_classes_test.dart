import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _responsesSpec = '''
{
  "openapi": "3.0.0",
  "paths": {
    "/pets/{id}": {
      "get": {
        "responses": {
          "200": {
            "description": "ok",
            "content": {
              "application/json": {
                "schema": {
                  "title": "PetWithOwner",
                  "allOf": [
                    { "\$ref": "#/components/schemas/Pet" },
                    { "type": "object", "properties": { "owner": { "type": "string" } } }
                  ]
                }
              }
            }
          }
        }
      },
      "put": {
        "responses": {
          "200": {
            "description": "ok",
            "content": {
              "application/json": {
                "schema": {
                  "type": "array",
                  "items": { "type": "object", "properties": { "changed": { "type": "boolean" } } }
                }
              }
            }
          }
        }
      },
      "post": {
        "requestBody": {
          "content": {
            "application/json": {
              "schema": { "type": "object", "properties": { "note": { "type": "string" } } }
            }
          }
        },
        "responses": {
          "201": {
            "description": "created",
            "content": {
              "application/json": {
                "schema": { "type": "object", "properties": { "created": { "type": "boolean" } } }
              }
            }
          }
        }
      }
    }
  },
  "components": {
    "schemas": {
      "Pet": { "type": "object", "properties": { "name": { "type": "string" } } }
    }
  }
}
''';

void main() {
  group('Top level array schemas', () {
    final models = generateModels(
      openApiSchemas('''
{
  "Id": { "type": "string" },
  "Pet": { "type": "object", "properties": { "name": { "type": "string" } } },
  "IdList": { "type": "array", "items": { "\$ref": "#/components/schemas/Id" } },
  "PetList": { "type": "array", "items": { "\$ref": "#/components/schemas/Pet" } },
  "Numbers": { "type": "array", "items": { "type": "integer" } },
  "Rows": {
    "type": "array",
    "items": {
      "type": "object",
      "properties": {
        "cell": { "type": "object", "properties": { "value": { "type": "string" } } },
        "notes": { "type": "array", "items": { "type": "string" } }
      }
    }
  },
  "Bare": { "type": "array" }
}
'''),
    );

    test('Should alias a list of primitive references', () {
      expect(models, containsCode('typedef IdList = List<String>;'));
    });

    test('Should alias a list of model references', () {
      expect(models, containsCode('typedef PetList = List<Pet>;'));
    });

    test('Should alias a list of primitives as a list of objects', () {
      expect(models, containsCode('typedef Numbers = List<Object>;'));
    });

    test('Should alias a list without items as a list of objects', () {
      expect(models, containsCode('typedef Bare = List<Object>;'));
    });

    test('Should generate an item class for a list of inline objects', () {
      expect(models, containsCode(r'typedef Rows = List<Rows$Item>;'));
      expect(models, containsCode(r'class Rows$Item{'));
      expect(models, containsCode(r'final Rows$Item$Cell? cell;'));
      expect(models, containsCode(r'class Rows$Item$Cell{'));
    });

    test('Should keep lists inside item classes untyped', () {
      expect(models, containsCode('final List<Object>? notes;'));
    });
  });

  group('Top level anyOf schemas', () {
    test('Should alias an object with constraint-only anyOf as a map', () {
      final models = generateModels(
        openApiSchemas('''
{ "Patch": { "type": "object", "anyOf": [{ "required": ["a"] }, { "required": ["b"] }] } }
'''),
      );

      expect(models, containsCode('typedef Patch = Map<String, dynamic>;'));
    });

    test('Should alias an untyped constraint-only anyOf as an object', () {
      final models = generateModels(
        openApiSchemas('''
{ "Patch": { "anyOf": [{ "required": ["a"] }] } }
'''),
      );

      expect(models, containsCode('typedef Patch = Object;'));
    });
  });

  group('Models of responses and request bodies', () {
    final models = generateModels(_responsesSpec);

    test('Should generate a class for an inline object response', () {
      expect(models, containsCode(r'class PetsIdPost$Response{'));
      expect(models, containsCode('final bool? created;'));
    });

    test('Should generate a class for a titled allOf response', () {
      expect(models, containsCode('class PetWithOwner{'));
      expect(models, containsCode('final String? owner;'));
      expect(models, containsCode('final String? name;'));
    });

    test('Should generate an item class for an array response', () {
      expect(
        models,
        containsCode(
          r'typedef PetsIdPut$Response = List<PetsIdPut$Response$Item>;',
        ),
      );
      expect(models, containsCode(r'class PetsIdPut$Response$Item{'));
    });

    test('Should generate a class for an inline object request body', () {
      expect(models, containsCode(r'class PetsIdPost$RequestBody{'));
      expect(models, containsCode('final String? note;'));
    });

    test(
      'Should not generate response models for paths outside include_paths',
      () {
        final result = generateModels(
          _responsesSpec,
          options: GeneratorOptions(
            inputFolder: '',
            outputFolder: '',
            includePaths: ['^/stores'],
          ),
        );

        expect(result, isNot(contains(r'PetsIdPost$Response')));
        expect(result, isNot(contains('PetWithOwner')));
      },
    );

    test('Should generate response models for paths in include_paths', () {
      final result = generateModels(
        _responsesSpec,
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          includePaths: ['^/pets'],
        ),
      );

      // The service of /pets/{id} returns PetsIdPost$Response.
      expect(result, containsCode(r'class PetsIdPost$Response{'));
    });

    test('Should not generate response models when every path is excluded', () {
      final result = generateModels(
        _responsesSpec,
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          excludePaths: ['.*'],
        ),
      );

      expect(result, isNot(contains(r'PetsIdPost$Response')));
    });
  });

  group('allOf inheritance', () {
    final models = generateModels(
      openApiSchemas('''
{
  "Pet": {
    "type": "object",
    "required": ["name"],
    "properties": {
      "name": { "type": "string" },
      "owner": { "type": "object", "properties": { "email": { "type": "string" } } }
    }
  },
  "Dog": {
    "allOf": [
      { "\$ref": "#/components/schemas/Pet" },
      { "type": "object", "required": ["bark"], "properties": { "bark": { "type": "boolean" } } }
    ]
  },
  "Puppy": {
    "allOf": [
      { "\$ref": "#/components/schemas/Dog" },
      { "type": "object", "properties": { "age": { "type": "integer" } } }
    ]
  },
  "Named": {
    "allOf": [{ "\$ref": "#/components/schemas/Pet" }],
    "properties": { "nickname": { "type": "string" } }
  },
  "Marker": { "allOf": [{ "\$ref": "#/components/schemas/Empty" }] },
  "Empty": { "type": "object" }
}
'''),
    );

    test('Should copy the properties and required list of the parent', () {
      final dog = modelClass(models, 'Dog');

      expect(dog, containsCode('final bool bark;'));
      expect(dog, containsCode('final String name;'));
      expect(dog, containsCode(r'final Dog$Owner? owner;'));
      expect(models, containsCode(r'class Dog$Owner{'));
    });

    test('Should copy the properties of the grandparent', () {
      final puppy = modelClass(models, 'Puppy');

      expect(puppy, containsCode('final int? age;'));
      expect(puppy, containsCode('final String name;'));
      expect(puppy, containsCode('final bool bark;'));
    });

    test('Should generate inner classes inherited from the grandparent', () {
      // Puppy declares `final Puppy$Owner? owner;`.
      expect(models, containsCode(r'class Puppy$Owner{'));
    });

    test('Should keep an own inner class over the grandparent one', () {
      final result = generateModels(
        openApiSchemas('''
{
  "Pet": {
    "type": "object",
    "properties": {
      "owner": { "type": "object", "properties": { "email": { "type": "string" } } }
    }
  },
  "Dog": { "allOf": [{ "\$ref": "#/components/schemas/Pet" }] },
  "Kitten": {
    "allOf": [
      {
        "type": "object",
        "properties": {
          "owner": { "type": "object", "properties": { "phone": { "type": "string" } } }
        }
      },
      { "\$ref": "#/components/schemas/Dog" }
    ]
  }
}
'''),
      );

      expect(
        modelClass(result, r'Kitten$Owner'),
        containsCode('final String? phone;'),
      );
    });

    test('Should merge own properties with the allOf reference', () {
      final named = modelClass(models, 'Named');

      expect(named, containsCode('final String? nickname;'));
      expect(named, containsCode('final String name;'));
    });

    test('Should generate an empty class when no properties are inherited', () {
      expect(models, containsCode('class Marker{ const Marker();'));
    });
  });

  group('Required properties of oneOf and anyOf', () {
    test(
      'Should keep the properties of an object constrained with anyOf',
      () {
        final models = generateModels(
          openApiSchemas('''
{
  "Search": {
    "type": "object",
    "properties": { "term": { "type": "string" }, "page": { "type": "integer" } },
    "anyOf": [{ "required": ["term"] }, { "required": ["page"] }]
  }
}
'''),
        );

        expect(models, containsCode('class Search{'));
        expect(models, containsCode('final String? term;'));
      },
      skip:
          'bug: an object with properties and a constraint-only anyOf becomes '
          '`typedef X = Map<String, dynamic>`, its properties are dropped',
    );

    test('Should require properties listed by a single oneOf entry', () {
      final models = generateModels(
        openApiSchemas('''
{
  "Query": {
    "type": "object",
    "properties": { "term": { "type": "string" }, "page": { "type": "integer" } },
    "oneOf": [{ "required": ["page"] }]
  }
}
'''),
      );

      expect(models, containsCode('final String? term;'));
      expect(models, containsCode('final int page;'));
    });

    test('Should stop following circular allOf references', () {
      final models = generateModels(
        openApiSchemas('''
{
  "A": { "allOf": [{ "\$ref": "#/components/schemas/B" }], "properties": { "a": { "type": "string" } } },
  "B": { "allOf": [{ "\$ref": "#/components/schemas/A" }], "properties": { "b": { "type": "string" } } }
}
'''),
      );

      expect(models, containsCode('class A{'));
      expect(models, containsCode('class B{'));
    });
  });

  group('Class names', () {
    test('Should prefix class names that start with a digit', () {
      final models = generateModels(
        openApiSchemas('''
{ "2FaCode": { "type": "object", "properties": { "code": { "type": "string" } } } }
'''),
      );

      expect(models, containsCode(r'class $2FaCode{'));
    });
  });

  group('Swagger 2 models', () {
    test('Should generate models of definitions and list enums', () {
      final models = generateModels('''
{
  "swagger": "2.0",
  "paths": {},
  "definitions": {
    "Sizes": { "type": "array", "items": { "type": "string", "enum": ["S", "M"] } },
    "Shirt": {
      "type": "object",
      "properties": { "sizes": { "\$ref": "#/definitions/Sizes" } }
    }
  }
}
''');

      expect(models, containsCode('class Shirt{'));
      expect(models, containsCode('final List<enums.Sizes>? sizes;'));
      expect(models, isNot(contains('class Sizes')));
    });
  });
}

import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _components = '''
{
  "schemas": {
    "Color": { "type": "string", "enum": ["red", "green"] },
    "Colors": { "type": "array", "items": { "\$ref": "#/components/schemas/Color" } },
    "Tag": { "type": "object", "properties": { "label": { "type": "string" } } },
    "TagList": { "type": "array", "items": { "\$ref": "#/components/schemas/Tag" } },
    "Numbers": { "type": "array", "items": { "type": "integer" } },
    "Prices": { "type": "array", "items": { "type": "number" } },
    "Rows": {
      "type": "array",
      "items": { "type": "object", "properties": { "cell": { "type": "string" } } }
    },
    "Name": { "type": "string" },
    "NameList": { "type": "array", "items": { "\$ref": "#/components/schemas/Name" } },
    "Grid": { "type": "array", "items": { "\$ref": "#/components/schemas/Prices" } }
  }
}
''';

String _petsService(String operation, {GeneratorOptions? options}) {
  return generateRequests(
    openApiPaths('{ "/pets": { $operation } }', components: _components),
    options: options,
  );
}

String _registration(String model) =>
    'generatedMapping.putIfAbsent($model, () => $model.fromJsonFactory);';

const _noContent = '"responses": { "200": { "description": "ok" } }';

String _jsonResponse(String schema) =>
    '"responses": { "200": { "description": "ok", '
    '"content": { "application/json": { "schema": $schema } } } }';

void main() {
  group('Models of parameters', () {
    test('Should register the items of a referenced list of models', () {
      final result = _petsService('''
"get": {
  "parameters": [
    { "name": "tags", "in": "query", "schema": { "\$ref": "#/components/schemas/TagList" } }
  ],
  $_noContent
}
''');

      expect(result, containsCode(_registration('Tag')));
    });

    test('Should not register the items of a referenced list of enums', () {
      final result = _petsService('''
"get": {
  "parameters": [
    { "name": "colors", "in": "query", "schema": { "\$ref": "#/components/schemas/Colors" } }
  ],
  $_noContent
}
''');

      expect(result, isNot(contains('putIfAbsent')));
    });

    test('Should not register the items of a referenced list of strings', () {
      final result = _petsService('''
"get": {
  "parameters": [
    { "name": "names", "in": "query", "schema": { "\$ref": "#/components/schemas/NameList" } }
  ],
  $_noContent
}
''');

      expect(result, isNot(contains('putIfAbsent')));
    });

    test(
      'Should register the item class of a referenced list of inline objects',
      () {
        final result = _petsService('''
"get": {
  "parameters": [
    { "name": "rows", "in": "query", "schema": { "\$ref": "#/components/schemas/Rows" } }
  ],
  ${_jsonResponse('{ "\$ref": "#/components/schemas/Tag" }')}
}
''');

        expect(result, containsCode(_registration(r'Rows$Item')));
        expect(result, isNot(contains(r'Tag$Item')));
      },
    );

    test(
      'Should not register an item class for a referenced list of numbers',
      () {
        final result = _petsService('''
"get": {
  "parameters": [
    { "name": "prices", "in": "query", "schema": { "\$ref": "#/components/schemas/Prices" } }
  ],
  $_noContent
}
''');

        expect(result, isNot(contains('putIfAbsent')));
      },
    );
  });

  group('Models of request bodies', () {
    test('Should register the items of a referenced list of models', () {
      final result = _petsService('''
"post": {
  "requestBody": {
    "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/TagList" } } }
  },
  $_noContent
}
''');

      expect(result, containsCode(_registration('Tag')));
    });

    test(
      'Should not register anything for a referenced list of primitives',
      () {
        final result = _petsService('''
"post": {
  "requestBody": {
    "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Numbers" } } }
  },
  $_noContent
}
''');

        expect(result, isNot(contains('putIfAbsent')));
      },
    );

    test(
      'Should not register an item class for a referenced list of numbers',
      () {
        final result = _petsService('''
"post": {
  "requestBody": {
    "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Prices" } } }
  },
  $_noContent
}
''');

        expect(result, isNot(contains('putIfAbsent')));
      },
    );

    test('Should not register the items of a referenced list of enums', () {
      final result = _petsService('''
"post": {
  "requestBody": {
    "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Colors" } } }
  },
  $_noContent
}
''');

      expect(result, isNot(contains('putIfAbsent')));
    });
  });

  group('Models of responses', () {
    test(
      'Should register the item class of a referenced list of inline objects',
      () {
        final result = _petsService('''
"get": { ${_jsonResponse('{ "\$ref": "#/components/schemas/Rows" }')} }
''');

        expect(result, containsCode(_registration(r'Rows$Item')));
      },
    );

    test(
      'Should not register an item class for a referenced list of numbers',
      () {
        final result = _petsService('''
"get": { ${_jsonResponse('{ "\$ref": "#/components/schemas/Prices" }')} }
''');

        expect(result, isNot(contains('putIfAbsent')));
      },
    );

    test('Should not register the items of a referenced list of enums', () {
      final result = _petsService('''
"get": { ${_jsonResponse('{ "\$ref": "#/components/schemas/Colors" }')} }
''');

      expect(result, isNot(contains('putIfAbsent')));
    });

    test('Should not register the items of a referenced list of lists', () {
      final result = _petsService('''
"get": { ${_jsonResponse('{ "\$ref": "#/components/schemas/Grid" }')} }
''');

      expect(result, isNot(contains('putIfAbsent')));
    });

    test('Should not register the enum of an inline list of enums', () {
      final result = _petsService('''
"get": {
  ${_jsonResponse('{ "type": "array", "items": { "\$ref": "#/components/schemas/Color" } }')}
}
''');

      expect(result, isNot(contains('putIfAbsent')));
    });

    test('Should keep registering the items of a list of an unknown schema', () {
      final result = generateRequests(
        openApiPaths(
          '{ "/pets": { "get": { ${_jsonResponse('{ "\$ref": "#/components/schemas/Pets" }')} } } }',
          components: '''
{
  "schemas": {
    "Pets": { "type": "array", "items": { "\$ref": "#/components/schemas/Missing" } }
  }
}
''',
        ),
      );

      expect(result, containsCode(_registration('Missing')));
    });

    test(
      'Should register the item class of an inline list of inline objects',
      () {
        final result = _petsService('''
"get": {
  ${_jsonResponse('{ "type": "array", "items": { "type": "object", "properties": { "a": { "type": "string" } } } }')}
}
''');

        expect(result, containsCode(_registration(r'PetsGet$Response$Item')));
      },
    );

    test('Should register the class of an inline object', () {
      final result = _petsService('''
"get": { ${_jsonResponse('{ "type": "object", "properties": { "a": { "type": "string" } } }')} }
''');

      expect(result, containsCode(_registration(r'PetsGet$Response')));
    });

    test('Should register the class of a titled allOf schema', () {
      final result = _petsService('''
"get": {
  ${_jsonResponse('{ "title": "TaggedPet", "allOf": [{ "\$ref": "#/components/schemas/Tag" }] }')}
}
''');

      expect(result, containsCode(_registration('TaggedPet')));
    });
  });

  group('Models of Swagger 2 responses', () {
    String definitionsService(String schema) => generateRequests(
      swaggerPaths(
        '{ "/pets": { "get": { "responses": { "200": { "description": "ok", "schema": $schema } } } } }',
        definitions: '''
{
  "Color": { "type": "string", "enum": ["red", "green"] },
  "Colors": { "type": "array", "items": { "\$ref": "#/definitions/Color" } },
  "Prices": { "type": "array", "items": { "type": "number" } }
}
''',
      ),
    );

    test(
      'Should not register an item class for a referenced list of numbers',
      () {
        final result = definitionsService(
          '{ "\$ref": "#/definitions/Prices" }',
        );

        expect(result, isNot(contains('putIfAbsent')));
      },
    );

    test('Should not register the items of a referenced list of enums', () {
      final result = definitionsService('{ "\$ref": "#/definitions/Colors" }');

      expect(result, isNot(contains('putIfAbsent')));
    });

    test('Should not register the enum of an inline list of enums', () {
      final result = definitionsService(
        '{ "type": "array", "items": { "\$ref": "#/definitions/Color" } }',
      );

      expect(result, isNot(contains('putIfAbsent')));
    });
  });

  group('Model registration options', () {
    final operation =
        '''
"get": { ${_jsonResponse('{ "\$ref": "#/components/schemas/TagList" }')} }
''';

    test('Should register models with model_postfix', () {
      final result = _petsService(
        operation,
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          modelPostfix: 'Dto',
        ),
      );

      expect(result, containsCode(_registration('TagDto')));
    });

    test('Should not register models without with_converter', () {
      final result = _petsService(
        operation,
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          withConverter: false,
        ),
      );

      // generatedMapping lives in client_mapping.dart, which the builder
      // does not write without with_converter.
      expect(result, isNot(contains('generatedMapping')));
    });

    test('Should use the Chopper JSON converter without with_converter', () {
      final result = _petsService(
        operation,
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          withConverter: false,
        ),
      );

      expect(
        result,
        containsCode('converter: converter ?? chopper.JsonConverter(),'),
      );
    });
  });

  group('Model registration with model_postfix', () {
    String postfixService(String operation) => _petsService(
      operation,
      options: GeneratorOptions(
        inputFolder: '',
        outputFolder: '',
        modelPostfix: 'Dto',
      ),
    );

    String queryParameter(String schema) =>
        '"parameters": [{ "name": "q", "in": "query", "schema": { "\$ref": "#/components/schemas/$schema" } }]';

    test('Should register a referenced model parameter', () {
      final result = postfixService('''
"get": { ${queryParameter('Tag')}, $_noContent }
''');

      expect(result, containsCode(_registration('TagDto')));
    });

    test('Should register the items of a referenced list parameter', () {
      final result = postfixService('''
"get": { ${queryParameter('TagList')}, $_noContent }
''');

      expect(result, containsCode(_registration('TagDto')));
    });

    test('Should register the item class of a list parameter', () {
      final result = postfixService('''
"get": { ${queryParameter('Rows')}, $_noContent }
''');

      expect(result, containsCode(_registration(r'Rows$ItemDto')));
    });

    test('Should register the items of a referenced list body', () {
      final result = postfixService('''
"post": {
  "requestBody": {
    "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/TagList" } } }
  },
  $_noContent
}
''');

      expect(result, containsCode(_registration('TagDto')));
    });

    test('Should register the item class of a referenced list response', () {
      final result = postfixService('''
"get": { ${_jsonResponse('{ "\$ref": "#/components/schemas/Rows" }')} }
''');

      expect(result, containsCode(_registration(r'Rows$ItemDto')));
    });

    test('Should register the item class of an inline list response', () {
      final result = postfixService('''
"get": {
  ${_jsonResponse('{ "type": "array", "items": { "type": "object", "properties": { "a": { "type": "string" } } } }')}
}
''');

      expect(result, containsCode(_registration(r'PetsGet$Response$ItemDto')));
    });
  });
}

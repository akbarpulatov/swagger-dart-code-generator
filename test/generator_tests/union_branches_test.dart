import 'package:test/test.dart';

import 'spec_test_helpers.dart';

/// The generated union class [name] of [models], up to the next class.
String _unionClass(String models, String name) {
  final start = models.indexOf('class $name {');
  if (start == -1) {
    return '';
  }

  final end = models.indexOf('\nclass ', start + 1);
  return models.substring(start, end == -1 ? models.length : end);
}

void main() {
  final models = generateModels(
    openApiSchemas('''
{
  "Base": { "type": "object", "required": ["id"], "properties": { "id": { "type": "string" } } },
  "Cat": {
    "allOf": [
      { "\$ref": "#/components/schemas/Base" },
      { "type": "object", "required": ["meow"], "properties": { "meow": { "type": "boolean" } } }
    ]
  },
  "Dog": { "type": "object", "required": ["bark"], "properties": { "bark": { "type": "boolean" } } },
  "CatAlias": { "\$ref": "#/components/schemas/Cat" },
  "CatList": { "type": "array", "items": { "\$ref": "#/components/schemas/Cat" } },
  "Sizes": { "type": "array", "items": { "type": "string", "enum": ["S", "M"] } },
  "AliasPet": {
    "oneOf": [{ "\$ref": "#/components/schemas/CatAlias" }, { "\$ref": "#/components/schemas/Dog" }]
  },
  "Many": {
    "oneOf": [
      { "\$ref": "#/components/schemas/CatList" },
      { "\$ref": "#/components/schemas/Sizes" },
      { "\$ref": "#/components/schemas/Dog" }
    ]
  },
  "Loose": {
    "anyOf": [
      { "\$ref": "#/components/schemas/Dog" },
      { "type": "object", "properties": { "x": { "type": "string" } } },
      { "type": "number" },
      { "type": "array", "items": { "type": "string" } }
    ]
  },
  "Ghost": {
    "oneOf": [{ "\$ref": "#/components/schemas/Nope" }, { "\$ref": "#/components/schemas/Nada" }]
  }
}
'''),
  );

  group('Referenced branches', () {
    test('Should follow a schema that only references another schema', () {
      final union = _unionClass(models, 'AliasPet');

      expect(
        union,
        containsCode('AliasPet.fromCat(Cat value) : json = value.toJson();'),
      );
      expect(union, containsCode('Cat? get asCat {'));
    });

    test('Should check the required keys inherited through allOf', () {
      final union = _unionClass(models, 'AliasPet');

      expect(
        union,
        containsCode("if (!const ['id', 'meow'].every(json.containsKey))"),
      );
    });

    test('Should use a referenced list of models as a model list branch', () {
      final union = _unionClass(models, 'Many');

      expect(
        union,
        containsCode(
          'Many.fromCatList(List<Cat> value) : json = value.map((e) => e.toJson()).toList();',
        ),
      );
      expect(union, containsCode('List<Cat>? get asCatList {'));
    });

    test('Should use a referenced list of enums as a list branch', () {
      final union = _unionClass(models, 'Many');

      expect(
        union,
        containsCode('Many.fromList(List<dynamic> value) : json = value;'),
      );
      expect(union, containsCode('return json is List ? json : null;'));
    });
  });

  group('Inline branches', () {
    test('Should use an inline object as a map branch', () {
      final union = _unionClass(models, 'Loose');

      expect(
        union,
        containsCode(
          'Loose.fromMap(Map<String, dynamic> value) : json = value;',
        ),
      );
      expect(
        union,
        containsCode(
          'Map<String, dynamic>? get asMap { final json = this.json; '
          'return json is Map<String, dynamic> ? json : null; }',
        ),
      );
    });

    test('Should read a number branch as a double', () {
      final union = _unionClass(models, 'Loose');

      expect(
        union,
        containsCode('Loose.fromDouble(double value) : json = value;'),
      );
      expect(
        union,
        containsCode(
          'double? get asDouble { final json = this.json; '
          'return json is num ? json.toDouble() : null; }',
        ),
      );
    });

    test('Should use an inline array as a list branch', () {
      final union = _unionClass(models, 'Loose');

      expect(
        union,
        containsCode('Loose.fromList(List<dynamic> value) : json = value;'),
      );
    });
  });

  group('Unions without branches', () {
    test('Should keep the raw json when no branch can be resolved', () {
      final union = _unionClass(models, 'Ghost');

      expect(
        union,
        containsCode('factory Ghost.fromJson(Object? json) => Ghost(json);'),
      );
      expect(union, isNot(contains(' get as')));
      expect(models, contains('Union declared with `oneOf`.'));
    });
  });
}

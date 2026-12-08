import 'package:swagger_dart_code_generator/src/code_generators/swagger_models_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_models_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

const _petSchemas = '''
{
  "Id": { "type": "string" },
  "Count": { "type": "integer" },
  "Flag": { "type": "boolean" },
  "Born": { "type": "string", "format": "datetime" },
  "Color": { "type": "string", "enum": ["red", "green"] },
  "Level": { "type": "integer", "enum": [1, 2] },
  "Levels": { "type": "array", "items": { "type": "integer", "enum": [1, 2] } },
  "Tag": { "type": "object", "properties": { "label": { "type": "string" } } },
  "Pet": {
    "type": "object",
    "required": ["name", "anyColor"],
    "properties": {
      "name": { "type": "string" },
      "status": { "type": "string", "enum": ["available", "sold"] },
      "owner": { "type": "object", "properties": { "email": { "type": "string" } } },
      "visits": {
        "type": "array",
        "items": { "type": "object", "properties": { "date": { "type": "string", "format": "date" } } }
      },
      "id": { "\$ref": "#/components/schemas/Id" },
      "born": { "\$ref": "#/components/schemas/Born" },
      "color": { "\$ref": "#/components/schemas/Color" },
      "levels": { "\$ref": "#/components/schemas/Levels" },
      "mainTag": { "\$ref": "#/components/schemas/Tag" },
      "parent": { "allOf": [{ "\$ref": "#/components/schemas/Pet" }] },
      "shade": { "allOf": [{ "\$ref": "#/components/schemas/Color" }] },
      "aliasId": { "allOf": [{ "\$ref": "#/components/schemas/Id" }] },
      "count": { "allOf": [{ "type": "integer" }] },
      "mixed": { "allOf": [{ "\$ref": "#/components/schemas/Pet" }, { "\$ref": "#/components/schemas/Tag" }] },
      "described": { "allOf": [{ "description": "only a description" }] },
      "nothing": { "anyOf": [{ "type": "null" }] },
      "either": { "anyOf": [{ "type": "string" }, { "type": "integer" }] },
      "anyColor": { "anyOf": [{ "\$ref": "#/components/schemas/Color" }] },
      "colorOrNull": { "anyOf": [{ "\$ref": "#/components/schemas/Color" }, { "type": "null" }] },
      "tagOrNull": { "oneOf": [{ "\$ref": "#/components/schemas/Tag" }, { "type": "null" }] },
      "anything": {},
      "matrix": { "type": "array", "items": { "type": "array", "items": { "type": "string" } } },
      "levelList": { "type": "array", "items": { "\$ref": "#/components/schemas/Level" } },
      "ids": { "type": "array", "items": { "\$ref": "#/components/schemas/Id" } },
      "tags": { "type": "array", "items": { "\$ref": "#/components/schemas/Tag" } },
      "untyped": { "type": "array" },
      "vaccinated": { "type": "boolean", "default": true },
      "meta": { "type": "object", "additionalProperties": true },
      "weight": { "type": "number" },
      "typedRef": { "type": "object", "\$ref": "#/components/schemas/Tag" },
      "typedEnumRef": { "type": "string", "\$ref": "#/components/schemas/Color" },
      "updated": { "type": "string", "format": "date-time" }
    }
  }
}
''';

void main() {
  final models = generateModels(openApiSchemas(_petSchemas));

  group('Primitive properties', () {
    test('Should keep required properties non-nullable', () {
      expect(models, containsCode('final String name;'));
      expect(models, containsCode('final double? weight;'));
      expect(models, containsCode('final DateTime? updated;'));
    });

    test('Should type a property referencing a primitive schema', () {
      expect(models, containsCode("@JsonKey(name: 'id') final String? id;"));
      expect(
        models,
        containsCode("@JsonKey(name: 'born') final DateTime? born;"),
      );
    });

    test('Should use the default of a boolean property', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'vaccinated', defaultValue: true)"),
      );
      expect(models, containsCode('final bool? vaccinated;'));
    });

    test('Should type an object with additionalProperties as a map', () {
      expect(models, containsCode('final Map<String,dynamic>? meta;'));
    });

    test('Should type a property without a schema as dynamic', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'anything') final dynamic anything;"),
      );
    });

    test('Should serialize date properties as dates', () {
      expect(
        models,
        containsCode(
          "@JsonKey(name: 'date', toJson: _dateToJson) final DateTime? date;",
        ),
      );
    });
  });

  group('Enum properties', () {
    test('Should type an inline string enum with a model enum', () {
      expect(models, containsCode('final enums.PetStatus? status;'));
      expect(
        models,
        containsCode(
          'toJson: petStatusNullableToJson, fromJson: petStatusNullableFromJson',
        ),
      );
    });

    test('Should type a reference to an enum schema with the enum', () {
      expect(models, containsCode('final enums.Color? color;'));
      expect(
        models,
        containsCode(
          'toJson: colorNullableToJson, fromJson: colorNullableFromJson',
        ),
      );
    });

    test('Should type a reference to a list enum schema as a list', () {
      expect(models, containsCode('final List<enums.Levels>? levels;'));
      expect(
        models,
        containsCode('toJson: levelsListToJson, fromJson: levelsListFromJson'),
      );
    });

    test('Should type a list of enum references', () {
      expect(models, containsCode('final List<enums.Level>? levelList;'));
      expect(
        models,
        containsCode('toJson: levelListToJson, fromJson: levelListFromJson'),
      );
    });

    test('Should type a typed property with an enum reference', () {
      expect(models, containsCode('final enums.Color? typedEnumRef;'));
    });
  });

  group('Object properties', () {
    test('Should type an inline object with an inner class', () {
      expect(models, containsCode(r'final Pet$Owner? owner;'));
      expect(models, containsCode(r'class Pet$Owner{'));
    });

    test('Should type a list of inline objects with an item class', () {
      expect(models, containsCode(r'final List<Pet$Visits$Item>? visits;'));
      expect(models, containsCode(r'class Pet$Visits$Item{'));
    });

    test('Should type references to models', () {
      expect(models, containsCode('final Tag? mainTag;'));
      expect(models, containsCode('final List<Tag>? tags;'));
      expect(
        models,
        containsCode("@JsonKey(name: 'tags', defaultValue: <Tag>[])"),
      );
    });

    test('Should type a typed property with a model reference', () {
      expect(models, containsCode('final Tag? typedRef;'));
    });
  });

  group('List properties', () {
    test('Should type a list of lists', () {
      expect(models, containsCode('final List<List<String?>>? matrix;'));
    });

    test('Should type a list of primitive references with the primitive', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'ids', defaultValue: <String>[])"),
      );
      expect(models, containsCode('final List<String>? ids;'));
    });

    test('Should type a list without items as a list of objects', () {
      expect(models, containsCode('final List<Object>? untyped;'));
    });
  });

  group('allOf properties', () {
    test('Should type a single model reference with the model', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'parent') final Pet? parent;"),
      );
    });

    test('Should type a single enum reference with the enum', () {
      expect(models, containsCode('final enums.Color? shade;'));
    });

    test('Should type a single primitive reference with the primitive', () {
      expect(models, containsCode('final String? aliasId;'));
    });

    test('Should type a single primitive entry with the primitive', () {
      expect(models, containsCode('final int? count;'));
    });

    test('Should type several references as dynamic', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'mixed') final dynamic mixed;"),
      );
    });

    test('Should type an entry without type or reference as dynamic', () {
      expect(models, containsCode('final dynamic described;'));
    });
  });

  group('anyOf and oneOf properties', () {
    test('Should type a null-only anyOf as dynamic', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'nothing') final dynamic nothing;"),
      );
    });

    test('Should type an anyOf of primitives as dynamic', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'either') final dynamic either;"),
      );
    });

    test('Should type a required single enum branch with the enum', () {
      expect(models, containsCode('final enums.Color anyColor;'));
      expect(
        models,
        containsCode('toJson: colorToJson, fromJson: colorFromJson'),
      );
    });

    test('Should make an enum branch with a null branch nullable', () {
      expect(models, containsCode('final enums.Color? colorOrNull;'));
    });

    test('Should make a oneOf with a null branch nullable', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'tagOrNull') final Tag? tagOrNull;"),
      );
    });
  });

  group('Enum default values', () {
    final result = generateModels(
      openApiSchemas('''
{
  "Color": { "type": "string", "enum": ["red", "dark-green"] },
  "Pet": {
    "type": "object",
    "required": ["color", "favorite"],
    "properties": {
      "color": { "\$ref": "#/components/schemas/Color", "default": "dark-green" },
      "favorite": {
        "type": "array",
        "items": { "\$ref": "#/components/schemas/Color" },
        "default": ["red"]
      },
      "hue": { "allOf": [{ "\$ref": "#/components/schemas/Color" }], "default": "red" }
    }
  }
}
'''),
    );

    test('Should read a required enum with its default value', () {
      expect(
        result,
        containsCode('toJson: colorToJson, fromJson: colorColorFromJson'),
      );
      expect(
        result,
        containsCode(
          'static enums.Color colorColorFromJson(Object? value) '
          '=> colorFromJson(value, enums.Color.darkGreen);',
        ),
      );
    });

    test('Should read an enum list with its default values', () {
      expect(
        result,
        containsCode(
          'static List<enums.Color> colorFavoriteListFromJson(List? value) '
          '=> colorListFromJson(value, [enums.Color.red]);',
        ),
      );
    });

    test('Should read an optional allOf enum with its default value', () {
      expect(
        result,
        containsCode(
          'static enums.Color? colorHueNullableFromJson(Object? value) '
          '=> colorNullableFromJson(value, enums.Color.red);',
        ),
      );
    });
  });

  group('Properties wrapped in a schema', () {
    final result = generateModels(
      openApiSchemas('''
{
  "Id": { "type": "string" },
  "Color": { "type": "string", "enum": ["red", "green"] },
  "Tag": { "type": "object", "properties": { "label": { "type": "string" } } },
  "Pet": {
    "type": "object",
    "required": ["tag", "id", "color"],
    "properties": {
      "tag": { "schema": { "\$ref": "#/components/schemas/Tag" } },
      "id": { "schema": { "\$ref": "#/components/schemas/Id" } },
      "color": { "schema": { "\$ref": "#/components/schemas/Color" } }
    }
  }
}
'''),
    );

    test('Should type a wrapped model reference with the model', () {
      expect(result, containsCode("@JsonKey(name: 'tag') final Tag tag;"));
    });

    test('Should type a wrapped primitive reference with the primitive', () {
      expect(result, containsCode("@JsonKey(name: 'id') final String id;"));
    });

    test('Should type a wrapped enum reference with the enum', () {
      expect(result, containsCode('final enums.Color color;'));
    });
  });

  group('References to a schema that only wraps an enum with allOf', () {
    final result = generateModels(
      openApiSchemas('''
{
  "StatusEnum": { "type": "string", "enum": ["active", "closed"] },
  "Status": { "allOf": [{ "\$ref": "#/components/schemas/StatusEnum" }] },
  "Kind": {
    "description": "Kind of the order.",
    "allOf": [{ "\$ref": "#/components/schemas/StatusEnum" }]
  },
  "MaybeStatus": {
    "nullable": true,
    "allOf": [{ "\$ref": "#/components/schemas/StatusEnum" }]
  },
  "Tag": { "type": "object", "properties": { "label": { "type": "string" } } },
  "TagWrapper": { "allOf": [{ "\$ref": "#/components/schemas/Tag" }] },
  "Order": {
    "type": "object",
    "required": ["status", "maybe"],
    "properties": {
      "status": { "\$ref": "#/components/schemas/Status" },
      "kind": { "\$ref": "#/components/schemas/Kind" },
      "maybe": { "\$ref": "#/components/schemas/MaybeStatus" },
      "history": { "type": "array", "items": { "\$ref": "#/components/schemas/Status" } },
      "direct": { "allOf": [{ "\$ref": "#/components/schemas/Status" }] },
      "tag": { "\$ref": "#/components/schemas/TagWrapper" }
    }
  }
}
'''),
    );

    test('Should type a reference with the enum', () {
      expect(
        result,
        containsCode(
          "@JsonKey(name: 'status', toJson: statusEnumToJson, fromJson: statusEnumFromJson, ) "
          'final enums.StatusEnum status;',
        ),
      );
    });

    test('Should type a reference to a described wrapper with the enum', () {
      expect(result, containsCode('final enums.StatusEnum? kind;'));
    });

    test('Should read a reference to a nullable wrapper as nullable', () {
      expect(
        result,
        containsCode(
          'toJson: statusEnumNullableToJson, fromJson: statusEnumNullableFromJson, ) '
          'final enums.StatusEnum? maybe;',
        ),
      );
    });

    test('Should type a list of references with the enum', () {
      expect(
        result,
        containsCode(
          "@JsonKey(name: 'history', toJson: statusEnumListToJson, fromJson: statusEnumListFromJson, ) "
          'final List<enums.StatusEnum>? history;',
        ),
      );
    });

    test('Should type an allOf reference with the enum', () {
      expect(result, containsCode('final enums.StatusEnum? direct;'));
    });

    test('Should keep the class of the wrapper', () {
      expect(result, containsCode('class Status{ const Status();'));
    });

    test(
      'Should type a reference to a wrapper of a model with the wrapper',
      () {
        expect(result, containsCode('final TagWrapper? tag;'));
      },
    );
  });

  group('Properties with an original reference', () {
    // A model without a `required` list, every property is optional.
    final result = generateModels(
      openApiSchemas('''
{
  "Tag": { "type": "object", "properties": { "label": { "type": "string" } } },
  "Pet": {
    "type": "object",
    "properties": {
      "tag": { "originalRef": "Tag" },
      "oldTag": { "originalRef": "Tag", "readOnly": true }
    }
  }
}
'''),
    );

    test('Should type a required property with the referenced model', () {
      final models = generateModels(
        openApiSchemas('''
{
  "Tag": { "type": "object", "properties": { "label": { "type": "string" } } },
  "Pet": {
    "type": "object",
    "required": ["tag"],
    "properties": { "tag": { "originalRef": "Tag" }, "note": { "originalRef": "Tag" } }
  }
}
'''),
      );

      expect(models, containsCode("@JsonKey(name: 'tag') final Tag tag;"));
      expect(models, containsCode("@JsonKey(name: 'note') final Tag? note;"));
    });

    test('Should make a read-only property nullable', () {
      expect(
        result,
        containsCode("@JsonKey(name: 'oldTag') final Tag? oldTag;"),
      );
    });

    test('Should make an optional property nullable', () {
      expect(result, containsCode("@JsonKey(name: 'tag') final Tag? tag;"));
    });
  });

  group('References to list schemas', () {
    test('Should type a reference to a list of a primitive declared later', () {
      final result = generateModels(
        openApiSchemas('''
{
  "Codes": { "type": "array", "items": { "\$ref": "#/components/schemas/Code" } },
  "Code": { "type": "integer" },
  "Pet": {
    "type": "object",
    "properties": { "codes": { "\$ref": "#/components/schemas/Codes" } }
  }
}
'''),
      );

      expect(result, containsCode('final List<int>? codes;'));
    });
  });

  group('Properties of type enum', () {
    test('Should type a property declared with type enum with its enum', () {
      final result = generateModels(
        openApiSchemas('''
{
  "Pet": {
    "type": "object",
    "properties": { "kind": { "type": "enum", "enum": ["cat", "dog"] } }
  }
}
'''),
      );

      expect(result, containsCode('final enums.PetKind? kind;'));
    });

    test('Should read a required property of type enum with its enum', () {
      final result = generateModels(
        openApiSchemas('''
{
  "Pet": {
    "type": "object",
    "required": ["kind"],
    "properties": { "kind": { "type": "enum", "enum": ["cat", "dog"] } }
  }
}
'''),
      );

      expect(
        result,
        containsCode(
          "@JsonKey(name: 'kind', toJson: petKindToJson, fromJson: petKindFromJson, ) "
          'final enums.PetKind kind;',
        ),
      );
    });

    test('Should type a property of type enum without values as Object', () {
      final result = generateModels(
        openApiSchemas('''
{
  "Pet": {
    "type": "object",
    "properties": { "kind": { "type": "enum" } }
  }
}
'''),
      );

      expect(
        result,
        containsCode("@JsonKey(name: 'kind') final Object? kind;"),
      );
    });

    test('Should type a property of type enum with its enum from items', () {
      final result = generateModels(
        openApiSchemas('''
{
  "Pet": {
    "type": "object",
    "properties": {
      "kind": { "type": "enum", "items": { "type": "string", "enum": ["cat", "dog"] } }
    }
  }
}
'''),
      );

      expect(result, containsCode('final enums.PetKind? kind;'));
    });
  });

  group('Property names', () {
    test('Should rename properties that collide after normalizing', () {
      final result = generateModels(
        openApiSchemas('''
{
  "Pet": {
    "type": "object",
    "properties": {
      "some-name": { "type": "string" },
      "some_name": { "type": "string" },
      "string": { "type": "string" }
    }
  }
}
'''),
      );

      expect(
        result,
        containsCode("@JsonKey(name: 'some-name') final String? someName;"),
      );
      expect(
        result,
        containsCode("@JsonKey(name: 'some_name') final String? \$someName;"),
      );
      expect(
        result,
        containsCode("@JsonKey(name: 'string') final String? \$string;"),
      );
    });

    test('Should keep the enums prefix of a parameter name', () {
      expect(
        SwaggerModelsGenerator.getValidatedParameterName('enums.pet_status'),
        'enums.petStatus',
      );
    });

    test('Should prefix field names that are primitive type names', () {
      final generator = SwaggerModelsGeneratorV3(
        GeneratorOptions(inputFolder: '', outputFolder: ''),
      );

      expect(generator.generateFieldName('integer'), r'$integer');
      expect(generator.generateFieldName('double'), r'$double');
    });
  });
}

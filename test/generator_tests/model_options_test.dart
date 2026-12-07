import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

final _spec = openApiSchemas('''
{
  "Id": { "type": "string" },
  "IdList": { "type": "array", "items": { "\$ref": "#/components/schemas/Id" } },
  "Uuid": { "type": "string", "format": "uuid" },
  "Color": { "type": "string", "enum": ["red", "dark-green"] },
  "Tag": { "type": "object", "properties": { "label": { "type": "string" } } },
  "Rows": {
    "type": "array",
    "items": { "type": "object", "properties": { "cell": { "type": "string" } } }
  },
  "Pet": {
    "type": "object",
    "required": ["name", "color", "best", "idList", "tags", "wrappedId"],
    "properties": {
      "name": { "type": "string", "x-description": "Pet name", "x-order": 1 },
      "count": { "type": "integer" },
      "tag": { "\$ref": "#/components/schemas/Tag", "x-description": "Main tag", "x-order": 2 },
      "tags": {
        "type": "array",
        "items": { "\$ref": "#/components/schemas/Tag" },
        "x-description": "All tags",
        "x-order": 3
      },
      "legacy": { "originalRef": "Tag", "x-description": "Old", "x-order": 4 },
      "color": { "\$ref": "#/components/schemas/Color", "default": "dark-green" },
      "favorite": {
        "type": "array",
        "items": { "\$ref": "#/components/schemas/Color" },
        "default": ["red"]
      },
      "best": { "anyOf": [{ "\$ref": "#/components/schemas/Tag" }] },
      "idList": { "\$ref": "#/components/schemas/IdList" },
      "owners": { "type": "array", "items": { "\$ref": "#/components/schemas/Uuid" } },
      "wrapped": { "schema": { "\$ref": "#/components/schemas/Tag" } },
      "wrappedId": { "schema": { "\$ref": "#/components/schemas/Id" } }
    }
  }
}
''');

GeneratorOptions _options({
  List<String> nullableModels = const [],
  List<String> classesWithNullabeLists = const [],
  List<CustomAnnotationMap> customAnnotations = const [],
  List<DefaultValueMap> defaultValuesMap = const [],
  List<String> generateToJsonFor = const [],
  String modelPostfix = '',
  bool? includeIfNull,
  Map<String, CustomScalar> scalars = const {},
  List<OverridenModelsItem> overridenModels = const [],
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    nullableModels: nullableModels,
    classesWithNullabeLists: classesWithNullabeLists,
    customAnnotations: customAnnotations,
    defaultValuesMap: defaultValuesMap,
    generateToJsonFor: generateToJsonFor,
    modelPostfix: modelPostfix,
    includeIfNull: includeIfNull,
    scalars: scalars,
    overridenModels: overridenModels,
  );
}

void main() {
  group('custom_annotations', () {
    final models = generateModels(
      _spec,
      options: _options(
        customAnnotations: [
          CustomAnnotationMap(
            typeName: 'JsonDescription',
            swaggerKey: 'x-description',
          ),
          CustomAnnotationMap(typeName: 'JsonOrder', swaggerKey: 'x-order'),
        ],
      ),
    );

    test(
      'Should annotate primitive properties with string and number values',
      () {
        expect(
          models,
          containsCode(
            "@JsonDescription('Pet name') @JsonOrder(1) final String name;",
          ),
        );
      },
    );

    test('Should annotate model reference properties', () {
      expect(
        models,
        containsCode(
          "@JsonDescription('Main tag') @JsonOrder(2) final Tag? tag;",
        ),
      );
    });

    test('Should annotate list properties', () {
      expect(
        models,
        containsCode(
          "@JsonDescription('All tags') @JsonOrder(3) final List<Tag> tags;",
        ),
      );
    });

    test('Should annotate properties with an original reference', () {
      expect(
        models,
        containsCode(
          "@JsonDescription('Old') @JsonOrder(4) final Tag? legacy;",
        ),
      );
    });

    test('Should not annotate properties without the swagger key', () {
      expect(models, containsCode("@JsonKey(name: 'count') final int? count;"));
    });
  });

  group('default_values_map', () {
    final models = generateModels(
      _spec,
      options: _options(
        defaultValuesMap: [
          DefaultValueMap(typeName: 'int', defaultValue: '36'),
          DefaultValueMap(typeName: 'String', defaultValue: 'none'),
        ],
      ),
    );

    test('Should use the mapped default of a number property', () {
      expect(models, containsCode("@JsonKey(name: 'count', defaultValue: 36)"));
    });

    test('Should quote the mapped default of a string property', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'name', defaultValue: 'none')"),
      );
    });

    test('Should not add defaults to types that are not mapped', () {
      expect(models, containsCode("@JsonKey(name: 'tag') final Tag? tag;"));
    });
  });

  group('nullable_models', () {
    final models = generateModels(
      _spec,
      options: _options(nullableModels: ['Pet']),
    );

    test('Should make required properties of listed models nullable', () {
      expect(models, containsCode('final String? name;'));
      expect(models, containsCode('final List<Tag>? tags;'));
      expect(models, containsCode('final List<String>? idList;'));
    });

    test('Should read required enums of listed models as nullable', () {
      expect(
        models,
        containsCode(
          'toJson: colorNullableToJson, fromJson: colorColorNullableFromJson',
        ),
      );
      expect(models, containsCode('final enums.Color? color;'));
    });

    test('Should make properties wrapped in a schema nullable', () {
      expect(models, containsCode('final Tag? wrapped;'));
    });

    test(
      'Should make required anyOf properties of listed models nullable',
      () {
        expect(models, containsCode('final Tag? best;'));
      },
      skip:
          'bug: nullable_models is matched against the anyOf property type '
          'instead of the model that owns the property',
    );

    test('Should keep properties of other models as they are', () {
      expect(modelClass(models, 'Tag'), containsCode('final String? label;'));
      expect(
        generateModels(_spec, options: _options(nullableModels: ['Tag'])),
        containsCode('final String name;'),
      );
    });
  });

  group('classes_with_nullable_lists', () {
    final models = generateModels(
      _spec,
      options: _options(classesWithNullabeLists: ['Pet']),
    );

    test('Should not default list properties to an empty list', () {
      expect(
        models,
        containsCode("@JsonKey(name: 'tags') final List<Tag> tags;"),
      );
    });

    test('Should make references to list schemas nullable', () {
      expect(models, containsCode('final List<String>? idList;'));
    });

    test('Should read enum lists with a nullable list reader', () {
      expect(
        models,
        containsCode(
          'fromJson: colorFavoriteNullableListFromJson, defaultValue: null,',
        ),
      );
      expect(
        models,
        containsCode(
          'static List<enums.Color>? colorFavoriteNullableListFromJson(List? value) '
          '=> colorNullableListFromJson(value, [enums.Color.red]);',
        ),
      );
    });

    test('Should keep the empty list default of other models', () {
      final result = generateModels(
        _spec,
        options: _options(classesWithNullabeLists: ['Tag']),
      );

      expect(
        result,
        containsCode("@JsonKey(name: 'tags', defaultValue: <Tag>[])"),
      );
    });
  });

  group('generate_to_json_for', () {
    final models = generateModels(
      _spec,
      options: _options(generateToJsonFor: ['Tag']),
    );

    test('Should generate toJson for listed models', () {
      expect(
        models,
        containsCode('Map<String, dynamic> toJson() => _\$TagToJson(this);'),
      );
      expect(
        models,
        containsCode('@JsonSerializable(explicitToJson: true ) class Tag{'),
      );
    });

    test('Should not generate toJson for other models', () {
      expect(models, isNot(contains(r'_$PetToJson')));
      expect(
        models,
        containsCode(
          '@JsonSerializable(explicitToJson: true , createToJson: false) class Pet{',
        ),
      );
    });
  });

  group('model_postfix', () {
    final models = generateModels(
      _spec,
      options: _options(modelPostfix: 'Dto'),
    );

    test('Should add the postfix to model classes and their references', () {
      expect(models, containsCode('class PetDto{'));
      expect(models, containsCode('final TagDto? tag;'));
      expect(models, containsCode('final List<TagDto> tags;'));
      expect(models, containsCode('final TagDto wrapped;'));
    });

    test('Should add the postfix to a required anyOf reference', () {
      expect(models, containsCode('final TagDto best;'));
    });

    test('Should not add the postfix to enums and primitive aliases', () {
      expect(models, containsCode('final enums.Color color;'));
      expect(models, containsCode('final List<String> idList;'));
    });

    test(
      'Should not add the postfix to a primitive wrapped in a schema',
      () {
        expect(models, containsCode('final String wrappedId;'));
      },
      skip: 'bug: model_postfix turns a schema-wrapped String into `StringDto`',
    );

    test(
      'Should add the postfix to the item class of a list alias',
      () {
        expect(models, containsCode(r'typedef Rows = List<Rows$ItemDto>;'));
      },
      skip:
          r'bug: with model_postfix the list alias points to `Rows$Item` '
          r'but the class is generated as `Rows$ItemDto`',
    );

    test(
      'Should add the postfix to properties with an original reference',
      () {
        expect(models, containsCode('final TagDto? legacy;'));
      },
      skip:
          'bug: model_postfix is not added to the type of a property that '
          'only has `originalRef`',
    );
  });

  group('include_if_null', () {
    test('Should not set includeIfNull by default', () {
      expect(generateModels(_spec), isNot(contains('includeIfNull')));
    });

    test('Should set includeIfNull on every property', () {
      final models = generateModels(
        _spec,
        options: _options(includeIfNull: false),
      );

      expect(
        models,
        containsCode("@JsonKey(name: 'count', includeIfNull: false)"),
      );
      expect(
        models,
        containsCode("@JsonKey(name: 'tag', includeIfNull: false)"),
      );
      expect(
        models,
        containsCode(
          "@JsonKey(name: 'tags', includeIfNull: false, defaultValue: <Tag>[])",
        ),
      );
    });
  });

  group('scalars', () {
    final models = generateModels(
      _spec,
      options: _options(
        scalars: {
          'uuid': CustomScalar(type: 'Uuid', deserialize: 'Uuid.parse'),
        },
      ),
    );

    test(
      'Should type a list of references to a scalar schema with the scalar',
      () {
        expect(models, containsCode('final List<Uuid>? owners;'));
      },
    );

    test(
      'Should convert a list of references to a scalar schema',
      () {
        expect(
          models,
          containsCode(r"@_$UuidJsonConverter() @JsonKey(name: 'owners'"),
        );
      },
      skip:
          'bug: a list of references to a scalar schema gets the scalar type '
          'but no JSON converter',
    );

    test('Should keep the primitive type without the scalar option', () {
      expect(
        generateModels(_spec),
        containsCode('final List<String>? owners;'),
      );
    });
  });

  group('overriden_models', () {
    test('Should not generate an overridden list of inline objects', () {
      final models = generateModels(
        _spec,
        options: _options(
          overridenModels: [
            OverridenModelsItem(
              fileName: 'models',
              overridenModels: [r'Rows$Item'],
              importUrl: 'package:pets/rows.dart',
            ),
          ],
        ),
      );

      expect(models, isNot(contains('typedef Rows')));
      expect(models, isNot(contains(r'class Rows$Item')));
      expect(models, containsCode('class Pet{'));
    });
  });

  group('cut_from_model_names', () {
    test('Should remove the text from model names and their references', () {
      final models = generateModels(
        openApiSchemas('''
{
  "TagDto": { "type": "object", "properties": { "label": { "type": "string" } } },
  "PetDto": {
    "type": "object",
    "properties": { "tag": { "\$ref": "#/components/schemas/TagDto" } }
  }
}
'''),
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          cutFromModelNames: 'Dto',
        ),
      );

      expect(models, containsCode('class Pet{'));
      expect(models, containsCode('class Tag{'));
      expect(models, containsCode('final Tag? tag;'));
      expect(models, isNot(contains('PetDto')));
    });
  });
}

import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

/// Models generated for an `Owner` schema with [properties], the JSON of its
/// `properties`, next to a few schemas the properties can refer to.
String _generate(
  String properties, {
  bool useSchemaDefaultValues = true,
  List<DefaultValueMap> defaultValuesMap = const [],
  List<String> classesWithNullabeLists = const [],
}) {
  final root = SwaggerRoot.parse('''
{
  "openapi": "3.0.1",
  "paths": {},
  "components": {
    "schemas": {
      "Owner": {"type": "object", "required": ["id"], "properties": $properties},
      "Color": {"type": "string", "enum": ["red", "green"], "default": "red"},
      "Name": {"type": "string", "default": "nobody"},
      "Ratio": {"type": "number", "default": 2},
      "Tags": {"type": "array", "items": {"type": "string"}, "default": ["new"]},
      "Pet": {"type": "object", "properties": {"name": {"type": "string"}}}
    }
  }
}''');
  final options = GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    useSchemaDefaultValues: useSchemaDefaultValues,
    defaultValuesMap: defaultValuesMap,
    classesWithNullabeLists: classesWithNullabeLists,
  );
  final generator = SwaggerCodeGenerator();

  final allEnums = generator.generateAllEnums(
    root: root,
    fileName: 'defaults',
    options: options,
  );

  return generator.generateModels(root, 'defaults', options, allEnums);
}

void main() {
  group('use_schema_default_values: false', () {
    test('Should ignore a string default', () {
      final result = _generate(
        '{"nickname": {"type": "string", "default": "anon"}}',
        useSchemaDefaultValues: false,
      );

      expect(result, contains("@JsonKey(name: 'nickname')\n"));
    });

    test('Should keep the boolean default', () {
      final result = _generate(
        '{"active": {"type": "boolean", "default": true}}',
        useSchemaDefaultValues: false,
      );

      expect(result, contains("@JsonKey(name: 'active', defaultValue: true)"));
    });

    test('Should keep the enum default for unknown values only', () {
      final result = _generate(
        '{"status": {"type": "string", "enum": ["on", "off"], "default": "off"}}',
        useSchemaDefaultValues: false,
      );

      expect(
        result,
        contains(
          'ownerStatusStatusNullableFromJson(Object? value) => '
          'ownerStatusNullableFromJson(value, enums.OwnerStatus.off);',
        ),
      );
    });

    test('Should ignore the default of a referenced schema', () {
      final result = _generate(
        r'{"name": {"$ref": "#/components/schemas/Name"}}',
        useSchemaDefaultValues: false,
      );

      expect(result, contains("@JsonKey(name: 'name')\n"));
    });

    test('Should keep default_values_map over the spec default', () {
      final result = _generate(
        '{"nickname": {"type": "string", "default": "anon"}}',
        useSchemaDefaultValues: false,
        defaultValuesMap: [
          DefaultValueMap(typeName: 'String', defaultValue: 'map'),
        ],
      );

      expect(
        result,
        contains("@JsonKey(name: 'nickname', defaultValue: 'map')"),
      );
    });

    test('Should not read a field out of a default_values_map value', () {
      final result = _generate(
        '{"nickname": {"type": "string"}}',
        useSchemaDefaultValues: false,
        defaultValuesMap: [
          DefaultValueMap(typeName: 'String', defaultValue: 'final for now;'),
        ],
      );

      expect(result, contains('Owner copyWith({String? nickname})'));
    });
  });

  group('strings', () {
    test('Should use a string default', () {
      final result = _generate(
        '{"nickname": {"type": "string", "default": "anon"}}',
      );

      expect(
        result,
        contains("@JsonKey(name: 'nickname', defaultValue: 'anon')"),
      );
    });

    test('Should escape quotes, backslashes, dollars and line breaks', () {
      final result = _generate(
        r'''{"note": {"type": "string", "default": "it's \\ $x\nnext"}}''',
      );

      expect(result, contains(r"defaultValue: 'it\'s \\ \$x\nnext')"));
    });

    test('Should not read a field out of the default text', () {
      final result = _generate(
        '{"note": {"type": "string", "default": "it is final for now;"}}',
      );

      expect(result, contains("defaultValue: 'it is final for now;')"));
      expect(result, contains('Owner copyWith({String? note})'));
    });

    test('Should use the default on a required field', () {
      final result = _generate('{"id": {"type": "string", "default": "none"}}');

      expect(
        result,
        contains(
          "@JsonKey(name: 'id', defaultValue: 'none')\n  final String id;",
        ),
      );
    });

    test('Should ignore a default that is not a string', () {
      final result = _generate('{"code": {"type": "string", "default": 18}}');

      expect(result, contains("@JsonKey(name: 'code')\n"));
    });
  });

  group('numbers and booleans', () {
    test('Should use an integer default', () {
      final result = _generate('{"age": {"type": "integer", "default": 18}}');

      expect(result, contains("@JsonKey(name: 'age', defaultValue: 18)"));
    });

    test('Should write an integer default of a number as a double', () {
      final result = _generate('{"score": {"type": "number", "default": 1}}');

      expect(result, contains("@JsonKey(name: 'score', defaultValue: 1.0)"));
    });

    test('Should ignore a decimal default on an integer', () {
      final result = _generate('{"age": {"type": "integer", "default": 1.5}}');

      expect(result, contains("@JsonKey(name: 'age')\n"));
    });

    test('Should keep the boolean default', () {
      final result = _generate(
        '{"active": {"type": "boolean", "default": false}}',
      );

      expect(result, contains("@JsonKey(name: 'active', defaultValue: false)"));
    });
  });

  group('enums', () {
    test('Should return the default of an inline enum for a missing value', () {
      final result = _generate(
        '{"status": {"type": "string", "enum": ["on", "off"], "default": "off"}}',
      );

      expect(
        result,
        contains(
          'ownerStatusStatusNullableFromJson(Object? value) => '
          'value == null ? enums.OwnerStatus.off : '
          'ownerStatusNullableFromJson(value, enums.OwnerStatus.off);',
        ),
      );
    });

    test('Should use the default of a referenced enum schema', () {
      final result = _generate(
        r'{"color": {"$ref": "#/components/schemas/Color"}}',
      );

      expect(
        result,
        contains(
          "@JsonKey(name: 'color', toJson: colorNullableToJson, "
          'fromJson: colorColorNullableFromJson, )',
        ),
      );
      expect(
        result,
        contains(
          'value == null ? enums.Color.red : '
          'colorNullableFromJson(value, enums.Color.red);',
        ),
      );
    });

    test('Should prefer the default written next to the \$ref', () {
      final result = _generate(
        r'{"color": {"$ref": "#/components/schemas/Color", "default": "green"}}',
      );

      expect(
        result,
        contains(
          'value == null ? enums.Color.green : '
          'colorNullableFromJson(value, enums.Color.green);',
        ),
      );
    });

    test('Should use the default of the enum schema inside allOf', () {
      final result = _generate(
        r'{"color": {"allOf": [{"$ref": "#/components/schemas/Color"}]}}',
      );

      expect(
        result,
        contains(
          'value == null ? enums.Color.red : '
          'colorNullableFromJson(value, enums.Color.red);',
        ),
      );
    });

    test('Should leave the default of enum lists to fromJson', () {
      final result = _generate(r'''{"colors": {
          "type": "array",
          "items": {"$ref": "#/components/schemas/Color"},
          "default": ["green"]
        }}''');

      expect(
        result,
        contains(
          "@JsonKey(name: 'colors', toJson: colorListToJson, "
          'fromJson: colorColorsListFromJson, )',
        ),
      );
      expect(
        result,
        contains('colorListFromJson(value, [enums.Color.green]);'),
      );
    });
  });

  group('arrays', () {
    test('Should use the default of an array of strings', () {
      final result = _generate(
        '{"tags": {"type": "array", "items": {"type": "string"}, "default": ["a", "b"]}}',
      );

      expect(
        result,
        contains("@JsonKey(name: 'tags', defaultValue: <String>['a', 'b'])"),
      );
    });

    test('Should write the items of a number array as doubles', () {
      final result = _generate(
        '{"sizes": {"type": "array", "items": {"type": "number"}, "default": [1, 2.5]}}',
      );

      expect(result, contains('defaultValue: <double>[1.0, 2.5])'));
    });

    test(
      'Should use an empty array default over classes_with_nullabe_lists',
      () {
        final result = _generate(
          r'''{"pets": {
          "type": "array",
          "items": {"$ref": "#/components/schemas/Pet"},
          "default": []
        }}''',
          classesWithNullabeLists: ['Owner'],
        );

        expect(
          result,
          contains("@JsonKey(name: 'pets', defaultValue: <Pet>[])"),
        );
      },
    );

    test('Should keep classes_with_nullabe_lists for arrays without one', () {
      final result = _generate(
        '{"tags": {"type": "array", "items": {"type": "string"}}}',
        classesWithNullabeLists: ['Owner'],
      );

      expect(result, contains("@JsonKey(name: 'tags')\n"));
    });

    test('Should fall back to the empty list when an item does not fit', () {
      final result = _generate(
        '{"ids": {"type": "array", "items": {"type": "integer"}, "default": [1, "two"]}}',
      );

      expect(result, contains("@JsonKey(name: 'ids', defaultValue: <int>[])"));
    });
  });

  group('references', () {
    test('Should use the default of a referenced string schema', () {
      final result = _generate(
        r'{"name": {"$ref": "#/components/schemas/Name"}}',
      );

      expect(
        result,
        contains("@JsonKey(name: 'name', defaultValue: 'nobody')"),
      );
    });

    test('Should prefer the default written next to the \$ref', () {
      final result = _generate(
        r'{"name": {"$ref": "#/components/schemas/Name", "default": "me"}}',
      );

      expect(result, contains("@JsonKey(name: 'name', defaultValue: 'me')"));
    });

    test('Should use the default of a referenced number schema', () {
      final result = _generate(
        r'{"ratio": {"$ref": "#/components/schemas/Ratio"}}',
      );

      expect(result, contains("@JsonKey(name: 'ratio', defaultValue: 2)"));
    });

    test('Should ignore the default of a referenced array schema', () {
      final result = _generate(
        r'{"tags": {"$ref": "#/components/schemas/Tags"}}',
      );

      expect(result, contains("@JsonKey(name: 'tags')\n\tfinal Tags? tags;"));
    });

    test('Should use the default of the schema inside allOf', () {
      final result = _generate(
        r'{"name": {"allOf": [{"$ref": "#/components/schemas/Name"}]}}',
      );

      expect(
        result,
        contains("@JsonKey(name: 'name', defaultValue: 'nobody')"),
      );
    });

    test('Should prefer the default written on the allOf wrapper', () {
      final result = _generate(r'''{"name": {
          "allOf": [{"$ref": "#/components/schemas/Name"}],
          "default": "wrapper"
        }}''');

      expect(
        result,
        contains("@JsonKey(name: 'name', defaultValue: 'wrapper')"),
      );
    });

    test('Should ignore the default of a referenced object schema', () {
      final result = _generate(
        r'{"pet": {"$ref": "#/components/schemas/Pet", "default": {"name": "Rex"}}}',
      );

      expect(result, contains("@JsonKey(name: 'pet')\n"));
    });
  });

  group('types without a constant', () {
    test('Should ignore date and date-time defaults', () {
      final result = _generate('''{
        "born": {"type": "string", "format": "date", "default": "2020-01-01"},
        "seen": {"type": "string", "format": "date-time", "default": "2020-01-01T00:00:00Z"}
      }''');

      expect(result, contains("@JsonKey(name: 'born', toJson: _dateToJson)\n"));
      expect(result, contains("@JsonKey(name: 'seen')\n"));
    });

    test('Should ignore an object default', () {
      final result = _generate('{"meta": {"type": "object", "default": {}}}');

      expect(result, contains("@JsonKey(name: 'meta')\n"));
    });
  });

  group('default_values_map', () {
    final defaultValuesMap = [
      DefaultValueMap(typeName: 'String', defaultValue: 'map'),
    ];

    test('Should prefer the spec default', () {
      final result = _generate(
        '{"nickname": {"type": "string", "default": "anon"}}',
        defaultValuesMap: defaultValuesMap,
      );

      expect(
        result,
        contains("@JsonKey(name: 'nickname', defaultValue: 'anon')"),
      );
    });

    test('Should still apply to fields without a spec default', () {
      final result = _generate(
        '{"nickname": {"type": "string"}}',
        defaultValuesMap: defaultValuesMap,
      );

      expect(
        result,
        contains("@JsonKey(name: 'nickname', defaultValue: 'map')"),
      );
    });
  });

  test('Should not add the default to the constructor', () {
    final result = _generate(
      '{"nickname": {"type": "string", "default": "anon"}}',
    );

    expect(result, contains('const Owner({\n\t\tthis.nickname,\n'));
  });
}

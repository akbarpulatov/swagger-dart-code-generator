import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

/// Models and enums generated for [schemas], the JSON of
/// `components.schemas` of an OpenAPI 3 document.
String _generate(String schemas, {bool generateDocComments = true}) {
  final root = SwaggerRoot.parse(
    '{"openapi": "3.0.1", "paths": {}, "components": {"schemas": $schemas}}',
  );
  final options = GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    generateDocComments: generateDocComments,
  );
  final generator = SwaggerCodeGenerator();

  final allEnums = generator.generateAllEnums(
    root: root,
    fileName: 'docs',
    options: options,
  );

  final models = generator.generateModels(root, 'docs', options, allEnums);
  final enums = generator.generateEnums(root, 'docs', allEnums, options);

  return '$models\n$enums';
}

String _withoutDocComments(String code) {
  return code.split('\n').where((line) => !line.startsWith('///')).join('\n');
}

const _ownerSpec = r'''
{
  "Owner": {
    "type": "object",
    "description": "A person who owns animals.",
    "properties": {
      "id": {"type": "string", "description": "Server generated id."},
      "status": {"type": "string", "enum": ["active", "gone"], "description": "Account status."},
      "pet": {"$ref": "#/components/schemas/Pet"}
    }
  },
  "Pet": {
    "type": "object",
    "description": "An animal.",
    "properties": {"name": {"type": "string"}}
  },
  "Color": {"type": "string", "enum": ["red", "green"], "description": "Paint colour."},
  "Pets": {
    "type": "array",
    "description": "Several animals.",
    "items": {"$ref": "#/components/schemas/Pet"}
  }
}''';

void main() {
  group('generate_doc_comments: false', () {
    test('Should not write any description', () {
      final result = _generate(_ownerSpec, generateDocComments: false);

      expect(result, isNot(contains('///')));
    });

    test('Should change nothing but doc comment lines when switched on', () {
      final withDocs = _generate(_ownerSpec);
      final withoutDocs = _generate(_ownerSpec, generateDocComments: false);

      expect(withDocs, isNot(equals(withoutDocs)));
      expect(_withoutDocComments(withDocs), equals(withoutDocs));
    });
  });

  group('models', () {
    final result = _generate(_ownerSpec);

    test('Should write schema description above the class', () {
      expect(
        result,
        contains('/// A person who owns animals.\n@JsonSerializable('),
      );
    });

    test('Should write property description above the field', () {
      expect(
        result,
        contains("/// Server generated id.\n\t@JsonKey(name: 'id')"),
      );
    });

    test('Should write enum description above the enum', () {
      expect(result, contains('/// Paint colour.\nenum Color {'));
    });

    test('Should write inline enum description on field and enum', () {
      expect(
        result,
        contains("/// Account status.\n\t@JsonKey(name: 'status'"),
      );
      expect(result, contains('/// Account status.\nenum OwnerStatus {'));
    });

    test('Should write schema description above a typedef', () {
      expect(
        result,
        contains('/// Several animals.\ntypedef Pets = List<Pet>;'),
      );
    });

    test('Should not copy the description of a referenced schema', () {
      expect(result, contains('/// An animal.\n@JsonSerializable('));
      expect(result, contains("status;\n\t@JsonKey(name: 'pet')"));
    });
  });

  group('description sources', () {
    test('Should use the description written next to a \$ref', () {
      final result = _generate(r'''
{
  "Pet": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Owner": {
    "type": "object",
    "properties": {
      "pet": {"$ref": "#/components/schemas/Pet", "description": "Favourite pet."}
    }
  }
}''');

      expect(result, contains("/// Favourite pet.\n\t@JsonKey(name: 'pet'"));
    });

    test('Should use the description of an allOf wrapper', () {
      final result = _generate(r'''
{
  "Pet": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Owner": {
    "type": "object",
    "properties": {
      "pet": {"allOf": [{"$ref": "#/components/schemas/Pet"}], "description": "Favourite pet."}
    }
  }
}''');

      expect(result, contains("/// Favourite pet.\n\t@JsonKey(name: 'pet'"));
    });

    test('Should use the description of an array, not of its items', () {
      final result = _generate(r'''
{
  "Owner": {
    "type": "object",
    "properties": {
      "tags": {
        "type": "array",
        "description": "Free tags.",
        "items": {"type": "string", "description": "One tag."}
      }
    }
  }
}''');

      expect(result, contains("/// Free tags.\n@JsonKey(name: 'tags'"));
      expect(result, isNot(contains('One tag.')));
    });

    test('Should document an inline object and its field', () {
      final result = _generate(r'''
{
  "Owner": {
    "type": "object",
    "properties": {
      "address": {
        "type": "object",
        "description": "Home address.",
        "properties": {"city": {"type": "string"}}
      }
    }
  }
}''');

      expect(result, contains("/// Home address.\n\t@JsonKey(name: 'address'"));
      expect(
        result,
        contains(
          '/// Home address.\n'
          '@JsonSerializable(explicitToJson: true )\n'
          'class Owner\$Address{',
        ),
      );
    });
  });

  group('text of the description', () {
    String docCommentOf(String description) {
      final result = _generate('''
{
  "Owner": {
    "type": "object",
    "description": $description,
    "properties": {"id": {"type": "string"}}
  }
}''');

      return result.substring(0, result.indexOf('@JsonSerializable('));
    }

    test('Should write one /// per line', () {
      expect(
        docCommentOf(r'"First line.\r\nSecond line.\rThird line.\nLast line."'),
        '/// First line.\n'
        '/// Second line.\n'
        '/// Third line.\n'
        '/// Last line.\n',
      );
    });

    test('Should write an empty line as a bare ///', () {
      expect(
        docCommentOf(r'"Summary.\n\nDetails."'),
        '/// Summary.\n'
        '///\n'
        '/// Details.\n',
      );
    });

    test('Should trim trailing whitespace and blank outer lines', () {
      expect(
        docCommentOf(r'"\n\n  Summary.  \n    - indented item\t\n\n"'),
        '/// Summary.\n'
        '///     - indented item\n',
      );
    });

    test('Should keep text that looks like code as it is', () {
      expect(
        docCommentOf(r'''"*/ final int broken = ; ${x} \u2028 \\ '\"''"'''),
        '/// */ final int broken = ; \${x} \u2028 \\ \'"\'\'\n',
      );
    });

    test('Should write nothing for a blank description', () {
      expect(docCommentOf(r'" \n\t "'), '');
    });

    test('Should keep doc comment text out of copyWith and hashCode', () {
      final result = _generate(r'''
{
  "Owner": {
    "type": "object",
    "properties": {
      "amount": {"type": "integer", "description": "The final amount in cents;"}
    }
  }
}''');

      expect(result, contains('Owner copyWith({int? amount})'));
      expect(result, contains('const DeepCollectionEquality().hash(amount) ^'));
      expect(result, isNot(contains('cents,')));
    });
  });

  group('typedefs', () {
    final result = _generate(r'''
{
  "Pet": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Id": {"type": "string"},
  "Ids": {"type": "array", "description": "Ids doc.", "items": {"$ref": "#/components/schemas/Id"}},
  "Names": {"type": "array", "description": "Names doc.", "items": {"type": "string"}},
  "Anything": {"type": "array", "description": "Anything doc."},
  "Rows": {
    "type": "array",
    "description": "Rows doc.",
    "items": {"type": "object", "description": "Row doc.", "properties": {"id": {"type": "string"}}}
  },
  "Loose": {"type": "object", "description": "Loose doc.", "anyOf": [{"required": ["a"]}]},
  "Untyped": {"description": "Untyped doc.", "anyOf": [{"required": ["a"]}]}
}''');

    test('Should document arrays of references to primitives', () {
      expect(result, contains('/// Ids doc.\ntypedef Ids = List<String>;'));
    });

    test('Should document arrays of inline primitives', () {
      expect(result, contains('/// Names doc.\ntypedef Names = List<Object>;'));
    });

    test('Should document arrays without items', () {
      expect(
        result,
        contains('/// Anything doc.\ntypedef Anything = List<Object>;'),
      );
    });

    test('Should document arrays of inline objects and their item class', () {
      expect(
        result,
        contains(
          '/// Rows doc.\ntypedef Rows = List<Rows\$Item>; /// Row doc.\n',
        ),
      );
    });

    test('Should document anyOf typedefs', () {
      expect(
        result,
        contains('/// Loose doc.\ntypedef Loose = Map<String, dynamic>;'),
      );
      expect(result, contains('/// Untyped doc.\ntypedef Untyped = Object;'));
    });
  });

  group('unions', () {
    const unionSpec = r'''
{
  "Cat": {"type": "object", "properties": {"kind": {"type": "string"}}},
  "Dog": {"type": "object", "properties": {"kind": {"type": "string"}}},
  "Pet": {
    "description": "Cat or dog.",
    "oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}]
  },
  "Animal": {
    "description": "Any animal.\nDecided by kind.",
    "oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}],
    "discriminator": {"propertyName": "kind"}
  },
  "Plain": {
    "anyOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}]
  }
}''';

    final result = _generate(unionSpec);

    test('Should put the description before the comment of a union', () {
      expect(
        result,
        contains(
          '/// Cat or dog.\n'
          '///\n'
          '/// Union of [Cat], [Dog], declared with `oneOf`.\n',
        ),
      );
    });

    test('Should put the description before the comment of a sealed union', () {
      expect(
        result,
        contains(
          '/// Any animal.\n'
          '/// Decided by kind.\n'
          '///\n'
          '/// Union of [Cat], [Dog], selected by the `kind` property.\n',
        ),
      );
    });

    test('Should keep the comment of a union without description', () {
      expect(
        result,
        contains('\n/// Union of [Cat], [Dog], declared with `anyOf`.\n'),
      );
      expect(
        result,
        isNot(
          contains('///\n/// Union of [Cat], [Dog], declared with `anyOf`.'),
        ),
      );
    });
  });
}

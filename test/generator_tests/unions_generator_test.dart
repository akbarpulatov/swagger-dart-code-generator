import 'package:swagger_dart_code_generator/src/code_generators/swagger_additions_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_unions_generator.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

/// Collapses whitespace, so that assertions do not depend on the layout of
/// the (not yet formatted) generator output.
String squash(String value) => value.replaceAll(RegExp(r'\s+'), ' ');

GeneratorOptions _options({
  bool overrideEqualsAndHashcode = true,
  String modelPostfix = '',
  List<OverridenModelsItem> overridenModels = const [],
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    overrideEqualsAndHashcode: overrideEqualsAndHashcode,
    modelPostfix: modelPostfix,
    overridenModels: overridenModels,
  );
}

String _models(String spec, {GeneratorOptions? options}) {
  final root = SwaggerRoot.parse(spec);
  final generator = SwaggerCodeGenerator();
  final generatorOptions = options ?? _options();

  final allEnums = generator.generateAllEnums(
    root: root,
    fileName: 'unions',
    options: generatorOptions,
  );

  return squash(
    generator.generateModels(root, 'unions', generatorOptions, allEnums),
  );
}

String _requests(String spec) {
  final root = SwaggerRoot.parse(spec);

  return squash(
    SwaggerRequestsGenerator(_options()).generate(
      swaggerRoot: root,
      className: 'Unions',
      fileName: 'unions',
      allEnums: [],
    ),
  );
}

/// Wraps component schemas into a minimal OpenAPI 3 document.
String _specWithSchemas(String schemas) {
  return '{"openapi": "3.0.1", "paths": {}, "components": {"schemas": $schemas}}';
}

void main() {
  group('discriminator parsing', () {
    test('Should parse OpenAPI 3 discriminator object', () {
      final schema = SwaggerSchema.fromJson({
        'oneOf': [
          {r'$ref': '#/components/schemas/Cat'},
        ],
        'discriminator': {
          'propertyName': 'kind',
          'mapping': {'cat': '#/components/schemas/Cat'},
        },
      });

      expect(schema.discriminator?.propertyName, 'kind');
      expect(schema.discriminator?.mapping, {
        'cat': '#/components/schemas/Cat',
      });
    });

    test('Should parse discriminator without mapping', () {
      final schema = SwaggerSchema.fromJson({
        'discriminator': {'propertyName': 'kind'},
      });

      expect(schema.discriminator?.propertyName, 'kind');
      expect(schema.discriminator?.mapping, isEmpty);
    });

    test('Should parse Swagger 2 discriminator string', () {
      final schema = SwaggerSchema.fromJson({'discriminator': 'petType'});

      expect(schema.discriminator?.propertyName, 'petType');
      expect(schema.discriminator?.mapping, isEmpty);
    });

    test('Should leave discriminator empty when it is not declared', () {
      expect(SwaggerSchema.fromJson({'type': 'object'}).discriminator, isNull);
    });
  });

  group('discriminated oneOf', () {
    final models = _models(unionsSpec);

    test('Should generate sealed class dispatching by mapping', () {
      expect(models, contains('sealed class Animal {'));
      expect(
        models,
        contains('factory Animal.fromJson(Map<String, dynamic> json) {'),
      );
      expect(models, contains("return switch (json['kind']?.toString()) {"));
      expect(models, contains("'cat' => Cat.fromJson(json),"));
      expect(models, contains("'dog' => Dog.fromJson(json),"));
      expect(
        models,
        contains('static const fromJsonFactory = Animal.fromJson;'),
      );
      expect(models, contains('Map<String, dynamic> toJson(); }'));
    });

    test('Should make members implement the sealed class', () {
      expect(models, contains('class Cat implements Animal{'));
      expect(models, contains('class Dog implements Animal{'));
      expect(models, isNot(contains('class Circle implements')));
    });

    test('Should not generate an empty class for the union', () {
      expect(models, isNot(contains('class Animal{')));
      expect(models, isNot(contains(r'_$AnimalFromJson')));
    });

    test('Should fall back to schema names without mapping', () {
      expect(models, contains('sealed class Vehicle {'));
      expect(
        models,
        contains("return switch (json['vehicleType']?.toString()) {"),
      );
      expect(models, contains("'Car' => Car.fromJson(json),"));
      expect(models, contains("'Truck' => Truck.fromJson(json),"));
    });

    test('Should also accept schema names when mapping is given', () {
      expect(models, contains("'Cat' => Cat.fromJson(json),"));
    });

    test('Should write discriminator the member does not declare', () {
      expect(models, contains('class Car implements Vehicle{'));
      expect(
        models,
        contains(
          r"Map<String, dynamic> toJson() => {..._$CarToJson(this), 'vehicleType': 'Car'};",
        ),
      );
    });

    test('Should not touch toJson of members declaring discriminator', () {
      expect(
        models,
        contains(r'Map<String, dynamic> toJson() => _$CatToJson(this);'),
      );
    });

    test('Should keep payload of unknown discriminator value', () {
      expect(models, contains(r'_ => Animal$Unknown(json),'));
      expect(models, contains(r'class Animal$Unknown extends Animal {'));
      expect(models, contains(r'const Animal$Unknown(this.json);'));
      expect(
        models,
        contains(
          'final Map<String, dynamic> json; '
          '@override Map<String, dynamic> toJson() => json;',
        ),
      );
      expect(
        models,
        contains(
          r'other is Animal$Unknown && '
          'const DeepCollectionEquality().equals(other.json, json)',
        ),
      );
    });

    test('Should implement every union the model is a member of', () {
      final result = _models(
        _specWithSchemas(r'''
{
  "Cat": {"type": "object", "properties": {"kind": {"type": "string"}}},
  "Dog": {"type": "object", "properties": {"kind": {"type": "string"}}},
  "Animal": {
    "oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}],
    "discriminator": {"propertyName": "kind"}
  },
  "Feline": {
    "anyOf": [{"$ref": "#/components/schemas/Cat"}],
    "discriminator": {"propertyName": "kind"}
  }
}'''),
      );

      expect(result, contains('class Cat implements Animal, Feline{'));
      expect(result, contains('class Dog implements Animal{'));
      expect(result, contains('sealed class Feline {'));
    });

    test('Should apply model postfix', () {
      final result = _models(
        unionsSpec,
        options: _options(modelPostfix: 'Dto'),
      );

      expect(result, contains('sealed class AnimalDto {'));
      expect(result, contains('class CatDto implements AnimalDto{'));
      expect(result, contains("'cat' => CatDto.fromJson(json),"));
      expect(result, contains(r'_ => Animal$UnknownDto(json),'));
    });

    test('Should not seal union with overridden member', () {
      final result = _models(
        unionsSpec,
        options: _options(
          overridenModels: [
            OverridenModelsItem(
              fileName: 'unions',
              importUrl: 'overriden_models.dart',
              overridenModels: ['Cat'],
            ),
          ],
        ),
      );

      expect(result, isNot(contains('sealed class Animal')));
      expect(result, contains('class Animal {'));
      expect(result, contains('Cat? get asCat {'));
      expect(result, contains('class Dog{'));
    });

    test('Should not seal union with branch that is not a model', () {
      final result = _models(
        _specWithSchemas(r'''
{
  "Cat": {"type": "object", "properties": {"kind": {"type": "string"}}},
  "Animal": {
    "oneOf": [{"$ref": "#/components/schemas/Cat"}, {"type": "string"}],
    "discriminator": {"propertyName": "kind"}
  }
}'''),
      );

      expect(result, isNot(contains('sealed class')));
      expect(result, contains('factory Animal.fromJson(Object? json)'));
      expect(result, contains('class Cat{'));
    });
  });

  group('oneOf without discriminator', () {
    final models = _models(unionsSpec);

    test('Should generate union keeping raw json', () {
      expect(models, contains('class Pet {'));
      expect(models, contains('const Pet(this.json);'));
      expect(
        models,
        contains(
          'factory Pet.fromJson(Map<String, dynamic> json) => Pet(json);',
        ),
      );
      expect(models, contains('final Map<String, dynamic> json;'));
      expect(models, contains('static const fromJsonFactory = Pet.fromJson;'));
      expect(models, contains('Map<String, dynamic> toJson() => json;'));
      expect(models, isNot(contains('class Pet{')));
      expect(models, isNot(contains('sealed class Pet')));
    });

    test('Should offer typed access to branches', () {
      expect(
        models,
        contains(
          "Cat? get asCat { if (!const ['kind', 'name'].every(json.containsKey)) "
          '{ return null; } try { return Cat.fromJson(json); } '
          'catch (_) { return null; } }',
        ),
      );
      expect(models, contains('Car? get asCar {'));
    });

    test('Should offer constructors from branches', () {
      expect(
        models,
        contains('Pet.fromCat(Cat value) : json = value.toJson();'),
      );
      expect(
        models,
        contains('Pet.fromCar(Car value) : json = value.toJson();'),
      );
    });

    test('Should not make branches implement the union', () {
      expect(models, isNot(contains('implements Pet')));
    });

    test('Should override equality only when requested', () {
      expect(
        models,
        contains(
          'other is Pet && '
          'const DeepCollectionEquality().equals(other.json, json)',
        ),
      );

      final result = _models(
        unionsSpec,
        options: _options(overrideEqualsAndHashcode: false),
      );

      expect(result, contains('class Pet {'));
      expect(result, isNot(contains('other is Pet')));
    });
  });

  group('anyOf', () {
    final models = _models(unionsSpec);

    test('Should generate union instead of typedef', () {
      expect(models, contains('class Shape {'));
      expect(models, contains('Circle? get asCircle {'));
      expect(models, contains('Square? get asSquare {'));
      expect(models, isNot(contains('typedef Shape')));
    });

    test('Should accept any json value when branch is not an object', () {
      expect(
        models,
        contains(
          'factory Identifier.fromJson(Object? json) => Identifier(json);',
        ),
      );
      expect(models, contains('final Object? json;'));
      expect(models, contains('Object? toJson() => json;'));
      expect(
        models,
        contains(
          'String? get asString { final json = this.json; '
          'return json is String ? json : null; }',
        ),
      );
      expect(models, contains('int? get asInt {'));
      expect(
        models,
        contains(
          'enums.Color? get asColor { return colorNullableFromJson(json); }',
        ),
      );
      expect(
        models,
        contains(
          'Circle? get asCircle { final json = this.json; '
          'if (json is! Map<String, dynamic>) { return null; }',
        ),
      );
      expect(models, contains('List<Circle>? get asCircleList {'));
      expect(
        models,
        contains('Identifier.fromString(String value) : json = value;'),
      );
      expect(
        models,
        contains(
          'Identifier.fromColor(enums.Color value) : json = value.value;',
        ),
      );
    });

    test('Should mark value unions for the json decoder', () {
      expect(models, contains(kValueUnionFromJsonSignature));

      final result = _models(
        _specWithSchemas(r'''
{
  "Cat": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Dog": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Pet": {"anyOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}]}
}'''),
      );

      expect(result, isNot(contains(kValueUnionFromJsonSignature)));
    });

    test('Should use nested unions as branches', () {
      final result = _models(
        _specWithSchemas(r'''
{
  "Cat": {"type": "object", "properties": {"kind": {"type": "string"}}},
  "Dog": {"type": "object", "properties": {"kind": {"type": "string"}}},
  "Tree": {"type": "object", "properties": {"height": {"type": "number"}}},
  "Animal": {
    "oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}],
    "discriminator": {"propertyName": "kind"}
  },
  "Scalar": {"anyOf": [{"type": "string"}, {"type": "number"}]},
  "Living": {"anyOf": [{"$ref": "#/components/schemas/Animal"}, {"$ref": "#/components/schemas/Tree"}]},
  "Anything": {"anyOf": [{"$ref": "#/components/schemas/Living"}, {"$ref": "#/components/schemas/Scalar"}]}
}'''),
      );

      expect(
        result,
        contains(
          'factory Living.fromJson(Map<String, dynamic> json) => Living(json);',
        ),
      );
      expect(
        result,
        contains('Animal? get asAnimal { return Animal.fromJson(json); }'),
      );
      expect(
        result,
        contains('factory Anything.fromJson(Object? json) => Anything(json);'),
      );
      expect(
        result,
        contains(
          'Living? get asLiving { final json = this.json; '
          'if (json is! Map<String, dynamic>) { return null; } '
          'return Living.fromJson(json); }',
        ),
      );
      expect(
        result,
        contains('Scalar? get asScalar { return Scalar.fromJson(json); }'),
      );
      expect(result, contains('double? get asDouble {'));
    });

    test('Should survive unions referring to each other', () {
      final result = _models(
        _specWithSchemas(r'''
{
  "Leaf": {"type": "object", "properties": {"name": {"type": "string"}}},
  "A": {"oneOf": [{"$ref": "#/components/schemas/B"}, {"$ref": "#/components/schemas/Leaf"}]},
  "B": {"oneOf": [{"$ref": "#/components/schemas/A"}, {"$ref": "#/components/schemas/Leaf"}]}
}'''),
      );

      expect(result, contains('factory A.fromJson(Object? json) => A(json);'));
      expect(result, contains('factory B.fromJson(Object? json) => B(json);'));
      expect(result, contains('Leaf? get asLeaf {'));
    });
  });

  group('union-typed properties', () {
    final models = _models(unionsSpec);

    test('Should use union type for refs to unions', () {
      expect(models, contains("@JsonKey(name: 'pet') final Animal pet;"));
      expect(
        models,
        contains("@JsonKey(name: 'favorite') final Pet? favorite;"),
      );
      expect(
        models,
        contains("@JsonKey(name: 'identifier') final Identifier? identifier;"),
      );
      expect(
        models,
        contains(
          "@JsonKey(name: 'animals', defaultValue: <Animal>[]) "
          'final List<Animal>? animals;',
        ),
      );
    });

    test('Should generate union for inline oneOf of refs', () {
      expect(
        models,
        contains(r"@JsonKey(name: 'contact') final Owner$Contact? contact;"),
      );
      expect(models, contains(r'class Owner$Contact {'));
      expect(models, contains('Email? get asEmail {'));
      expect(models, contains('Phone? get asPhone {'));
    });

    test('Should generate sealed class for inline discriminated oneOf', () {
      expect(
        models,
        contains(r"@JsonKey(name: 'channel') final Owner$Channel? channel;"),
      );
      expect(models, contains(r'sealed class Owner$Channel {'));
      expect(models, contains("'email' => Email.fromJson(json),"));
      expect(models, contains(r'class Email implements Owner$Channel{'));
      expect(
        models,
        contains(r'class Owner$Channel$Unknown extends Owner$Channel {'),
      );
      expect(
        models,
        contains(
          r"Map<String, dynamic> toJson() => {..._$EmailToJson(this), 'channelType': 'email'};",
        ),
      );
    });

    test('Should generate union for array items declared inline', () {
      expect(
        models,
        contains(
          r"@JsonKey(name: 'tags', defaultValue: <Owner$Tags$Item>[]) "
          r'final List<Owner$Tags$Item>? tags;',
        ),
      );
      expect(models, contains(r'class Owner$Tags$Item {'));
    });

    test('Should refer to inline union by the name it is declared with', () {
      // `list` is a reserved class name and gets a `$` suffix.
      final result = _models(
        _specWithSchemas(r'''
{
  "Cat": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Dog": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Holder": {
    "type": "object",
    "properties": {
      "list": {
        "type": "array",
        "items": {"oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}]}
      }
    }
  }
}'''),
      );

      expect(result, contains(r'class Holder$List$Item {'));
      expect(result, contains(r'final List<Holder$List$Item>? list;'));
    });

    test('Should use the only branch of nullable oneOf', () {
      expect(
        models,
        contains("@JsonKey(name: 'maybeCat') final Cat? maybeCat;"),
      );
    });

    test('Should keep unions of inline schemas as before', () {
      expect(
        models,
        contains(
          "@JsonKey(name: 'loc', defaultValue: <Object>[]) "
          'final List<Object>? loc;',
        ),
      );
      expect(models, contains("@JsonKey(name: 'raw') final dynamic raw;"));
      expect(models, isNot(contains(r'Owner$Loc')));
      expect(models, isNot(contains(r'Owner$Raw')));
    });

    test('Should make required property nullable when union allows null', () {
      final result = _models(
        _specWithSchemas(r'''
{
  "Cat": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Dog": {"type": "object", "properties": {"name": {"type": "string"}}},
  "MaybePet": {"oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}, {"type": "null"}]},
  "Owner": {
    "type": "object",
    "required": ["pet", "other"],
    "properties": {
      "pet": {"$ref": "#/components/schemas/MaybePet"},
      "other": {"anyOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}, {"type": "null"}]}
    }
  }
}'''),
      );

      expect(result, contains("@JsonKey(name: 'pet') final MaybePet? pet;"));
      expect(
        result,
        contains(r"@JsonKey(name: 'other') final Owner$Other? other;"),
      );
    });
  });

  group('Swagger 2 definitions', () {
    test('Should generate sealed class with string discriminator', () {
      final result = _models(r'''
{
  "swagger": "2.0",
  "paths": {},
  "definitions": {
    "Cat": {"type": "object", "properties": {"kind": {"type": "string"}}},
    "Dog": {"type": "object", "properties": {"kind": {"type": "string"}}},
    "Animal": {
      "oneOf": [{"$ref": "#/definitions/Cat"}, {"$ref": "#/definitions/Dog"}],
      "discriminator": "kind"
    }
  }
}''');

      expect(result, contains('sealed class Animal {'));
      expect(result, contains("return switch (json['kind']?.toString()) {"));
      expect(result, contains("'Cat' => Cat.fromJson(json),"));
      expect(result, contains('class Cat implements Animal{'));
    });

    test('Should ignore discriminator of schema without oneOf', () {
      final result = _models(r'''
{
  "swagger": "2.0",
  "paths": {},
  "definitions": {
    "Pet": {
      "type": "object",
      "discriminator": "petType",
      "properties": {"petType": {"type": "string"}}
    }
  }
}''');

      expect(result, contains('class Pet{'));
      expect(result, isNot(contains('sealed class')));
    });
  });

  group('schemas that are not unions', () {
    test('Should keep class for object constrained with oneOf', () {
      final result = _models(
        _specWithSchemas(r'''
{
  "Contact": {
    "type": "object",
    "properties": {"email": {"type": "string"}, "phone": {"type": "string"}},
    "oneOf": [{"required": ["email"]}, {"required": ["phone"]}]
  }
}'''),
      );

      expect(result, contains('class Contact{'));
      expect(result, contains("@JsonKey(name: 'email')"));
      expect(result, isNot(contains('this.json')));
    });

    test('Should keep typedef for anyOf without branches', () {
      final result = _models(
        _specWithSchemas(r'''
{
  "Contact": {
    "type": "object",
    "anyOf": [{"required": ["email"]}, {"required": ["phone"]}]
  }
}'''),
      );

      expect(result, contains('typedef Contact = Map<String, dynamic>;'));
    });

    test('Should keep nullable anyOf property', () {
      final result = _models(
        _specWithSchemas(r'''
{
  "Contact": {
    "type": "object",
    "properties": {
      "email": {"anyOf": [{"type": "string"}, {"type": "null"}]}
    }
  }
}'''),
      );

      expect(result, contains("@JsonKey(name: 'email') final String? email;"));
    });
  });

  group('responses and request bodies', () {
    final requests = _requests(unionsSpec);

    test('Should return list of unions and register its factory', () {
      expect(
        requests,
        contains('Future<chopper.Response<List<Animal>>> animalsGet()'),
      );
      expect(
        requests,
        contains(
          'generatedMapping.putIfAbsent(Animal, () => Animal.fromJsonFactory);',
        ),
      );
      expect(
        requests,
        contains('Future<chopper.Response<List<Pet>>> petsGet()'),
      );
      expect(
        requests,
        contains(
          'generatedMapping.putIfAbsent(Pet, () => Pet.fromJsonFactory);',
        ),
      );
      expect(
        requests,
        contains('Future<chopper.Response<List<Identifier>>> identifiersGet()'),
      );
    });

    test('Should use union as response and request body', () {
      expect(
        requests,
        contains(
          'Future<chopper.Response<Animal>> animalsPost({required Animal? body})',
        ),
      );
      expect(requests, contains('@Body() required Animal? body,'));
      expect(
        requests,
        contains(
          'Future<chopper.Response<Pet>> petsPost({required Pet? body})',
        ),
      );
    });

    test('Should return union for Swagger 2 response', () {
      final result = _requests(r'''
{
  "swagger": "2.0",
  "paths": {
    "/animal": {
      "get": {
        "responses": {
          "200": {"description": "ok", "schema": {"$ref": "#/definitions/Animal"}}
        }
      }
    }
  },
  "definitions": {
    "Cat": {"type": "object", "properties": {"kind": {"type": "string"}}},
    "Dog": {"type": "object", "properties": {"kind": {"type": "string"}}},
    "Animal": {
      "oneOf": [{"$ref": "#/definitions/Cat"}, {"$ref": "#/definitions/Dog"}],
      "discriminator": {"propertyName": "kind"}
    }
  }
}''');

      expect(result, contains('Future<chopper.Response<Animal>> animalGet()'));
      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(Animal, () => Animal.fromJsonFactory);',
        ),
      );
    });

    test('Should decode non-object values only for value unions', () {
      final generator = SwaggerAdditionsGenerator(_options());

      final withValueUnions = squash(
        generator.generateCustomJsonConverter('unions', hasValueUnions: true),
      );

      expect(
        withValueUnions,
        contains(
          'final valueFactory = factories[T]; '
          'if (valueFactory is T Function(Object?)) '
          '{ return valueFactory(entity); } return entity;',
        ),
      );

      expect(
        generator.generateCustomJsonConverter('unions'),
        isNot(contains('valueFactory')),
      );
    });

    test('Should not split value unions that are arrays themselves', () {
      final generator = SwaggerAdditionsGenerator(_options());

      final withValueUnions = squash(
        generator.generateCustomJsonConverter('unions', hasValueUnions: true),
      );

      // Items of a `List<Union>` response.
      expect(
        withValueUnions,
        contains(
          'List<T> _decodeList<T>(Iterable values) { '
          'final valueFactory = factories[T]; '
          'if (valueFactory is T Function(Object?)) { '
          'return values.where((v) => v != null).map<T>(valueFactory).toList(); }',
        ),
      );

      // A single union response whose body is an array.
      expect(
        withValueUnions,
        contains(
          'if (ResultType == Item && jsonRes.body is Iterable && '
          'valueFactory is Item Function(Object?)) { '
          'return jsonRes.copyWith<ResultType>( '
          'body: valueFactory(jsonRes.body) as ResultType); }',
        ),
      );

      final withoutValueUnions = squash(
        generator.generateCustomJsonConverter('unions'),
      );

      expect(
        withoutValueUnions,
        contains(
          'List<T> _decodeList<T>(Iterable values) => '
          'values.where((v) => v != null).map<T>((v) => decode<T>(v) as T).toList();',
        ),
      );
      expect(
        withoutValueUnions,
        contains(
          'final jsonRes = await super.convertResponse(response); '
          'return jsonRes.copyWith<ResultType>( '
          'body: \$jsonDecoder.decode<Item>(jsonRes.body) as ResultType);',
        ),
      );
    });
  });
}

const unionsSpec = r'''
{
  "openapi": "3.0.1",
  "info": {"title": "Unions", "version": "1.0.0"},
  "paths": {
    "/animals": {
      "get": {
        "operationId": "listAnimals",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Animal"}}}}}}
      },
      "post": {
        "operationId": "createAnimal",
        "requestBody": {"content": {"application/json": {"schema": {"$ref": "#/components/schemas/Animal"}}}},
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Animal"}}}}}
      }
    },
    "/vehicles": {
      "get": {
        "operationId": "listVehicles",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Vehicle"}}}}}}
      }
    },
    "/pets": {
      "get": {
        "operationId": "listPets",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Pet"}}}}}}
      },
      "post": {
        "operationId": "createPet",
        "requestBody": {"content": {"application/json": {"schema": {"$ref": "#/components/schemas/Pet"}}}},
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Pet"}}}}}
      }
    },
    "/shapes": {
      "get": {
        "operationId": "listShapes",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Shape"}}}}}}
      }
    },
    "/identifiers": {
      "get": {
        "operationId": "listIdentifiers",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Identifier"}}}}}}
      }
    },
    "/identifier": {
      "get": {
        "operationId": "getIdentifier",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Identifier"}}}}}
      }
    },
    "/owners": {
      "get": {
        "operationId": "listOwners",
        "responses": {"200": {"description": "ok", "content": {"application/json": {"schema": {"type": "array", "items": {"$ref": "#/components/schemas/Owner"}}}}}}
      }
    }
  },
  "components": {
    "schemas": {
      "Cat": {
        "type": "object",
        "required": ["kind", "name"],
        "properties": {"kind": {"type": "string"}, "name": {"type": "string"}, "lives": {"type": "integer"}}
      },
      "Dog": {
        "type": "object",
        "required": ["kind", "name"],
        "properties": {"kind": {"type": "string"}, "name": {"type": "string"}, "goodBoy": {"type": "boolean"}}
      },
      "Animal": {
        "oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Dog"}],
        "discriminator": {"propertyName": "kind", "mapping": {"cat": "#/components/schemas/Cat", "dog": "#/components/schemas/Dog"}}
      },
      "Car": {
        "type": "object",
        "required": ["doors"],
        "properties": {"doors": {"type": "integer"}}
      },
      "Truck": {
        "type": "object",
        "required": ["payload"],
        "properties": {"payload": {"type": "number"}}
      },
      "Vehicle": {
        "oneOf": [{"$ref": "#/components/schemas/Car"}, {"$ref": "#/components/schemas/Truck"}],
        "discriminator": {"propertyName": "vehicleType"}
      },
      "Pet": {
        "oneOf": [{"$ref": "#/components/schemas/Cat"}, {"$ref": "#/components/schemas/Car"}]
      },
      "Circle": {
        "type": "object",
        "required": ["radius"],
        "properties": {"radius": {"type": "number"}}
      },
      "Square": {
        "type": "object",
        "required": ["side"],
        "properties": {"side": {"type": "number"}, "label": {"type": "string"}}
      },
      "Shape": {
        "anyOf": [{"$ref": "#/components/schemas/Circle"}, {"$ref": "#/components/schemas/Square"}]
      },
      "Color": {"type": "string", "enum": ["red", "green"]},
      "Identifier": {
        "anyOf": [{"type": "string"}, {"type": "integer"}, {"$ref": "#/components/schemas/Color"}, {"$ref": "#/components/schemas/Circle"}, {"type": "array", "items": {"$ref": "#/components/schemas/Circle"}}]
      },
      "Email": {"type": "object", "required": ["address"], "properties": {"address": {"type": "string"}}},
      "Phone": {"type": "object", "required": ["number"], "properties": {"number": {"type": "string"}}},
      "Owner": {
        "type": "object",
        "required": ["name", "pet"],
        "properties": {
          "name": {"type": "string"},
          "pet": {"$ref": "#/components/schemas/Animal"},
          "favorite": {"$ref": "#/components/schemas/Pet"},
          "animals": {"type": "array", "items": {"$ref": "#/components/schemas/Animal"}},
          "contact": {"oneOf": [{"$ref": "#/components/schemas/Email"}, {"$ref": "#/components/schemas/Phone"}]},
          "channel": {
            "oneOf": [{"$ref": "#/components/schemas/Email"}, {"$ref": "#/components/schemas/Phone"}],
            "discriminator": {"propertyName": "channelType", "mapping": {"email": "#/components/schemas/Email", "phone": "#/components/schemas/Phone"}}
          },
          "tags": {"type": "array", "items": {"anyOf": [{"$ref": "#/components/schemas/Color"}, {"type": "string"}]}},
          "maybeCat": {"oneOf": [{"$ref": "#/components/schemas/Cat"}, {"type": "null"}]},
          "identifier": {"$ref": "#/components/schemas/Identifier"},
          "loc": {"type": "array", "items": {"anyOf": [{"type": "string"}, {"type": "integer"}]}},
          "raw": {"anyOf": [{"type": "string"}, {"type": "integer"}]}
        }
      }
    }
  }
}
''';

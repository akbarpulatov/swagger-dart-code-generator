import 'package:dart_style/dart_style.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_additions_generator.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

GeneratorOptions _options({
  bool typed = true,
  String modelPostfix = '',
  HttpClientType httpClient = HttpClientType.chopper,
  Map<String, CustomScalar> scalars = const {},
  List<OverridenModelsItem> overridenModels = const [],
  bool generateDocComments = false,
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    typedAdditionalProperties: typed,
    modelPostfix: modelPostfix,
    httpClient: httpClient,
    scalars: scalars,
    overridenModels: overridenModels,
    generateDocComments: generateDocComments,
  );
}

/// The schemas the specs of these tests refer to.
const _sharedSchemas = r'''
  "Dog": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Mood": {"type": "string", "enum": ["happy", "sad"]},
  "Name": {"type": "string"},
  "Scores": {"type": "object", "additionalProperties": {"type": "integer"}},
  "Dogs": {"type": "array", "items": {"$ref": "#/components/schemas/Dog"}}
''';

/// Models of an OpenAPI 3 spec with the shared schemas and [schemas].
String _models(String schemas, {GeneratorOptions? options}) {
  return generateModels(
    openApiSchemas('{$_sharedSchemas, $schemas}'),
    options: options ?? _options(),
  );
}

/// The `Holder` class generated for a schema with the given [properties].
String _holder(String properties, {GeneratorOptions? options}) {
  final models = _models(
    '"Holder": {"type": "object", "properties": $properties}',
    options: options,
  );

  return modelClass(models, 'Holder');
}

/// The `Pets` service of OpenAPI 3 [paths] next to the shared schemas.
String _requests(String paths, {GeneratorOptions? options}) {
  return generateRequests(
    openApiPaths(paths, components: '{"schemas": {$_sharedSchemas}}'),
    options: options ?? _options(),
  );
}

String _getResponse(String schema) =>
    '''
{
  "/scores": {
    "get": {
      "responses": {
        "200": {"description": "ok", "content": {"application/json": {"schema": $schema}}}
      }
    }
  }
}''';

/// The map spec of the feature request.
const _mapSpec = r'''
{
  "openapi": "3.0.0",
  "paths": {},
  "components": {
    "schemas": {
      "Dog": {"type": "object", "properties": {"name": {"type": "string"}}},
      "Mood": {"type": "string", "enum": ["happy", "sad"]},
      "Scores": {"type": "object", "additionalProperties": {"type": "integer"}},
      "DogsByName": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Dog"}},
      "Free": {"type": "object", "additionalProperties": true},
      "Mixed": {"type": "object", "properties": {"id": {"type": "string"}}, "additionalProperties": {"type": "string"}},
      "Holder": {
        "type": "object",
        "properties": {
          "counts": {"type": "object", "additionalProperties": {"type": "integer"}},
          "dogs": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Dog"}},
          "moods": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Mood"}},
          "lists": {"type": "object", "additionalProperties": {"type": "array", "items": {"type": "string"}}},
          "nested": {"type": "object", "additionalProperties": {"type": "object", "additionalProperties": {"type": "number"}}},
          "dates": {"type": "object", "additionalProperties": {"type": "string", "format": "date-time"}},
          "free": {"type": "object", "additionalProperties": true},
          "any": {"type": "object"},
          "scoresRef": {"$ref": "#/components/schemas/Scores"},
          "listOfMaps": {"type": "array", "items": {"type": "object", "additionalProperties": {"type": "integer"}}}
        }
      }
    }
  }
}
''';

void main() {
  group('typed_additional_properties: false', () {
    test('Should generate the map spec as before the option', () {
      final models = generateModels(_mapSpec, options: _options(typed: false));

      final formatter = DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
      );

      expect(formatter.format(models), _modelsBeforeTheOption);
    });

    test('Should register fromJsonFactory of a map schema', () {
      final result = _requests(
        _getResponse(r'{"$ref": "#/components/schemas/Scores"}'),
        options: _options(typed: false),
      );

      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(Scores, () => Scores.fromJsonFactory);',
        ),
      );
    });

    test('Should return the raw JSON for every Map type', () {
      final result = SwaggerAdditionsGenerator(
        _options(typed: false),
      ).generateCustomJsonConverter('pets');

      expect(result, contains('if (isTypeOf<T, Map>()) {'));
    });
  });

  group('properties', () {
    test('Should type a map of integers', () {
      final result = _holder(
        '{"counts": {"type": "object", "additionalProperties": {"type": "integer"}}}',
      );

      expect(result, contains('final Map<String,int>? counts;'));
    });

    test('Should type a map of numbers and booleans', () {
      final result = _holder('''
{
  "prices": {"type": "object", "additionalProperties": {"type": "number"}},
  "flags": {"type": "object", "additionalProperties": {"type": "boolean"}}
}''');

      expect(result, contains('final Map<String,double>? prices;'));
      expect(result, contains('final Map<String,bool>? flags;'));
    });

    test('Should type a map of models', () {
      final result = _holder(
        r'{"dogs": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Dog"}}}',
      );

      expect(result, contains('final Map<String,Dog>? dogs;'));
    });

    test('Should add model_postfix to the models of a map', () {
      final result = modelClass(
        _models(
          r'"Holder": {"type": "object", "properties": {"dogs": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Dog"}}}}',
          options: _options(modelPostfix: 'Dto'),
        ),
        'HolderDto',
      );

      expect(result, contains('final Map<String,DogDto>? dogs;'));
    });

    test('Should type a map of a primitive schema', () {
      final result = _holder(
        r'{"names": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Name"}}}',
      );

      expect(result, contains('final Map<String,String>? names;'));
    });

    test('Should keep a map of enums dynamic', () {
      final result = _holder(r'''
{
  "moods": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Mood"}},
  "inline": {"type": "object", "additionalProperties": {"type": "string", "enum": ["a", "b"]}},
  "moodLists": {"type": "object", "additionalProperties": {"type": "array", "items": {"$ref": "#/components/schemas/Mood"}}}
}''');

      expect(result, contains('final Map<String,dynamic>? moods;'));
      expect(result, contains('final Map<String,dynamic>? inline;'));
      expect(result, contains('final Map<String,dynamic>? moodLists;'));
    });

    test('Should type a map of arrays', () {
      final result = _holder(
        '{"lists": {"type": "object", "additionalProperties": {"type": "array", "items": {"type": "string"}}}}',
      );

      expect(result, contains('final Map<String,List<String>>? lists;'));
    });

    test('Should type a nested map', () {
      final result = _holder('''
{
  "nested": {
    "type": "object",
    "additionalProperties": {"type": "object", "additionalProperties": {"type": "number"}}
  }
}''');

      expect(result, contains('final Map<String,Map<String,double>>? nested;'));
    });

    test('Should type date and date-time values as DateTime', () {
      final result = _holder('''
{
  "dates": {"type": "object", "additionalProperties": {"type": "string", "format": "date"}},
  "times": {"type": "object", "additionalProperties": {"type": "string", "format": "date-time"}}
}''');

      expect(result, contains('final Map<String,DateTime>? dates;'));
      expect(result, contains('final Map<String,DateTime>? times;'));
    });

    test('Should keep custom scalar values dynamic', () {
      final result = _holder(
        '{"ids": {"type": "object", "additionalProperties": {"type": "string", "format": "uuid"}}}',
        options: _options(
          scalars: {
            'uuid': CustomScalar(
              type: 'UuidValue',
              deserialize: 'UuidValue.fromString',
            ),
          },
        ),
      );

      expect(result, contains('final Map<String,dynamic>? ids;'));
    });

    test('Should keep additionalProperties true and {} dynamic', () {
      final result = _holder('''
{
  "free": {"type": "object", "additionalProperties": true},
  "empty": {"type": "object", "additionalProperties": {}}
}''');

      expect(result, contains('final Map<String,dynamic>? free;'));
      expect(result, contains('final Map<String,dynamic>? empty;'));
    });

    test('Should keep an object without additionalProperties', () {
      final result = _holder('{"any": {"type": "object"}}');

      expect(result, contains('final Object? any;'));
    });

    test('Should keep an object with properties and additionalProperties', () {
      final result = _holder('''
{
  "mixed": {
    "type": "object",
    "properties": {"id": {"type": "string"}},
    "additionalProperties": {"type": "integer"}
  }
}''');

      expect(result, contains('final Map<String,dynamic>? mixed;'));
    });

    test(
      'Should keep values that refer to arrays, maps and unknown schemas dynamic',
      () {
        final result = _holder(r'''
{
  "packs": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Dogs"}},
  "scores": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Scores"}},
  "missing": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Missing"}}
}''');

        expect(result, contains('final Map<String,dynamic>? packs;'));
        expect(result, contains('final Map<String,dynamic>? scores;'));
        expect(result, contains('final Map<String,dynamic>? missing;'));
      },
    );

    test('Should keep the name of a referenced map schema', () {
      final result = _holder(
        r'{"scoresRef": {"$ref": "#/components/schemas/Scores"}}',
      );

      expect(result, contains('final Scores? scoresRef;'));
    });

    test('Should type an array of maps', () {
      final result = _holder('''
{
  "listOfMaps": {
    "type": "array",
    "items": {"type": "object", "additionalProperties": {"type": "integer"}}
  }
}''');

      expect(
        result,
        contains(
          "@JsonKey(name: 'listOfMaps', defaultValue: <Map<String,int>>[])\n"
          ' final List<Map<String,int>>? listOfMaps;',
        ),
      );
    });

    test('Should not make a required map nullable', () {
      final models = _models('''
"Holder": {
  "type": "object",
  "required": ["labels"],
  "properties": {"labels": {"type": "object", "additionalProperties": {"type": "string"}}}
}''');

      expect(
        modelClass(models, 'Holder'),
        contains('final Map<String,String> labels;'),
      );
    });

    test('Should copy typed maps', () {
      final models = _models('''
"Holder": {
  "type": "object",
  "properties": {"counts": {"type": "object", "additionalProperties": {"type": "integer"}}}
}''');

      expect(models, contains('Holder copyWith({Map<String,int>? counts})'));
      expect(
        models,
        contains('Holder copyWithWrapped({Wrapped<Map<String,int>?>? counts})'),
      );
    });
  });

  group('map schemas', () {
    test('Should write a typedef and its decode function', () {
      final result = _models(
        '"Counts": {"type": "object", "additionalProperties": {"type": "integer"}}',
      );

      expect(result, contains('typedef Counts = Map<String, int>;'));
      expect(
        result,
        contains(
          'Counts countsFromJson(Map<String, dynamic> json) => '
          'json.map((k, e) => MapEntry(k, (e as num).toInt()));',
        ),
      );
      expect(result, isNot(contains('class Counts')));
    });

    test('Should decode the models of a map of models', () {
      final result = _models(
        r'"DogsByName": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Dog"}}',
      );

      expect(result, contains('typedef DogsByName = Map<String, Dog>;'));
      expect(
        result,
        contains(
          'DogsByName dogsByNameFromJson(Map<String, dynamic> json) => '
          'json.map((k, e) => MapEntry(k, Dog.fromJson(e as Map<String, dynamic>)));',
        ),
      );
    });

    test('Should return the JSON of a map without a value type', () {
      final result = _models('''
"Free": {"type": "object", "additionalProperties": true},
"Moods": {"type": "object", "additionalProperties": {"\$ref": "#/components/schemas/Mood"}}
''');

      expect(result, contains('typedef Free = Map<String, dynamic>;'));
      expect(
        result,
        contains('Free freeFromJson(Map<String, dynamic> json) => json;'),
      );
      expect(result, contains('typedef Moods = Map<String, dynamic>;'));
    });

    test('Should decode primitive values', () {
      final result = _models('''
"Prices": {"type": "object", "additionalProperties": {"type": "number"}},
"Flags": {"type": "object", "additionalProperties": {"type": "boolean"}},
"Labels": {"type": "object", "additionalProperties": {"type": "string"}},
"Times": {"type": "object", "additionalProperties": {"type": "string", "format": "date-time"}}
''');

      expect(result, contains('MapEntry(k, (e as num).toDouble())'));
      expect(result, contains('MapEntry(k, e as bool)'));
      expect(result, contains('MapEntry(k, e as String)'));
      expect(result, contains('MapEntry(k, DateTime.parse(e as String))'));
    });

    test('Should decode nested arrays and maps', () {
      final result = _models('''
"Calendar": {
  "type": "object",
  "additionalProperties": {
    "type": "array",
    "items": {"type": "object", "additionalProperties": {"type": "string", "format": "date"}}
  }
},
"Tags": {
  "type": "object",
  "additionalProperties": {"type": "object", "additionalProperties": true}
}''');

      expect(
        result,
        contains('typedef Calendar = Map<String, List<Map<String,DateTime>>>;'),
      );
      expect(
        result,
        contains(
          'json.map((k, e) => MapEntry(k, (e as List<dynamic>).map((e) => '
          '(e as Map<String, dynamic>).map((k, e) => MapEntry(k, DateTime.parse(e as String))))'
          '.toList()))',
        ),
      );
      expect(
        result,
        contains('typedef Tags = Map<String, Map<String,dynamic>>;'),
      );
      expect(
        result,
        contains('json.map((k, e) => MapEntry(k, e as Map<String,dynamic>))'),
      );
    });

    test('Should keep a map that refers to itself untyped', () {
      final result = _models(
        r'"Tree": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Tree"}}',
      );

      expect(result, contains('typedef Tree = Map<String, dynamic>;'));
    });

    test(
      'Should keep a schema with properties and additionalProperties a class',
      () {
        final result = _models('''
"Mixed": {
  "type": "object",
  "properties": {"id": {"type": "string"}},
  "additionalProperties": {"type": "string"}
}''');

        expect(result, contains('class Mixed{'));
        expect(result, isNot(contains('typedef Mixed')));
      },
    );

    test('Should add model_postfix to the typedef', () {
      final result = generateModels(
        openApiSchemas(r'''
{
  "Dog": {"type": "object", "properties": {"name": {"type": "string"}}},
  "DogsByName": {"type": "object", "additionalProperties": {"$ref": "#/components/schemas/Dog"}}
}'''),
        options: _options(modelPostfix: 'Dto'),
      );

      expect(result, contains('typedef DogsByNameDto = Map<String, DogDto>;'));
      expect(result, contains('DogsByNameDto dogsByNameDtoFromJson('));
      expect(result, contains('DogDto.fromJson(e as Map<String, dynamic>)'));
    });

    test('Should write the description above the typedef', () {
      final result = generateModels(
        openApiSchemas(
          '{"Counts": {"type": "object", "description": "Votes.", "additionalProperties": {"type": "integer"}}}',
        ),
        options: _options(generateDocComments: true),
      );

      expect(
        result,
        contains('/// Votes.\ntypedef Counts = Map<String, int>;'),
      );
    });

    test('Should not write an overridden map schema', () {
      final result = _models(
        '"Counts": {"type": "object", "additionalProperties": {"type": "integer"}}',
        options: _options(
          overridenModels: [
            OverridenModelsItem(
              fileName: 'models',
              overridenModels: ['Counts'],
              importUrl: '',
            ),
          ],
        ),
      );

      expect(result, isNot(contains('Counts')));
    });
  });

  group('Swagger 2', () {
    String swagger2Models(String definitions) {
      return generateModels(
        swaggerPaths('{}', definitions: definitions),
        options: _options(),
      );
    }

    test('Should write a typedef for a map definition', () {
      final result = swagger2Models(r'''
{
  "Dog": {"type": "object", "properties": {"name": {"type": "string"}}},
  "DogsByName": {"type": "object", "additionalProperties": {"$ref": "#/definitions/Dog"}}
}''');

      expect(result, contains('typedef DogsByName = Map<String, Dog>;'));
      expect(
        result,
        contains('DogsByName dogsByNameFromJson(Map<String, dynamic> json)'),
      );
    });

    test('Should type map properties', () {
      final result = swagger2Models(r'''
{
  "Dog": {"type": "object", "properties": {"name": {"type": "string"}}},
  "Scores": {"type": "object", "additionalProperties": {"type": "integer"}},
  "Holder": {
    "type": "object",
    "properties": {
      "dogs": {"type": "object", "additionalProperties": {"$ref": "#/definitions/Dog"}},
      "nested": {"type": "object", "additionalProperties": {"type": "object", "additionalProperties": {"type": "number"}}},
      "scoresRef": {"$ref": "#/definitions/Scores"},
      "listOfMaps": {"type": "array", "items": {"type": "object", "additionalProperties": {"type": "integer"}}}
    }
  }
}''');

      final holder = modelClass(result, 'Holder');

      expect(holder, contains('final Map<String,Dog>? dogs;'));
      expect(holder, contains('final Map<String,Map<String,double>>? nested;'));
      expect(holder, contains('final Scores? scoresRef;'));
      expect(holder, contains('final List<Map<String,int>>? listOfMaps;'));
    });

    test('Should register the decode function of a map body parameter', () {
      final result = generateRequests(
        swaggerPaths(
          r'''
{
  "/scores": {
    "put": {
      "parameters": [{"in": "body", "name": "body", "schema": {"$ref": "#/definitions/Scores"}}],
      "responses": {"200": {"description": "ok"}}
    }
  }
}''',
          definitions:
              '{"Scores": {"type": "object", "additionalProperties": {"type": "integer"}}}',
        ),
        options: _options(),
      );

      expect(
        result,
        contains('generatedMapping.putIfAbsent(Scores, () => scoresFromJson);'),
      );
    });
  });

  group('unions', () {
    const unionSpec = r'''
"Pet": {
  "oneOf": [{"$ref": "#/components/schemas/Dog"}, {"$ref": "#/components/schemas/Scores"}]
}''';

    test('Should read a map schema branch as a map', () {
      final result = _models(unionSpec);

      expect(
        result,
        contains('Pet.fromMap(Map<String, dynamic> value) : json = value;'),
      );
      expect(result, isNot(contains('Scores.fromJson')));
    });

    test('Should not make a map schema a member of a sealed union', () {
      final result = _models(r'''
"Pet": {
  "oneOf": [{"$ref": "#/components/schemas/Dog"}, {"$ref": "#/components/schemas/Scores"}],
  "discriminator": {"propertyName": "kind"}
}''');

      expect(result, isNot(contains('sealed class Pet')));
      expect(result, contains('class Pet {'));
    });
  });

  group('services', () {
    test('Should return the map typedef and register its decode function', () {
      final result = _requests(
        _getResponse(r'{"$ref": "#/components/schemas/Scores"}'),
      );

      expect(result, contains('Future<chopper.Response<Scores>> scoresGet()'));
      expect(
        result,
        contains('generatedMapping.putIfAbsent(Scores, () => scoresFromJson);'),
      );
    });

    test('Should register the decode function for an array of map schemas', () {
      final result = _requests(
        _getResponse(
          r'{"type": "array", "items": {"$ref": "#/components/schemas/Scores"}}',
        ),
      );

      expect(
        result,
        contains('Future<chopper.Response<List<Scores>>> scoresGet()'),
      );
      expect(
        result,
        contains('generatedMapping.putIfAbsent(Scores, () => scoresFromJson);'),
      );
    });

    test('Should register the decode function of a map component response', () {
      final result = generateRequests(
        openApiPaths(
          r'''
{
  "/counts": {
    "get": {"responses": {"200": {"$ref": "#/components/responses/Counts"}}}
  }
}''',
          components: '''
{
  "responses": {
    "Counts": {
      "description": "ok",
      "content": {
        "application/json": {"schema": {"type": "object", "additionalProperties": {"type": "integer"}}}
      }
    }
  }
}''',
        ),
        options: _options(),
      );

      expect(
        result,
        contains(
          r'generatedMapping.putIfAbsent(Counts$Response, () => counts$ResponseFromJson);',
        ),
      );
    });

    test('Should add model_postfix to the registered map schema', () {
      final result = _requests(
        _getResponse(r'{"$ref": "#/components/schemas/Scores"}'),
        options: _options(modelPostfix: 'Dto'),
      );

      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(ScoresDto, () => scoresDtoFromJson);',
        ),
      );
    });

    test('Should add model_postfix to map items and body parameters', () {
      final result = generateRequests(
        swaggerPaths(
          r'''
{
  "/scores": {
    "put": {
      "parameters": [{"in": "body", "name": "body", "schema": {"$ref": "#/definitions/Scores"}}],
      "responses": {
        "200": {"description": "ok", "schema": {"type": "array", "items": {"$ref": "#/definitions/Counts"}}}
      }
    }
  }
}''',
          definitions: '''
{
  "Scores": {"type": "object", "additionalProperties": {"type": "integer"}},
  "Counts": {"type": "object", "additionalProperties": {"type": "number"}}
}''',
        ),
        options: _options(modelPostfix: 'Dto'),
      );

      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(ScoresDto, () => scoresDtoFromJson);',
        ),
      );
      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(CountsDto, () => countsDtoFromJson);',
        ),
      );
      expect(result, isNot(contains('.fromJsonFactory')));
    });

    test('Should register fromJsonFactory of an overridden map schema', () {
      final result = _requests(
        _getResponse(r'{"$ref": "#/components/schemas/Scores"}'),
        options: _options(
          overridenModels: [
            OverridenModelsItem(
              fileName: 'pets',
              overridenModels: ['Scores'],
              importUrl: '',
            ),
          ],
        ),
      );

      expect(
        result,
        contains(
          'generatedMapping.putIfAbsent(Scores, () => Scores.fromJsonFactory);',
        ),
      );
    });

    test('Should register the decode function in the Dio client', () {
      final result = _requests(
        _getResponse(r'{"$ref": "#/components/schemas/Scores"}'),
        options: _options(httpClient: HttpClientType.dio),
      );

      expect(
        result,
        contains('generatedMapping.putIfAbsent(Scores, () => scoresFromJson);'),
      );
      expect(
        result,
        contains(r'_dioDecodeResponse<Scores, Scores>($response)'),
      );
    });
  });

  group('decoder', () {
    for (final httpClient in HttpClientType.values) {
      test('Should decode a map type with a factory (${httpClient.name})', () {
        final result = SwaggerAdditionsGenerator(
          _options(httpClient: httpClient),
        ).generateCustomJsonConverter('pets');

        expect(
          result,
          contains('if (isTypeOf<T, Map>() && !factories.containsKey(T)) {'),
        );
      });
    }
  });
}

/// [_mapSpec] as the generator wrote it before `typed_additional_properties`.
const _modelsBeforeTheOption = r'''
@JsonSerializable(explicitToJson: true)
class Dog {
  const Dog({this.name});

  factory Dog.fromJson(Map<String, dynamic> json) => _$DogFromJson(json);

  static const toJsonFactory = _$DogToJson;
  Map<String, dynamic> toJson() => _$DogToJson(this);

  @JsonKey(name: 'name')
  final String? name;
  static const fromJsonFactory = _$DogFromJson;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Dog &&
            (identical(other.name, name) ||
                const DeepCollectionEquality().equals(other.name, name)));
  }

  @override
  String toString() => jsonEncode(this);

  @override
  int get hashCode =>
      const DeepCollectionEquality().hash(name) ^ runtimeType.hashCode;
}

extension $DogExtension on Dog {
  Dog copyWith({String? name}) {
    return Dog(name: name ?? this.name);
  }

  Dog copyWithWrapped({Wrapped<String?>? name}) {
    return Dog(name: (name != null ? name.value : this.name));
  }
}

@JsonSerializable(explicitToJson: true)
class Scores {
  const Scores();

  factory Scores.fromJson(Map<String, dynamic> json) => _$ScoresFromJson(json);

  static const toJsonFactory = _$ScoresToJson;
  Map<String, dynamic> toJson() => _$ScoresToJson(this);

  static const fromJsonFactory = _$ScoresFromJson;

  @override
  String toString() => jsonEncode(this);

  @override
  int get hashCode => runtimeType.hashCode;
}

@JsonSerializable(explicitToJson: true)
class DogsByName {
  const DogsByName();

  factory DogsByName.fromJson(Map<String, dynamic> json) =>
      _$DogsByNameFromJson(json);

  static const toJsonFactory = _$DogsByNameToJson;
  Map<String, dynamic> toJson() => _$DogsByNameToJson(this);

  static const fromJsonFactory = _$DogsByNameFromJson;

  @override
  String toString() => jsonEncode(this);

  @override
  int get hashCode => runtimeType.hashCode;
}

@JsonSerializable(explicitToJson: true)
class Free {
  const Free();

  factory Free.fromJson(Map<String, dynamic> json) => _$FreeFromJson(json);

  static const toJsonFactory = _$FreeToJson;
  Map<String, dynamic> toJson() => _$FreeToJson(this);

  static const fromJsonFactory = _$FreeFromJson;

  @override
  String toString() => jsonEncode(this);

  @override
  int get hashCode => runtimeType.hashCode;
}

@JsonSerializable(explicitToJson: true)
class Mixed {
  const Mixed({this.id});

  factory Mixed.fromJson(Map<String, dynamic> json) => _$MixedFromJson(json);

  static const toJsonFactory = _$MixedToJson;
  Map<String, dynamic> toJson() => _$MixedToJson(this);

  @JsonKey(name: 'id')
  final String? id;
  static const fromJsonFactory = _$MixedFromJson;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Mixed &&
            (identical(other.id, id) ||
                const DeepCollectionEquality().equals(other.id, id)));
  }

  @override
  String toString() => jsonEncode(this);

  @override
  int get hashCode =>
      const DeepCollectionEquality().hash(id) ^ runtimeType.hashCode;
}

extension $MixedExtension on Mixed {
  Mixed copyWith({String? id}) {
    return Mixed(id: id ?? this.id);
  }

  Mixed copyWithWrapped({Wrapped<String?>? id}) {
    return Mixed(id: (id != null ? id.value : this.id));
  }
}

@JsonSerializable(explicitToJson: true)
class Holder {
  const Holder({
    this.counts,
    this.dogs,
    this.moods,
    this.lists,
    this.nested,
    this.dates,
    this.free,
    this.any,
    this.scoresRef,
    this.listOfMaps,
  });

  factory Holder.fromJson(Map<String, dynamic> json) => _$HolderFromJson(json);

  static const toJsonFactory = _$HolderToJson;
  Map<String, dynamic> toJson() => _$HolderToJson(this);

  @JsonKey(name: 'counts')
  final Map<String, dynamic>? counts;
  @JsonKey(name: 'dogs')
  final Map<String, dynamic>? dogs;
  @JsonKey(name: 'moods')
  final Map<String, dynamic>? moods;
  @JsonKey(name: 'lists')
  final Map<String, dynamic>? lists;
  @JsonKey(name: 'nested')
  final Map<String, dynamic>? nested;
  @JsonKey(name: 'dates')
  final Map<String, dynamic>? dates;
  @JsonKey(name: 'free')
  final Map<String, dynamic>? free;
  @JsonKey(name: 'any')
  final Object? any;
  @JsonKey(name: 'scoresRef')
  final Scores? scoresRef;
  @JsonKey(name: 'listOfMaps', defaultValue: <Object>[])
  final List<Object>? listOfMaps;
  static const fromJsonFactory = _$HolderFromJson;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Holder &&
            (identical(other.counts, counts) ||
                const DeepCollectionEquality().equals(other.counts, counts)) &&
            (identical(other.dogs, dogs) ||
                const DeepCollectionEquality().equals(other.dogs, dogs)) &&
            (identical(other.moods, moods) ||
                const DeepCollectionEquality().equals(other.moods, moods)) &&
            (identical(other.lists, lists) ||
                const DeepCollectionEquality().equals(other.lists, lists)) &&
            (identical(other.nested, nested) ||
                const DeepCollectionEquality().equals(other.nested, nested)) &&
            (identical(other.dates, dates) ||
                const DeepCollectionEquality().equals(other.dates, dates)) &&
            (identical(other.free, free) ||
                const DeepCollectionEquality().equals(other.free, free)) &&
            (identical(other.any, any) ||
                const DeepCollectionEquality().equals(other.any, any)) &&
            (identical(other.scoresRef, scoresRef) ||
                const DeepCollectionEquality().equals(
                  other.scoresRef,
                  scoresRef,
                )) &&
            (identical(other.listOfMaps, listOfMaps) ||
                const DeepCollectionEquality().equals(
                  other.listOfMaps,
                  listOfMaps,
                )));
  }

  @override
  String toString() => jsonEncode(this);

  @override
  int get hashCode =>
      const DeepCollectionEquality().hash(counts) ^
      const DeepCollectionEquality().hash(dogs) ^
      const DeepCollectionEquality().hash(moods) ^
      const DeepCollectionEquality().hash(lists) ^
      const DeepCollectionEquality().hash(nested) ^
      const DeepCollectionEquality().hash(dates) ^
      const DeepCollectionEquality().hash(free) ^
      const DeepCollectionEquality().hash(any) ^
      const DeepCollectionEquality().hash(scoresRef) ^
      const DeepCollectionEquality().hash(listOfMaps) ^
      runtimeType.hashCode;
}

extension $HolderExtension on Holder {
  Holder copyWith({
    Map<String, dynamic>? counts,
    Map<String, dynamic>? dogs,
    Map<String, dynamic>? moods,
    Map<String, dynamic>? lists,
    Map<String, dynamic>? nested,
    Map<String, dynamic>? dates,
    Map<String, dynamic>? free,
    Object? any,
    Scores? scoresRef,
    List<Object>? listOfMaps,
  }) {
    return Holder(
      counts: counts ?? this.counts,
      dogs: dogs ?? this.dogs,
      moods: moods ?? this.moods,
      lists: lists ?? this.lists,
      nested: nested ?? this.nested,
      dates: dates ?? this.dates,
      free: free ?? this.free,
      any: any ?? this.any,
      scoresRef: scoresRef ?? this.scoresRef,
      listOfMaps: listOfMaps ?? this.listOfMaps,
    );
  }

  Holder copyWithWrapped({
    Wrapped<Map<String, dynamic>?>? counts,
    Wrapped<Map<String, dynamic>?>? dogs,
    Wrapped<Map<String, dynamic>?>? moods,
    Wrapped<Map<String, dynamic>?>? lists,
    Wrapped<Map<String, dynamic>?>? nested,
    Wrapped<Map<String, dynamic>?>? dates,
    Wrapped<Map<String, dynamic>?>? free,
    Wrapped<Object?>? any,
    Wrapped<Scores?>? scoresRef,
    Wrapped<List<Object>?>? listOfMaps,
  }) {
    return Holder(
      counts: (counts != null ? counts.value : this.counts),
      dogs: (dogs != null ? dogs.value : this.dogs),
      moods: (moods != null ? moods.value : this.moods),
      lists: (lists != null ? lists.value : this.lists),
      nested: (nested != null ? nested.value : this.nested),
      dates: (dates != null ? dates.value : this.dates),
      free: (free != null ? free.value : this.free),
      any: (any != null ? any.value : this.any),
      scoresRef: (scoresRef != null ? scoresRef.value : this.scoresRef),
      listOfMaps: (listOfMaps != null ? listOfMaps.value : this.listOfMaps),
    );
  }
}

String? moodNullableToJson(enums.Mood? mood) {
  return mood?.value;
}

String? moodToJson(enums.Mood mood) {
  return mood.value;
}

enums.Mood moodFromJson(Object? mood, [enums.Mood? defaultValue]) {
  return enums.Mood.values.firstWhereOrNull((e) => e.value == mood) ??
      defaultValue ??
      enums.Mood.swaggerGeneratedUnknown;
}

enums.Mood? moodNullableFromJson(Object? mood, [enums.Mood? defaultValue]) {
  if (mood == null) {
    return null;
  }
  return enums.Mood.values.firstWhereOrNull((e) => e.value == mood) ??
      defaultValue;
}

String moodExplodedListToJson(List<enums.Mood>? mood) {
  return mood?.map((e) => e.value!).join(',') ?? '';
}

List<String> moodListToJson(List<enums.Mood>? mood) {
  if (mood == null) {
    return [];
  }

  return mood.map((e) => e.value!).toList();
}

List<enums.Mood> moodListFromJson(
  List? mood, [
  List<enums.Mood>? defaultValue,
]) {
  if (mood == null) {
    return defaultValue ?? [];
  }

  return mood.map((e) => moodFromJson(e.toString())).toList();
}

List<enums.Mood>? moodNullableListFromJson(
  List? mood, [
  List<enums.Mood>? defaultValue,
]) {
  if (mood == null) {
    return defaultValue;
  }

  return mood.map((e) => moodFromJson(e.toString())).toList();
}
''';

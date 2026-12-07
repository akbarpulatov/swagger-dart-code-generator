import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

final _spec = openApiPaths('''
{
  "/health": {
    "get": { "responses": { "200": { "description": "ok" } } }
  },
  "/animals": {
    "get": { "tags": ["animals"], "responses": { "200": { "description": "ok" } } },
    "post": { "tags": ["animals", "owners"], "responses": { "200": { "description": "ok" } } }
  },
  "/owners": {
    "get": { "tags": ["owners"], "responses": { "200": { "description": "ok" } } }
  },
  "/version": {
    "get": { "responses": { "200": { "description": "ok" } } }
  },
  "/events": {
    "get": { "tags": ["events"], "responses": { "200": { "description": "ok" } } }
  }
}
''');

final _swagger2Spec = swaggerPaths('''
{
  "/pets": {
    "get": { "tags": ["pets"], "responses": { "200": { "description": "ok" } } }
  },
  "/stores": {
    "get": { "tags": ["stores"], "responses": { "200": { "description": "ok" } } }
  }
}
''');

/// OpenAPI 3 spec with one GET operation per tag of [tags], on the paths
/// `/op0`, `/op1` and so on.
String _specWithTags(List<String> tags, {String rootTags = '[]'}) {
  final paths = [
    for (var i = 0; i < tags.length; i++)
      '"/op$i": { "get": { "tags": ["${tags[i]}"], "responses": { "200": { "description": "ok" } } } }',
  ];

  return '''
{
  "openapi": "3.0.0",
  "tags": $rootTags,
  "paths": { ${paths.join(',\n')} }
}
''';
}

GeneratorOptions _options({
  bool servicePerTag = true,
  HttpClientType httpClient = HttpClientType.chopper,
  bool generateDocComments = false,
  List<String> includeTags = const [],
  List<String> excludeTags = const [],
}) {
  return GeneratorOptions(
    inputFolder: '',
    outputFolder: '',
    servicePerTag: servicePerTag,
    httpClient: httpClient,
    generateDocComments: generateDocComments,
    includeTags: includeTags,
    excludeTags: excludeTags,
  );
}

/// Names of the service classes in [requests], in their order.
List<String> _classNames(String requests) {
  final matches = RegExp(r'static (\w+) create\(').allMatches(requests);

  return matches.map((match) => match.group(1)!).toList();
}

/// Names of the public methods of the service class [name] in [requests].
List<String> _methodNames(String requests, String name) {
  final start = requests.indexOf(RegExp('class $name\\b'));
  final end = requests.indexOf('// ****', start);
  final serviceClass = requests.substring(start, end == -1 ? null : end);
  final matches = RegExp(r'> ([a-z]\w*)\(').allMatches(serviceClass);

  return matches.map((match) => match.group(1)!).toList();
}

void main() {
  group('service_per_tag', () {
    test(
      'Should generate one class per first tag after the class of the file',
      () {
        final requests = generateRequests(_spec, options: _options());

        expect(_classNames(requests), [
          'Pets',
          'PetsAnimals',
          'PetsOwners',
          'PetsEvents',
        ]);
      },
    );

    test('Should keep untagged operations in the class of the file', () {
      final requests = generateRequests(_spec, options: _options());

      expect(_methodNames(requests, 'Pets'), ['healthGet', 'versionGet']);
    });

    test(
      'Should put an operation with several tags into the class of its first tag',
      () {
        final requests = generateRequests(_spec, options: _options());

        expect(_methodNames(requests, 'PetsAnimals'), [
          'animalsGet',
          'animalsPost',
        ]);
        expect(_methodNames(requests, 'PetsOwners'), ['ownersGet']);
      },
    );

    test('Should not create a class for a tag that is never the first tag', () {
      final spec = openApiPaths('''
{
  "/animals": {
    "get": { "tags": ["animals", "owners"], "responses": { "200": { "description": "ok" } } }
  }
}
''');
      final requests = generateRequests(spec, options: _options());

      expect(_classNames(requests), ['Pets', 'PetsAnimals']);
    });

    test(
      'Should generate the class of the file without untagged operations',
      () {
        final requests = generateRequests(
          _specWithTags(['animals', 'owners']),
          options: _options(),
        );

        expect(_classNames(requests), ['Pets', 'PetsAnimals', 'PetsOwners']);
        expect(_methodNames(requests, 'Pets'), isEmpty);
      },
    );

    test('Should turn tag names into valid class names', () {
      final requests = generateRequests(
        _specWithTags([
          'pet store',
          'v1.users',
          '123abc',
          'response',
          'C++ (beta)',
        ]),
        options: _options(),
      );

      expect(_classNames(requests), [
        'Pets',
        'PetsPetStore',
        'PetsV1Users',
        'Pets123abc',
        'PetsResponse',
        'PetsCBeta',
      ]);
    });

    test(
      'Should apply cut_from_model_names to tag names as to other names',
      () {
        final requests = generateRequests(
          _specWithTags(['user-controller']),
          options: GeneratorOptions(
            inputFolder: '',
            outputFolder: '',
            servicePerTag: true,
            cutFromModelNames: 'Controller',
          ),
        );

        expect(_classNames(requests), ['Pets', 'PetsUser']);
      },
    );

    test('Should share one class between tags with the same class name', () {
      final requests = generateRequests(
        _specWithTags(['pet store', 'animals', 'pet-store', 'Pet/Store']),
        options: _options(),
      );

      expect(_classNames(requests), ['Pets', 'PetsPetStore', 'PetsAnimals']);
      expect(_methodNames(requests, 'PetsPetStore'), [
        'op0Get',
        'op2Get',
        'op3Get',
      ]);
    });

    test(
      'Should put operations of tags without ASCII letters into the class of the file',
      () {
        final requests = generateRequests(
          _specWithTags(['', '用户', 'animals']),
          options: _options(),
        );

        expect(_classNames(requests), ['Pets', 'PetsAnimals']);
        expect(_methodNames(requests, 'Pets'), ['op0Get', 'op1Get']);
      },
    );

    test('Should give every Chopper class its own create method', () {
      final requests = generateRequests(_spec, options: _options());

      expect(
        requests,
        containsCode(r'abstract class PetsAnimals extends ChopperService'),
      );
      expect(
        requests,
        containsCode(r'static PetsAnimals create({ChopperClient? client,'),
      );
      expect(
        requests,
        containsCode(r'if(client!=null){ return _$PetsAnimals(client); }'),
      );
      expect(requests, containsCode(r'services: [_$PetsAnimals()],'));
      expect(requests, containsCode(r'return _$PetsAnimals(newClient);'));
      expect(requests, containsCode(r'services: [_$Pets()],'));
    });

    test('Should generate a Dio class per tag with its own create method', () {
      final requests = generateRequests(
        _spec,
        options: _options(httpClient: HttpClientType.dio),
      );

      expect(_classNames(requests), [
        'Pets',
        'PetsAnimals',
        'PetsOwners',
        'PetsEvents',
      ]);
      expect(_methodNames(requests, 'PetsAnimals'), [
        'animalsGet',
        'animalsPost',
      ]);
      expect(
        requests,
        containsCode('class PetsAnimals {PetsAnimals(this.client);'),
      );
      expect(requests, containsCode('return PetsAnimals(newClient);'));
    });

    test('Should write the Dio helpers once after all classes', () {
      final requests = generateRequests(
        _spec,
        options: _options(httpClient: HttpClientType.dio),
      );

      const helper = 'dio.Options _dioRequestOptions(';

      expect(helper.allMatches(requests), hasLength(1));
      expect(
        requests.indexOf(helper),
        greaterThan(requests.indexOf('class PetsEvents')),
      );
    });

    test('Should write the parameter helpers once for all classes', () {
      final spec = openApiPaths('''
{
  "/animals": {
    "get": {
      "tags": ["animals"],
      "parameters": [{ "name": "session", "in": "cookie", "schema": { "type": "string" } }],
      "responses": { "200": { "description": "ok" } }
    }
  },
  "/owners": {
    "get": {
      "tags": ["owners"],
      "parameters": [{ "name": "session", "in": "cookie", "schema": { "type": "string" } }],
      "responses": { "200": { "description": "ok" } }
    }
  }
}
''');
      final requests = generateRequests(spec, options: _options());

      expect(r'String? _$cookieHeader('.allMatches(requests), hasLength(1));
      expect(
        requests.indexOf(r'String? _$cookieHeader('),
        greaterThan(requests.indexOf('class PetsOwners')),
      );
    });

    test('Should generate Swagger 2 operations per tag', () {
      final requests = generateRequests(_swagger2Spec, options: _options());

      expect(_classNames(requests), ['Pets', 'PetsPets', 'PetsStores']);
      expect(_methodNames(requests, 'PetsStores'), ['storesGet']);
    });

    test('Should generate Swagger 2 operations per tag for Dio', () {
      final requests = generateRequests(
        _swagger2Spec,
        options: _options(httpClient: HttpClientType.dio),
      );

      expect(_classNames(requests), ['Pets', 'PetsPets', 'PetsStores']);
    });

    test(
      'Should keep one class with every operation when the option is off',
      () {
        final requests = generateRequests(
          _spec,
          options: _options(servicePerTag: false),
        );

        expect(_classNames(requests), ['Pets']);
        expect(_methodNames(requests, 'Pets'), [
          'healthGet',
          'animalsGet',
          'animalsPost',
          'ownersGet',
          'versionGet',
          'eventsGet',
        ]);
      },
    );

    test('Should be off by default', () {
      final options = GeneratorOptions.fromJson({
        'input_folder': '',
        'output_folder': '',
      });

      expect(options.servicePerTag, isFalse);
    });

    test('Should read service_per_tag from build options', () {
      final options = GeneratorOptions.fromJson({
        'input_folder': '',
        'output_folder': '',
        'service_per_tag': true,
      });

      expect(options.servicePerTag, isTrue);
      expect(options.toJson()['service_per_tag'], isTrue);
    });
  });

  group('service_per_tag with tag filters', () {
    test('Should group only the operations left by include_tags', () {
      final requests = generateRequests(
        _spec,
        options: _options(includeTags: ['owners']),
      );

      // The POST has the tags animals and owners, so it goes to its first tag.
      expect(_classNames(requests), ['Pets', 'PetsAnimals', 'PetsOwners']);
      expect(_methodNames(requests, 'Pets'), isEmpty);
      expect(_methodNames(requests, 'PetsAnimals'), ['animalsPost']);
      expect(_methodNames(requests, 'PetsOwners'), ['ownersGet']);
    });

    test('Should not create classes for tags of skipped operations', () {
      final requests = generateRequests(
        _spec,
        options: _options(excludeTags: ['events', 'owners']),
      );

      expect(_classNames(requests), ['Pets', 'PetsAnimals']);
      expect(_methodNames(requests, 'PetsAnimals'), ['animalsGet']);
    });
  });

  group('service_per_tag doc comments', () {
    const rootTags = '''
[
  { "name": "animals", "description": "Everything about animals.\\nAnd their owners." },
  { "name": "owners" },
  { "name": "Owners", "description": "People with animals." }
]
''';

    test('Should write the tag description as doc comment of its class', () {
      final requests = generateRequests(
        _specWithTags(['animals'], rootTags: rootTags),
        options: _options(generateDocComments: true),
      );

      expect(
        requests,
        contains(
          '/// Everything about animals.\n'
          '/// And their owners.\n'
          '@ChopperApi() abstract class PetsAnimals',
        ),
      );
    });

    test('Should write the tag description above a Dio class', () {
      final requests = generateRequests(
        _specWithTags(['animals'], rootTags: rootTags),
        options: _options(
          generateDocComments: true,
          httpClient: HttpClientType.dio,
        ),
      );

      expect(requests, contains('/// And their owners.\nclass PetsAnimals {'));
    });

    test('Should use the first description of tags that share a class', () {
      final requests = generateRequests(
        _specWithTags(['owners'], rootTags: rootTags),
        options: _options(generateDocComments: true),
      );

      expect(
        requests,
        contains(
          '/// People with animals.\n@ChopperApi() abstract class PetsOwners',
        ),
      );
    });

    test('Should not write doc comments without generate_doc_comments', () {
      final requests = generateRequests(
        _specWithTags(['animals'], rootTags: rootTags),
        options: _options(),
      );

      expect(requests, isNot(contains('Everything about animals')));
    });

    test('Should keep the class header of a tag without description', () {
      final requests = generateRequests(
        _specWithTags(['events'], rootTags: rootTags),
        options: _options(generateDocComments: true),
      );

      expect(
        requests,
        contains('*\n  \n@ChopperApi() abstract class PetsEvents'),
      );
      expect(requests, isNot(contains('/// Everything')));
    });

    test('Should not write a tag description above the class of the file', () {
      final requests = generateRequests(
        _specWithTags([
          '用户',
        ], rootTags: '[{ "name": "用户", "description": "Users." }]'),
        options: _options(generateDocComments: true),
      );

      expect(_methodNames(requests, 'Pets'), ['op0Get']);
      expect(requests, isNot(contains('/// Users.')));
    });

    test('Should not write tag descriptions when the option is off', () {
      final requests = generateRequests(
        _specWithTags(['animals'], rootTags: rootTags),
        options: _options(servicePerTag: false, generateDocComments: true),
      );

      expect(requests, isNot(contains('Everything about animals')));
    });
  });
}

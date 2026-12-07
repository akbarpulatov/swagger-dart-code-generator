import 'dart:io';

import 'package:swagger_dart_code_generator_web_ui/src/dependency_note.dart';
import 'package:swagger_dart_code_generator_web_ui/src/generation.dart';
import 'package:swagger_dart_code_generator_web_ui/src/generator_api.dart';
import 'package:swagger_dart_code_generator_web_ui/src/options.dart';
import 'package:swagger_dart_code_generator_web_ui/src/sample_spec.dart';
import 'package:test/test.dart';

const _chopperPackages = ['chopper', 'http', 'json_annotation', 'collection'];
const _dioPackages = ['dio', 'json_annotation', 'collection'];
const _modelsOnlyPackages = ['json_annotation', 'collection'];

const _chopperDevPackages = [
  'chopper_generator',
  'json_serializable',
  'build_runner',
];
const _otherDevPackages = ['json_serializable', 'build_runner'];

/// A spec with models and an enum, but no oneOf / anyOf.
const _specWithoutUnions = '''
openapi: 3.0.3
info:
  title: Plain
  version: 1.0.0
paths:
  /items:
    get:
      operationId: listItems
      responses:
        '200':
          description: The items
          content:
            application/json:
              schema:
                type: array
                items:
                  \$ref: '#/components/schemas/Item'
components:
  schemas:
    Kind:
      type: string
      enum: [small, large]
    Item:
      type: object
      properties:
        id:
          type: integer
        kind:
          \$ref: '#/components/schemas/Kind'
''';

/// One combination of the options that affect the note.
typedef _Mode = ({
  HttpClientType client,
  bool buildOnlyModels,
  bool separateModels,
});

final _allModes = <_Mode>[
  for (final client in HttpClientType.values)
    for (final buildOnlyModels in [false, true])
      for (final separateModels in [false, true])
        (
          client: client,
          buildOnlyModels: buildOnlyModels,
          separateModels: separateModels,
        ),
];

String _describe(_Mode mode) =>
    '${mode.client.name}'
    '${mode.buildOnlyModels ? ', build_only_models' : ''}'
    '${mode.separateModels ? ', separate_models' : ''}';

GenerationResult _generate(
  _Mode mode, {
  String spec = sampleSpecYaml,
  String name = sampleSpecName,
  String optionsYaml = '',
  String? sourceFileName,
}) {
  final result = generate(
    GenerationInput(
      specText: spec,
      name: name,
      formValues: {
        ...defaultFormValues(),
        'http_client': mode.client.name,
        'build_only_models': mode.buildOnlyModels,
        'separate_models': mode.separateModels,
      },
      optionsYaml: optionsYaml,
      sourceFileName: sourceFileName,
    ),
  );
  expect(result.isSuccess, isTrue, reason: '${result.error}');
  return result;
}

DependencyNote _note(
  _Mode mode, {
  String baseName = sampleSpecName,
  Map<String, String>? files,
}) => dependencyNoteFor(
  client: mode.client,
  buildOnlyModels: mode.buildOnlyModels,
  separateModels: mode.separateModels,
  baseName: baseName,
  files: files,
);

/// The note for a generation result, as the page builds it.
DependencyNote _noteFor(GenerationResult result) {
  final options = result.options!;
  return dependencyNoteFor(
    client: options.httpClient,
    buildOnlyModels: options.buildOnlyModels,
    separateModels: options.separateModels,
    baseName: result.names!.baseName,
    files: result.files,
  );
}

/// The build_runner outputs as comparable records.
Set<(String, String, String)> _outputs(DependencyNote note) => {
  for (final output in note.buildRunnerOutputs)
    (output.fileName, output.partOf, output.generator),
};

final _packageImport = RegExp(
  r'''^\s*import\s+['"]package:([^/'"]+)/''',
  multiLine: true,
);
final _anyImport = RegExp(
  r'''^\s*import\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// Every package imported by [files].
Set<String> _importedPackages(Map<String, String> files) => {
  for (final content in files.values)
    for (final match in _packageImport.allMatches(content)) match.group(1)!,
};

void main() {
  group('packages and commands', () {
    test('Chopper', () {
      for (final separateModels in [false, true]) {
        final note = _note((
          client: HttpClientType.chopper,
          buildOnlyModels: false,
          separateModels: separateModels,
        ));
        expect(note.client, HttpClientType.chopper);
        expect(note.buildOnlyModels, isFalse);
        expect(note.packages, _chopperPackages);
        expect(note.devPackages, _chopperDevPackages);
        expect(
          note.addCommand,
          'dart pub add chopper http json_annotation collection',
        );
        expect(
          note.addDevCommand,
          'dart pub add --dev chopper_generator json_serializable build_runner',
        );
        expect(note.commands, [
          note.addCommand,
          note.addDevCommand,
          'dart run build_runner build',
        ]);
      }
    });

    test('Dio', () {
      for (final separateModels in [false, true]) {
        final note = _note((
          client: HttpClientType.dio,
          buildOnlyModels: false,
          separateModels: separateModels,
        ));
        expect(note.client, HttpClientType.dio);
        expect(note.packages, _dioPackages);
        expect(note.devPackages, _otherDevPackages);
        expect(note.addCommand, 'dart pub add dio json_annotation collection');
        expect(
          note.addDevCommand,
          'dart pub add --dev json_serializable build_runner',
        );
        expect(note.commands.last, 'dart run build_runner build');
      }
    });

    test('build_only_models, both clients', () {
      for (final client in HttpClientType.values) {
        final note = _note((
          client: client,
          buildOnlyModels: true,
          separateModels: false,
        ));
        expect(note.client, client);
        expect(note.buildOnlyModels, isTrue);
        expect(note.packages, _modelsOnlyPackages);
        expect(note.devPackages, _otherDevPackages);
        expect(note.addCommand, 'dart pub add json_annotation collection');
        expect(
          note.addDevCommand,
          'dart pub add --dev json_serializable build_runner',
        );
        expect(note.commands, [
          'dart pub add json_annotation collection',
          'dart pub add --dev json_serializable build_runner',
          'dart run build_runner build',
        ]);
      }
    });

    test('the build command', () {
      expect(DependencyNote.buildCommand, 'dart run build_runner build');
    });
  });

  group('build_runner outputs predicted without files', () {
    test('Chopper', () {
      final note = _note((
        client: HttpClientType.chopper,
        buildOnlyModels: false,
        separateModels: false,
      ), baseName: 'api');
      expect(_outputs(note), {
        ('api.swagger.g.dart', 'api.swagger.dart', 'json_serializable'),
        ('api.swagger.chopper.dart', 'api.swagger.dart', 'chopper_generator'),
      });
      expect(note.hasUnions, isFalse);
    });

    test('Dio', () {
      final note = _note((
        client: HttpClientType.dio,
        buildOnlyModels: false,
        separateModels: false,
      ), baseName: 'api');
      expect(_outputs(note), {
        ('api.swagger.g.dart', 'api.swagger.dart', 'json_serializable'),
      });
      expect(note.hasUnions, isFalse);
    });

    test('separate_models', () {
      expect(
        _outputs(
          _note((
            client: HttpClientType.chopper,
            buildOnlyModels: false,
            separateModels: true,
          ), baseName: 'api'),
        ),
        {
          (
            'api.models.swagger.g.dart',
            'api.models.swagger.dart',
            'json_serializable',
          ),
          ('api.swagger.chopper.dart', 'api.swagger.dart', 'chopper_generator'),
        },
      );
      expect(
        _outputs(
          _note((
            client: HttpClientType.dio,
            buildOnlyModels: false,
            separateModels: true,
          ), baseName: 'api'),
        ),
        {
          (
            'api.models.swagger.g.dart',
            'api.models.swagger.dart',
            'json_serializable',
          ),
        },
      );
    });

    test('build_only_models', () {
      for (final client in HttpClientType.values) {
        expect(
          _outputs(
            _note((
              client: client,
              buildOnlyModels: true,
              separateModels: false,
            ), baseName: 'api'),
          ),
          {('api.swagger.g.dart', 'api.swagger.dart', 'json_serializable')},
        );
      }
    });
  });

  group('build_runner outputs read from the generated files', () {
    test('Chopper: .chopper.dart and .g.dart of the main file', () {
      final result = _generate((
        client: HttpClientType.chopper,
        buildOnlyModels: false,
        separateModels: false,
      ));
      final note = _noteFor(result);
      expect(_outputs(note), {
        (
          'pet_shop.swagger.chopper.dart',
          'pet_shop.swagger.dart',
          'chopper_generator',
        ),
        (
          'pet_shop.swagger.g.dart',
          'pet_shop.swagger.dart',
          'json_serializable',
        ),
      });
      expect(note.buildRunnerOutputs, hasLength(2));
    });

    test('Dio: only .g.dart', () {
      final result = _generate((
        client: HttpClientType.dio,
        buildOnlyModels: false,
        separateModels: false,
      ));
      expect(_outputs(_noteFor(result)), {
        (
          'pet_shop.swagger.g.dart',
          'pet_shop.swagger.dart',
          'json_serializable',
        ),
      });
    });

    test('separate_models: the .g.dart belongs to the models file', () {
      final chopper = _generate((
        client: HttpClientType.chopper,
        buildOnlyModels: false,
        separateModels: true,
      ));
      expect(_outputs(_noteFor(chopper)), {
        (
          'pet_shop.swagger.chopper.dart',
          'pet_shop.swagger.dart',
          'chopper_generator',
        ),
        (
          'pet_shop.models.swagger.g.dart',
          'pet_shop.models.swagger.dart',
          'json_serializable',
        ),
      });

      final dio = _generate((
        client: HttpClientType.dio,
        buildOnlyModels: false,
        separateModels: true,
      ));
      expect(_outputs(_noteFor(dio)), {
        (
          'pet_shop.models.swagger.g.dart',
          'pet_shop.models.swagger.dart',
          'json_serializable',
        ),
      });
    });

    for (final mode in _allModes) {
      test('the prediction matches the files: ${_describe(mode)}', () {
        final result = _generate(mode);
        final fromFiles = _noteFor(result);
        final predicted = _note(mode);
        expect(_outputs(fromFiles), _outputs(predicted));
        expect(fromFiles.packages, predicted.packages);
        expect(fromFiles.devPackages, predicted.devPackages);
        // Every code generator that writes an output is a dev dependency,
        // and every dev dependency but build_runner writes one.
        expect({
          ...fromFiles.buildRunnerOutputs.map((o) => o.generator),
          'build_runner',
        }, fromFiles.devPackages.toSet());
        // Each output belongs to a generated file.
        for (final output in fromFiles.buildRunnerOutputs) {
          expect(result.files.keys, contains(output.partOf));
          expect(output.fileName, isNot(isIn(result.files.keys)));
        }
      });
    }

    // A broken import keeps the main (and models) file unformatted: its
    // part directives are then on one line, or indented.
    const brokenImport = 'import_paths:\n  - "broken.dart\'"\n';

    void expectOutputsOfUnformattedFiles(_Mode mode) {
      final result = _generate(mode, optionsYaml: brokenImport);
      expect(result.notices.map((n) => n.title), contains('Formatting failed'));
      expect(
        _outputs(_noteFor(result)),
        _outputs(_note(mode)),
        reason: _describe(mode),
      );
    }

    test(
      'two part directives on one line of an unformatted file are found',
      () => expectOutputsOfUnformattedFiles((
        client: HttpClientType.chopper,
        buildOnlyModels: false,
        separateModels: false,
      )),
    );

    test(
      'an indented part directive of an unformatted file is found',
      () => expectOutputsOfUnformattedFiles((
        client: HttpClientType.dio,
        buildOnlyModels: false,
        separateModels: true,
      )),
    );
  });

  group('hasUnions', () {
    test('true for the sample (oneOf with discriminator)', () {
      for (final client in HttpClientType.values) {
        final result = _generate((
          client: client,
          buildOnlyModels: false,
          separateModels: false,
        ));
        expect(_noteFor(result).hasUnions, isTrue);
      }
    });

    test('true with separate models', () {
      final result = _generate((
        client: HttpClientType.chopper,
        buildOnlyModels: false,
        separateModels: true,
      ));
      expect(_noteFor(result).hasUnions, isTrue);
    });

    test('false for a spec without oneOf / anyOf', () {
      for (final client in HttpClientType.values) {
        final result = _generate(
          (client: client, buildOnlyModels: false, separateModels: false),
          spec: _specWithoutUnions,
          name: 'plain',
        );
        final note = _noteFor(result);
        expect(note.hasUnions, isFalse);
        expect(
          _outputs(note),
          _outputs(
            _note((
              client: client,
              buildOnlyModels: false,
              separateModels: false,
            ), baseName: 'plain'),
          ),
        );
      }
    });

    test('false without files', () {
      for (final mode in _allModes) {
        expect(_note(mode).hasUnions, isFalse);
      }
    });
  });

  group('packages match the imports of the generated files', () {
    final mismatches = <String>[];

    void check(String label, GenerationResult result) {
      final note = _noteFor(result);
      final imported = _importedPackages(result.files);
      if (imported.difference(note.packages.toSet()).isNotEmpty ||
          note.packages.toSet().difference(imported).isNotEmpty) {
        mismatches.add('$label: imports $imported, note ${note.packages}');
      }
      expect(imported, note.packages.toSet(), reason: label);
      expect(note.packages.toSet(), hasLength(note.packages.length));

      // Every import is dart:, package: or a relative file name.
      for (final content in result.files.values) {
        for (final match in _anyImport.allMatches(content)) {
          final uri = match.group(1)!;
          expect(
            uri.startsWith('dart:') ||
                uri.startsWith('package:') ||
                !uri.contains(':'),
            isTrue,
            reason: '$label: $uri',
          );
        }
      }
    }

    for (final mode in _allModes) {
      test('sample, ${_describe(mode)}', () {
        check('sample, ${_describe(mode)}', _generate(mode));
      });
    }

    for (final fileName in [
      'pet_service_json.json',
      'pet_service_yaml.yaml',
      'pet_service_swagger.swagger',
      'some_file_name.json',
    ]) {
      for (final client in HttpClientType.values) {
        test('$fileName with the example build.yaml, ${client.name}', () {
          final spec = File(
            '../example/input_folder/$fileName',
          ).readAsStringSync();
          final buildYaml = File('../example/build.yaml').readAsStringSync();
          final result = _generate(
            (client: client, buildOnlyModels: false, separateModels: false),
            spec: spec,
            name: fileName.substring(0, fileName.indexOf('.')),
            optionsYaml: buildYaml,
            sourceFileName: fileName,
          );
          check('$fileName, ${client.name}', result);
        });
      }
    }

    test('chopper mode imports exactly chopper, http, json_annotation, '
        'collection', () {
      final result = _generate((
        client: HttpClientType.chopper,
        buildOnlyModels: false,
        separateModels: false,
      ));
      expect(_importedPackages(result.files), _chopperPackages.toSet());
    });

    test('dio mode imports exactly dio, json_annotation, collection', () {
      final result = _generate((
        client: HttpClientType.dio,
        buildOnlyModels: false,
        separateModels: false,
      ));
      expect(_importedPackages(result.files), _dioPackages.toSet());
    });

    test('build_only_models imports exactly json_annotation, collection', () {
      for (final client in HttpClientType.values) {
        final result = _generate((
          client: client,
          buildOnlyModels: true,
          separateModels: false,
        ));
        expect(_importedPackages(result.files), _modelsOnlyPackages.toSet());
      }
    });

    tearDownAll(() {
      if (mismatches.isNotEmpty) {
        // Visible in the test output when a list drifts from the imports.
        print('Package list mismatches:\n${mismatches.join('\n')}');
      }
    });
  });
}

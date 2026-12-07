import 'dart:convert';
import 'dart:io';

import 'package:swagger_dart_code_generator_web_ui/src/generation.dart';
import 'package:swagger_dart_code_generator_web_ui/src/generator_api.dart';
import 'package:swagger_dart_code_generator_web_ui/src/options.dart';
import 'package:swagger_dart_code_generator_web_ui/src/sample_spec.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

// Tests run in the package root (web_ui/).
const _exampleInputFolder = '../example/input_folder';
const _exampleBuildYamlPath = '../example/build.yaml';

const _exampleSpecs = [
  'pet_service_json.json',
  'pet_service_yaml.yaml',
  'pet_service_swagger.swagger',
  'some_file_name.json',
];

String _readExampleSpec(String fileName) =>
    File('$_exampleInputFolder/$fileName').readAsStringSync();

String _exampleBuildYaml() => File(_exampleBuildYamlPath).readAsStringSync();

/// The options of swagger_dart_code_generator in the example build.yaml, as
/// the builder receives them (plain maps and lists).
Map<String, dynamic> _exampleBuilderOptions() {
  final root = loadYaml(_exampleBuildYaml()) as YamlMap;
  final options =
      root['targets'][r'$default']['builders']['swagger_dart_code_generator']['options'];
  return jsonDecode(jsonEncode(options)) as Map<String, dynamic>;
}

/// The form with the generator defaults and the given client.
Map<String, Object?> _form(
  HttpClientType client, [
  Map<String, Object?>? more,
]) => {...defaultFormValues(), 'http_client': client.name, ...?more};

GenerationResult _generate(
  String specText, {
  String name = 'api',
  HttpClientType client = HttpClientType.chopper,
  Map<String, Object?>? form,
  String optionsYaml = '',
  String? sourceFileName,
}) => generate(
  GenerationInput(
    specText: specText,
    name: name,
    formValues: _form(client, form),
    optionsYaml: optionsYaml,
    sourceFileName: sourceFileName,
  ),
);

GenerationResult _generateSample(
  HttpClientType client, {
  Map<String, Object?>? form,
  String optionsYaml = '',
}) => _generate(
  sampleSpecYaml,
  name: sampleSpecName,
  client: client,
  form: form,
  optionsYaml: optionsYaml,
);

/// Options as JSON, comparable with `==` (nested option objects encoded).
Object? _comparable(GeneratorOptions options) =>
    jsonDecode(jsonEncode(options.toJson()));

void _expectSuccess(GenerationResult result) {
  expect(
    result.isSuccess,
    isTrue,
    reason: '${result.error}\n${result.error?.details ?? ''}',
  );
  expect(result.error, isNull);
  expect(result.files, isNotEmpty);
  expect(result.names, isNotNull);
  expect(result.options, isNotNull);
}

GenerationError _expectFailure(GenerationResult result, String title) {
  expect(result.isSuccess, isFalse);
  expect(result.files, isEmpty);
  expect(result.options, isNull);
  final error = result.error!;
  expect(error.title, title, reason: '$error');
  expect(error.message, isNotEmpty);
  return error;
}

Iterable<Notice> _noticesOf(GenerationResult result, NoticeKind kind) =>
    result.notices.where((n) => n.kind == kind);

void main() {
  group('the sample spec', () {
    for (final client in HttpClientType.values) {
      group(client.name, () {
        late GenerationResult result;

        setUpAll(() {
          result = _generateSample(client);
        });

        test('generates without notices', () {
          _expectSuccess(result);
          expect(result.notices, isEmpty);
          expect(result.options!.httpClient, client);
        });

        test('generates the expected files', () {
          expect(result.files.keys.toList(), [
            'pet_shop.swagger.dart',
            'pet_shop.enums.swagger.dart',
            'pet_shop.metadata.swagger.dart',
            'client_index.dart',
            'client_mapping.dart',
          ]);
          expect(result.names!.mainFileName, 'pet_shop.swagger.dart');
          expect(result.names!.className, 'PetShop');
          expect(result.names!.inputFileName, 'pet_shop.yaml');
        });

        test('has the union and the enum', () {
          expect(
            result.files['pet_shop.swagger.dart'],
            contains('sealed class Pet'),
          );
          expect(
            result.files['pet_shop.enums.swagger.dart'],
            contains('enum PetStatus'),
          );
          expect(
            result.files['client_index.dart'],
            contains("export 'pet_shop.swagger.dart' show PetShop;"),
          );
        });

        test('is written for the client', () {
          final main = result.files['pet_shop.swagger.dart']!;
          if (client == HttpClientType.chopper) {
            expect(main, contains("part 'pet_shop.swagger.chopper.dart';"));
            expect(main, contains("import 'package:chopper/chopper.dart'"));
            expect(main, isNot(contains('package:dio/')));
          } else {
            expect(main, contains("import 'package:dio/dio.dart'"));
            expect(main, isNot(contains('.chopper.dart')));
            expect(main, isNot(contains('package:chopper/')));
          }
          expect(main, contains("part 'pet_shop.swagger.g.dart';"));
        });

        test('equals generateSwaggerFiles called directly', () {
          final options = GeneratorOptions(
            inputFolder: '',
            outputFolder: '',
            httpClient: client,
          );
          final warnings = <String>[];
          final expected = generateSwaggerFiles(
            specContents: sampleSpecYaml,
            fileName: 'pet_shop.yaml',
            options: options,
            onWarning: warnings.add,
          );
          expect(warnings, isEmpty);
          expect(result.files, expected);
          expect(result.files.keys.toList(), expected.keys.toList());
          expect(_comparable(result.options!), _comparable(options));
        });
      });
    }

    test('separate_models and build_only_models change the files', () {
      final separate = _generateSample(
        HttpClientType.chopper,
        form: {'separate_models': true},
      );
      _expectSuccess(separate);
      expect(
        separate.files.keys,
        containsAll(['pet_shop.swagger.dart', 'pet_shop.models.swagger.dart']),
      );

      final modelsOnly = _generateSample(
        HttpClientType.dio,
        form: {'build_only_models': true},
      );
      _expectSuccess(modelsOnly);
      expect(modelsOnly.files.keys, isNot(contains(kIndexFileName)));
      expect(modelsOnly.files.keys, isNot(contains(kMappingFileName)));
    });
  });

  group('the example specs with the example build.yaml', () {
    for (final fileName in _exampleSpecs) {
      for (final client in HttpClientType.values) {
        test('$fileName, ${client.name}', () {
          final text = _readExampleSpec(fileName);
          final name = fileName.substring(0, fileName.indexOf('.'));
          final result = _generate(
            text,
            name: name,
            client: client,
            optionsYaml: _exampleBuildYaml(),
            sourceFileName: fileName,
          );
          _expectSuccess(result);

          // Names as the builder derives them.
          expect(result.names!.mainFileName, '$name.swagger.dart');
          expect(result.names!.className, getClassNameFromFileName(fileName));
          expect(result.files.keys.first, '$name.swagger.dart');

          // Notices: the unknown option and the ignored folders.
          final warnings = _noticesOf(result, NoticeKind.warning).toList();
          expect(warnings, hasLength(1));
          expect(
            warnings.single.message,
            contains('use_default_null_for_lists'),
          );
          final infos = _noticesOf(result, NoticeKind.info).toList();
          expect(infos, hasLength(1));
          expect(infos.single.message, contains('input_folder'));
          expect(infos.single.message, contains('output_folder'));

          // The same files the builder writes for this input.
          final builderOptions = GeneratorOptions.fromJson({
            ..._exampleBuilderOptions(),
            'http_client': client.name,
          });
          final expected = generateSwaggerFiles(
            specContents: text,
            fileName: fileName,
            options: builderOptions,
          );
          expect(result.files.keys.toList(), expected.keys.toList());
          expect(result.files, expected);

          // The options equal the builder's, except for the folders.
          final actualOptions = _comparable(result.options!) as Map;
          final builderJson = _comparable(builderOptions) as Map;
          for (final folder in ['input_folder', 'output_folder']) {
            expect(actualOptions[folder], '');
            actualOptions.remove(folder);
            builderJson.remove(folder);
          }
          expect(actualOptions, builderJson);
          expect(result.options!.enumsCaseSensitive, isFalse);
          expect(result.options!.httpClient, client);
        });
      }
    }

    test('names of pet_service_json', () {
      final result = _generate(
        _readExampleSpec('pet_service_json.json'),
        name: 'pet_service_json',
        optionsYaml: _exampleBuildYaml(),
        sourceFileName: 'pet_service_json.json',
      );
      _expectSuccess(result);
      expect(result.names!.mainFileName, 'pet_service_json.swagger.dart');
      expect(result.names!.className, 'PetServiceJson');
      expect(
        result.files['client_index.dart'],
        contains("export 'pet_service_json.swagger.dart' show PetServiceJson;"),
      );
      // overriden_models of the build.yaml applies to this file name.
      expect(
        result.files['pet_service_json.swagger.dart'],
        contains("import '../overriden_models.dart';"),
      );
    });

    test('the .swagger file is decoded as JSON', () {
      // The text starts with "{" anyway; also without the file name.
      final text = _readExampleSpec('pet_service_swagger.swagger');
      final withName = _generate(
        text,
        name: 'pet_service_swagger',
        sourceFileName: 'pet_service_swagger.swagger',
      );
      final withoutName = _generate(text, name: 'pet_service_swagger');
      _expectSuccess(withName);
      expect(withName.names!.inputFileName, 'pet_service_swagger.json');
      expect(withoutName.files, withName.files);
    });

    test('a YAML spec opened from a .yml file', () {
      final result = _generate(
        _readExampleSpec('pet_service_yaml.yaml'),
        name: 'pet_service_yaml',
        sourceFileName: 'pet_service_yaml.yml',
      );
      _expectSuccess(result);
      expect(result.names!.inputFileName, 'pet_service_yaml.yaml');
    });
  });

  group('errors', () {
    test('empty spec', () {
      for (final text in ['', '  \n\t ', '﻿', '﻿  \n']) {
        final result = _generate(text);
        final error = _expectFailure(result, 'No spec yet');
        expect(error.field, InputField.spec);
        expect(error.reportIssue, isFalse);
        expect(result.names, isNull);
      }
    });

    test('invalid name', () {
      for (final name in ['', 'pet.service', 'pet service', '2pet', '_']) {
        final result = _generate(sampleSpecYaml, name: name);
        final error = _expectFailure(result, 'Invalid name');
        expect(error.field, InputField.name, reason: name);
        expect(result.names, isNull);
      }
      expect(
        _generate(sampleSpecYaml, name: 'pet.service').error!.message,
        contains('dot'),
      );
    });

    test('malformed JSON: line, column and offset', () {
      const text =
          '{\n'
          '  "openapi": "3.0.0",\n'
          '  "info": {"title": "x" "version": "1"},\n'
          '  "paths": {}\n'
          '}\n';
      final result = _generate(text);
      final error = _expectFailure(result, 'Invalid JSON');
      expect(error.field, InputField.spec);
      expect(error.message, contains('line 3, column 25'));
      expect(error.offset, text.indexOf('"version"'));
      expect(text.substring(error.offset!), startsWith('"version"'));
      expect(error.position!.line, 3);
      expect(error.position!.column, 25);
      expect(error.position!.offset, error.offset);
      // The names are known even though the spec is broken.
      expect(result.names!.mainFileName, 'api.swagger.dart');
    });

    test('malformed JSON in a large spec: missing comma', () {
      final original = _readExampleSpec('pet_service_json.json');
      // Remove the comma at the end of the 40th line that ends with one.
      final lines = original.split('\n');
      var count = 0;
      var lineIndex = -1;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimRight().endsWith(',') && ++count == 40) {
          lineIndex = i;
          break;
        }
      }
      expect(lineIndex, isNonNegative);
      lines[lineIndex] = lines[lineIndex].trimRight().replaceFirst(
        RegExp(r',$'),
        '',
      );
      final text = lines.join('\n');

      // The error is at the first character of the next line's content.
      var nextLine = lineIndex + 1;
      while (lines[nextLine].trim().isEmpty) {
        nextLine++;
      }
      final column = lines[nextLine].indexOf(RegExp(r'\S')) + 1;
      final offset =
          lines.take(nextLine).fold<int>(0, (sum, l) => sum + l.length + 1) +
          column -
          1;

      final result = _generate(
        text,
        name: 'pet_service_json',
        sourceFileName: 'pet_service_json.json',
      );
      final error = _expectFailure(result, 'Invalid JSON');
      expect(error.message, contains('line ${nextLine + 1}, column $column'));
      expect(error.offset, offset);
      expect(error.message, isNot(contains('The file name ends with')));
    });

    test('a .json file whose text is YAML: extension hint', () {
      final result = _generate(
        sampleSpecYaml,
        name: sampleSpecName,
        sourceFileName: 'pet_shop.json',
      );
      final error = _expectFailure(result, 'Invalid JSON');
      expect(error.field, InputField.spec);
      expect(error.offset, 0);
      expect(error.message, contains('line 1, column 1'));
      expect(error.message, contains('".json"'));
      expect(error.message, contains('.yaml'));

      final swagger = _generate(
        sampleSpecYaml,
        name: sampleSpecName,
        sourceFileName: 'pet_shop.swagger',
      );
      expect(
        _expectFailure(swagger, 'Invalid JSON').message,
        contains('".swagger"'),
      );
    });

    test('pasted broken JSON gets no extension hint', () {
      final result = _generate('{"openapi": "3.0.0",}');
      final error = _expectFailure(result, 'Invalid JSON');
      expect(error.message, isNot(contains('file name')));
      expect(error.offset, 20);
    });

    test('malformed YAML: line, column and offset', () {
      const text =
          'openapi: 3.0.0\n'
          'info:\n'
          '  title: x\n'
          '   version: 1\n'
          'paths: {}\n';
      final result = _generate(text);
      final error = _expectFailure(result, 'Invalid YAML');
      expect(error.field, InputField.spec);
      expect(error.message, contains('line 4, column 11'));
      expect(error.offset, text.indexOf(': 1'));
      expect(error.position!.line, 4);
      expect(error.position!.column, 11);
      expect(error.position!.offset, error.offset);
    });

    test('malformed YAML: tab indentation', () {
      const text = 'openapi: 3.0.0\ninfo:\n\ttitle: x\npaths: {}\n';
      final error = _expectFailure(_generate(text), 'Invalid YAML');
      expect(error.message, contains('line 3, column 1'));
      expect(error.offset, text.indexOf('\t'));
    });

    test(
      'the Invalid YAML message has no stray full stop before the position',
      () {
        const text = 'openapi: 3.0.0\nopenapi: 3.0.1\n';
        final error = _expectFailure(_generate(text), 'Invalid YAML');
        expect(error.message, contains('line 2, column 1'));
        expect(error.message, isNot(matches(RegExp(r'[.?!] at line'))));
      },
    );

    test('top-level JSON array', () {
      for (final sourceFileName in [null, 'list.json']) {
        final result = _generate('[1, 2]', sourceFileName: sourceFileName);
        final error = _expectFailure(result, 'Not a spec');
        expect(error.field, InputField.spec);
        expect(error.message, contains('a list'));
      }
    });

    test('top-level JSON scalar', () {
      final error = _expectFailure(
        _generate('"x"', sourceFileName: 'x.json'),
        'Not a spec',
      );
      expect(error.message, contains('string'));
    });

    test('top-level YAML scalar', () {
      for (final text in ['hello', '42', 'true', '---\n']) {
        final error = _expectFailure(_generate(text), 'Not a spec');
        expect(error.field, InputField.spec);
      }
      expect(_generate('hello').error!.message, contains('a single string'));
      expect(_generate('42').error!.message, contains('a number'));
    });

    test('a map without swagger/openapi: success with a warning', () {
      for (final text in ['{"paths": {}}', 'paths: {}\n']) {
        final result = _generate(text);
        _expectSuccess(result);
        final warnings = _noticesOf(result, NoticeKind.warning).toList();
        expect(warnings, hasLength(1));
        expect(warnings.single.message, contains('"swagger"'));
        expect(warnings.single.message, contains('"openapi"'));
      }
    });

    test('Dio without converter (form): options cannot be combined', () {
      final result = _generateSample(
        HttpClientType.dio,
        form: {'with_converter': false},
      );
      final error = _expectFailure(result, 'These options cannot be combined');
      expect(error.field, InputField.options);
      expect(error.reportIssue, isFalse);
      expect(error.message, contains('with_converter'));

      // The generator's own text.
      ArgumentError? generatorError;
      try {
        generateSwaggerFiles(
          specContents: sampleSpecYaml,
          fileName: 'pet_shop.yaml',
          options: GeneratorOptions(
            inputFolder: '',
            outputFolder: '',
            httpClient: HttpClientType.dio,
            withConverter: false,
          ),
        );
      } on ArgumentError catch (e) {
        generatorError = e;
      }
      expect(generatorError, isNotNull);
      expect(error.message, contains('${generatorError!.message}'));
      expect(error.message, startsWith('with_converter: '));
    });

    test('Dio without converter (YAML): options cannot be combined', () {
      for (final yaml in [
        'http_client: dio\nwith_converter: false\n',
        'swagger_dart_code_generator:\n'
            '  options:\n'
            '    http_client: dio\n'
            '    with_converter: false\n',
      ]) {
        final result = _generateSample(
          HttpClientType.chopper,
          optionsYaml: yaml,
        );
        final error = _expectFailure(
          result,
          'These options cannot be combined',
        );
        expect(error.field, InputField.options);
        expect(error.message, contains('"with_converter: true"'));
      }
    });

    test('Dio with an unsupported custom_return_type', () {
      final result = _generateSample(
        HttpClientType.dio,
        optionsYaml: 'custom_return_type: MyResponse\n',
      );
      final error = _expectFailure(result, 'These options cannot be combined');
      expect(error.message, contains('custom_return_type'));
      expect(error.message, contains('MyResponse'));
    });

    test('unknown http_client in YAML: the generator message, with the '
        'line', () {
      const yaml = 'http_client: retrofit\n';
      final result = _generateSample(HttpClientType.chopper, optionsYaml: yaml);
      // Checked up front with GeneratorOptions.fromJson, so the message is
      // the generator's own, and the offset points at the value.
      final error = _expectFailure(result, 'Problem in the options');
      expect(error.field, InputField.options);
      expect(error.offset, yaml.indexOf('retrofit'));
      expect(error.message, contains('Unsupported HTTP client'));
      expect(error.message, contains('line 1'));
      expect(error.message, contains('http_client'));
      expect(error.message, contains('retrofit'));
      expect(error.message, contains('chopper, dio'));
      expect(error.reportIssue, isFalse);
    });

    test('wrong option types in YAML: problem in the options', () {
      const yaml = '# options\nseparate_models: true\npage_width: abc\n';
      final result = _generateSample(HttpClientType.chopper, optionsYaml: yaml);
      final error = _expectFailure(result, 'Problem in the options');
      expect(error.field, InputField.options);
      expect(error.offset, yaml.indexOf('abc'));
      expect(error.message, contains('"page_width"'));
      expect(error.message, contains('line 3'));
      expect(result.names, isNotNull);
    });

    test('several wrong option types: the first offset', () {
      const yaml = 'with_converter: "no"\npage_width: abc\n';
      final result = _generateSample(HttpClientType.chopper, optionsYaml: yaml);
      final error = _expectFailure(result, '2 problems in the options');
      expect(error.offset, yaml.indexOf('"no"'));
      expect(error.message.split('\n'), hasLength(2));
    });

    test('options YAML syntax error', () {
      const yaml = 'with_converter: false\nimport_paths: [a\n';
      final result = _generateSample(HttpClientType.chopper, optionsYaml: yaml);
      final error = _expectFailure(result, 'Problem in the options');
      expect(error.field, InputField.options);
      expect(error.offset, isNotNull);
      expect(error.message, contains('not valid YAML'));
    });

    test('a form value of the wrong type: the options could not be read', () {
      final result = _generateSample(
        HttpClientType.chopper,
        form: {'with_converter': 'yes'},
      );
      final error = _expectFailure(result, 'The options could not be read');
      expect(error.field, InputField.options);
      expect(error.reportIssue, isTrue);
      expect(error.details, isNotEmpty);
    });

    test('an unknown client in the form: unsupported option value', () {
      final result = generate(
        GenerationInput(
          specText: sampleSpecYaml,
          name: sampleSpecName,
          formValues: {...defaultFormValues(), 'http_client': 'retrofit'},
        ),
      );
      _expectFailure(result, 'Unsupported option value');
    });

    test('a spec the generator fails on', () {
      for (final text in [
        'openapi: 3.0.0\npaths: 5\n',
        'openapi: 3.0.0\ncomponents:\n  schemas: 3\n',
        '{"swagger": "2.0", "definitions": []}',
      ]) {
        final result = _generate(text);
        final error = _expectFailure(
          result,
          'The generator failed on this spec',
        );
        expect(error.reportIssue, isTrue, reason: text);
        expect(error.details, isNotEmpty, reason: text);
        expect(error.field, InputField.none);
        expect(result.names, isNotNull);
      }
    });

    test('notices are kept when the generation fails', () {
      final result = _generate(
        'openapi: 3.0.0\npaths: 5\n',
        optionsYaml: 'input_folder: a/\nwith_convertor: false\n',
      );
      expect(result.isSuccess, isFalse);
      expect(result.notices, hasLength(2));
    });
  });

  group('notices', () {
    test('builder-only keys: info', () {
      final result = _generateSample(
        HttpClientType.chopper,
        optionsYaml: 'input_folder: specs/\n',
      );
      _expectSuccess(result);
      final infos = _noticesOf(result, NoticeKind.info).toList();
      expect(infos, hasLength(1));
      expect(infos.single.message, startsWith('input_folder is ignored'));
      expect(_noticesOf(result, NoticeKind.warning), isEmpty);

      final several = _generateSample(
        HttpClientType.chopper,
        optionsYaml: 'input_folder: a/\noutput_folder: b/\ninput_urls: []\n',
      );
      expect(
        _noticesOf(several, NoticeKind.info).single.message,
        startsWith('input_folder, output_folder, input_urls are ignored'),
      );
    });

    test('unknown key: warning', () {
      final result = _generateSample(
        HttpClientType.chopper,
        optionsYaml: 'with_convertor: false\n',
      );
      _expectSuccess(result);
      final warnings = _noticesOf(result, NoticeKind.warning).toList();
      expect(warnings, hasLength(1));
      expect(warnings.single.message, contains('"with_convertor"'));
      expect(warnings.single.message, contains('"with_converter"'));
      // The unknown key is ignored, so with_converter stays true.
      expect(result.options!.withConverter, isTrue);
    });

    test('options from YAML are applied', () {
      final result = _generateSample(
        HttpClientType.chopper,
        optionsYaml: 'model_postfix: Dto\n',
      );
      _expectSuccess(result);
      expect(result.options!.modelPostfix, 'Dto');
      expect(result.files['pet_shop.swagger.dart'], contains('class CatDto'));
    });
  });

  group('byte order mark', () {
    test('a BOM-prefixed JSON spec generates', () {
      const json =
          '{"openapi": "3.0.0", "info": {"title": "x", "version": "1"}, '
          '"paths": {}, "components": {"schemas": {"Pet": {"type": "object", '
          '"properties": {"name": {"type": "string"}}}}}}';
      final result = _generate('﻿$json');
      _expectSuccess(result);
      expect(result.files, _generate(json).files);
      expect(result.names!.inputFileName, 'api.json');
    });

    test('a BOM-prefixed YAML spec generates', () {
      final result = _generate('﻿$sampleSpecYaml', name: sampleSpecName);
      _expectSuccess(result);
      expect(result.files, _generateSample(HttpClientType.chopper).files);
    });

    test('error offsets count the BOM', () {
      const text = '﻿{"openapi": "3.0.0",, "paths": {}}';
      final error = _expectFailure(_generate(text), 'Invalid JSON');
      expect(text[error.offset!], ',');
      expect(error.offset, text.indexOf(',,') + 1);

      const yaml = '﻿openapi: 3.0.0\nopenapi: 3.0.1\n';
      final yamlError = _expectFailure(_generate(yaml), 'Invalid YAML');
      expect(yamlError.offset, yaml.indexOf('openapi: 3.0.1'));
    });
  });

  group('formatting', () {
    // Not a valid import directive: the main file cannot be formatted.
    const brokenImport = 'import_paths:\n  - "broken.dart\'"\n';

    test('a formatter failure is a warning naming the file', () {
      final result = _generateSample(
        HttpClientType.chopper,
        optionsYaml: brokenImport,
      );
      _expectSuccess(result);
      final notice = result.notices.singleWhere(
        (n) => n.title == 'Formatting failed',
      );
      expect(notice.kind, NoticeKind.warning);
      expect(notice.message, startsWith('pet_shop.swagger.dart could not be'));
      expect(notice.message, isNot(contains('enums')));
      expect(notice.details, contains('Code formatting failed'));
      expect(notice.details, contains("broken.dart'"));
      // The file is returned as generated.
      expect(
        result.files['pet_shop.swagger.dart'],
        contains("import 'broken.dart'';"),
      );
      // Same as the generator.
      expect(
        result.files,
        generateSwaggerFiles(
          specContents: sampleSpecYaml,
          fileName: 'pet_shop.yaml',
          options: result.options!,
        ),
      );
    });

    test('several files that cannot be formatted are all named', () {
      final result = _generateSample(
        HttpClientType.dio,
        optionsYaml: 'separate_models: true\n$brokenImport',
      );
      _expectSuccess(result);
      final notice = result.notices.singleWhere(
        (n) => n.title == 'Formatting failed',
      );
      expect(notice.message, contains('pet_shop.swagger.dart'));
      expect(notice.message, contains('pet_shop.models.swagger.dart'));
      expect(notice.message, isNot(contains('enums')));
    });

    test('the notice for several files uses the plural', () {
      final result = _generateSample(
        HttpClientType.dio,
        optionsYaml: 'separate_models: true\n$brokenImport',
      );
      final notice = result.notices.singleWhere(
        (n) => n.title == 'Formatting failed',
      );
      expect(notice.message, contains('could not be formatted and are shown'));
    });
  });

  group('robustness', () {
    test('generate never throws for mutilated specs', () {
      final lines = sampleSpecYaml.split('\n');
      for (var i = 0; i < lines.length; i += 3) {
        final text = [...lines]..removeAt(i);
        final result = _generate(text.join('\n'), name: sampleSpecName);
        if (!result.isSuccess) {
          expect(result.error!.message, isNotEmpty);
        }
      }
      final json = _readExampleSpec('pet_service_json.json');
      for (var cut = 100; cut < json.length; cut += json.length ~/ 15) {
        final result = _generate(json.substring(0, cut));
        expect(result.error?.title, 'Invalid JSON');
        expect(result.error?.offset, inInclusiveRange(0, cut));
      }
    });

    test('a deeply nested JSON spec does not break generate', () {
      final nested = '${'[' * 100000}${']' * 100000}';
      final result = _generate('{"openapi": "3.0.0", "x-deep": $nested}');
      _expectSuccess(result);
      final broken = _generate(
        '{"openapi": "3.0.0", "x-deep": ${'[' * 100000}}',
      );
      expect(broken.error!.title, 'Invalid JSON');
    });

    test('generate never throws for a deeply nested YAML spec', () {
      final nested = '${'[' * 20000}${']' * 20000}';
      late GenerationResult result;
      expect(
        () => result = _generate('openapi: 3.0.0\nx-deep: $nested\n'),
        returnsNormally,
      );
      expect(result.isSuccess, isFalse);
    });

    test('generate never throws for deeply nested options YAML', () {
      final nested = '${'[' * 20000}${']' * 20000}';
      late GenerationResult result;
      expect(
        () => result = _generateSample(
          HttpClientType.chopper,
          optionsYaml: 'import_paths: $nested\n',
        ),
        returnsNormally,
      );
      expect(result.error?.field, InputField.options);
    });
  });
}

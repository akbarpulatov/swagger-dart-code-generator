import 'dart:io';

import 'package:swagger_dart_code_generator_web_ui/src/generator_api.dart';
import 'package:swagger_dart_code_generator_web_ui/src/options.dart';
import 'package:test/test.dart';

/// The generator's example build.yaml; tests run in the package root.
String _exampleBuildYaml() => File('../example/build.yaml').readAsStringSync();

/// Builds the options the way generation does: never throws for valid maps.
GeneratorOptions _fromJson(EffectiveOptions effective) =>
    GeneratorOptions.fromJson(effective.optionMap);

/// Expects exactly one error in [yaml] about [key] on [line].
OptionProblem _expectSingleError(
  String yaml,
  String key, {
  required int line,
  Object? message,
}) {
  final result = parseOptionsYaml(yaml);
  expect(result.errors, hasLength(1), reason: '$yaml\n${result.errors}');
  final error = result.errors.single;
  expect(error.key, key);
  expect(error.line, line);
  expect(error.offset, isNotNull);
  expect(error.message, contains('"$key"'));
  expect(error.message, contains('line $line'));
  if (message != null) {
    expect(error.message, message);
  }
  // The offset is on the reported line.
  final lineOfOffset = '\n'.allMatches(yaml.substring(0, error.offset)).length;
  expect(lineOfOffset + 1, line);
  expect(result.values.containsKey(key), isFalse);
  expect(result.keys, contains(key));
  return error;
}

void main() {
  group('option keys', () {
    test('knownOptionKeys are the keys of GeneratorOptions.toJson', () {
      expect(
        knownOptionKeys,
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
        ).toJson().keys.toSet(),
      );
    });

    test('knownOptionKeys are the keys GeneratorOptions.fromJson reads', () {
      final source = File(
        '../lib/src/models/generator_options.g.dart',
      ).readAsStringSync();
      final start = source.indexOf(
        r'GeneratorOptions _$GeneratorOptionsFromJson',
      );
      final end = source.indexOf(r'_$GeneratorOptionsToJson', start);
      expect(start, isNonNegative);
      expect(end, greaterThan(start));
      final read = RegExp(r"json\['([a-z_]+)'\]")
          .allMatches(source.substring(start, end))
          .map((m) => m.group(1)!)
          .toSet();
      expect(knownOptionKeys, read);
    });

    test('typedOptionKeys are known keys', () {
      // The tables may lag behind the generator (new options get their type
      // from the generator default), but must not name options that are gone.
      expect(knownOptionKeys, containsAll(typedOptionKeys));
    });

    test('an option missing from the tables is typed by its default', () {
      const defaults = <String, Object?>{
        'new_flag': false,
        'new_name': '',
        'new_list': <String>[],
        'new_map': <String, Object?>{},
        'new_nullable': null,
      };
      String? check(String key, Object? value) =>
          validateOptionValue(key, value, defaults: defaults);

      expect(check('new_flag', true), isNull);
      expect(check('new_flag', 'yes'), contains('must be true or false'));
      expect(check('new_name', 'x'), isNull);
      expect(check('new_name', 1), contains('must be a string'));
      expect(check('new_list', ['a']), isNull);
      expect(check('new_list', 'a'), contains('must be a list'));
      expect(check('new_map', {'a': 1}), isNull);
      expect(check('new_map', ['a']), contains('must be a map'));
      // No default to learn the type from: not checked.
      expect(check('new_nullable', 'anything'), isNull);
      // Table entries win over the default.
      expect(
        validateOptionValue('page_width', 'wide', defaults: defaults),
        contains('positive whole number'),
      );
    });

    test('builder-only keys are known keys', () {
      expect(knownOptionKeys, containsAll(builderOnlyOptionKeys));
    });

    test('form options are known keys', () {
      expect(knownOptionKeys, containsAll(formOptions.keys));
    });

    test('the default option map is the generator default', () {
      expect(
        defaultOptionMap,
        GeneratorOptions(inputFolder: '', outputFolder: '').toJson(),
      );
      expect(defaultGeneratorOptions.httpClient, HttpClientType.chopper);
    });
  });

  group('defaultFormValues', () {
    test('are the generator defaults', () {
      expect(defaultFormValues(), {
        'http_client': 'chopper',
        'with_base_url': true,
        'with_converter': true,
        'separate_models': false,
        'enums_case_sensitive': true,
        'use_path_for_request_names': true,
        'build_only_models': false,
        'include_if_null': null,
        'multipart_file_type': 'List<int>',
      });
    });

    test('match GeneratorOptions with an empty option map', () {
      final defaults = GeneratorOptions.fromJson({
        'input_folder': '',
        'output_folder': '',
      }).toJson();
      for (final entry in defaultFormValues().entries) {
        expect(defaults[entry.key], entry.value, reason: entry.key);
      }
    });

    test('are a fresh copy each time', () {
      final values = defaultFormValues()..['with_converter'] = false;
      expect(values['with_converter'], isFalse);
      expect(defaultFormValues()['with_converter'], isTrue);
    });
  });

  group('multipartFileTypeSuggestions', () {
    test('Chopper suggests MultipartFile of package:http', () {
      final suggestions = multipartFileTypeSuggestions(HttpClientType.chopper);
      expect(suggestions.map((s) => s.type), contains('List<int>'));
      final multipart = suggestions.singleWhere(
        (s) => s.type == 'MultipartFile',
      );
      expect(multipart.description, contains('package:http'));
      expect(
        suggestions.map((s) => s.description).join(' '),
        isNot(contains('package:dio')),
      );
    });

    test('Dio suggests MultipartFile of package:dio', () {
      final suggestions = multipartFileTypeSuggestions(HttpClientType.dio);
      expect(suggestions.map((s) => s.type), contains('List<int>'));
      final multipart = suggestions.singleWhere(
        (s) => s.type == 'MultipartFile',
      );
      expect(multipart.description, contains('package:dio'));
      expect(
        suggestions.map((s) => s.description).join(' '),
        isNot(contains('package:http')),
      );
    });

    test('the first suggestion is the default', () {
      for (final client in HttpClientType.values) {
        expect(
          multipartFileTypeSuggestions(client).first.type,
          defaultOptionMap['multipart_file_type'],
        );
      }
    });
  });

  group('parseOptionsYaml: empty input', () {
    for (final text in ['', '   ', '\n\n', '# only a comment\n', '# a\n# b']) {
      test('${text.trim().isEmpty ? 'blank' : 'comments'}: "$text"', () {
        final result = parseOptionsYaml(text);
        expect(result.values, isEmpty);
        expect(result.errors, isEmpty);
        expect(result.warnings, isEmpty);
        expect(result.ignoredBuilderKeys, isEmpty);
        expect(result.source, isNull);
        expect(result.keys, isEmpty);
      });
    }
  });

  group('parseOptionsYaml: where the options are', () {
    test('a bare option map', () {
      final result = parseOptionsYaml(
        'with_converter: false\nseparate_models: true\npage_width: 100\n',
      );
      expect(result.values, {
        'with_converter': false,
        'separate_models': true,
        'page_width': 100,
      });
      expect(result.errors, isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.source, isNull);
    });

    test('the example build.yaml', () {
      final result = parseOptionsYaml(_exampleBuildYaml());

      expect(result.errors, isEmpty);
      expect(
        result.source,
        r'targets.$default.builders.swagger_dart_code_generator.options',
      );
      expect(result.ignoredBuilderKeys, ['input_folder', 'output_folder']);

      // Only the unknown key is reported; chopper_generator's "header" is
      // not looked at.
      expect(result.warnings, hasLength(1));
      expect(
        result.warnings.single.message,
        contains('"use_default_null_for_lists"'),
      );
      expect(result.warnings.single.key, 'use_default_null_for_lists');
      expect(result.warnings.single.line, 23);
      expect(result.values.containsKey('header'), isFalse);
      expect(result.values.containsKey('use_default_null_for_lists'), isFalse);
      expect(result.values.containsKey('input_folder'), isFalse);
      expect(result.values.containsKey('output_folder'), isFalse);

      expect(result.values, {
        'with_base_url': true,
        'with_converter': true,
        'use_path_for_request_names': true,
        'include_null_query_vars': true,
        'override_equals_and_hashcode': true,
        'build_only_models': false,
        'additional_headers': ['Cache-Control'],
        'overriden_models': [
          {
            'file_name': 'pet_service_json',
            'import_url': '../overriden_models.dart',
            'overriden_models': ['Pet', 'Order'],
          },
        ],
        'separate_models': false,
        'enums_case_sensitive': false,
        'cut_from_model_names': 'ModelRenameV3',
        'nullable_models': ['Pet', 'Dog'],
        'ignore_headers': false,
        'use_required_attribute_for_headers': false,
        'include_if_null': false,
        'classes_with_nullabe_lists': ['Pet', 'Dog', 'Cat'],
        'exclude_paths': ['/items/{id}'],
        'response_override_value_map': [
          {
            'url': '/v2/commons/availableColours',
            'method': 'get',
            'overridden_value': 'List<Map>',
          },
          {
            'url': '/v2/commons/availableGenres',
            'method': 'get',
            'overridden_value': 'List<GenreV2Result>',
          },
          {
            'url': '/v2/channels',
            'method': 'get',
            'overridden_value': 'List<Channel>',
          },
          {
            'url': '/{country}/{lang}/events/segments/{segmentName}',
            'method': 'get',
            'overridden_value': 'Map',
          },
          {
            'url': '/v1/titlePreferredInstance/{titleCrid}',
            'method': 'get',
            'overridden_value': 'TitlePreferredInstance',
          },
          {
            'url': '/v2/detailscreen/{crid}',
            'method': 'get',
            'overridden_value': 'Map<String, dynamic>',
          },
        ],
        'default_header_values_map': [
          {
            'header_name': 'X-Entitlements-Token',
            'default_value': 'X-Entitlements-Token',
          },
          {'header_name': 'X-Cus', 'default_value': 'X-Cus'},
        ],
        'default_values_map': [
          {'type_name': 'String', 'default_value': ''},
        ],
      });
    });

    test('the example build.yaml is accepted by GeneratorOptions.fromJson', () {
      final effective = mergeOptions(defaultFormValues(), _exampleBuildYaml());
      final options = _fromJson(effective);
      expect(options.enumsCaseSensitive, isFalse);
      expect(options.includeIfNull, isFalse);
      expect(options.includeNullQueryVars, isTrue);
      expect(options.cutFromModelNames, 'ModelRenameV3');
      expect(options.responseOverrideValueMap, hasLength(6));
      expect(options.overridenModels.single.overridenModels, ['Pet', 'Order']);
      expect(options.defaultValuesMap.single.typeName, 'String');
      expect(options.defaultHeaderValuesMap, hasLength(2));
      expect(options.classesWithNullabeLists, ['Pet', 'Dog', 'Cat']);
      expect(options.inputFolder, '');
      expect(options.outputFolder, '');
    });

    test('the swagger_dart_code_generator: level with options:', () {
      final result = parseOptionsYaml('''
swagger_dart_code_generator:
  options:
    with_converter: false
    model_postfix: Dto
''');
      expect(result.values, {'with_converter': false, 'model_postfix': 'Dto'});
      expect(result.errors, isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.source, 'swagger_dart_code_generator.options');
    });

    test('the swagger_dart_code_generator: level with options directly', () {
      final result = parseOptionsYaml('''
swagger_dart_code_generator:
  with_converter: false
  separate_models: true
''');
      expect(result.values, {'with_converter': false, 'separate_models': true});
      expect(result.errors, isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.source, 'swagger_dart_code_generator');
    });

    test('the options: level alone', () {
      final result = parseOptionsYaml('''
options:
  with_converter: false
  http_client: dio
''');
      expect(result.values, {'with_converter': false, 'http_client': 'dio'});
      expect(result.errors, isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.source, 'options');
    });

    test('the options: level with the other keys of a builder', () {
      final result = parseOptionsYaml('''
enabled: true
generate_for:
  - swaggers/**
options:
  with_base_url: false
''');
      expect(result.values, {'with_base_url': false});
      expect(result.errors, isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.source, 'options');
    });

    test('the builders: level', () {
      final result = parseOptionsYaml('''
builders:
  chopper_generator:
    options:
      header: "//Generated code"
  swagger_dart_code_generator:
    options:
      with_converter: false
''');
      expect(result.values, {'with_converter': false});
      expect(result.errors, isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.source, 'builders.swagger_dart_code_generator.options');
    });

    test('a qualified builder key', () {
      final result = parseOptionsYaml('''
targets:
  \$default:
    builders:
      swagger_dart_code_generator:swagger_dart_code_generator:
        options:
          separate_models: true
''');
      expect(result.values, {'separate_models': true});
      expect(
        result.source,
        r'targets.$default.builders.'
        'swagger_dart_code_generator:swagger_dart_code_generator.options',
      );
    });

    test('global_options', () {
      final result = parseOptionsYaml('''
global_options:
  swagger_dart_code_generator:
    options:
      with_base_url: false
''');
      expect(result.values, {'with_base_url': false});
      expect(
        result.source,
        'global_options.swagger_dart_code_generator.options',
      );
    });

    test('a build.yaml without swagger options: warning, no values', () {
      final result = parseOptionsYaml('''
targets:
  \$default:
    builders:
      chopper_generator:
        options:
          header: "//Generated code"
''');
      expect(result.values, isEmpty);
      expect(result.errors, isEmpty);
      expect(result.warnings, hasLength(1));
      expect(result.warnings.single.message, contains('no options'));
      expect(
        result.warnings.single.message,
        contains('swagger_dart_code_generator'),
      );
    });

    test('two targets: warning, the first is used', () {
      final result = parseOptionsYaml('''
targets:
  first:
    builders:
      swagger_dart_code_generator:
        options:
          with_converter: false
  second:
    builders:
      swagger_dart_code_generator:
        options:
          with_converter: true
          separate_models: true
''');
      expect(result.values, {'with_converter': false});
      expect(result.errors, isEmpty);
      expect(result.warnings, hasLength(1));
      expect(result.warnings.single.message, contains('more than once'));
      expect(
        result.warnings.single.message,
        contains('targets.first.builders.swagger_dart_code_generator.options'),
      );
      expect(
        result.source,
        'targets.first.builders.swagger_dart_code_generator.options',
      );
    });

    test('dev_options and release_options: warning, options used', () {
      const yaml = '''
targets:
  \$default:
    builders:
      swagger_dart_code_generator:
        options:
          with_converter: false
        dev_options:
          separate_models: true
        release_options:
          build_only_models: true
''';
      final result = parseOptionsYaml(yaml);
      expect(result.values, {'with_converter': false});
      expect(result.errors, isEmpty);
      expect(result.warnings, hasLength(2));
      expect(result.warnings[0].message, contains('"dev_options"'));
      expect(result.warnings[0].line, inInclusiveRange(7, 8));
      expect(result.warnings[1].message, contains('"release_options"'));
      expect(result.warnings[1].line, inInclusiveRange(9, 10));
    });

    test('the dev_options warning names the line of the key', () {
      const yaml = '''
swagger_dart_code_generator:
  options:
    with_converter: false
  dev_options:
    separate_models: true
''';
      final warning = parseOptionsYaml(yaml).warnings.single;
      expect(warning.message, contains('"dev_options" (line 4)'));
      expect(warning.line, 4);
      expect(warning.offset, yaml.indexOf('dev_options'));
    });

    test('an empty options: section gives no values', () {
      final result = parseOptionsYaml('''
swagger_dart_code_generator:
  options:
''');
      expect(result.values, isEmpty);
      expect(result.errors, isEmpty);
      expect(result.source, 'swagger_dart_code_generator.options');
    });

    test('options: that is not a map is an error', () {
      final result = parseOptionsYaml('options: 5\n');
      expect(result.values, isEmpty);
      expect(result.errors, hasLength(1));
      expect(result.errors.single.line, 1);
      expect(result.errors.single.offset, 'options: '.length);
    });

    test('other keys next to swagger_dart_code_generator: are reported', () {
      final result = parseOptionsYaml('''
chopper_generator:
  options:
    header: x
swagger_dart_code_generator:
  options:
    with_converter: false
''');
      expect(result.values, {'with_converter': false});
      expect(result.warnings, hasLength(1));
      expect(result.warnings.single.message, contains('chopper_generator'));
    });
  });

  group('parseOptionsYaml: errors', () {
    test('YAML syntax error with offset and line', () {
      const yaml =
          'with_converter: false\nimport_paths: [a, b\nseparate_models: true\n';
      final result = parseOptionsYaml(yaml);
      expect(result.values, isEmpty);
      expect(result.errors, hasLength(1));
      final error = result.errors.single;
      expect(error.message, startsWith('The options are not valid YAML'));
      expect(error.line, isNotNull);
      expect(error.offset, isNotNull);
      expect(error.message, contains('line ${error.line}'));
      expect(error.offset, inInclusiveRange(0, yaml.length));
      final lineOfOffset = '\n'
          .allMatches(yaml.substring(0, error.offset))
          .length;
      expect(lineOfOffset + 1, error.line);
    });

    test('YAML syntax error on a given line', () {
      const yaml = 'with_converter: false\nmodel_postfix: "Dto\n';
      final result = parseOptionsYaml(yaml);
      expect(result.errors, hasLength(1));
      final error = result.errors.single;
      expect(error.line, inInclusiveRange(2, 3));
      expect(error.message, contains('line ${error.line}, column'));
    });

    test('YAML syntax error: bad indentation', () {
      const yaml = 'with_converter: false\n  separate_models: true\n';
      final result = parseOptionsYaml(yaml);
      expect(result.errors, hasLength(1));
      expect(result.errors.single.line, 2);
      expect(result.errors.single.offset, greaterThanOrEqualTo(22));
    });

    test('a top-level list is an error', () {
      final result = parseOptionsYaml('- with_converter: false\n');
      expect(result.values, isEmpty);
      expect(result.errors, hasLength(1));
      expect(result.errors.single.message, contains('must be a YAML map'));
      expect(result.errors.single.offset, 0);
      expect(result.errors.single.line, 1);
    });

    test('a top-level scalar is an error', () {
      final result = parseOptionsYaml('with_converter\n');
      expect(result.errors, hasLength(1));
      expect(result.errors.single.message, contains('must be a YAML map'));
    });

    test('deeply nested YAML is an error, not an exception', () {
      final nested = '${'[' * 20000}${']' * 20000}';
      late OptionsYaml result;
      expect(
        () => result = parseOptionsYaml('import_paths: $nested\n'),
        returnsNormally,
      );
      expect(result.errors, hasLength(1));
    });

    test('swagger_dart_code_generator: with a scalar is an error', () {
      final result = parseOptionsYaml('swagger_dart_code_generator: 5\n');
      expect(result.errors, hasLength(1));
      expect(result.errors.single.line, 1);
    });
  });

  group('parseOptionsYaml: unknown and ignored keys', () {
    test('an unknown key is a warning with a suggestion', () {
      final result = parseOptionsYaml(
        'separate_models: true\nwith_convertor: false\n',
      );
      expect(result.values, {'separate_models': true});
      expect(result.errors, isEmpty);
      expect(result.warnings, hasLength(1));
      final warning = result.warnings.single;
      expect(warning.key, 'with_convertor');
      expect(warning.line, 2);
      expect(warning.offset, 'separate_models: true\n'.length);
      expect(warning.message, contains('"with_convertor"'));
      expect(warning.message, contains('line 2'));
      expect(warning.message, contains('Did you mean "with_converter"?'));
    });

    test('dashes and case are suggested as underscores', () {
      for (final key in [
        'with-converter',
        'With_Converter',
        'WITH-CONVERTER',
      ]) {
        final result = parseOptionsYaml('$key: false\n');
        expect(result.values, isEmpty, reason: key);
        expect(
          result.warnings.single.message,
          contains('Did you mean "with_converter"?'),
          reason: key,
        );
      }
    });

    test('other typos', () {
      expect(
        parseOptionsYaml('separate_model: true').warnings.single.message,
        contains('"separate_models"'),
      );
      expect(
        parseOptionsYaml('http_clent: dio').warnings.single.message,
        contains('"http_client"'),
      );
    });

    test('no suggestion for something completely different', () {
      final result = parseOptionsYaml('header: x\n');
      expect(result.warnings.single.message, isNot(contains('Did you mean')));
    });

    test('builder-only keys are ignored', () {
      final result = parseOptionsYaml('''
input_folder: input_folder/
output_folder: lib/
input_urls:
  - url: https://example.com/api.json
with_converter: false
''');
      expect(result.values, {'with_converter': false});
      expect(result.ignoredBuilderKeys, [
        'input_folder',
        'output_folder',
        'input_urls',
      ]);
      expect(result.warnings, isEmpty);
      expect(result.errors, isEmpty);
    });

    test('input_urls alone', () {
      final result = parseOptionsYaml('input_urls: []\n');
      expect(result.ignoredBuilderKeys, ['input_urls']);
      expect(result.values, isEmpty);
    });
  });

  group('parseOptionsYaml: value types', () {
    test('bool option given a string', () {
      _expectSingleError(
        'separate_models: true\nwith_converter: "yes"\n',
        'with_converter',
        line: 2,
        message: contains('true or false'),
      );
    });

    test('YAML 1.2: yes is a string, not a bool', () {
      _expectSingleError('with_base_url: yes\n', 'with_base_url', line: 1);
    });

    test('page_width must be a positive whole number', () {
      _expectSingleError(
        'page_width: abc\n',
        'page_width',
        line: 1,
        message: contains('positive whole number'),
      );
      _expectSingleError('page_width: 0\n', 'page_width', line: 1);
      _expectSingleError('\n\npage_width: -5\n', 'page_width', line: 3);
      expect(parseOptionsYaml('page_width: 120').values, {'page_width': 120});
    });

    test('string option given a number', () {
      _expectSingleError(
        'model_postfix: 5\n',
        'model_postfix',
        line: 1,
        message: contains('must be a string'),
      );
      _expectSingleError('http_client: true\n', 'http_client', line: 1);
      _expectSingleError(
        'multipart_file_type: [a]\n',
        'multipart_file_type',
        line: 1,
      );
    });

    test('string list given a string', () {
      _expectSingleError(
        'import_paths: package:a/a.dart\n',
        'import_paths',
        line: 1,
        message: contains('list of strings'),
      );
    });

    test('string list with an item that is not a string', () {
      _expectSingleError(
        'nullable_models:\n  - Pet\n  - 5\n',
        'nullable_models',
        line: 2,
        message: contains('item 2'),
      );
      _expectSingleError(
        'additional_headers:\n  - {a: b}\n',
        'additional_headers',
        line: 2,
      );
    });

    test('default_values_map item not a map', () {
      _expectSingleError(
        'default_values_map:\n  - String\n',
        'default_values_map',
        line: 2,
        message: contains('item 1'),
      );
      _expectSingleError(
        'default_values_map: {type_name: String}\n',
        'default_values_map',
        line: 1,
        message: contains('list of maps'),
      );
    });

    test('default_values_map field of the wrong type', () {
      _expectSingleError(
        'default_values_map:\n'
            '  - type_name: String\n'
            '    default_value: ""\n'
            '  - type_name: int\n'
            '    default_value: 0\n',
        'default_values_map',
        line: 2,
        message: allOf(contains('item 2'), contains('"default_value"')),
      );
    });

    test('overriden_models item missing a required field', () {
      _expectSingleError(
        'overriden_models:\n'
            '  - file_name: pet_service\n'
            '    import_url: ../models.dart\n',
        'overriden_models',
        line: 2,
        message: contains('needs "overriden_models"'),
      );
      _expectSingleError(
        'overriden_models:\n'
            '  - file_name: pet_service\n'
            '    import_url: ../models.dart\n'
            '    overriden_models: Pet\n',
        'overriden_models',
        line: 2,
        message: contains('list of strings'),
      );
    });

    test('scalars entry missing deserialize', () {
      _expectSingleError(
        'scalars:\n  date:\n    type: DateTime\n',
        'scalars',
        line: 2,
        message: allOf(contains('"date"'), contains('needs "deserialize"')),
      );
      _expectSingleError(
        'scalars: [a]\n',
        'scalars',
        line: 1,
        message: contains('must be a map'),
      );
    });

    test('several errors are all reported, valid values are kept', () {
      final result = parseOptionsYaml('''
with_converter: "no"
separate_models: true
page_width: wide
''');
      expect(result.errors.map((e) => e.key), ['with_converter', 'page_width']);
      expect(result.errors.map((e) => e.line), [1, 3]);
      expect(result.values, {'separate_models': true});
    });

    test('null values are accepted and mean the default', () {
      final result = parseOptionsYaml('''
with_converter:
page_width: ~
import_paths: null
scalars:
http_client:
''');
      expect(result.errors, isEmpty);
      expect(result.values, {
        'with_converter': null,
        'page_width': null,
        'import_paths': null,
        'scalars': null,
        'http_client': null,
      });
      final options = GeneratorOptions.fromJson(
        mergeOptions(defaultFormValues(), '''
with_converter:
page_width: ~
import_paths: null
scalars:
http_client:
''').optionMap,
      );
      expect(options.withConverter, isTrue);
      expect(options.pageWidth, isNull);
      expect(options.importPaths, isEmpty);
      expect(options.httpClient, HttpClientType.chopper);
    });

    test('valid values of every type are accepted by fromJson', () {
      const yaml = '''
use_path_for_request_names: false
generate_first_succeed_response: false
with_base_url: false
add_base_path_to_requests: true
include_null_query_vars: true
page_width: 100
override_to_string: false
override_equals_and_hashcode: false
multipart_file_type: MultipartFile
urlencoded_file_type: Map<String, dynamic>
with_converter: true
scalars:
  date:
    type: DateTime
    deserialize: DateTime.parse
    serialize: _dateToJson
overriden_models:
  - file_name: api
    import_url: ../models.dart
    overriden_models: [Pet]
generate_to_json_for: [Pet]
additional_headers: [X-Header]
nullable_models: [Pet]
separate_models: true
use_required_attribute_for_headers: false
ignore_headers: true
enums_case_sensitive: false
include_if_null: true
classes_with_nullabe_lists: [Pet]
cut_from_model_names: Dto
build_only_models: false
generate_doc_comments: true
use_schema_default_values: true
model_postfix: Model
default_values_map:
  - type_name: int
    default_value: "0"
default_header_values_map:
  - header_name: X-Header
    default_value: x
response_override_value_map:
  - url: /pets
    method: get
    overridden_value: List<Pet>
include_paths: [/pets]
import_paths: [package:a/a.dart]
custom_return_type: Response
exclude_paths: [/admin]
include_tags: [pets]
exclude_tags: [internal]
custom_annotations:
  - type_name: "@JsonKey(includeIfNull: false)"
    swagger_key: x-annotation
http_client: chopper
''';
      final result = parseOptionsYaml(yaml);
      expect(result.errors, isEmpty);
      expect(result.warnings, isEmpty);
      // Every option of the tables except the builder-only ones is set.
      expect(
        result.values.keys.toSet(),
        containsAll(typedOptionKeys.difference(builderOnlyOptionKeys)),
      );
      expect(knownOptionKeys, containsAll(result.values.keys));

      final options = GeneratorOptions.fromJson(
        mergeOptions(defaultFormValues(), yaml).optionMap,
      );
      expect(options.usePathForRequestNames, isFalse);
      expect(options.pageWidth, 100);
      expect(options.scalars['date']!.deserialize, 'DateTime.parse');
      expect(options.overridenModels.single.importUrl, '../models.dart');
      expect(options.separateModels, isTrue);
      expect(options.includeIfNull, isTrue);
      expect(options.defaultValuesMap.single.defaultValue, '0');
      expect(
        options.responseOverrideValueMap.single.overriddenValue,
        'List<Pet>',
      );
      expect(options.customAnnotations.single.swaggerKey, 'x-annotation');
      expect(options.multipartFileType, 'MultipartFile');
      expect(options.urlencodedFileType, 'Map<String, dynamic>');
      expect(options.httpClient, HttpClientType.chopper);
    });
  });

  group('validateOptionValue', () {
    test('null is fine for every option', () {
      for (final key in knownOptionKeys) {
        expect(validateOptionValue(key, null), isNull, reason: key);
      }
    });

    test('default values are valid', () {
      for (final entry in defaultOptionMap.entries) {
        // toJson keeps typed objects for lists of maps; only check the
        // plain values.
        final value = entry.value;
        if (value is List && value.isNotEmpty || value is Map) {
          continue;
        }
        expect(
          validateOptionValue(entry.key, value),
          isNull,
          reason: '${entry.key}: $value',
        );
      }
    });

    test('unknown keys are not checked', () {
      expect(validateOptionValue('not_an_option', 5), isNull);
    });
  });

  group('mergeOptions', () {
    test('form values are used without YAML', () {
      final effective = mergeOptions({
        ...defaultFormValues(),
        'http_client': 'dio',
        'separate_models': true,
        'multipart_file_type': 'MultipartFile',
      }, '');
      expect(effective.optionMap['http_client'], 'dio');
      expect(effective.optionMap['separate_models'], true);
      expect(effective.optionMap['multipart_file_type'], 'MultipartFile');
      expect(effective.errors, isEmpty);
      expect(effective.overriddenFormKeys, isEmpty);
      expect(effective.httpClient, HttpClientType.dio);
      expect(effective.flag('separate_models'), isTrue);

      final options = _fromJson(effective);
      expect(options.httpClient, HttpClientType.dio);
      expect(options.separateModels, isTrue);
      expect(options.multipartFileType, 'MultipartFile');
    });

    test('keys that are not form options are not taken from the form', () {
      final effective = mergeOptions({
        ...defaultFormValues(),
        'page_width': 40,
      }, '');
      expect(effective.optionMap.containsKey('page_width'), isFalse);
    });

    test('YAML wins over the form', () {
      final effective = mergeOptions({
        ...defaultFormValues(),
        'with_converter': true,
        'separate_models': true,
      }, 'with_converter: false\npage_width: 100\n');
      expect(effective.optionMap['with_converter'], false);
      expect(effective.optionMap['separate_models'], true);
      expect(effective.optionMap['page_width'], 100);
      expect(effective.overriddenFormKeys, {'with_converter'});

      final options = _fromJson(effective);
      expect(options.withConverter, isFalse);
      expect(options.separateModels, isTrue);
      expect(options.pageWidth, 100);
    });

    test('an unset include_if_null is not passed', () {
      final effective = mergeOptions(defaultFormValues(), '');
      expect(effective.optionMap.containsKey('include_if_null'), isFalse);
      expect(_fromJson(effective).includeIfNull, isNull);

      final set = mergeOptions({
        ...defaultFormValues(),
        'include_if_null': false,
      }, '');
      expect(set.optionMap['include_if_null'], false);
      expect(_fromJson(set).includeIfNull, isFalse);
    });

    test('input_folder and output_folder are empty', () {
      for (final yaml in ['', 'input_folder: a/\noutput_folder: b/\n']) {
        final effective = mergeOptions(defaultFormValues(), yaml);
        expect(effective.optionMap['input_folder'], '');
        expect(effective.optionMap['output_folder'], '');
      }
      final options = _fromJson(
        mergeOptions(defaultFormValues(), _exampleBuildYaml()),
      );
      expect(options.inputFolder, '');
      expect(options.outputFolder, '');
    });

    test('form defaults give the generator defaults', () {
      final options = _fromJson(mergeOptions(defaultFormValues(), ''));
      expect(options.toJson(), defaultOptionMap);
    });

    test('an empty form gives the generator defaults too', () {
      final options = _fromJson(mergeOptions(const {}, ''));
      expect(options.toJson(), defaultOptionMap);
    });

    test('overriddenFormKeys include invalid YAML values', () {
      final effective = mergeOptions(
        defaultFormValues(),
        'separate_models: maybe\nmodel_postfix: Dto\nwith_base_url: false\n',
      );
      expect(effective.overriddenFormKeys, {
        'separate_models',
        'with_base_url',
      });
      expect(effective.errors, hasLength(1));
      expect(effective.isInvalidInYaml('separate_models'), isTrue);
      expect(effective.isInvalidInYaml('with_base_url'), isFalse);
      expect(effective.isInvalidInYaml('with_converter'), isFalse);
    });

    test('displayValue', () {
      final effective = mergeOptions(
        {
          ...defaultFormValues(),
          'http_client': 'dio',
          'separate_models': true,
          'multipart_file_type': 'MultipartFile',
        },
        'with_converter: false\n'
        'http_client:\n'
        'separate_models: maybe\n'
        'multipart_file_type: String\n',
      );
      // The YAML value.
      expect(effective.displayValue('with_converter'), false);
      expect(effective.displayValue('multipart_file_type'), 'String');
      // The default for a YAML null.
      expect(effective.displayValue('http_client'), 'chopper');
      // Nothing for an invalid YAML value.
      expect(effective.displayValue('separate_models'), isNull);
      expect(effective.isInvalidInYaml('separate_models'), isTrue);
      // The form value otherwise.
      expect(effective.displayValue('with_base_url'), true);
      expect(effective.displayValue('build_only_models'), false);
      expect(effective.overriddenFormKeys, {
        'with_converter',
        'http_client',
        'separate_models',
        'multipart_file_type',
      });
    });

    test('a YAML null overrides the form with the default', () {
      final effective = mergeOptions({
        ...defaultFormValues(),
        'http_client': 'dio',
        'with_converter': false,
      }, 'http_client: ~\nwith_converter:\n');
      expect(effective.httpClient, HttpClientType.chopper);
      expect(effective.flag('with_converter'), isTrue);
      final options = _fromJson(effective);
      expect(options.httpClient, HttpClientType.chopper);
      expect(options.withConverter, isTrue);
    });

    test('httpClient', () {
      expect(
        mergeOptions(defaultFormValues(), '').httpClient,
        HttpClientType.chopper,
      );
      expect(mergeOptions(const {}, '').httpClient, HttpClientType.chopper);
      expect(
        mergeOptions({'http_client': 'dio'}, '').httpClient,
        HttpClientType.dio,
      );
      expect(
        mergeOptions({'http_client': 'chopper'}, 'http_client: dio').httpClient,
        HttpClientType.dio,
      );
      expect(
        mergeOptions(defaultFormValues(), 'http_client: retrofit').httpClient,
        isNull,
      );
      expect(
        mergeOptions(defaultFormValues(), 'http_client: Dio').httpClient,
        isNull,
      );
    });

    test('flag', () {
      final effective = mergeOptions({
        ...defaultFormValues(),
        'build_only_models': true,
      }, 'separate_models: true\n');
      expect(effective.flag('build_only_models'), isTrue);
      expect(effective.flag('separate_models'), isTrue);
      expect(effective.flag('with_converter'), isTrue);
      expect(effective.flag('ignore_headers'), isFalse);
      expect(effective.flag('include_if_null'), isFalse);
    });

    test('errors are the YAML errors', () {
      final effective = mergeOptions(defaultFormValues(), 'page_width: x\n');
      expect(effective.errors, hasLength(1));
      expect(effective.errors.single.key, 'page_width');
      expect(effective.optionMap.containsKey('page_width'), isFalse);
    });

    test('the form values are kept and not changed', () {
      final form = {...defaultFormValues(), 'separate_models': true};
      final effective = mergeOptions(form, 'separate_models: false\n');
      expect(effective.formValues, form);
      expect(form['separate_models'], isTrue);
      expect(() => effective.formValues['x'] = 1, throwsUnsupportedError);
    });

    test('valid merged maps are accepted by GeneratorOptions.fromJson', () {
      final cases = <String, (Map<String, Object?>, String)>{
        'defaults': (defaultFormValues(), ''),
        'dio form': ({...defaultFormValues(), 'http_client': 'dio'}, ''),
        'dio yaml': (defaultFormValues(), 'http_client: dio'),
        'include_if_null true': (
          {...defaultFormValues(), 'include_if_null': true},
          '',
        ),
        'build.yaml': (defaultFormValues(), _exampleBuildYaml()),
        'nested': (
          defaultFormValues(),
          'swagger_dart_code_generator:\n  options:\n'
              '    with_converter: false\n',
        ),
        'unknown keys': (defaultFormValues(), 'foo: bar\nwith_convertor: 1\n'),
        'nulls': (defaultFormValues(), 'with_converter:\nscalars:\n'),
      };
      for (final entry in cases.entries) {
        final (form, yaml) = entry.value;
        final effective = mergeOptions(form, yaml);
        expect(effective.errors, isEmpty, reason: entry.key);
        expect(() => _fromJson(effective), returnsNormally, reason: entry.key);
      }
      expect(
        _fromJson(
          mergeOptions(defaultFormValues(), 'with_converter: false'),
        ).withConverter,
        isFalse,
      );
      expect(
        _fromJson(
          mergeOptions(
            defaultFormValues(),
            'swagger_dart_code_generator:\n  options:\n'
            '    with_converter: false\n',
          ),
        ).withConverter,
        isFalse,
      );
    });
  });
}

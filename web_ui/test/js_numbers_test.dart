import 'package:swagger_dart_code_generator_web_ui/src/generation.dart';
import 'package:swagger_dart_code_generator_web_ui/src/js_numbers.dart';
import 'package:swagger_dart_code_generator_web_ui/src/options.dart';
import 'package:swagger_dart_code_generator_web_ui/src/sample_spec.dart';
import 'package:swagger_dart_code_generator_web_ui/src/spec_input.dart';
import 'package:test/test.dart';

const _jsonSpec = '''
{
  "openapi": "3.0.0",
  "info": {"title": "t", "version": "1.0"},
  "paths": {},
  "components": {
    "schemas": {
      "Rate": {"type": "number", "enum": [0.5, 1.0, 2e3]},
      "Big": {"type": "integer", "enum": [1, 9007199254740993]},
      "Text": {"type": "string", "enum": ["1.0", "x"]}
    }
  }
}
''';

const _yamlSpec = '''
openapi: 3.0.0
info:
  title: t
  version: '1.0'
paths: {}
components:
  schemas:
    Rate:
      type: number
      enum: [0.5, 1.0, 2e3]
    Hex:
      type: integer
      enum: [0x1E, 7]
    Text:
      type: string
      enum: ['1.0', x]
''';

GenerationResult _generate(String spec, {required bool js}) => generate(
  GenerationInput(specText: spec, name: 'api', formValues: defaultFormValues()),
  javaScriptNumbers: js,
);

void main() {
  test('the VM does not run as JavaScript', () {
    expect(runsAsJavaScript, isFalse);
  });

  group('findDriftingNumbers', () {
    test(
      'JSON: integral numbers with a fraction or exponent, big integers',
      () {
        final found = findDriftingNumbers(
          _jsonSpec,
          SpecFormat.json,
          limit: 10,
        );
        expect(found.map((n) => n.text), ['1.0', '2e3', '9007199254740993']);
        expect(found.first.position.line, 7);
        expect(found.last.position.line, 8);
        expect(found.first.position.offset, _jsonSpec.indexOf('1.0, 2e3'));
      },
    );

    test('JSON: numbers inside strings are skipped', () {
      expect(
        findDriftingNumbers('{"a": "1.0", "b\\"1.0": 0.5}', SpecFormat.json),
        isEmpty,
      );
    });

    test('YAML: number scalars only, hexadecimal is not an exponent', () {
      final found = findDriftingNumbers(_yamlSpec, SpecFormat.yaml, limit: 10);
      expect(found.map((n) => n.text), ['1.0', '2e3']);
      expect(found.first.position.line, 10);
    });

    test('limit', () {
      expect(findDriftingNumbers(_jsonSpec, SpecFormat.json), hasLength(3));
      expect(
        findDriftingNumbers(_jsonSpec, SpecFormat.json, limit: 1),
        hasLength(1),
      );
    });

    test('the sample and invalid YAML have none', () {
      expect(findDriftingNumbers(sampleSpecYaml, SpecFormat.yaml), isEmpty);
      expect(findDriftingNumbers('a: [', SpecFormat.yaml), isEmpty);
    });
  });

  group('generate', () {
    test('warns about such numbers when compiled to JavaScript', () {
      final result = _generate(_jsonSpec, js: true);
      expect(result.isSuccess, isTrue, reason: '${result.error}');
      final notice = result.notices.singleWhere(
        (n) => n.title == 'Numbers may differ from the builder',
      );
      expect(notice.kind, NoticeKind.warning);
      expect(notice.message, contains('1.0 (line 7)'));
    });

    test('does not warn on the VM, where the output equals the builder', () {
      final result = _generate(_jsonSpec, js: false);
      expect(result.isSuccess, isTrue, reason: '${result.error}');
      expect(result.notices, isEmpty);
    });

    test('does not warn for the sample', () {
      final result = generate(
        GenerationInput(
          specText: sampleSpecYaml,
          name: sampleSpecName,
          formValues: defaultFormValues(),
        ),
        javaScriptNumbers: true,
      );
      expect(result.notices, isEmpty);
    });
  });

  group('error classification', () {
    test('a RangeError from the generator is a failure on the spec, not '
        'an options problem', () {
      // x-enumNames shorter than enum makes the generator index past the
      // end of the list.
      const spec = '''
{
  "openapi": "3.0.0",
  "info": {"title": "t", "version": "1"},
  "paths": {},
  "components": {"schemas": {
    "E": {"type": "string", "enum": ["a", "b"], "x-enumNames": ["a"]}
  }}
}
''';
      final result = _generate(spec, js: false);
      expect(result.isSuccess, isFalse);
      expect(result.error!.title, 'The generator failed on this spec');
      expect(result.error!.reportIssue, isTrue);
      expect(result.error!.details, isNotEmpty);
      expect(result.error!.field, InputField.none);
    });

    test('a TypeError is explained in plain words', () {
      const spec =
          '{"openapi": "3.0.0", "info": {"title": "t", "version": "1"}, '
          '"paths": 5}';
      final result = _generate(spec, js: false);
      expect(result.error!.title, 'The generator failed on this spec');
      expect(
        result.error!.message,
        startsWith(
          'A value in the spec has a type the generator does not '
          'expect',
        ),
      );
    });
  });

  group('http_client in the options YAML', () {
    test('an unknown client is reported with the generator message and '
        'the line', () {
      expect(validateOptionValue('http_client', 'dio'), isNull);
      expect(validateOptionValue('http_client', 'chopper'), isNull);
      expect(
        validateOptionValue('http_client', 'retrofit'),
        allOf(contains('Unsupported HTTP client'), contains('retrofit')),
      );
      final yaml = parseOptionsYaml('with_base_url: true\nhttp_client: x\n');
      expect(yaml.errors.single.key, 'http_client');
      expect(yaml.errors.single.line, 2);
      final effective = mergeOptions(defaultFormValues(), 'http_client: x');
      expect(effective.isInvalidInYaml('http_client'), isTrue);
      expect(effective.httpClient, isNull);
    });
  });
}

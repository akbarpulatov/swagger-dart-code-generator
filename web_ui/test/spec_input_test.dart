import 'package:swagger_dart_code_generator_web_ui/src/generator_api.dart';
import 'package:swagger_dart_code_generator_web_ui/src/spec_input.dart';
import 'package:test/test.dart';

/// The names the builder derives for an input file called [inputFileName],
/// computed with the builder's own helpers.
({String mainFileName, String className}) _builderNames(String inputFileName) {
  final base = getFileNameBase(inputFileName);
  return (
    mainFileName: '${removeFileExtension(base)}$kOutputFileExtension',
    className: getClassNameFromFileName(base),
  );
}

void _expectValidName(
  String name, {
  required SpecFormat format,
  required String inputFileName,
  required String mainFileName,
  required String className,
}) {
  final check = checkSpecName(name, format: format);
  expect(check.isValid, isTrue, reason: 'error: ${check.error}');
  expect(check.error, isNull);
  final names = check.names!;
  expect(names.format, format);
  expect(names.inputFileName, inputFileName);
  expect(names.mainFileName, mainFileName);
  expect(names.className, className);
  expect(names.baseName, removeFileExtension(inputFileName));

  // The same as the builder computes for an input file of this name.
  final builder = _builderNames(inputFileName);
  expect(names.mainFileName, builder.mainFileName);
  expect(names.className, builder.className);
}

void _expectInvalidName(String name, {Matcher message = isNotEmpty}) {
  for (final format in SpecFormat.values) {
    final check = checkSpecName(name, format: format);
    expect(check.isValid, isFalse, reason: '"$name" ($format)');
    expect(check.names, isNull);
    expect(check.error, allOf(isNotNull, message), reason: '"$name"');
  }
}

void main() {
  group('SpecFormat', () {
    test('extensions select the decoder of the generator', () {
      expect(SpecFormat.json.extension, '.json');
      expect(SpecFormat.yaml.extension, '.yaml');
    });
  });

  group('firstSignificantIndex', () {
    test('skips white space and byte order marks', () {
      expect(firstSignificantIndex('{'), 0);
      expect(firstSignificantIndex('  \t\r\n{'), 5);
      expect(firstSignificantIndex('\uFEFF{'), 1);
      expect(firstSignificantIndex('\uFEFF \n\uFEFFa'), 4);
      expect(firstSignificantIndex('\v\f x'), 3);
    });

    test('is -1 for empty or blank text', () {
      expect(firstSignificantIndex(''), -1);
      expect(firstSignificantIndex(' \n\t\r'), -1);
      expect(firstSignificantIndex('\uFEFF'), -1);
    });
  });

  group('detectSpecFormat', () {
    test('text starting with "{" is JSON', () {
      expect(detectSpecFormat('{"openapi": "3.0.0"}'), SpecFormat.json);
      expect(detectSpecFormat('{}'), SpecFormat.json);
    });

    test('leading white space and BOM are skipped', () {
      expect(detectSpecFormat('   \n\t\r\n{"a": 1}'), SpecFormat.json);
      expect(detectSpecFormat('\uFEFF{"a": 1}'), SpecFormat.json);
      expect(detectSpecFormat('\uFEFF  \n {"a": 1}'), SpecFormat.json);
    });

    test('anything else is YAML', () {
      expect(detectSpecFormat('openapi: 3.0.0'), SpecFormat.yaml);
      expect(detectSpecFormat('  swagger: "2.0"'), SpecFormat.yaml);
      expect(detectSpecFormat('# {comment}\n{"a": 1}'), SpecFormat.yaml);
      expect(detectSpecFormat('---\n{"a": 1}'), SpecFormat.yaml);
      expect(detectSpecFormat('[1, 2]'), SpecFormat.yaml);
      expect(detectSpecFormat(''), SpecFormat.yaml);
      expect(detectSpecFormat('   '), SpecFormat.yaml);
      expect(detectSpecFormat('\uFEFF'), SpecFormat.yaml);
    });

    test('.json and .swagger files are JSON whatever the text', () {
      const yamlText = 'openapi: 3.0.0\ninfo: {}\n';
      expect(
        detectSpecFormat(yamlText, sourceFileName: 'pet.json'),
        SpecFormat.json,
      );
      expect(
        detectSpecFormat(yamlText, sourceFileName: 'pet_service.swagger'),
        SpecFormat.json,
      );
      expect(
        detectSpecFormat('', sourceFileName: 'dir/pet.json'),
        SpecFormat.json,
      );
    });

    test(
      '.yaml and .yml files are YAML even when the text starts with "{"',
      () {
        const jsonText = '{"openapi": "3.0.0"}';
        expect(
          detectSpecFormat(jsonText, sourceFileName: 'pet.yaml'),
          SpecFormat.yaml,
        );
        expect(
          detectSpecFormat(jsonText, sourceFileName: 'pet.yml'),
          SpecFormat.yaml,
        );
      },
    );

    test('the extension is case-insensitive', () {
      expect(
        detectSpecFormat('a: 1', sourceFileName: 'PET.JSON'),
        SpecFormat.json,
      );
      expect(
        detectSpecFormat('a: 1', sourceFileName: 'Pet.Swagger'),
        SpecFormat.json,
      );
      expect(
        detectSpecFormat('{}', sourceFileName: 'PET.YAML'),
        SpecFormat.yaml,
      );
      expect(
        detectSpecFormat('{}', sourceFileName: 'pet.YmL'),
        SpecFormat.yaml,
      );
    });

    test('other file names fall back to the text', () {
      expect(
        detectSpecFormat('{}', sourceFileName: 'spec.txt'),
        SpecFormat.json,
      );
      expect(
        detectSpecFormat('a: 1', sourceFileName: 'spec.txt'),
        SpecFormat.yaml,
      );
      expect(detectSpecFormat('{}', sourceFileName: 'json'), SpecFormat.json);
      expect(detectSpecFormat('a: 1', sourceFileName: ''), SpecFormat.yaml);
    });
  });

  group('nameFromFileName', () {
    test('removes the extension', () {
      expect(nameFromFileName('pet_service_json.json'), 'pet_service_json');
      expect(nameFromFileName('api.yaml'), 'api');
      expect(nameFromFileName('api'), 'api');
    });

    test('removes directories, everything after the first dot and "-"', () {
      expect(nameFromFileName('dir/pet-store.v2.json'), 'pet_store');
      expect(nameFromFileName('a/b/c/pet.swagger'), 'pet');
    });

    test('handles Windows paths', () {
      expect(nameFromFileName(r'C:\specs\pet-store.v2.json'), 'pet_store');
      expect(nameFromFileName(r'specs\api.yaml'), 'api');
    });

    test('matches the builder helpers', () {
      for (final file in [
        'pet_service_json.json',
        'dir/pet-store.v2.json',
        r'C:\specs\pet-store.yaml',
        'some_file_name.json',
      ]) {
        expect(
          nameFromFileName(file),
          removeFileExtension(getFileNameBase(file)),
        );
      }
    });

    test('names of example files are valid spec names', () {
      for (final file in [
        'pet_service_json.json',
        'pet_service_yaml.yaml',
        'pet_service_swagger.swagger',
        'some_file_name.json',
      ]) {
        expect(checkSpecName(nameFromFileName(file)).isValid, isTrue);
      }
    });
  });

  group('checkSpecName', () {
    test('pet_service', () {
      _expectValidName(
        'pet_service',
        format: SpecFormat.json,
        inputFileName: 'pet_service.json',
        mainFileName: 'pet_service.swagger.dart',
        className: 'PetService',
      );
      _expectValidName(
        'pet_service',
        format: SpecFormat.yaml,
        inputFileName: 'pet_service.yaml',
        mainFileName: 'pet_service.swagger.dart',
        className: 'PetService',
      );
    });

    test('the format defaults to JSON', () {
      expect(checkSpecName('api').names!.format, SpecFormat.json);
      expect(checkSpecName('api').names!.inputFileName, 'api.json');
    });

    test('"-" becomes "_" as in the builder', () {
      _expectValidName(
        'pet-service',
        format: SpecFormat.json,
        inputFileName: 'pet_service.json',
        mainFileName: 'pet_service.swagger.dart',
        className: 'PetService',
      );
      _expectValidName(
        'pet-service',
        format: SpecFormat.yaml,
        inputFileName: 'pet_service.yaml',
        mainFileName: 'pet_service.swagger.dart',
        className: 'PetService',
      );
    });

    test('api', () {
      _expectValidName(
        'api',
        format: SpecFormat.json,
        inputFileName: 'api.json',
        mainFileName: 'api.swagger.dart',
        className: 'Api',
      );
    });

    test('the name keeps its name and is trimmed', () {
      final names = checkSpecName('  pet_shop \n').names!;
      expect(names.name, 'pet_shop');
      expect(names.mainFileName, 'pet_shop.swagger.dart');
      expect(names.className, 'PetShop');
    });

    test('other valid names', () {
      _expectValidName(
        '_api',
        format: SpecFormat.json,
        inputFileName: '_api.json',
        mainFileName: '_api.swagger.dart',
        className: 'Api',
      );
      _expectValidName(
        'Pet2Store',
        format: SpecFormat.yaml,
        inputFileName: 'Pet2Store.yaml',
        mainFileName: 'Pet2Store.swagger.dart',
        className: 'Pet2Store',
      );
      _expectValidName(
        'pet_service_json',
        format: SpecFormat.json,
        inputFileName: 'pet_service_json.json',
        mainFileName: 'pet_service_json.swagger.dart',
        className: 'PetServiceJson',
      );
      _expectValidName(
        'pet__store_',
        format: SpecFormat.json,
        inputFileName: 'pet__store_.json',
        mainFileName: 'pet__store_.swagger.dart',
        className: 'PetStore',
      );
    });

    test('empty and blank names are rejected', () {
      _expectInvalidName('');
      _expectInvalidName('   ');
      _expectInvalidName('\t\n');
    });

    test('a dot is rejected with a message about the extension', () {
      _expectInvalidName('pet.service', message: contains('dot'));
      _expectInvalidName('pet.json', message: contains('extension'));
    });

    test('characters outside A-Z, 0-9, "_", "-" are rejected', () {
      for (final name in ['pet service', 'ü', 'pet\$', 'pet/store', 'pét']) {
        _expectInvalidName(name, message: contains('Use only'));
      }
    });

    test('names whose class name is not an identifier are rejected', () {
      _expectInvalidName('2pet', message: contains('2pet'));
      _expectInvalidName('_2pet', message: contains('Start the name'));
    });

    test('names without letters or digits are rejected', () {
      for (final name in ['_', '__', '-', '-_-']) {
        _expectInvalidName(name);
      }
    });

    test('every accepted name yields a valid Dart class name', () {
      final identifier = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');
      for (final name in [
        'a',
        'A',
        'api',
        'a_b-c',
        'x1',
        '_x',
        '-x',
        'x_',
        'api_v2',
        'API',
      ]) {
        final check = checkSpecName(name);
        expect(check.isValid, isTrue, reason: name);
        expect(check.names!.className, matches(identifier), reason: name);
        expect(
          check.names!.className,
          _builderNames('$name.json').className,
          reason: name,
        );
      }
    });
  });

  group('positionOf', () {
    test('offset 0 is line 1, column 1', () {
      final p = positionOf('abc', 0);
      expect((p.offset, p.line, p.column), (0, 1, 1));
      expect(p.toString(), 'line 1, column 1');
    });

    test('empty text', () {
      final p = positionOf('', 0);
      expect((p.offset, p.line, p.column), (0, 1, 1));
    });

    test('columns count within the line', () {
      final p = positionOf('abc', 2);
      expect((p.offset, p.line, p.column), (2, 1, 3));
    });

    test('a line break starts a new line', () {
      const text = 'ab\ncd\nef';
      // The line break itself belongs to the line it ends.
      expect(_lc(positionOf(text, 2)), (1, 3));
      expect(_lc(positionOf(text, 3)), (2, 1));
      expect(_lc(positionOf(text, 4)), (2, 2));
      expect(_lc(positionOf(text, 6)), (3, 1));
      expect(_lc(positionOf('\n\n\n', 3)), (4, 1));
    });

    test('offsets beyond the text are clamped', () {
      const text = 'ab\ncd';
      final end = positionOf(text, text.length);
      expect((end.offset, end.line, end.column), (5, 2, 3));
      final beyond = positionOf(text, 1000);
      expect((beyond.offset, beyond.line, beyond.column), (5, 2, 3));
      final negative = positionOf(text, -3);
      expect((negative.offset, negative.line, negative.column), (0, 1, 1));
    });

    test('CRLF line ends count as one line break', () {
      const text = 'ab\r\ncd\r\nef';
      expect(_lc(positionOf(text, 4)), (2, 1));
      expect(_lc(positionOf(text, 5)), (2, 2));
      expect(_lc(positionOf(text, 8)), (3, 1));
      expect(positionOf(text, 9).toString(), 'line 3, column 2');
    });
  });
}

(int, int) _lc(TextPosition p) => (p.line, p.column);

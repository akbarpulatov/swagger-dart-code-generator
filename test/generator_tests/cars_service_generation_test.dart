import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_files_generator.dart';
import 'package:test/test.dart';

import 'test_data.dart';

/// Generates all files of [carsService] with the default options. The
/// messages passed to `onWarning` are added to [warnings].
Map<String, String> _generateCars([List<String>? warnings]) {
  return generateSwaggerFiles(
    specContents: carsService,
    fileName: 'cars.json',
    options: GeneratorOptions(inputFolder: '', outputFolder: ''),
    onWarning: warnings?.add,
  );
}

void main() {
  group('Generation of carsService', () {
    test('Should generate the files without throwing', () {
      expect(() => _generateCars(), returnsNormally);
    });

    test('Should format every generated file without a warning', () {
      final warnings = <String>[];
      _generateCars(warnings);

      expect(warnings, isEmpty);
    });

    test('Should type the property of type enum without values as Object', () {
      final main = _generateCars()['cars.swagger.dart']!;

      expect(main, contains("@JsonKey(name: 'type')\n  final Object? type;"));
      expect(main, isNot(contains('CarModelType')));
    });

    test('Should declare every enum the main file refers to', () {
      final files = _generateCars();
      final main = files['cars.swagger.dart']!;
      final enumsFile = files['cars.enums.swagger.dart']!;

      final usedEnums = RegExp(
        r'\benums\.([A-Z]\w*)',
      ).allMatches(main).map((match) => match.group(1)).toSet();
      final declaredEnums = RegExp(
        r'^enum (\w+)',
        multiLine: true,
      ).allMatches(enumsFile).map((match) => match.group(1)).toSet();

      expect(usedEnums, isNotEmpty);
      expect(declaredEnums, containsAll(usedEnums));
    });
  });
}

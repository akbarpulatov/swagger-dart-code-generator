import 'package:swagger_dart_code_generator/src/code_generators/swagger_additions_generator.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

String _imports(
  GeneratorOptions options, {
  bool hasModels = true,
  bool hasEnums = false,
}) => SwaggerAdditionsGenerator(options).generateImportsContent(
  'pet_service',
  hasModels,
  options.buildOnlyModels,
  hasEnums,
  options.separateModels,
);

void main() {
  group('Service file imports', () {
    test('Should import and export separate models instead of a part', () {
      final result = _imports(
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          separateModels: true,
        ),
      );

      expect(result, contains("import 'pet_service.models.swagger.dart';"));
      expect(result, contains("export 'pet_service.models.swagger.dart';"));
      expect(result, isNot(contains("part 'pet_service.swagger.g.dart';")));
    });

    test('Should not reference models when there are none', () {
      final result = _imports(
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          separateModels: true,
        ),
        hasModels: false,
      );

      expect(result, isNot(contains('pet_service.models.swagger.dart')));
      expect(result, isNot(contains('pet_service.swagger.g.dart')));
    });

    test('Should export enums', () {
      final result = _imports(
        GeneratorOptions(inputFolder: '', outputFolder: ''),
        hasEnums: true,
      );

      expect(result, contains("export 'pet_service.enums.swagger.dart';"));
    });

    test('Should import overridden models of the same file only', () {
      final options = GeneratorOptions(
        inputFolder: '',
        outputFolder: '',
        overridenModels: [
          OverridenModelsItem(
            fileName: 'pet_service',
            overridenModels: ['Pet'],
            importUrl: '../overriden_models.dart',
          ),
          OverridenModelsItem(
            fileName: 'store_service',
            overridenModels: ['Order'],
            importUrl: '../store_models.dart',
          ),
        ],
      );

      final result = _imports(options);

      expect(result, contains("import '../overriden_models.dart';"));
      expect(result, isNot(contains('store_models.dart')));
    });

    test('Should add import_paths', () {
      final result = _imports(
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          importPaths: ['package:uuid/uuid.dart', 'custom.dart'],
        ),
      );

      expect(result, contains("import 'package:uuid/uuid.dart';"));
      expect(result, contains("import 'custom.dart';"));
    });

    test('Should not import the client when building only models', () {
      final result = _imports(
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          buildOnlyModels: true,
        ),
      );

      expect(result, isNot(contains('package:chopper')));
      expect(result, isNot(contains('pet_service.metadata.swagger.dart')));
      expect(result, isNot(contains('pet_service.swagger.chopper.dart')));
      expect(result, contains("part 'pet_service.swagger.g.dart';"));
    });

    test('Should import dart:convert only for toString', () {
      final withToString = _imports(
        GeneratorOptions(inputFolder: '', outputFolder: ''),
      );
      final withoutToString = _imports(
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          overrideToString: false,
        ),
      );

      expect(withToString, contains("import 'dart:convert';"));
      expect(withoutToString, isNot(contains("import 'dart:convert';")));
    });

    test('Should not import client_mapping.dart without with_converter', () {
      final result = _imports(
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          withConverter: false,
        ),
      );

      // The builder writes client_mapping.dart only with with_converter.
      expect(result, isNot(contains("import 'client_mapping.dart';")));
    });

    test('Should import client_mapping.dart with with_converter', () {
      final result = _imports(
        GeneratorOptions(inputFolder: '', outputFolder: ''),
      );

      expect(result, contains("import 'client_mapping.dart';"));
    });
  });

  group('JSON converter', () {
    test('Should generate nothing without with_converter', () {
      final result = SwaggerAdditionsGenerator(
        GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          withConverter: false,
        ),
      ).generateCustomJsonConverter('pet_service');

      expect(result, isEmpty);
    });
  });
}

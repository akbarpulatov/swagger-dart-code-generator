import 'dart:convert';

import 'package:dart_style/dart_style.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_unions_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/unused_models.dart';
import 'package:swagger_dart_code_generator/src/extensions/file_name_extensions.dart';
import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:yaml/yaml.dart';

// This library assembles the generated files without touching the file
// system, so that it can run anywhere Dart runs, including the browser
// (`dart compile js`). Keep file system, network, path and build_runner
// libraries out of its imports.

/// Suffix of the main generated file (models, requests and converter).
const String kOutputFileExtension = '.swagger.dart';

/// Suffix of the generated enums file.
const String kOutputEnumsFileExtension = '.enums.swagger.dart';

/// Suffix of the models file generated with `separate_models: true`.
const String kOutputModelsFileExtension = '.models.swagger.dart';

/// Suffix registered for responses; no such file is written today.
const String kOutputResponsesFileExtension = '.responses.swagger.dart';

/// Suffix of the generated metadata file.
const String kOutputMetaDataFileExtension = '.metadata.swagger.dart';

/// Name of the file that exports all generated services.
const String kIndexFileName = 'client_index.dart';

/// Name of the file that holds the `generatedMapping` of the converter.
const String kMappingFileName = 'client_mapping.dart';

/// Called when formatting of a generated file fails and the unformatted text
/// is used instead.
typedef SwaggerWarningCallback = void Function(String message);

/// Turns parsed specs into the contents of the generated files.
///
/// File names in the returned maps are relative to the output folder.
class SwaggerFilesGenerator {
  SwaggerFilesGenerator(this.options, {SwaggerWarningCallback? onWarning})
    : _onWarning = onWarning;

  final GeneratorOptions options;

  final SwaggerWarningCallback? _onWarning;

  DartFormatter? _formatter;

  /// Formatter for the generated code, created on first use.
  DartFormatter get formatter {
    _formatter ??= DartFormatter(
      pageWidth: options.pageWidth,
      languageVersion: DartFormatter.latestLanguageVersion,
    );

    return _formatter!;
  }

  /// Decodes the text of a spec. [isYaml] selects YAML, otherwise the text
  /// is decoded as JSON.
  static Map<String, dynamic> decodeSpec(
    String contents, {
    required bool isYaml,
  }) {
    if (isYaml) {
      final yamlMap = loadYaml(contents) as YamlMap;
      return yamlMap.toMap();
    }

    return jsonDecode(contents) as Map<String, dynamic>;
  }

  /// Decodes the text of a spec and parses it into a [SwaggerRoot].
  static SwaggerRoot parseSpec(String contents, {required bool isYaml}) {
    return SwaggerRoot.fromJson(decodeSpec(contents, isYaml: isYaml));
  }

  /// Generates the files of one spec: the main file, the enums file (only if
  /// the spec has enums), the models file (only with `separate_models`) and
  /// the metadata file, in that order.
  ///
  /// [fileNameWithExtension] is the name of the input file without
  /// directories, for example `pet_service_json.json`.
  ///
  /// With `prune_unused_models` the unused models are removed from [root].
  Map<String, String> generateSpecFiles({
    required SwaggerRoot root,
    required String fileNameWithExtension,
  }) {
    removeUnusedModels(root, options);

    final codeGenerator = SwaggerCodeGenerator();

    final fileNameWithoutExtension = removeFileExtension(fileNameWithExtension);

    final allEnums = codeGenerator.generateAllEnums(
      root: root,
      fileName: fileNameWithoutExtension,
      options: options,
    );

    final models = codeGenerator.generateModels(
      root,
      fileNameWithoutExtension,
      options,
      allEnums,
    );

    final enums = codeGenerator.generateEnums(
      root,
      fileNameWithoutExtension,
      allEnums,
      options,
    );

    final imports = codeGenerator.generateImportsContent(
      fileNameWithoutExtension,
      models.contains('@JsonSerializable'),
      options.buildOnlyModels,
      enums.isNotEmpty,
      options.separateModels,
      options,
    );

    final requests = codeGenerator.generateRequests(
      root,
      getClassNameFromFileName(fileNameWithExtension),
      fileNameWithoutExtension,
      options,
      allEnums,
    );

    final metadata = codeGenerator.generateMetaData(options);

    final customDecoder = codeGenerator.generateCustomJsonConverter(
      fileNameWithoutExtension,
      options,
      hasValueUnions: models.contains(kValueUnionFromJsonSignature),
    );

    final dateToJson = codeGenerator.generateDateToJson(options);

    final result = <String, String>{};

    if (!options.separateModels || !options.buildOnlyModels) {
      result['$fileNameWithoutExtension$kOutputFileExtension'] =
          _generateFileContent(
            imports,
            requests,
            options.separateModels ? '' : models,
            customDecoder,
            options.separateModels ? '' : dateToJson,
          );
    }

    if (enums.isNotEmpty) {
      result['$fileNameWithoutExtension$kOutputEnumsFileExtension'] =
          _tryFormatCode(enums);
    }

    if (options.separateModels) {
      result['$fileNameWithoutExtension$kOutputModelsFileExtension'] =
          _tryFormatCode(
            _generateSeparateModelsFileContent(
              models,
              fileNameWithoutExtension,
              dateToJson,
              enums.isNotEmpty,
            ),
          );
    }

    result['$fileNameWithoutExtension$kOutputMetaDataFileExtension'] =
        _tryFormatCode(_generateMetaDataFileContent(metadata));

    return result;
  }

  /// Generates [kIndexFileName] (not with `build_only_models`) and
  /// [kMappingFileName] (only with `with_converter` and without
  /// `build_only_models`) for all inputs of a build.
  ///
  /// [allFiles] are the names, paths or URLs of the inputs. Unlike the files
  /// of [generateSpecFiles], a formatting error is not caught here.
  Map<String, String> generateAdditionalFiles({
    required List<String> allFiles,
    bool hasModels = true,
  }) {
    final codeGenerator = SwaggerCodeGenerator();

    final result = <String, String>{};

    final imports = codeGenerator.generateIndexes(allFiles, options);

    if (!options.buildOnlyModels) {
      result[kIndexFileName] = formatter.format(imports);
    }

    if (options.withConverter && !options.buildOnlyModels) {
      final mapping = codeGenerator.generateConverterMappings(
        hasModels,
        options,
      );

      result[kMappingFileName] = formatter.format(mapping);
    }

    return result;
  }

  String _generateFileContent(
    String imports,
    String requests,
    String models,
    String customDecoder,
    String dateToJson,
  ) {
    final result =
        """
$imports

${options.buildOnlyModels ? '' : requests}

$models

${options.buildOnlyModels ? '' : customDecoder}

$dateToJson
""";

    return _tryFormatCode(result);
  }

  String _tryFormatCode(String code) {
    try {
      final formattedResult = formatter.format(code);
      return formattedResult;
    } catch (e) {
      _onWarning?.call('''[WARNING] Code formatting failed.
          Please raise an issue on https://github.com/epam-cross-platform-lab/swagger-dart-code-generator/issues/
          Reason: $e''');
      return code;
    }
  }

  String _generateSeparateModelsFileContent(
    String models,
    String fileNameWithoutExtension,
    String dateToJson,
    bool hasEnums,
  ) {
    final enumsImport = hasEnums
        ? "import '$fileNameWithoutExtension.enums.swagger.dart' as enums;"
        : '';

    final overridenModels = options.overridenModels.isEmpty
        ? ''
        : options.overridenModels
              .map((e) => 'import \'${e.importUrl}\';')
              .join('\n');

    // json_serializable writes no part file for a file without models.
    final modelsPart = models.contains('@JsonSerializable')
        ? "part '$fileNameWithoutExtension.models.swagger.g.dart';"
        : '';

    return '''
// coverage:ignore-file
// ignore_for_file: type=lint

import 'package:json_annotation/json_annotation.dart';
import 'package:collection/collection.dart';
import 'dart:convert';
${options.importPaths.map((e) => "import '$e';").join('\n')}
$enumsImport
$overridenModels

    $modelsPart

    $models

    $dateToJson
    ''';
  }

  String _generateMetaDataFileContent(String metadata) {
    return '''
// ignore_for_file: type=lint

$metadata
    ''';
  }
}

/// Generates everything a build over the single input [fileName] with
/// contents [specContents] writes: the files of the spec followed by
/// [kIndexFileName] and [kMappingFileName], each when the options call for
/// it. Keys are file names relative to the output folder.
///
/// [fileName] may contain directories. The spec is decoded as YAML when the
/// file name ends with `.yaml`, otherwise as JSON.
Map<String, String> generateSwaggerFiles({
  required String specContents,
  required String fileName,
  required GeneratorOptions options,
  SwaggerWarningCallback? onWarning,
}) {
  final fileNameWithExtension = getFileNameBase(fileName);

  final generator = SwaggerFilesGenerator(options, onWarning: onWarning);

  // Same order as the builder: the additional files of the first input are
  // generated before its spec is parsed.
  final additionalFiles = generator.generateAdditionalFiles(
    allFiles: [fileName],
  );

  final root = SwaggerFilesGenerator.parseSpec(
    specContents,
    isYaml: fileNameWithExtension.endsWith('.yaml'),
  );

  final specFiles = generator.generateSpecFiles(
    root: root,
    fileNameWithExtension: fileNameWithExtension,
  );

  return {...specFiles, ...additionalFiles};
}

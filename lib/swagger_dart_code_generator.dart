import 'dart:convert';

import 'package:build/build.dart';
import 'package:swagger_dart_code_generator/src/extensions/file_name_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_files_generator.dart';
import 'package:universal_io/io.dart';
import 'package:dart_style/dart_style.dart';
import 'package:path/path.dart' show join, normalize;
import 'package:http/http.dart' as http;

///Returns instance of SwaggerDartCodeGenerator
SwaggerDartCodeGenerator swaggerCodeBuilder(BuilderOptions options) =>
    SwaggerDartCodeGenerator(options);

const _inputFileExtensions = ['.swagger', '.json', '.yaml'];

String normal(String path) {
  return AssetId('', path).path;
}

Iterable<FileSystemEntity> _getInputFolderFilesList(GeneratorOptions options) {
  return Directory(normalize(options.inputFolder)).listSync().where(
      (FileSystemEntity file) =>
          _inputFileExtensions.any((ending) => file.path.endsWith(ending)));
}

String _getAdditionalResultPath(GeneratorOptions options) {
  final filesList = _getInputFolderFilesList(options);

  if (filesList.isNotEmpty) {
    return filesList.first.path;
  }

  if (options.inputUrls.isNotEmpty) {
    final firstUrl = options.inputUrls.first;
    final path = normalize(join(options.inputFolder,
        getFileNameBase(firstUrl.fileName ?? firstUrl.url)));
    File(path).createSync();
    return path;
  }

  return _getInputFolderFilesList(options).first.path;
}

///Root library entry
class SwaggerDartCodeGenerator implements Builder {
  SwaggerDartCodeGenerator(BuilderOptions builderOptions) {
    options = GeneratorOptions.fromJson(builderOptions.config);
  }

  @override
  Map<String, List<String>> get buildExtensions =>
      _buildExtensionsCopy ??= _generateExtensions();

  Map<String, List<String>>? _buildExtensionsCopy;

  late GeneratorOptions options;

  /// The input that also downloads the input urls and writes the index and
  /// mapping files. Set by [buildExtensions].
  String additionalResultPath = '';

  /// The inputs and input urls that the index exports. Set by
  /// [buildExtensions].
  final Set<String> allFiledList = {};

  // Input urls whose file is not in the input folder yet. build_runner does
  // not know that file in this build, so the first input writes its outputs.
  final List<InputUrl> _newInputUrls = [];

  /// Assembles the generated files, see [SwaggerFilesGenerator].
  late final SwaggerFilesGenerator _filesGenerator =
      SwaggerFilesGenerator(options, onWarning: print);

  DartFormatter get formatter => _filesGenerator.formatter;

  Map<String, List<String>> _generateExtensions() {
    final result = <String, Set<String>>{};

    final filesList = _getInputFolderFilesList(options);

    additionalResultPath =
        _getAdditionalResultPath(options).replaceAll('\\', '/');

    File(additionalResultPath).createSync();

    var out = normalize(options.outputFolder);

    final filesPaths = filesList.map((e) => e.path.replaceAll('\\', '/'));
    final fileNames = filesList.map((e) => getFileNameBase(e.path));

    allFiledList.addAll(filesPaths);
    allFiledList.addAll(options.inputUrls.map((e) => e.fileName ?? e.url));

    result[additionalResultPath] = {};

    for (var url in filesPaths) {
      final name = removeFileExtension(getFileNameBase(url));
      if (name == additionalResultPath) {
        continue;
      }

      result[url] = {};
      result[url]!.add(join(out, '$name$kOutputFileExtension'));
      result[url]!.add(join(out, '$name$kOutputEnumsFileExtension'));
      result[url]!.add(join(out, '$name$kOutputModelsFileExtension'));
      result[url]!.add(join(out, '$name$kOutputResponsesFileExtension'));
      result[url]!.add(join(out, '$name$kOutputMetaDataFileExtension'));
    }

    for (var inputUrl in options.inputUrls) {
      if (fileNames
          .contains(getFileNameBase(inputUrl.fileName ?? inputUrl.url))) {
        continue;
      }

      _newInputUrls.add(inputUrl);

      final name = removeFileExtension(
          getFileNameBase(inputUrl.fileName ?? inputUrl.url));

      result[additionalResultPath]!
          .add(join(out, '$name$kOutputFileExtension'));
      result[additionalResultPath]!
          .add(join(out, '$name$kOutputEnumsFileExtension'));
      result[additionalResultPath]!
          .add(join(out, '$name$kOutputModelsFileExtension'));
      result[additionalResultPath]!
          .add(join(out, '$name$kOutputResponsesFileExtension'));
      result[additionalResultPath]!
          .add(join(out, '$name$kOutputMetaDataFileExtension'));
    }

    ///Register additional outputs in first input
    result[additionalResultPath]!.add(join(out, kIndexFileName));
    result[additionalResultPath]!.add(join(out, kMappingFileName));

    return result.map((key, value) => MapEntry(key, value.toList()));
  }

  @override
  Future<void> build(BuildStep buildStep) async {
    final fileNameWithExtension = getFileNameBase(buildStep.inputId.path);

    if (buildStep.inputId.path == additionalResultPath) {
      for (final url in options.inputUrls) {
        final urlFileName = getFileNameBase(url.fileName ?? url.url);

        final contents = await _download(url.url);

        final filePath = join(options.inputFolder, urlFileName);
        await File(filePath).create();
        await File(filePath).writeAsString(contents);

        // With an empty input folder the first url is this input, whose
        // files are written below.
        if (_newInputUrls.contains(url) &&
            urlFileName != fileNameWithExtension) {
          await _writeSpecFiles(buildStep, contents, urlFileName);
        }
      }

      await _writeFiles(
        buildStep,
        _filesGenerator.generateAdditionalFiles(
          allFiles: allFiledList.toList(),
        ),
      );
    }
    final file = File(buildStep.inputId.path);
    var contents = await file.readAsString();

    await _writeSpecFiles(buildStep, contents, fileNameWithExtension);
  }

  /// Parses [contents], the spec [fileNameWithExtension], and writes its files.
  Future<void> _writeSpecFiles(
    BuildStep buildStep,
    String contents,
    String fileNameWithExtension,
  ) async {
    final parsed = SwaggerFilesGenerator.parseSpec(
      contents,
      isYaml: fileNameWithExtension.endsWith('.yaml'),
    );

    await _writeFiles(
      buildStep,
      _filesGenerator.generateSpecFiles(
        root: parsed,
        fileNameWithExtension: fileNameWithExtension,
      ),
    );
  }

  /// Writes [files] (name relative to the output folder -> content) in order.
  Future<void> _writeFiles(
    BuildStep buildStep,
    Map<String, String> files,
  ) async {
    for (final file in files.entries) {
      await buildStep.writeAsString(
        AssetId(
          buildStep.inputId.package,
          join(options.outputFolder, file.key),
        ),
        file.value,
      );
    }
  }
}

Future<String> _download(String url) async {
  var response = await http.get(Uri.parse(url));

  if (response.statusCode < 200 || response.statusCode > 299) {
    throw Exception(
        'Could not download $url: HTTP status ${response.statusCode}');
  }

  return utf8.decode(response.bodyBytes);
}

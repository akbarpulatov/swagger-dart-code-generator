// The generator lives in the same repository, and its file assembly is not
// part of its public API, so the implementation imports are deliberate.
// ignore_for_file: implementation_imports

/// The parts of `swagger_dart_code_generator` this page uses. All imports of
/// the generator's `src/` libraries are in this file.
library;

export 'package:swagger_dart_code_generator/src/extensions/file_name_extensions.dart'
    show getClassNameFromFileName, getFileNameBase, removeFileExtension;
export 'package:swagger_dart_code_generator/src/models/generator_options.dart'
    show GeneratorOptions, HttpClientType;
export 'package:swagger_dart_code_generator/src/swagger_files_generator.dart'
    show
        SwaggerFilesGenerator,
        generateSwaggerFiles,
        kIndexFileName,
        kMappingFileName,
        kOutputEnumsFileExtension,
        kOutputFileExtension,
        kOutputMetaDataFileExtension,
        kOutputModelsFileExtension;

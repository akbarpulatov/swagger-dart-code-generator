/// What a project needs to use the generated files.
library;

import 'generator_api.dart';

/// A file that `build_runner` creates from a `part` directive of a
/// generated file.
class BuildRunnerOutput {
  const BuildRunnerOutput(this.fileName, this.partOf, this.generator);

  /// e.g. `api.swagger.g.dart`.
  final String fileName;

  /// The generated file with the `part` directive, e.g. `api.swagger.dart`.
  final String partOf;

  /// The package that writes it: `json_serializable` or `chopper_generator`.
  final String generator;
}

/// Packages, commands and build_runner outputs for one generation.
class DependencyNote {
  DependencyNote._({
    required this.client,
    required this.buildOnlyModels,
    required this.packages,
    required this.devPackages,
    required this.buildRunnerOutputs,
    required this.hasUnions,
  });

  /// The HTTP client of the generated services.
  final HttpClientType client;

  /// Whether only models are generated (no services, no HTTP client).
  final bool buildOnlyModels;

  /// Packages the generated code imports.
  final List<String> packages;

  /// Packages needed to run the code generation in the project.
  final List<String> devPackages;

  /// Files `dart run build_runner build` creates next to the generated ones.
  final List<BuildRunnerOutput> buildRunnerOutputs;

  /// Whether the generated code has union types (from the generated files;
  /// `false` before a generation).
  final bool hasUnions;

  /// `dart pub add` for [packages].
  String get addCommand => 'dart pub add ${packages.join(' ')}';

  /// `dart pub add --dev` for [devPackages].
  String get addDevCommand => 'dart pub add --dev ${devPackages.join(' ')}';

  /// Runs the code generators of the project.
  static const buildCommand = 'dart run build_runner build';

  /// All commands, in the order to run them.
  List<String> get commands => [addCommand, addDevCommand, buildCommand];
}

/// A `part` directive (not `part of`). Not anchored to the line start: a file
/// the formatter failed on can have several directives on one line or
/// indented ones.
final _partDirective = RegExp(r"(?<![\w$.])part\s+'([^']+)'\s*;");

/// The note for the given options. With [files] (the generated files) the
/// build_runner outputs are read from their `part` directives; without, they
/// are predicted from the options for a spec with models, named [baseName].
DependencyNote dependencyNoteFor({
  required HttpClientType client,
  required bool buildOnlyModels,
  required bool separateModels,
  required String baseName,
  Map<String, String>? files,
}) {
  final isChopper = !buildOnlyModels && client == HttpClientType.chopper;
  final isDio = !buildOnlyModels && client == HttpClientType.dio;

  // Matches the imports written by generateImportsContent in
  // lib/src/code_generators/swagger_additions_generator.dart.
  final packages = [
    if (isChopper) ...['chopper', 'http'],
    if (isDio) 'dio',
    'json_annotation',
    'collection',
  ];
  final devPackages = [
    if (isChopper) 'chopper_generator',
    'json_serializable',
    'build_runner',
  ];

  final outputs = <BuildRunnerOutput>[];
  if (files != null) {
    for (final file in files.entries) {
      for (final match in _partDirective.allMatches(file.value)) {
        final part = match.group(1)!;
        outputs.add(
          BuildRunnerOutput(
            part,
            file.key,
            part.endsWith('.chopper.dart')
                ? 'chopper_generator'
                : 'json_serializable',
          ),
        );
      }
    }
  } else {
    final modelsFile = separateModels
        ? '$baseName$kOutputModelsFileExtension'
        : '$baseName$kOutputFileExtension';
    outputs.add(
      BuildRunnerOutput(
        '${modelsFile.substring(0, modelsFile.length - '.dart'.length)}.g.dart',
        modelsFile,
        'json_serializable',
      ),
    );
    if (isChopper) {
      outputs.add(
        BuildRunnerOutput(
          '$baseName.swagger.chopper.dart',
          '$baseName$kOutputFileExtension',
          'chopper_generator',
        ),
      );
    }
  }

  return DependencyNote._(
    client: client,
    buildOnlyModels: buildOnlyModels,
    packages: packages,
    devPackages: devPackages,
    buildRunnerOutputs: outputs,
    hasUnions: files != null && files.values.any(_hasUnion),
  );
}

/// Recognises the classes of swagger_unions_generator.dart by their doc
/// comments ("Union of …" / "Union declared with …") and sealed classes.
bool _hasUnion(String content) =>
    content.contains('sealed class ') ||
    content.contains('/// Union of ') ||
    content.contains('/// Union declared with ');

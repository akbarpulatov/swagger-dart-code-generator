import 'package:swagger_dart_code_generator/src/code_generators/v2/swagger_enums_generator_v2.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v2/swagger_models_generator_v2.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_enums_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_models_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

/// Generates the `Pets` service of [spec] the way the builder does, with the
/// enums of the spec.
String generateRequests(String spec, {GeneratorOptions? options}) {
  options ??= GeneratorOptions(inputFolder: '', outputFolder: '');

  final generator = SwaggerCodeGenerator();
  final allEnums = generator.generateAllEnums(
    root: SwaggerRoot.parse(spec),
    fileName: 'pets',
    options: options,
  );

  return generator.generateRequests(
    SwaggerRoot.parse(spec),
    'Pets',
    'pets',
    options,
    allEnums,
  );
}

/// OpenAPI 3 spec with the given `paths` and `components` JSON.
String openApiPaths(String paths, {String components = '{}'}) =>
    '''
{
  "openapi": "3.0.0",
  "paths": $paths,
  "components": $components
}
''';

/// Swagger 2 spec with the given `paths` and `definitions` JSON.
String swaggerPaths(String paths, {String definitions = '{}'}) =>
    '''
{
  "swagger": "2.0",
  "paths": $paths,
  "definitions": $definitions
}
''';

/// Generates the models of [spec] the way the builder does: enums first,
/// then the models of the Swagger 2 or OpenAPI 3 generator.
String generateModels(String spec, {GeneratorOptions? options}) {
  options ??= GeneratorOptions(inputFolder: '', outputFolder: '');

  // The generators change the parsed spec, each one gets its own copy.
  final isOpenApi3 = SwaggerRoot.parse(spec).openapiVersion != null;

  if (isOpenApi3) {
    final allEnums = SwaggerEnumsGeneratorV3(
      options,
    ).generateAllEnums(root: SwaggerRoot.parse(spec), fileName: 'models');

    return SwaggerModelsGeneratorV3(options).generate(
      root: SwaggerRoot.parse(spec),
      fileName: 'models',
      allEnums: allEnums,
    );
  }

  final allEnums = SwaggerEnumsGeneratorV2(
    options,
  ).generateAllEnums(root: SwaggerRoot.parse(spec), fileName: 'models');

  return SwaggerModelsGeneratorV2(options).generate(
    root: SwaggerRoot.parse(spec),
    fileName: 'models',
    allEnums: allEnums,
  );
}

/// OpenAPI 3 spec with the given `components.schemas` JSON.
String openApiSchemas(String schemas) =>
    '''
{
  "openapi": "3.0.0",
  "paths": {},
  "components": { "schemas": $schemas }
}
''';

/// The generated class [name] of [models], from its declaration up to its
/// `fromJsonFactory`.
String modelClass(String models, String name) {
  final start = models.indexOf('class $name{');
  if (start == -1) {
    return '';
  }

  final end = models.indexOf('fromJsonFactory', start);
  return models.substring(start, end == -1 ? models.length : end);
}

String compactCode(String code) => code.replaceAll(RegExp(r'\s+'), '');

/// Matches generated code that contains [code], ignoring whitespace.
Matcher containsCode(String code) => predicate<String>(
  (value) => compactCode(value).contains(compactCode(code)),
  'contains code `$code`',
);

import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/exception_words.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/models/swagger_enum.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

abstract class SwaggerGeneratorBase {
  GeneratorOptions get options;

  String getValidatedClassName(String className) {
    if (className == kDynamic) {
      return className;
    }

    if (kBasicTypes.contains(className)) {
      return className;
    }

    if (exceptionWords.contains(className)) {
      className = '\$$className';
    }

    if (className.isEmpty) {
      return className;
    }

    final isEnum = className.startsWith('enums.');

    if (isEnum) {
      className = className.substring(6);
    }

    final words = className.split('\$');

    final result = words
        .map(
          (e) => e.pascalCase.split(RegExp(r'\W+|\_')).map((String str) => str.capitalize).join(),
        )
        .join('\$')
        .replaceFirst(RegExp(options.cutFromModelNames), '');

    if (kKeyClasses.contains(result)) {
      return '$result\$';
    }

    if (isEnum) {
      return 'enums.$result';
    }

    if (result.startsWith(RegExp('[0-9]'))) {
      return '\$$result';
    }

    return result.replaceFirst(options.cutFromModelNames, '').replaceAll('\$\$', '\$');
  }

  /// [description] as `///` lines, ready to put above a declaration. Empty
  /// when `generate_doc_comments` is off or there is no description.
  String generateDocComment(String description) {
    final text = description.trim();

    if (!options.generateDocComments || text.isEmpty) {
      return '';
    }

    // Only a line break ends a `///` comment, so giving every line its own
    // `///` is all it takes to keep the text inside the comment.
    final lines = text.split(RegExp(r'\r\n|\r|\n'));
    final docLines = lines.map((line) => '/// $line'.trimRight());

    return '${docLines.join('\n')}\n';
  }

  /// Whether [schema] is an object that only has `additionalProperties`,
  /// generated as a `Map` with `typed_additional_properties`.
  bool isTypedMap(SwaggerSchema schema) {
    return options.typedAdditionalProperties &&
        schema.type == kObject &&
        schema.hasAdditionalProperties &&
        schema.properties.isEmpty &&
        schema.allOf.isEmpty &&
        schema.anyOf.isEmpty &&
        schema.oneOf.isEmpty;
  }

  // The requests, models and enums generators all ask this, so they agree on
  // which operations get code.
  bool isOperationIncluded(String path, SwaggerRequest request) {
    if (options.excludePaths.any((excludePath) => RegExp(excludePath).hasMatch(path))) {
      return false;
    }

    if (options.includePaths.isNotEmpty &&
        !options.includePaths.any((includePath) => RegExp(includePath).hasMatch(path))) {
      return false;
    }

    if (request.tags.any((tag) => options.excludeTags.contains(tag))) {
      return false;
    }

    if (options.includeTags.isNotEmpty &&
        !request.tags.any((tag) => options.includeTags.contains(tag))) {
      return false;
    }

    return true;
  }

  String generateEnumName(String className, String enumName) {
    return getValidatedClassName('${className.capitalize}_$enumName');
  }

  String generateRequestEnumName(String path, String requestType, String parameterName) {
    if (path == '/') {
      path = '\$';
    }

    path = path.split('{').map((e) => e.capitalize).join();
    path = path.split('}').map((e) => e.capitalize).join();

    final correctedPath = generateFieldName(path);

    final result =
        '${correctedPath.capitalize}${requestType.capitalize}${parameterName.capitalize}';

    return getValidatedClassName(result);
  }

  String generateFieldName(String jsonKey) {
    final forbiddenCharacters = <String>['#'];

    jsonKey = jsonKey.camelCase;

    for (var element in forbiddenCharacters) {
      if (jsonKey.startsWith(element)) {
        jsonKey = '\$forbiddenFieldName';
      }
    }

    if (jsonKey.startsWith(RegExp('[0-9]')) || exceptionWords.contains(jsonKey)) {
      jsonKey = '\$$jsonKey';
    }

    if (kBasicTypes.contains(jsonKey)) {
      jsonKey = '\$$jsonKey';
    }

    return jsonKey;
  }

  List<SwaggerEnum> getEnumsFromRequests(SwaggerRoot swaggerRoot) {
    final enums = <SwaggerEnum>[];

    //Link defined parameters with requests
    swaggerRoot.paths.forEach((String path, SwaggerPath swaggerPath) {
      swaggerPath.requests.forEach((String req, SwaggerRequest swaggerRequest) {
        swaggerRequest.parameters = swaggerRequest.parameters
            .map(
              (SwaggerRequestParameter parameter) => getOriginalOrOverriddenRequestParameter(
                parameter,
                swaggerRoot.components?.parameters.values.toList() ?? [],
              ),
            )
            .toList();
      });
    });

    swaggerRoot.paths.forEach((String path, SwaggerPath swaggerPath) {
      swaggerPath.requests.forEach((String requestType, SwaggerRequest swaggerRequest) {
        if (swaggerRequest.parameters.isEmpty) {
          return;
        }

        for (var p = 0; p < swaggerRequest.parameters.length; p++) {
          final swaggerRequestParameter = swaggerRequest.parameters[p];

          var name = generateRequestEnumName(path, requestType, swaggerRequestParameter.name);

          if (enums.any((element) => element.name == name)) {
            continue;
          }

          final enumValues =
              swaggerRequestParameter.schema?.enumValues ??
              swaggerRequestParameter.items?.enumValues ??
              [];

          if (enumValues.isNotEmpty) {
            enums.add(
              SwaggerEnum(
                name: name,
                isInteger: kIntegerTypes.contains(swaggerRequestParameter.schema?.type),
                defaultValue: swaggerRequestParameter.schema?.defaultValue,
              ),
            );
          }
        }
      });
    });

    return enums;
  }

  SwaggerRequestParameter getOriginalOrOverriddenRequestParameter(
    SwaggerRequestParameter swaggerRequestParameter,
    List<SwaggerRequestParameter> definedParameters,
  ) {
    if (swaggerRequestParameter.ref.isEmpty || definedParameters.isEmpty) {
      return swaggerRequestParameter;
    }

    final parameterClassName = swaggerRequestParameter.ref.split('/').last;

    final neededParameter = definedParameters.firstWhere(
      (SwaggerRequestParameter element) => element.key == parameterClassName,
      orElse: () => swaggerRequestParameter,
    );

    return neededParameter;
  }

  String generateRequestName(String path, String requestType) {
    path = path.split('{').map((e) => e.capitalize).join();
    path = path.split('}').map((e) => e.capitalize).join();
    path = path.split(',').map((e) => e.capitalize).join();

    final correctedPath = getValidatedClassName(path);

    return '${correctedPath.capitalize}${requestType.capitalize}'.camelCase;
  }
}

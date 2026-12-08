import 'package:swagger_dart_code_generator/src/code_generators/swagger_generator_base.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

/// Removes the models that the generated operations do not use from [root]
/// when `prune_unused_models` is on. Runs before the generators, which all
/// read the models from [root].
void removeUnusedModels(SwaggerRoot root, GeneratorOptions options) {
  // Without services there is no operation to start from: all models stay.
  if (!options.pruneUnusedModels || options.buildOnlyModels) {
    return;
  }

  final usedNames = _UsedModels(options).namesIn(root);

  bool isUnused(String name, Object? _) => !usedNames.contains(name);

  root.definitions.removeWhere(isUnused);
  root.components?.schemas.removeWhere(isUnused);
  root.components?.responses.removeWhere(isUnused);
  root.components?.requestBodies.removeWhere(isUnused);
}

class _UsedModels extends SwaggerGeneratorBase {
  _UsedModels(this.options);

  @override
  final GeneratorOptions options;

  /// Names in `definitions`, `components.schemas`, `components.responses`
  /// and `components.requestBodies` that an included operation or
  /// `keep_models` refers to, directly or through other models. A name keeps
  /// the entries of that name in all four maps.
  Set<String> namesIn(SwaggerRoot root) {
    final refs = [...options.keepModels];

    root.paths.forEach((path, swaggerPath) {
      swaggerPath.requests.forEach((method, request) {
        if (isOperationIncluded(path, request)) {
          refs.addAll(_operationRefs(root, swaggerPath, request));
        }
      });
    });

    final names = <String>{};

    while (refs.isNotEmpty) {
      final name = refs.removeLast().getUnformattedRef();

      if (name.isNotEmpty && names.add(name)) {
        refs.addAll(_modelRefs(root, name));
      }
    }

    return names;
  }

  List<String> _operationRefs(
    SwaggerRoot root,
    SwaggerPath swaggerPath,
    SwaggerRequest request,
  ) {
    final refs = <String>[];

    final definedParameters = {
      ...root.parameters,
      ...?root.components?.parameters,
    };

    final parameters = [...swaggerPath.parameters, ...request.parameters];

    for (final parameter in parameters) {
      // Parameters are not models: a `$ref` to one is followed right here.
      final defined =
          definedParameters[parameter.ref.getUnformattedRef()] ?? parameter;

      refs.add(defined.items?.ref ?? '');
      _collectRefs(defined.schema?.rawJson, refs);
    }

    final requestBody = request.requestBody;

    refs.add(requestBody?.ref ?? '');
    _collectRefs(requestBody?.content?.schema?.rawJson, refs);

    // All responses, not only the successful one: callers read the error
    // models too.
    for (final response in request.responses.values) {
      refs.add(response.ref);
      refs.add(response.content?.ref ?? '');
      _collectRefs(response.schema?.rawJson, refs);
      _collectRefs(response.content?.schema?.rawJson, refs);
    }

    return refs;
  }

  List<String> _modelRefs(SwaggerRoot root, String name) {
    final components = root.components;
    final refs = <String>[];

    _collectRefs(root.definitions[name]?.rawJson, refs);
    _collectRefs(components?.schemas[name]?.rawJson, refs);
    _collectRefs(components?.responses[name]?.rawJson, refs);
    _collectRefs(components?.requestBodies[name]?.rawJson, refs);

    // Only result_per_status types the body of a Swagger 2 shared response.
    if (options.resultPerStatus) {
      _collectRefs(root.responses[name]?.schema?.rawJson, refs);
    }

    return refs;
  }
}

/// Adds every `$ref`, Swagger 2 `originalRef` and `discriminator.mapping`
/// target in [json] to [refs]. The raw JSON is walked because the parsed
/// schema does not keep the schema of `additionalProperties`.
void _collectRefs(Object? json, List<String> refs) {
  if (json is List) {
    for (final item in json) {
      _collectRefs(item, refs);
    }

    return;
  }

  if (json is! Map) {
    return;
  }

  json.forEach((key, value) {
    if ((key == r'$ref' || key == 'originalRef') && value is String) {
      refs.add(value);
    }

    if (key == 'discriminator' && value is Map && value['mapping'] is Map) {
      refs.addAll((value['mapping'] as Map).values.whereType<String>());
    }

    _collectRefs(value, refs);
  });
}

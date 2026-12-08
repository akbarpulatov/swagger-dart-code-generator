import 'package:code_builder/code_builder.dart';
import 'package:collection/collection.dart';
import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/operation_result.dart';
import 'package:swagger_dart_code_generator/src/code_generators/parameter_serialization.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_dio_requests_helper.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_generator_base.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_models_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_unions_generator.dart';
import 'package:swagger_dart_code_generator/src/extensions/parameter_extensions.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_response.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

import 'constants.dart';

class SwaggerRequestsGenerator extends SwaggerGeneratorBase {
  final GeneratorOptions _options;

  @override
  GeneratorOptions get options => _options;

  SwaggerRequestsGenerator(this._options);

  bool get _isDio => options.httpClient == HttpClientType.dio;

  late final SwaggerDioRequestsHelper _dioHelper = SwaggerDioRequestsHelper(_options);

  /// Run-time helpers needed by parameters with a stated serialization or
  /// cookie parameters, emitted after the service class.
  final _serializationHelpers = SerializationHelpers();

  /// Spec defaults of parameters, used by the public methods only. Keyed by
  /// the parameter annotation, like [parameterSerializations].
  final _parameterDefaults = Expando<Code>('parameterDefault');

  final _wrapperUnionTypeNamesCache = Expando<Set<String>>();

  /// Names of the classes generated for `oneOf` / `anyOf` schemas without a
  /// discriminator. They keep the raw JSON, which the Dio client sends for
  /// path and query parameters of these types.
  Set<String> _wrapperUnionTypeNames(SwaggerRoot root) {
    return _wrapperUnionTypeNamesCache[root] ??= () {
      final overriddenNames = options.overridenModels.expand((e) => e.overridenModels).toSet();

      return {...root.definitions, ...?root.components?.schemas}.entries
          .where((e) => e.value.isUnion && (e.value.discriminator?.propertyName ?? '').isEmpty)
          .map((e) => getValidatedClassName(e.key.pascalCase))
          .where((name) => !overriddenNames.contains(name))
          .map((name) => '$name${options.modelPostfix}')
          .toSet();
    }();
  }

  /// Names of the typedefs generated for [isTypedMap] schemas, set by
  /// [generate]. They are decoded by a `...FromJson` function, a typedef has
  /// no `fromJsonFactory`.
  Set<String> _typedMapNames = {};

  Set<String> _getTypedMapNames(SwaggerRoot root) {
    final overriddenNames = options.overridenModels.expand((e) => e.overridenModels).toSet();
    final responses = root.components?.responses ?? {};
    final schemas = {
      ...root.definitions,
      ...?root.components?.schemas,
      for (final MapEntry(:key, :value) in responses.entries) '$key\$$kResponse': value,
    };

    return schemas.entries
        .where((e) => isTypedMap(e.value))
        .map((e) => getValidatedClassName(e.key.pascalCase))
        .where((name) => !overriddenNames.contains(name))
        .map((name) => '$name${options.modelPostfix}')
        .toSet();
  }

  /// Item types of the list typedefs that operations return, by return type
  /// name, such as `Tag` for `TagList`. The Dio client decodes the items
  /// with them, chopper_generator finds them in the typedef itself.
  final _listItemTypes = <String, String>{};

  /// Results of the operations with `result_per_status`, emitted after the
  /// service classes.
  final _results = <OperationResult>[];

  String generate({
    required SwaggerRoot swaggerRoot,
    required String className,
    required String fileName,
    required List<EnumModel> allEnums,
  }) {
    if (_isDio) {
      _dioHelper.validateOptions();
    }

    _serializationHelpers.clear();
    _listItemTypes.clear();
    _results.clear();
    _typedMapNames = _getTypedMapNames(swaggerRoot);

    final services = _getAllMethodsContent(
      swaggerRoot: swaggerRoot,
      allEnums: allEnums,
      className: className,
    );

    final servicesCode = services.entries.map((service) {
      final docComment = _getServiceDocComment(swaggerRoot, className, service.key);
      final serviceClass = _generateService(swaggerRoot, service.key, service.value, docComment);

      return serviceClass.accept(DartEmitter());
    }).join('\n\n');

    final String result;

    if (_isDio) {
      result = '$servicesCode\n${SwaggerDioRequestsHelper.helpers}${_getResultsCode()}';
    } else {
      result = '$servicesCode${_getResultsCode()}';
    }

    if (_serializationHelpers.isEmpty) {
      return result;
    }

    return '$result\n${_serializationHelpers.source}';
  }

  /// The result classes of the operations and their helpers, empty without
  /// `result_per_status`.
  String _getResultsCode() {
    if (!options.resultPerStatus) {
      return '';
    }

    final classes = _results.map((result) => result.classes()).join('\n');
    final helpers = _isDio ? SwaggerDioRequestsHelper.resultHelpers : OperationResult.chopperHelper;

    return '\n$classes\n$helpers';
  }

  Class _generateService(
    SwaggerRoot swaggerRoot,
    String className,
    List<Method> methods,
    String docComment,
  ) {
    if (_isDio) {
      return _dioHelper.buildService(
        className: className,
        defaultBaseUrl: _getDefaultBaseUrl(swaggerRoot),
        methods: methods,
        docComment: docComment,
      );
    }

    final chopperClient = getChopperClientContent(
      className,
      _getDefaultBaseUrl(swaggerRoot),
    );

    return Class(
      (c) => c
        ..methods.addAll([_generateCreateMethod(className, chopperClient), ...methods])
        ..extend = Reference(kChopperService)
        ..docs.addAll([kServiceHeader, if (docComment.isNotEmpty) docComment])
        ..annotations.add(refer(kChopperApi).call([]))
        ..abstract = true
        ..name = className,
    );
  }

  /// Class an operation goes to: the class of the file or, with
  /// `service_per_tag`, the class of its first tag.
  String _getServiceClassName(String className, SwaggerRequest swaggerRequest) {
    if (!options.servicePerTag || swaggerRequest.tags.isEmpty) {
      return className;
    }

    return _getTagServiceClassName(className, swaggerRequest.tags.first);
  }

  String _getTagServiceClassName(String className, String tag) {
    // With the class name of the file in front, tags such as `123abc` or
    // `response` give valid names without the `$` that getValidatedClassName
    // adds to them.
    final tagName = getValidatedClassName(tag.pascalCase).replaceAll(r'$', '');

    return '$className$tagName';
  }

  /// The `description` of the tag of a per-tag service class from the root
  /// `tags` list, as a doc comment.
  String _getServiceDocComment(
    SwaggerRoot swaggerRoot,
    String className,
    String serviceClassName,
  ) {
    if (serviceClassName == className) {
      return '';
    }

    final tag = swaggerRoot.tags.firstWhereOrNull(
      (tag) =>
          tag.description.isNotEmpty &&
          _getTagServiceClassName(className, tag.name) == serviceClassName,
    );

    // code_builder ends every doc line itself.
    return generateDocComment(tag?.description ?? '').trimRight();
  }

  Method _generateCreateMethod(String className, String body) {
    return Method(
      (m) => m
        ..returns = Reference(className)
        ..name = 'create'
        ..static = true
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('ChopperClient?')
              ..name = 'client',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('http.Client?')
              ..name = 'httpClient',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('Authenticator?')
              ..name = 'authenticator',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('ErrorConverter?')
              ..name = 'errorConverter',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('Converter?')
              ..name = 'converter',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('Uri?')
              ..name = 'baseUrl',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('List<Interceptor>?')
              ..name = 'interceptors',
          ),
        )
        ..body = Code(body),
    );
  }

  /// Methods of each service class, by class name. The class of the file
  /// comes first, the per-tag classes follow in the order of their tags.
  Map<String, List<Method>> _getAllMethodsContent({
    required SwaggerRoot swaggerRoot,
    required List<EnumModel> allEnums,
    required String className,
  }) {
    final services = <String, List<Method>>{className: []};

    swaggerRoot.paths.forEach((String path, SwaggerPath swaggerPath) {
      swaggerPath.requests.forEach((String requestType, SwaggerRequest swaggerRequest) {
        // Chopper has no TRACE annotation and its `Method` annotation is
        // sealed, so TRACE operations are generated for Dio only.
        if (requestType.toLowerCase() == kRequestTypeTrace && !_isDio) {
          return;
        }

        if (!isOperationIncluded(path, swaggerRequest)) {
          return;
        }

        final methodName = _getRequestMethodName(
          requestType: requestType,
          swaggerRequest: swaggerRequest,
          path: path,
        );

        final parameters = _getAllParameters(
          swaggerRequest: swaggerRequest,
          ignoreHeaders: options.ignoreHeaders,
          modelPostfix: options.modelPostfix,
          swaggerPath: swaggerPath,
          allEnums: allEnums,
          path: path,
          requestType: requestType,
          root: swaggerRoot,
        );

        final overridenResponses = Map.fromEntries(
          options.responseOverrideValueMap
              .where((v) => v.method.isEmpty || v.method == requestType)
              .map((v) => MapEntry(v.url, v)),
        );

        final returnTypeName = _getReturnTypeName(
          responses: swaggerRequest.responses,
          path: path,
          methodName: methodName,
          method: requestType,
          modelPostfix: options.modelPostfix,
          swaggerRoot: swaggerRoot,
          overridenResponses: overridenResponses,
        );

        final result = options.resultPerStatus
            ? _getOperationResult(
                responses: swaggerRequest.responses,
                path: path,
                methodName: methodName,
                requestType: requestType,
                returnTypeName: returnTypeName,
                isOverridden: overridenResponses.containsKey(path),
                swaggerRoot: swaggerRoot,
              )
            : null;

        if (result != null) {
          _results.add(result);
        }

        final String returns;

        if (result != null) {
          // The private method returns the response of any status, the public
          // method its result.
          returns = _isDio ? 'Future<dio.Response<dynamic>>' : kFutureResponse;
        } else if (_isDio) {
          returns = _dioHelper.returnType(returnTypeName);
        } else if (options.customReturnType.isNotEmpty) {
          final innerResponseType = returnTypeName.isEmpty ? 'dynamic' : returnTypeName;

          returns = '${options.customReturnType}<$innerResponseType>';
        } else {
          returns = returnTypeName.isEmpty ? kFutureResponse : returnTypeName.asFutureResponse();
        }

        final hasOptionalBody =
            ['post', 'put', 'patch'].contains(requestType) &&
            swaggerRequest.parameters.none((p) => p.inParameter == kBody);

        final isMultipart = parameters.any((p) {
          return p.annotations.any((p0) => p0.call([]).toString().contains('symbol=Part'));
        });

        final isUrlencoded = parameters.any(
          (p) => p.type != null && p.type!.symbol == options.urlencodedFileType,
        );

        var annotationPath = path;
        if (options.addBasePathToRequests) {
          annotationPath = '${swaggerRoot.basePath}$path';
        }

        final method = Method(
          (m) => m
            ..optionalParameters.addAll(parameters)
            ..docs.add(
              _getCommentsForMethod(
                methodDescription: swaggerRequest.summary,
                parameters: swaggerRequest.parameters,
                componentsParameters: swaggerRoot.components?.parameters ?? {},
              ),
            )
            ..name = methodName
            ..annotations.addAll(
              _getMethodAnnotation(
                requestType: requestType,
                path: annotationPath,
                hasOptionalBody: hasOptionalBody,
                isMultipart: isMultipart,
                isUrlencoded: isUrlencoded,
                isDeprecated: swaggerRequest.deprecated,
                includeNullQueryVars: options.includeNullQueryVars,
              ),
            )
            ..returns = Reference(returns),
        );

        final allModels = _getAllMethodModels(swaggerRoot, swaggerRequest, returnTypeName, result);

        // Add SwaggerMetaData parameter
        final metaDataParameter = Parameter(
          (p) => p
            ..name = kSwaggerMetaDataParameter
            ..annotations.add(refer('chopper.Tag').call([]))
            ..named = true
            ..required = false
            ..type = Reference(kSwaggerMetaData)
            ..defaultTo = _getDefaultMetaDataValue(swaggerRequest, swaggerRoot),
        );

        final methods = services.putIfAbsent(
          _getServiceClassName(className, swaggerRequest),
          () => [],
        );

        if (_isDio) {
          methods.addAll(
            _getDioMethods(
              method: method,
              metaDataParameter: metaDataParameter,
              allModels: allModels,
              swaggerRequest: swaggerRequest,
              swaggerPath: swaggerPath,
              swaggerRoot: swaggerRoot,
              requestType: requestType,
              path: annotationPath,
              returnTypeName: returnTypeName,
              isUrlencoded: isUrlencoded,
              result: result,
            ),
          );
          return;
        }

        methods.addAll(
          _getChopperMethods(
            method: method,
            metaDataParameter: metaDataParameter,
            allModels: allModels,
            isDeprecated: swaggerRequest.deprecated,
            result: result,
          ),
        );
      });
    });

    return services;
  }

  /// Public and private method of one operation for `http_client: dio`.
  List<Method> _getDioMethods({
    required Method method,
    required Parameter metaDataParameter,
    required List<String> allModels,
    required SwaggerRequest swaggerRequest,
    required SwaggerPath swaggerPath,
    required SwaggerRoot swaggerRoot,
    required String requestType,
    required String path,
    required String returnTypeName,
    required bool isUrlencoded,
    required OperationResult? result,
  }) {
    final parameters = _dioHelper.reserveNames(method.optionalParameters);
    final extraParameters = _dioHelper.extraParameters(parameters);

    final annotatedPrivateMethod = _getPrivateMethod(
      method.rebuild(
        (m) => m.optionalParameters
          ..clear()
          ..addAll([...parameters, metaDataParameter]),
      ),
    );

    final privateMethod = _dioHelper.buildPrivateMethod(
      annotatedMethod: annotatedPrivateMethod,
      extraParameters: extraParameters,
      requestType: requestType,
      path: path,
      returnTypeName: returnTypeName,
      listItemType: _listItemTypes[returnTypeName],
      consumes: swaggerRequest.consumes,
      formDataFileNames: SwaggerDioRequestsHelper.formDataFileNames(
        swaggerRequest: swaggerRequest,
        swaggerPath: swaggerPath,
        root: swaggerRoot,
      ),
      isUrlencoded: isUrlencoded,
      unionTypeNames: _wrapperUnionTypeNames(swaggerRoot),
      serializationHelpers: _serializationHelpers,
    );

    final publicMethod = _getPublicMethod(
      method.rebuild(
        (m) => m.optionalParameters
          ..clear()
          ..addAll([...parameters, ...extraParameters]),
      ),
      allModels,
      swaggerRequest.deprecated,
      result: result,
    );

    return [publicMethod, privateMethod];
  }

  /// Public and private method of one operation for `http_client: chopper`.
  ///
  /// Values of parameters with a serialization (see [ParameterSerialization])
  /// are converted in the public method, the private method receives the
  /// final values: a `String` for joined query values, path and header
  /// values, one `@QueryMap` for query objects and one `Cookie` header for
  /// all cookies.
  List<Method> _getChopperMethods({
    required Method method,
    required Parameter metaDataParameter,
    required List<String> allModels,
    required bool isDeprecated,
    required OperationResult? result,
  }) {
    final privateMethod = _getPrivateMethod(
      (method.toBuilder()..optionalParameters.add(metaDataParameter)).build(),
    );

    if (method.optionalParameters.every((p) => serializationOf(p) == null)) {
      final publicMethod = _getPublicMethod(method, allModels, isDeprecated, result: result);
      return [publicMethod, privateMethod];
    }

    final privateParameters = privateMethod.optionalParameters.toList();
    final metaData = privateParameters.removeLast();
    final keepNulls = options.includeNullQueryVars;
    final helpers = _serializationHelpers;

    final parameters = <Parameter>[];
    final arguments = <(String, String)>[];
    final queryObjects = <String>[];
    final cookies = <String, String>{};
    // Header parameters named `Cookie` (the spec and additional_headers can
    // both declare one). Chopper sends the last one that is not null.
    final cookieHeaderIndexes = <int>[];

    for (final (index, parameter) in method.optionalParameters.indexed) {
      final privateParameter = privateParameters[index];
      final name = privateParameter.name;
      final value = _publicArgumentValue(parameter);
      final serialization = serializationOf(parameter);

      if (serialization == null) {
        if (_isCookieHeader(parameter)) {
          cookieHeaderIndexes.add(parameters.length);
        }
        parameters.add(privateParameter);
        arguments.add((name, value));
        continue;
      }

      switch (serialization.kind) {
        case SerializationKind.queryList:
          parameters.add(privateParameter.copyWith(type: Reference('String?')));
          arguments.add((name, serialization.listCall(value, helpers, keepNulls: keepNulls)));
        case SerializationKind.header:
          if (_isCookieHeader(parameter)) {
            cookieHeaderIndexes.add(parameters.length);
          }
          parameters.add(privateParameter.copyWith(type: Reference('String?')));
          arguments.add((name, serialization.listCall(value, helpers)));
        case SerializationKind.path:
          parameters.add(privateParameter.copyWith(type: Reference('String?')));
          arguments.add((name, serialization.pathCall(value, helpers)));
        case SerializationKind.queryObject:
          queryObjects.add(serialization.queryObjectSpread(value, helpers, keepNulls: keepNulls));
        case SerializationKind.cookie:
          // The same cookie declared twice (operation and path level): the
          // first one, of the operation, wins when it has a value.
          cookies.update(
            serialization.name,
            (first) => '($first) ?? ($value)',
            ifAbsent: () => value,
          );
      }
    }

    final addedParameters = [
      if (queryObjects.isNotEmpty)
        Parameter(
          (p) => p
            ..name = 'queryMap'
            ..named = true
            ..type = Reference('Map<String, dynamic>?')
            ..annotations.add(refer('QueryMap').call([])),
        ),
      if (cookies.isNotEmpty && cookieHeaderIndexes.isEmpty)
        Parameter(
          (p) => p
            ..name = 'cookie'
            ..named = true
            ..type = Reference('String?')
            ..annotations.add(refer(kHeader.pascalCase).call([literalString('Cookie')])),
        ),
    ];

    final allParameters = [...parameters, ...addedParameters].distinctParameters();
    final addedNames = allParameters.skip(parameters.length).map((p) => p.name).iterator;

    if (queryObjects.isNotEmpty) {
      addedNames.moveNext();
      arguments.add((addedNames.current, '<String, dynamic>{${queryObjects.join(', ')}}'));
    }

    if (cookies.isNotEmpty) {
      if (cookieHeaderIndexes.isNotEmpty) {
        // A Cookie header of the spec is merged with the cookies. The merged
        // value goes to the last Cookie header parameter, the one Chopper
        // sends, and starts from the last one that has a value.
        final values = cookieHeaderIndexes.reversed.map((index) => arguments[index].$2).toList();
        final existing = values.length == 1
            ? values.single
            : values.map((e) => '($e)').join(' ?? ');
        final index = cookieHeaderIndexes.last;

        arguments[index] = (
          arguments[index].$1,
          ParameterSerialization.cookieCall(cookies, helpers, existing),
        );
      } else {
        addedNames.moveNext();
        arguments.add((addedNames.current, ParameterSerialization.cookieCall(cookies, helpers)));
      }
    }

    return [
      _getPublicMethod(
        method,
        allModels,
        isDeprecated,
        arguments: arguments.map((e) => '${e.$1} : ${e.$2}'),
        result: result,
      ),
      privateMethod.rebuild(
        (m) => m.optionalParameters
          ..clear()
          ..addAll([...allParameters, metaData]),
      ),
    ];
  }

  /// Whether [parameter] is a header parameter named `Cookie`.
  static bool _isCookieHeader(Parameter parameter) {
    final annotation = parameter.annotations.firstOrNull;

    if (annotation is! InvokeExpression) {
      return false;
    }

    final target = annotation.target;
    final argument = annotation.positionalArguments.firstOrNull;

    return target is Reference &&
        target.symbol == kHeader.pascalCase &&
        argument is LiteralExpression &&
        argument.literal.toLowerCase() == "'cookie'";
  }

  List<String> _getAllMethodModels(
    SwaggerRoot root,
    SwaggerRequest request,
    String response,
    OperationResult? result,
  ) {
    // generatedMapping lives in client_mapping.dart, which the builder writes
    // only with with_converter.
    if (!options.withConverter) {
      return [];
    }

    final results = <String>[];

    ///Models from parameters
    for (var parameter in request.parameters) {
      final ref = parameter.anyRef;

      if (ref.isNotEmpty) {
        final schema = root.allSchemas[ref.getUnformattedRef()];

        if (schema?.type == kArray) {
          if (schema?.items?.ref.isNotEmpty == true) {
            final ref = schema!.items!.ref;

            final itemSchema = root.allSchemas[ref.getUnformattedRef()];

            if (!_hasModelClass(itemSchema)) {
              continue;
            }

            final itemType = getValidatedClassName(ref.getUnformattedRef()) + options.modelPostfix;
            results.add(itemType);
          } else {
            final itemsType = schema?.items?.type;

            // Only an array of objects gets an item class, `<array name>$Item`.
            if (itemsType == kObject) {
              final arrayName = getValidatedClassName(ref.getUnformattedRef());
              final itemClassName = '$arrayName\$Item${options.modelPostfix}';

              results.add(itemClassName);
            }
          }
        }

        if (schema == null || schema.type != kObject) {
          continue;
        }

        results.add(ref.getRef() + options.modelPostfix);
      }
    }

    if (request.requestBody != null) {
      final refs = [request.requestBody?.ref, request.requestBody?.content?.schema?.ref];

      final ref = refs.firstWhereOrNull((element) => element?.isNotEmpty == true) ?? '';

      final refName = ref.getUnformattedRef();

      final schema = root.allSchemas[refName] ?? root.allSchemas['$refName\$RequestBody'];

      if (schema?.type == kArray && schema?.items?.ref.isNotEmpty == true) {
        final ref = schema!.items!.ref;
        final itemSchema = root.allSchemas[ref.getUnformattedRef()];

        if (_hasModelClass(itemSchema)) {
          final itemType = getValidatedClassName(ref.getUnformattedRef()) + options.modelPostfix;
          results.add(itemType);
        }
      }
    }

    //Models from responses
    final successResponses = getSuccessedResponses(responses: request.responses);
    for (final successResponse in successResponses) {
      results.addAll(_getResponseModels(root, successResponse, response));
    }

    // With result_per_status the bodies of the other responses are decoded
    // too. Their objects declared in place have no class.
    for (final variant in result?.variants ?? <ResultVariant>[]) {
      final swaggerResponse = request.responses[variant.status];

      if (swaggerResponse == null ||
          _hasInlineObject(swaggerResponse) ||
          variant.valueType == _decodedObject ||
          variant.valueType == _decodedList) {
        continue;
      }

      final body = _sharedResponse(swaggerResponse, root) ?? swaggerResponse;
      results.addAll(_getResponseModels(root, body, variant.valueType));
    }

    return results.where((element) => _isValidModelName(element)).toList();
  }

  /// Models to register for decoding the body of [swaggerResponse] as
  /// [response], the name of its type.
  List<String> _getResponseModels(
    SwaggerRoot root,
    SwaggerResponse swaggerResponse,
    String response,
  ) {
    final results = <String>[];
    final responseRef = swaggerResponse.anyRef;

    if (responseRef.isNotEmpty) {
      final schema = root.allSchemas[responseRef.getUnformattedRef()];

      if (schema?.type == kArray) {
        if (schema?.items?.ref.isNotEmpty == true) {
          final ref = schema!.items!.ref;
          final itemSchema = root.allSchemas[ref.getUnformattedRef()];

          if (_hasModelClass(itemSchema)) {
            final itemType = getValidatedClassName(ref.getUnformattedRef()) + options.modelPostfix;
            results.add(itemType);
          }
        } else {
          final itemsType = schema?.items?.type;

          // Only an array of objects gets an item class, `<array name>$Item`.
          if (itemsType == kObject) {
            // The item class is named after the array, not after the
            // response type, which can have the postfix.
            final arrayName = getValidatedClassName(responseRef.getUnformattedRef());
            final itemClassName = '$arrayName\$Item${options.modelPostfix}';

            results.add(itemClassName);
          }
        }
      } else {
        if (!response.startsWith('$kMap<')) {
          final neededResponse = response.removeListOrStream();

          if (!kBasicTypes.contains(neededResponse) && neededResponse != kDynamic) {
            results.add(getValidatedClassName(neededResponse));
          }
        }
      }
    } else if (swaggerResponse.schema?.properties.isNotEmpty == true) {
      results.add(response);
    } else if (swaggerResponse.content?.schema?.properties.isNotEmpty == true) {
      results.add(response);
    } else if (swaggerResponse.content?.schema?.items?.properties.isNotEmpty == true) {
      final itemClassName = '$response\$Item${options.modelPostfix}';

      results.add(itemClassName);
    } else if (swaggerResponse.content?.schema?.allOf.isNotEmpty == true &&
        swaggerResponse.content?.schema?.title.isNotEmpty == true) {
      results.add(response);
    }

    return results;
  }

  bool _isValidModelName(String modelName) {
    if (modelName.isEmpty || kBasicTypes.contains(modelName) || modelName.startsWith('$kMap<')) {
      return false;
    }
    return true;
  }

  /// Whether the models generator writes a class for [schema]. Enums, basic
  /// types such as `string` and arrays get none, so no `fromJsonFactory`
  /// either. A reference to a missing schema is registered as before.
  bool _hasModelClass(SwaggerSchema? schema) {
    if (schema == null) {
      return true;
    }

    return schema.enumValues.isEmpty &&
        !kBasicSwaggerTypes.contains(schema.type) &&
        schema.type != kArray;
  }

  Method _getPrivateMethod(Method method) {
    final parameters = method.optionalParameters.map((p) {
      Parameter result = p;

      if (p.type!.symbol!.startsWith('enums.')) {
        if (p.annotations.any((p0) => p0.code.toString().contains('symbol=Body'))) {
          result = result.copyWith(type: Reference('dynamic'));
        } else {
          result = result.copyWith(type: Reference('String?'));
        }
      }

      // Header values with a serialization are converted later.
      if (p.annotations.first.code.toString().contains('symbol=Header') &&
          serializationOf(p) == null) {
        if (p.type?.symbol?.startsWith('List<') == true) {
          result = result.copyWith(type: Reference('Iterable<String>?'));
        }
        result = result.copyWith(type: Reference('String?'));
      }

      if (p.type!.symbol!.startsWith('List')) {
        final listType = p.type!.symbol!.removeListOrStream();

        if (listType.startsWith('enums.')) {
          if (p.annotations.any((p0) => p0.code.toString().contains('symbol=Body'))) {
            result = result.copyWith(type: Reference('dynamic'));
          } else {
            result = result.copyWith(type: Reference('List<Object?>?'));
          }
        }
      }

      return result;
    });

    return Method(
      (m) => m
        ..optionalParameters.addAll(parameters)
        ..docs.addAll(method.docs)
        ..name = '_${method.name}'
        ..annotations.addAll(method.annotations)
        ..returns = method.returns,
    );
  }

  /// [arguments] of the call of the private method, by default every
  /// parameter is passed with [_publicArgumentValue].
  ///
  /// With a [result] (`result_per_status`) the method returns it.
  Method _getPublicMethod(
    Method method,
    List<String> allModels,
    bool isDeprecated, {
    Iterable<String>? arguments,
    OperationResult? result,
  }) {
    final parameters = method.optionalParameters.map(
      (p) => p.copyWith(annotations: [], defaultTo: _parameterDefaultOf(p)),
    );

    return Method(
      (m) => m
        ..optionalParameters.addAll(parameters)
        ..docs.addAll(method.docs)
        ..name = method.name
        ..returns = result == null ? method.returns : Reference('Future<${result.name}>')
        ..modifier = result == null ? null : MethodModifier.async
        ..annotations.addAll([if (isDeprecated) refer('deprecated')])
        ..body = _generatePublicMethodCode(
          method.optionalParameters,
          method.name!,
          allModels,
          arguments: arguments,
          result: result,
        ),
    );
  }

  /// The spec default of [p] (`use_parameter_default_values`), `null` when
  /// it has none.
  Code? _parameterDefaultOf(Parameter p) {
    final annotation = p.annotations.firstOrNull;

    return annotation == null ? null : _parameterDefaults[annotation];
  }

  /// Value of the public parameter [p] passed to the private method.
  String _publicArgumentValue(Parameter p) {
    if (p.type!.symbol!.startsWith('enums.')) {
      return '${p.name}?.value?.toString()';
    }

    // Header values with a serialization are joined by a run-time helper.
    if (p.annotations.firstOrNull?.code.toString().contains('symbol=Header') == true &&
        serializationOf(p) == null) {
      if (p.type?.symbol?.startsWith('List<') == true) {
        return '${p.name}?.map((e) => e.toString())';
      }
      return '${p.name}?.toString()';
    }

    if (p.type!.symbol!.startsWith('List<enums.')) {
      final typeName = p.type!.symbol!;
      final name = typeName.substring(11, typeName.length - 2).camelCase;

      // The ListToJson functions return an empty list for null. A parameter
      // with a serialization must stay null, or an optional header or cookie
      // would be sent with an empty value.
      if (serializationOf(p) != null) {
        return '${p.name} == null ? null : ${name}ListToJson(${p.name})';
      }

      return '${name}ListToJson(${p.name})';
    }

    return p.name;
  }

  Code _generatePublicMethodCode(
    Iterable<Parameter> parameters,
    String publicMethodName,
    List<String> allModels, {
    Iterable<String>? arguments,
    OperationResult? result,
  }) {
    final parametersListString =
        (arguments ?? parameters.map((p) => '${p.name} : ${_publicArgumentValue(p)}')).join(', ');

    var allModelsString = '';

    allModels.toSet().forEach((model) {
      final validatedName = getValidatedClassName(model);
      final factory = _typedMapNames.contains(validatedName)
          ? '${validatedName.camelCase}FromJson'
          : '$validatedName.fromJsonFactory';
      allModelsString += 'generatedMapping.putIfAbsent($validatedName, () => $factory);\n';
    });

    if (result != null) {
      return Code('''
$allModelsString
final \$response = await _$publicMethodName($parametersListString);

${result.switchCode()}''');
    }

    return Code('$allModelsString\nreturn _$publicMethodName($parametersListString);');
  }

  List<Expression> _getMethodAnnotation({
    required String requestType,
    required String path,
    required bool hasOptionalBody,
    required bool isMultipart,
    required bool isUrlencoded,
    required bool isDeprecated,
    required bool includeNullQueryVars,
  }) {
    return [
      if (isDeprecated) refer('deprecated'),
      refer(requestType.toUpperCase()).call([], {
        // chopper_generator copies the path into a string literal of its own
        // without escaping it, so a `$` (as in the OData path `/$count`) must
        // reach it as `\$`.
        kPath: literalString(path.replaceAll(r'$', r'\\\$')),
        if (hasOptionalBody && !isUrlencoded) 'optionalBody': refer(true.toString()),
        if (isUrlencoded) 'headers': refer('{contentTypeKey: formEncodedHeaders}'),
        if (includeNullQueryVars) kIncludeNullQueryVars: refer(true.toString()),
      }),
      if (isUrlencoded)
        refer(
          kFactoryConverter.pascalCase,
        ).call([], {'request': refer('FormUrlEncodedConverter.requestFactory')}),
      if (isMultipart) refer(kMultipart.pascalCase).call([], {}),
    ];
  }

  String _getCommentsForMethod({
    required String methodDescription,
    required List<SwaggerRequestParameter> parameters,
    required Map<String, SwaggerRequestParameter> componentsParameters,
  }) {
    final parametersComments = parameters.map(
      (SwaggerRequestParameter parameter) =>
          _createSummaryParameters(parameter, componentsParameters),
    );

    // A carriage return alone would end the comment line as well.
    final formattedDescription = methodDescription
        .replaceAll(RegExp(r'\r(?!\n)'), '\n')
        .split('\n')
        .join('\n///');

    return [
      '///$formattedDescription',
      ...parametersComments,
    ].where((String element) => element.isNotEmpty).join('\n');
  }

  String _createSummaryParameters(
    SwaggerRequestParameter parameter,
    Map<String, SwaggerRequestParameter> componentsParameters,
  ) {
    final neededParameter = componentsParameters[parameter.ref.getUnformattedRef()] ?? parameter;

    if (neededParameter.inParameter == kHeader && options.ignoreHeaders) {
      return '';
    }

    final description = [neededParameter.description, neededParameter.schema?.description]
        .firstWhere((element) => element?.isNotEmpty == true, orElse: () => '')!
        .replaceAll(RegExp(r'\n|\r|\t'), ' ');

    return '///@param ${neededParameter.name} $description';
  }

  Expression _getParameterAnnotation(SwaggerRequestParameter parameter) {
    switch (parameter.inParameter) {
      case kFormData:
        return refer(kField).call([literalString(parameter.name.replaceAll('\$', ''))]);
      case kBody:
        return refer(kBody.pascalCase).call([]);
      default:
        //https://github.com/lejard-h/chopper/issues/295
        return refer(
          parameter.inParameter.pascalCase,
        ).call([literalString(parameter.name.replaceAll('\$', ''))]);
    }
  }

  String _getEnumParameterTypeName({
    required String parameterName,
    required String path,
    required String requestType,
  }) {
    final pathString = path
        .split('/')
        .map((e) => e.replaceAll('}', '').replaceAll('{', '').pascalCase)
        .join();

    final result = getValidatedClassName('$pathString ${requestType.pascalCase} $parameterName');

    return result.asEnum();
  }

  bool _isEnumRefParameter(SwaggerRequestParameter parameter, SwaggerRoot root) {
    final schemas = root.components?.schemas ?? {};
    schemas.addAll(root.definitions);

    final refs = [
      parameter.schema?.items?.ref.getUnformattedRef(),
      parameter.schema?.ref.getUnformattedRef(),
      parameter.items?.ref.getUnformattedRef(),
    ];
    final schema = schemas[refs.firstWhereOrNull((ref) => ref?.isNotEmpty == true)];

    if (schema == null) {
      return false;
    }

    if (schema.type == kString && schema.enumValues.isNotEmpty) {
      return true;
    }

    return false;
  }

  String _getParameterTypeName({
    required SwaggerRequestParameter parameter,
    required String path,
    required String requestType,
    required String modelPostfix,
    required SwaggerRoot root,
    required List<EnumModel> allEnums,
    required Map<String, SwaggerRequestParameter> definedParameters,
  }) {
    final format = parameter.format ?? parameter.schema?.format ?? '';

    if (parameter.items?.enumValues.isNotEmpty == true ||
        parameter.schema?.enumValues.isNotEmpty == true ||
        parameter.enumValues.isNotEmpty) {
      if (definedParameters.containsValue(parameter)) {
        final neededKey =
            definedParameters.entries.firstWhereOrNull((e) => e.value == parameter)?.key ?? '';
        return getValidatedClassName(neededKey).asEnum();
      }

      if (parameter.type == kArray || parameter.schema?.type == kArray) {
        final result = _getEnumParameterTypeName(
          parameterName: parameter.name,
          path: path,
          requestType: requestType,
        );

        return result.asList();
      }

      return _getEnumParameterTypeName(
        parameterName: parameter.name,
        path: path,
        requestType: requestType,
      );
    } else if (parameter.items?.type.isNotEmpty == true) {
      return _mapParameterName(parameter.items!.type, format, modelPostfix).asList();
    } else if (parameter.items?.hasRef == true) {
      if (_isEnumRefParameter(parameter, root)) {
        return parameter.items!.ref.getRef().asEnum();
      }
      return _mapParameterName(parameter.items!.ref.getRef(), format, modelPostfix).asList();
    } else if (parameter.schema?.items?.hasRef == true) {
      if (_isEnumRefParameter(parameter, root)) {
        return parameter.schema!.items!.ref.getRef().asEnum().asList().makeNullable();
      }

      var className = parameter.schema!.items!.ref.getRef();

      if (allEnums.any((e) => e.name == className)) {
        className = 'enums.$className';
      }

      return (className + modelPostfix).asList();
    } else if (parameter.schema?.hasRef == true) {
      if (_isEnumRefParameter(parameter, root)) {
        return parameter.schema!.ref.getRef().asEnum();
      }

      if (_isEnumRef(parameter.schema!.ref.getUnformattedRef(), root)) {
        return parameter.schema!.ref.getRef().asEnum();
      }

      if (parameter.schema!.items != null || parameter.schema!.type == kArray) {
        return (parameter.schema!.ref.getRef() + modelPostfix).asList();
      }

      final ref = parameter.schema?.ref;

      if (ref != null) {
        final neededSchema = root.allSchemas[ref.getUnformattedRef()];

        if (neededSchema?.type != 'object' && kBasicTypesMap.containsKey(neededSchema?.type)) {
          return kBasicTypesMap[neededSchema?.type]!;
        }
      }

      return (parameter.schema!.ref.getRef() + modelPostfix);
    } else if (parameter.schema?.type == kArray &&
        parameter.schema?.items?.type.isNotEmpty == true) {
      return _mapParameterName(parameter.schema!.items!.type, format, '').asList();
    } else if (parameter.schema?.anyOf.firstOrNull?.type.isNotEmpty == true) {
      return _mapParameterName(parameter.schema!.anyOf.first.type, format, '');
    }

    if (parameter.type.isNotEmpty) {
      return _mapParameterName(parameter.type, format, modelPostfix);
    }

    if (parameter.schema?.type.isNotEmpty == true) {
      if (parameter.schema?.format == kDateTimeFormat) {
        return kDateTimeType;
      }

      return _mapParameterName(parameter.schema!.type, format, modelPostfix);
    }

    return kObject.pascalCase;
  }

  String _mapParameterName(String name, String format, String modelPostfix) {
    if (name == kString && format == kDateTimeFormat) {
      return kDateTimeType;
    }

    if (name == kArray) {
      return 'List?';
    }

    final result = kBasicTypesMap[name] ?? '';

    if (result.isEmpty) {
      return kDynamic;
    }

    return result;
  }

  List<Parameter> _getAllParameters({
    required SwaggerRequest swaggerRequest,
    required bool ignoreHeaders,
    required String path,
    required String requestType,
    required String modelPostfix,
    required SwaggerRoot root,
    required SwaggerPath swaggerPath,
    required List<EnumModel> allEnums,
  }) {
    final definedParameters = <String, SwaggerRequestParameter>{};
    definedParameters.addAll(root.parameters);
    definedParameters.addAll(root.components?.parameters ?? {});

    // Only the operation's own security adds parameters. The global security
    // would add new parameters to methods that existing users already call.
    final securityParameters = (swaggerRequest.security ?? [])
        .map((e) => root.securityDefinitions[e])
        .nonNulls;

    final additionalHeaders = options.additionalHeaders.map(
      (e) => SwaggerRequestParameter(inParameter: 'header', name: e, type: 'String'),
    );

    final parameters = [
      ...swaggerRequest.parameters,
      ...swaggerPath.parameters,
      ...securityParameters,
      ...additionalHeaders,
    ].map((par) => definedParameters[par.ref.split('/').last] ?? par).toList();

    final schemas = root.allSchemas;

    final result = parameters
        .where((swaggerParameter) => ignoreHeaders ? swaggerParameter.inParameter != kHeader : true)
        .where((swaggerParameter) => swaggerParameter.inParameter.isNotEmpty)
        .map((swaggerParameter) {
          final isRequired =
              swaggerParameter.isRequired &&
              _getHeaderDefaultValue(swaggerParameter) == null &&
              swaggerParameter.inParameter != kHeader;

          // Cookie parameters, `style` / `explode` and `collectionFormat`.
          final annotation = _getParameterAnnotation(swaggerParameter);
          final serialization = ParameterSerialization.resolve(swaggerParameter, schemas);

          if (serialization != null) {
            parameterSerializations[annotation] = serialization;
          }

          var typeName = _getParameterTypeName(
            parameter: swaggerParameter,
            path: path,
            requestType: requestType,
            definedParameters: definedParameters,
            modelPostfix: modelPostfix,
            allEnums: allEnums,
            root: root,
          );

          if (serialization?.isInlineObject == true) {
            typeName = 'Map<String, dynamic>';
          }

          final defaultValue = _getParameterDefaultValue(
            swaggerParameter,
            typeName,
            root,
            allEnums,
          );

          if (defaultValue != null) {
            _parameterDefaults[annotation] = defaultValue;
          }

          return Parameter(
            (p) => p
              ..name = swaggerParameter.name.asParameterName()
              ..named = true
              ..required = isRequired
              ..type = Reference(typeName.makeNullable())
              ..named = true
              ..annotations.add(annotation)
              ..defaultTo = _getHeaderDefaultValue(swaggerParameter),
          );
        })
        .toList();

    final requestBody = swaggerRequest.requestBody;

    if (requestBody != null) {
      // MULTIPART REQUESTS
      if (requestBody.content?.isMultipart == true) {
        var schema = requestBody.content?.schema;

        if (schema?.ref.isNotEmpty == true) {
          schema = root.allSchemas[schema?.ref.getUnformattedRef()];
        }

        // in case a scheme for the request is defined, we use only one param const kBody and the type of this param will be the scheme as class.
        if (requestBody.content?.schema?.ref.isNotEmpty == true) {
          result.add(
            Parameter(
              (p) => p
                ..name = kBody
                ..named = true
                ..required = true
                ..type = Reference(
                  getValidatedClassName(
                    requestBody.content!.schema!.ref.getRef(),
                  ).withPostfix(modelPostfix),
                )
                ..named = true
                ..annotations.add(refer(kPart.pascalCase).call([])),
            ),
          );

          // early return
          return result.distinctParameters();
        }

        if (schema?.properties.isEmpty == true) {
          result.add(
            Parameter(
              (p) => p
                ..name = 'file'
                ..named = true
                ..required = true
                ..type = Reference(options.multipartFileType)
                ..named = true
                ..annotations.add(refer(kPartFile.pascalCase).call([])),
            ),
          );
        }

        // otherwise no request scheme is defined, we provide every param as a separate param.
        schema?.properties.forEach((key, value) {
          isBinary(SwaggerSchema? value) =>
              (value?.type == 'string' && value?.format == 'binary') || value?.type == 'file';
          if ((isBinary(value) || value.type == 'array' && isBinary(value.items))) {
            final isRequired = value.type == 'array' || schema!.required.contains(key);
            String typeRef = isRequired
                ? options.multipartFileType
                : options.multipartFileType.makeNullable();

            if (value.type == 'array') {
              typeRef = 'List<$typeRef>';
            }

            result.add(
              Parameter(
                (p) => p
                  ..name = key
                  ..named = true
                  ..required = isRequired
                  ..type = Reference(typeRef)
                  ..annotations.add(refer(kPartFile.pascalCase).call([])),
              ),
            );
          } else {
            final typeName = _mapParameterName(value.type, value.format, modelPostfix);

            result.add(
              Parameter(
                (p) => p
                  ..name = SwaggerModelsGenerator.getValidatedParameterName(key)
                  ..named = true
                  ..required = schema!.required.contains(key)
                  ..type = Reference(typeName.makeNullable())
                  ..named = true
                  ..annotations.add(refer(kPart.pascalCase).call([literalString(key)])),
              ),
            );
          }
        });

        return result.distinctParameters();
      }

      // URLENCODED REQUESTS
      if (requestBody.content?.isUrlencoded == true) {
        var schema = requestBody.content?.schema;

        if (schema?.ref.isNotEmpty == true) {
          schema = root.allSchemas[schema?.ref.getUnformattedRef()];
        }

        // in case a scheme for the request is defined, we use only one param const kBody and the type of this param will be the scheme as class.
        result.add(
          Parameter(
            (p) => p
              ..name = kBody
              ..named = true
              ..required = true
              ..type = Reference(options.urlencodedFileType)
              ..named = true
              ..annotations.add(refer(kBody.pascalCase).call([])),
          ),
        );

        // early return
        return result.distinctParameters();
      }

      // OTHER REQUESTS EXCEPT MULTIPART
      var typeName = '';

      if (requestBody.hasRef) {
        final ref = requestBody.ref;
        typeName = ref.getRef();

        if (root.components?.requestBodies.containsKey(ref.getUnformattedRef()) == true) {
          typeName = getValidatedClassName('${ref.getUnformattedRef()}\$RequestBody');
        }

        final requestBodyRef = root.components?.requestBodies[ref.getRef()]?.ref ?? '';

        if (requestBodyRef.isNotEmpty) {
          typeName = requestBodyRef.getRef();
        }

        typeName = getValidatedClassName(typeName);
      }

      final schema = requestBody.content?.schema;

      if (schema != null) {
        if (schema.oneOf.length == 1) {
          final oneOfRef = schema.oneOf.first.ref.getUnformattedRef();
          typeName = getValidatedClassName(oneOfRef);
        } else if (schema.format == kBinary || schema.oneOf.isNotEmpty) {
          typeName = kObject.pascalCase;
        } else if (schema.items?.type.isNotEmpty == true) {
          typeName = _mapParameterName(
            schema.items!.type,
            schema.items!.format,
            options.modelPostfix,
          ).asList();
        } else if (schema.allOf.length == 1 && schema.allOf.first.ref.isNotEmpty) {
          typeName = getValidatedClassName(schema.allOf.first.ref.getRef());
        } else {
          typeName = _getRequestBodyTypeName(
            schema: schema,
            modelPostfix: options.modelPostfix,
            root: root,
            requestPath: path + requestType.pascalCase,
          );
        }
      }

      result.add(
        Parameter(
          (p) => p
            ..name = kBody
            ..named = true
            ..required = true
            ..type = Reference((typeName.isNotEmpty ? typeName : kObject.pascalCase).makeNullable())
            ..named = true
            ..annotations.add(refer(kBody.pascalCase).call([])),
        ),
      );
    }

    return result.distinctParameters();
  }

  bool _isBasicTypeRef(String ref, SwaggerRoot root) {
    final schemas = _getAllReusableObjects(root);

    final neededSchema = schemas[ref.getUnformattedRef()];

    if (neededSchema == null) {
      return false;
    }

    return kBasicTypes.contains(neededSchema.type);
  }

  bool _isEnumRef(String ref, SwaggerRoot root) {
    final schemas = root.components?.schemas ?? <String, SwaggerSchema>{};
    schemas.addAll(root.definitions);

    final neededSchemaKey = schemas.keys.firstWhereOrNull((key) => key.getRef() == ref.getRef());

    if (neededSchemaKey == null) {
      return false;
    }

    final neededSchema = schemas[neededSchemaKey]!;

    if ((neededSchema.type == kString || neededSchema.type == kInteger) &&
        neededSchema.enumValues.isNotEmpty) {
      return true;
    }

    return false;
  }

  String _getRequestBodyTypeName({
    required SwaggerSchema schema,
    required String modelPostfix,
    required SwaggerRoot root,
    required String requestPath,
  }) {
    if (schema.type.isNotEmpty) {
      if (schema.type == kArray) {
        final ref = schema.items?.ref.getRef() ?? '';

        if (_isEnumRef(ref, root)) {
          return ref.asEnum().asList();
        }

        if (_isBasicTypeRef(ref, root)) {
          return kObject.pascalCase;
        }

        if (ref.isNotEmpty) {
          return getValidatedClassName(ref.withPostfix(modelPostfix)).asList();
        }

        return '';
      } else if (schema.type == kObject) {
        if (schema.properties.isNotEmpty) {
          return getValidatedClassName('$requestPath\$$kRequestBody');
        }

        return kObject.pascalCase;
      }

      return kBasicTypesMap[schema.type] ?? schema.type;
    }

    if (schema.hasRef) {
      if (_isEnumRef(schema.ref, root)) {
        return schema.ref.getRef().asEnum();
      }

      if (_isBasicTypeRef(schema.ref, root)) {
        return kObject.pascalCase;
      }

      return getValidatedClassName(schema.ref.getRef().withPostfix(modelPostfix));
    }

    return '';
  }

  Code? _getHeaderDefaultValue(SwaggerRequestParameter swaggerParameter) {
    final overridenValue = options.defaultHeaderValuesMap.firstWhereOrNull(
      (map) => map.headerName.toLowerCase() == swaggerParameter.name.toLowerCase(),
    );

    if (overridenValue != null) {
      return Code('\'${overridenValue.defaultValue}\'');
    }

    return null;
  }

  /// The spec `default` of [parameter] as a constant of [typeName], `null`
  /// when `use_parameter_default_values` is off or there is no such constant.
  Code? _getParameterDefaultValue(
    SwaggerRequestParameter parameter,
    String typeName,
    SwaggerRoot root,
    List<EnumModel> allEnums,
  ) {
    // Required parameters are left alone: a required Dart parameter can not
    // have a default. A default_header_values_map value is the default already.
    if (!options.useParameterDefaultValues ||
        parameter.isRequired ||
        parameter.inParameter == kBody ||
        _getHeaderDefaultValue(parameter) != null) {
      return null;
    }

    final schema = parameter.schema;
    final value =
        parameter.defaultValue ??
        schema?.defaultValue ??
        root.allSchemas[schema?.ref.getUnformattedRef()]?.defaultValue;

    final literal = _defaultLiteral(typeName.replaceAll('?', ''), value, allEnums);

    return literal == null ? null : Code(literal);
  }

  /// Constant of the type [typeName] for the spec default [value], `null`
  /// when the value does not fit the type or the type has no constants.
  String? _defaultLiteral(String typeName, Object? value, List<EnumModel> allEnums) {
    if (typeName.startsWith('List<') && value is List) {
      final itemType = typeName.substring(5, typeName.length - 1);
      final items = value.map((item) => _defaultLiteral(itemType, item, allEnums)).toList();

      return items.contains(null) ? null : 'const <$itemType>[${items.join(', ')}]';
    }

    // `null` means no default, also for an enum with a `null` member.
    if (typeName.startsWith('enums.') && value != null) {
      final enumModel = allEnums.firstWhereOrNull((e) => e.name == typeName.substring(6));
      final fieldName = enumModel?.fieldName('$value');

      return fieldName == null ? null : '$typeName.$fieldName';
    }

    return switch (typeName) {
      'String' when value is String => ParameterSerialization.dartString(value),
      'int' when value is int => '$value',
      'num' when value is num => '$value',
      'bool' when value is bool => '$value',
      _ => null,
    };
  }

  String _getRequestMethodName({
    required SwaggerRequest swaggerRequest,
    required String path,
    required String requestType,
  }) {
    String methodName;
    if (options.usePathForRequestNames || swaggerRequest.operationId.isEmpty) {
      methodName = generateRequestName(path, requestType);
    } else {
      methodName = swaggerRequest.operationId;
    }

    return methodName;
  }

  static List<SwaggerResponse> getSuccessedResponses({
    required Map<String, SwaggerResponse> responses,
  }) {
    return responses.entries
        .where((responseEntry) {
          final code = int.tryParse(responseEntry.key) ?? 0;

          return code ~/ 100 == 2 || successDescriptions.contains(responseEntry.value.description);
        })
        .map((e) => e.value)
        .toList();
  }

  String _getResponseModelName({
    required String path,
    required String methodName,
    required String modelPostfix,
  }) {
    return '${methodName.pascalCase}\$$kResponse$modelPostfix';
  }

  String? _getReturnTypeFromType(SwaggerResponse swaggerResponse, String modelPostfix) {
    final responseType = swaggerResponse.schema?.type ?? '';
    if (responseType.isEmpty) {
      return null;
    }

    if (responseType == kArray) {
      final itemsOriginalRef = swaggerResponse.schema?.items?.originalRef;
      final itemsType = swaggerResponse.schema?.items?.type;
      final itemsRef = swaggerResponse.schema?.items?.ref.getRef();

      final arrayType = [
        itemsRef,
        itemsOriginalRef,
        itemsType,
        kObject,
      ].firstWhere((element) => element?.isNotEmpty == true)!;

      final mappedArrayType = kBasicTypesMap[arrayType];

      if (mappedArrayType == null) {
        return null;
      }

      // Arrays of `object` and arrays without an item type keep their
      // `List<dynamic>`: user code may call members on the items.
      if (arrayType == kString) {
        return mappedArrayType.asList();
      }

      return _mapParameterName(mappedArrayType, '', modelPostfix).asList();
    }

    return kBasicTypesMap[responseType] ?? responseType + modelPostfix;
  }

  String? _getReturnTypeFromSchema(
    SwaggerResponse swaggerResponse,
    String modelPostfix,
    SwaggerRoot root,
  ) {
    final listRef = swaggerResponse.schema?.items?.ref ?? '';

    if (listRef.isNotEmpty) {
      return _basicItemType(listRef, root)?.asList() ?? (listRef.getRef() + modelPostfix).asList();
    }

    final ref = swaggerResponse.schema?.ref ?? swaggerResponse.ref;

    if (ref.isNotEmpty) {
      final allReusableObjects = _getAllReusableObjects(root);
      final neededResponse = allReusableObjects[ref.getUnformattedRef()];

      if (neededResponse == null) {
        return kObject.pascalCase;
      }

      if (neededResponse.ref.isNotEmpty) {
        return kObject.pascalCase;
      }

      if (kBasicTypes.contains(neededResponse.type)) {
        return kBasicTypesMap[neededResponse.type]!;
      }

      if (neededResponse.oneOf.isNotEmpty && !neededResponse.isUnion) {
        return kObject.pascalCase;
      }

      if (ref.contains('/responses/')) {
        return getValidatedClassName('${ref.getRef()}\$$kResponse$modelPostfix');
      }

      final typeName = getValidatedClassName(ref.getRef() + modelPostfix);
      _rememberListItemType(typeName, ref, root);

      return typeName;
    }

    return null;
  }

  /// `String` for a `string` schema or a `string` enum (`int` for `integer`
  /// and so on), `null` for other schemas. Lists of them hold their JSON
  /// values, they have no class.
  String? _basicItemType(String ref, SwaggerRoot root) {
    final schema = root.allSchemas[ref.getUnformattedRef()];

    if (schema == null) {
      return null;
    }

    if (schema.enumValues.isEmpty && !kBasicSwaggerTypes.contains(schema.type)) {
      return null;
    }

    return kBasicTypesMap[schema.type] ?? kObject.pascalCase;
  }

  /// Puts the item type of [typeName] into [_listItemTypes] when [ref] is
  /// an array schema. The items are typed as in its typedef, which the
  /// models generator writes as `List<Tag>`, `List<Rows$Item>`,
  /// `List<String>` or `List<Object>`.
  void _rememberListItemType(String typeName, String ref, SwaggerRoot root) {
    final schema = root.allSchemas[ref.getUnformattedRef()];

    if (schema == null || schema.type != kArray) {
      return;
    }

    final itemsRef = schema.items?.ref ?? '';

    if (itemsRef.isNotEmpty) {
      _listItemTypes[typeName] =
          _basicItemType(itemsRef, root) ??
          getValidatedClassName(itemsRef.getUnformattedRef()) + options.modelPostfix;
    } else if (schema.items?.type == kObject) {
      final arrayName = getValidatedClassName(ref.getUnformattedRef());
      _listItemTypes[typeName] = '$arrayName\$Item${options.modelPostfix}';
    } else {
      _listItemTypes[typeName] = kObject.pascalCase;
    }
  }

  Map<String, SwaggerSchema> _getAllReusableObjects(SwaggerRoot root) {
    final results = <String, SwaggerSchema>{};
    results.addAll(root.definitions);
    results.addAll(root.components?.schemas ?? {});
    results.addAll(root.components?.responses ?? {});
    results.addAll(root.components?.requestBodies ?? {});

    return results;
  }

  String? _getReturnTypeFromOriginalRef(SwaggerResponse swaggerResponse, String modelPostfix) {
    if (swaggerResponse.schema?.hasOriginalRef == true) {
      return swaggerResponse.schema!.originalRef + modelPostfix;
    }

    return null;
  }

  String? _getReturnTypeFromContent({
    required SwaggerResponse swaggerResponse,
    required String modelPostfix,
    required SwaggerRoot swaggerRoot,
    required String requestName,
    required String path,
    required String method,
  }) {
    final content = swaggerResponse.content;

    if (content == null) {
      return null;
    }

    if (content.hasRef) {
      final ref = content.ref;
      final type = ref.getRef().withPostfix(modelPostfix);
      return kBasicTypesMap[type] ?? type;
    }

    final contentSchema = content.schema;

    if (contentSchema != null &&
        contentSchema.allOf.isNotEmpty == true &&
        contentSchema.title.isNotEmpty) {
      return contentSchema.title;
    }

    final schemaRef = content.schema?.ref ?? '';
    if (schemaRef.isNotEmpty) {
      final allRefs = _getAllReusableObjects(swaggerRoot);
      final neededSchema = allRefs[schemaRef.getUnformattedRef()];

      if (neededSchema == null) {
        return kObject.pascalCase;
      }

      if (kBasicTypes.contains(neededSchema.type)) {
        return kObject.pascalCase;
      }

      var typeName = getValidatedClassName(schemaRef.getRef()).withPostfix(modelPostfix);

      if (neededSchema.isNullable == true) {
        typeName = typeName.makeNullable();
      }

      _rememberListItemType(typeName, schemaRef, swaggerRoot);

      return typeName;
    }

    final responseType = content.responseType;

    if (responseType.isNotEmpty) {
      if (responseType == kArray) {
        final originalRef = swaggerResponse.schema?.items?.originalRef ?? '';

        if (originalRef.isNotEmpty) {
          return kBasicTypesMap[originalRef]?.asList();
        }
      }
    }

    final itemsRef = content.items?.ref ?? '';
    if (itemsRef.isNotEmpty) {
      return kBasicTypesMap[itemsRef]?.withPostfix(modelPostfix).asList();
    }

    final schemaItemsRef = content.schema?.items?.ref ?? '';
    if (schemaItemsRef.isNotEmpty) {
      final basicItemType = _basicItemType(schemaItemsRef, swaggerRoot);

      if (basicItemType != null) {
        return basicItemType.asList();
      }

      final result = getValidatedClassName(
        schemaItemsRef.getRef(),
      ).withPostfix(modelPostfix).asList();

      return result;
    }

    if (content.schema?.type == kArray) {
      final itemsType = content.schema?.items?.type ?? '';
      final itemsFormat = content.schema?.items?.format ?? '';

      if (itemsType == kArray && content.schema?.items?.items?.ref != null) {
        final itemsItemsType =
            content.schema?.items?.items?.ref.getRef() ??
            content.schema?.items?.items?.type ??
            kObject;

        return itemsItemsType.asList().asList();
      } else if (content.schema?.items?.properties.isNotEmpty == true) {
        final requestText = requestName.pascalCase;

        final typeName = getValidatedClassName('$requestText\$Response');
        return typeName;
      } else if (itemsType.isNotEmpty) {
        final parameterType = _mapParameterName(itemsType, itemsFormat, '');
        return parameterType.asList();
      }
    }

    final contentSchemaType = content.schema?.type ?? '';
    if (contentSchemaType.isNotEmpty == true) {
      if (contentSchemaType == 'string' && content.schema?.format == kDateTimeFormat) {
        return kDateTimeType;
      }

      if (content.schema?.properties.isNotEmpty == true) {
        final pathText = path.split('/').map((e) => e.pascalCase).join();
        final requestText = method.pascalCase;

        return getValidatedClassName('$pathText$requestText\$Response');
      }

      return kBasicTypesMap[contentSchemaType];
    }

    if (responseType.isEmpty) {
      return '';
    }

    return kBasicTypesMap[responseType] ?? responseType + modelPostfix;
  }

  String _getReturnTypeName({
    required Map<String, SwaggerResponse> responses,
    required Map<String, ResponseOverrideValueMap> overridenResponses,
    required String path,
    required String methodName,
    required String modelPostfix,
    required SwaggerRoot swaggerRoot,
    required String method,
  }) {
    if (overridenResponses.containsKey(path)) {
      return overridenResponses[path]!.overriddenValue;
    }

    final neededResponse = _getReturnTypeResponse(responses);

    if (neededResponse == null) {
      return '';
    }

    return _getResponseTypeName(
      neededResponse,
      path: path,
      methodName: methodName,
      modelPostfix: modelPostfix,
      swaggerRoot: swaggerRoot,
      method: method,
    );
  }

  /// The response that gives a method its return type: the only success
  /// response, or the first one with `generate_first_succeed_response`.
  SwaggerResponse? _getReturnTypeResponse(Map<String, SwaggerResponse> responses) {
    final neededResponses = getSuccessedResponses(responses: responses);

    if (neededResponses.length > 1 && !options.generateFirstSucceedResponse) {
      return null;
    }

    return neededResponses.firstOrNull;
  }

  /// Type of the body of [neededResponse], empty when it has none.
  String _getResponseTypeName(
    SwaggerResponse neededResponse, {
    required String path,
    required String methodName,
    required String modelPostfix,
    required SwaggerRoot swaggerRoot,
    required String method,
  }) {
    if (neededResponse.schema?.type == kObject &&
        neededResponse.schema?.properties.isNotEmpty == true) {
      return _getResponseModelName(path: path, methodName: methodName, modelPostfix: modelPostfix);
    }

    final type =
        _getReturnTypeFromType(neededResponse, modelPostfix) ??
        _getReturnTypeFromSchema(neededResponse, modelPostfix, swaggerRoot) ??
        _getReturnTypeFromOriginalRef(neededResponse, modelPostfix) ??
        _getReturnTypeFromContent(
          swaggerResponse: neededResponse,
          modelPostfix: modelPostfix,
          swaggerRoot: swaggerRoot,
          requestName: methodName,
          path: path,
          method: method,
        ) ??
        '';

    if (type.isNotEmpty) {
      return type;
    }

    return '';
  }

  /// The result of an operation with `result_per_status`, with a variant for
  /// every declared response. The response that gives the method its return
  /// type keeps that type, [returnTypeName], unless it refers to a shared
  /// response: that type is mostly `Object`. An override always wins.
  OperationResult _getOperationResult({
    required Map<String, SwaggerResponse> responses,
    required String path,
    required String methodName,
    required String requestType,
    required String returnTypeName,
    required bool isOverridden,
    required SwaggerRoot swaggerRoot,
  }) {
    final returnTypeResponse = _getReturnTypeResponse(responses);
    final variants = <ResultVariant>[];

    responses.forEach((status, response) {
      final keepsReturnType =
          response == returnTypeResponse &&
          (isOverridden || _sharedResponse(response, swaggerRoot) == null);

      final valueType = keepsReturnType
          ? returnTypeName
          : _getResultValueType(
              response,
              path: path,
              methodName: methodName,
              requestType: requestType,
              swaggerRoot: swaggerRoot,
            );

      variants.add(
        ResultVariant(
          status,
          valueType: valueType,
          itemType: _listItemTypes[valueType] ?? SwaggerDioRequestsHelper.itemTypeOf(valueType),
          docComment: generateDocComment(response.description),
        ),
      );
    });

    // The base name of the inline response class, as in `PetsGet$Response`.
    final pathText = path.split('/').map((e) => e.pascalCase).join();
    final baseName = getValidatedClassName('$pathText${requestType.pascalCase}');

    return OperationResult(baseName, variants, isDio: _isDio);
  }

  /// Type of the body of a response that does not give the method its return
  /// type. An object declared in place there has no class, so its value is
  /// the decoded JSON. A reference to a shared response is typed as if the
  /// shared response were written in place.
  String _getResultValueType(
    SwaggerResponse response, {
    required String path,
    required String methodName,
    required String requestType,
    required SwaggerRoot swaggerRoot,
  }) {
    final body = _sharedResponse(response, swaggerRoot) ?? response;
    final schema = body.schema ?? body.content?.schema;

    if (schema?.items?.properties.isNotEmpty == true) {
      return _decodedList;
    }

    if (_hasInlineObject(body)) {
      // The models generator writes a class for an object in an OpenAPI 3
      // shared response, `Forbidden$Response`.
      if (response.ref.contains(_componentsResponses)) {
        return getValidatedClassName(
          '${response.ref.getRef()}\$$kResponse${options.modelPostfix}',
        );
      }

      return _decodedObject;
    }

    return _getResponseTypeName(
      body,
      path: path,
      methodName: methodName,
      modelPostfix: options.modelPostfix,
      swaggerRoot: swaggerRoot,
      method: requestType,
    );
  }

  static const _componentsResponses = '#/components/responses/';
  static const _swagger2Responses = '#/responses/';

  /// Types of a body decoded as JSON, for objects that have no class.
  static const _decodedObject = 'Map<String, dynamic>';
  static const _decodedList = 'List<Map<String, dynamic>>';

  /// The shared response that [response] refers to, as if it were written in
  /// place: `#/components/responses/Name` (OpenAPI 3) or `#/responses/Name`
  /// (Swagger 2). Without a body when the shared response has none or is
  /// missing. Null when [response] refers to no shared response.
  static SwaggerResponse? _sharedResponse(SwaggerResponse response, SwaggerRoot root) {
    final ref = response.ref;
    final name = ref.getUnformattedRef();

    if (ref.contains(_componentsResponses)) {
      // Only the body schema of a shared OpenAPI 3 response is kept.
      final body = root.components?.responses[name];

      return SwaggerResponse(content: body == null ? null : Content(schema: body));
    }

    if (ref.contains(_swagger2Responses)) {
      return root.responses[name] ?? SwaggerResponse();
    }

    return null;
  }

  /// Whether the body of [response] is an object, or an array of objects,
  /// declared in place. The models generator only writes a class for the one
  /// of the response that gives a method its return type.
  static bool _hasInlineObject(SwaggerResponse response) {
    final schema = response.schema ?? response.content?.schema;

    if (schema == null) {
      return false;
    }

    return schema.properties.isNotEmpty ||
        (schema.allOf.isNotEmpty && schema.title.isNotEmpty) ||
        schema.items?.properties.isNotEmpty == true;
  }

  /// Base URL that `create()` uses when it gets none: the first OpenAPI 3
  /// server, or `host` and `basePath` of a Swagger 2 spec.
  String _getDefaultBaseUrl(SwaggerRoot root) {
    final server = root.servers.firstOrNull;

    if (server == null) {
      return 'http://${root.host}${root.basePath}';
    }

    var url = server.url;
    server.variables.forEach((name, variable) {
      url = url.replaceAll('{$name}', variable.defaultValue);
    });

    // A relative server URL such as '/api' gets 'http://' in front, as a
    // Swagger 2 spec with a basePath and no host does.
    if (!url.contains('://')) {
      return 'http://$url';
    }

    return url;
  }

  String getChopperClientContent(String className, String defaultBaseUrl) {
    final baseUrlString = options.withBaseUrl
        ? 'baseUrl:  baseUrl ?? Uri.parse(${ParameterSerialization.dartString(defaultBaseUrl)})'
        : 'baseUrl: baseUrl';

    final converterString = options.withConverter
        ? 'converter: converter ?? \$JsonSerializableConverter(),'
        : 'converter: converter ?? chopper.JsonConverter(),';

    final chopperClientBody =
        '''
    if(client!=null){
      return _\$$className(client);
    }

    final newClient = ChopperClient(
      services: [_\$$className()],
      $converterString
      interceptors: interceptors ?? [],
      client: httpClient,
      authenticator: authenticator,
      errorConverter: errorConverter,
      $baseUrlString);
    return _\$$className(newClient);
''';
    return chopperClientBody;
  }

  Code _getDefaultMetaDataValue(SwaggerRequest swaggerRequest, SwaggerRoot swaggerRoot) {
    final description = formatMethodDescription(swaggerRequest.description);
    final summary = formatMethodDescription(swaggerRequest.summary);
    final security = swaggerRequest.security ?? swaggerRoot.security;

    return Code('''
const $kSwaggerMetaData(
  ${description.isNotEmpty ? 'description: $description,' : ''}
  ${summary.isNotEmpty ? 'summary: $summary,' : ''}
  operationId: ${ParameterSerialization.dartString(swaggerRequest.operationId)},
  consumes: ${_metaDataList(swaggerRequest.consumes)},
  produces: ${_metaDataList(swaggerRequest.produces)},
  security: ${_metaDataList(security)},
  tags: ${_metaDataList(swaggerRequest.tags)},
  deprecated: ${swaggerRequest.deprecated},
)''');
  }

  /// [values] as a list of double quoted strings, like `["a", "b"]`.
  String _metaDataList(List<String> values) {
    final items = values.map((value) {
      final escaped = value
          .replaceAll(r'\', r'\\')
          .replaceAll('"', r'\"')
          .replaceAll(r'$', r'\$')
          .replaceAll('\n', r'\n')
          .replaceAll('\r', r'\r');

      return '"$escaped"';
    });

    return '[${items.join(', ')}]';
  }
}

extension on SwaggerRequestParameter {
  String get anyRef => schema?.ref ?? items?.ref ?? schema?.items?.ref ?? ref;
}

extension SwaggerRootExtension on SwaggerRoot {
  Map<String, SwaggerSchema> get allSchemas => {
    ...definitions,
    ...components?.schemas ?? {},
    ...components?.responses ?? {},
    ...components?.requestBodies ?? {},
  };
}

extension on SwaggerResponse {
  String get anyRef {
    final allRefs = [
      content?.ref,
      content?.schema?.ref,
      content?.schema?.items?.ref,
      schema?.ref,
      schema?.items?.ref,
      ref,
    ];

    return allRefs.firstWhereOrNull((element) => element?.isNotEmpty == true) ?? '';
  }
}

String formatMethodDescription(String desc) {
  final formattedDesc = desc
      .replaceAll(r'\', r'\\')
      .replaceAll("'", "\\'")
      .replaceAll(r'$', r'\$');

  if (formattedDesc.contains('\n')) {
    return "'''$formattedDesc'''";
  }

  return "'${formattedDesc.replaceAll('\r', r'\r')}'";
}

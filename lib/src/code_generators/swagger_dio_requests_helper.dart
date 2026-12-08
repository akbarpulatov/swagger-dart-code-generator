import 'package:code_builder/code_builder.dart';
import 'package:collection/collection.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/code_generators/parameter_serialization.dart';
import 'package:swagger_dart_code_generator/src/extensions/parameter_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

/// Emits Dio specific parts of generated services (`http_client: dio`).
///
/// [SwaggerRequestsGenerator] builds every operation exactly as in Chopper
/// mode: the Chopper annotations on the built parameters (`@Query('x')`,
/// `@Path('x')`, `@Body()`, ...) describe where each value goes. This helper
/// reads those annotations and emits a concrete private method that calls
/// `Dio.request` instead.
class SwaggerDioRequestsHelper {
  SwaggerDioRequestsHelper(this.options);

  final GeneratorOptions options;

  static const _clientField = 'client';
  static const _dioPrefix = 'dio';
  static const _cancelTokenParameter = 'cancelToken';
  static const _optionsParameter = 'options';
  static const _supportedCustomReturnType = 'Future';
  static const _jsonContentType = 'application/json';
  static const _urlencodedContentType = 'application/x-www-form-urlencoded';
  static const _multipartContentType = 'multipart/form-data';

  /// Throws when options can not be combined with `http_client: dio`.
  void validateOptions() {
    if (options.buildOnlyModels) {
      return;
    }

    if (!options.withConverter) {
      throw ArgumentError.value(
        options.withConverter,
        'with_converter',
        '"http_client: dio" requires "with_converter: true", because the '
            'generated Dio client decodes responses with the generated '
            '\$CustomJsonDecoder. Remove "with_converter: false" or use '
            '"http_client: chopper"',
      );
    }

    if (options.customReturnType.isNotEmpty &&
        options.customReturnType != _supportedCustomReturnType) {
      throw ArgumentError.value(
        options.customReturnType,
        'custom_return_type',
        'Only "$_supportedCustomReturnType" is supported together with '
            '"http_client: dio"',
      );
    }
  }

  /// Return type of generated methods for [returnTypeName]
  /// (empty when the operation has no response model).
  String returnType(String returnTypeName) {
    final resultType = _resultType(returnTypeName);

    if (options.customReturnType.isNotEmpty) {
      return '$_supportedCustomReturnType<$resultType>';
    }

    return 'Future<$_dioPrefix.Response<$resultType>>';
  }

  /// Renames spec parameters that would shadow the `dio` import prefix.
  List<Parameter> reserveNames(Iterable<Parameter> parameters) =>
      parameters.toList().distinctParameters(reservedNames: [_dioPrefix]);

  /// `cancelToken` and `options` parameters added to every method.
  ///
  /// Spec parameters keep their names, the added ones get a `$` suffix on
  /// conflicts.
  List<Parameter> extraParameters(List<Parameter> parameters) {
    final extras = [
      Parameter(
        (p) => p
          ..name = _cancelTokenParameter
          ..named = true
          ..type = Reference('$_dioPrefix.CancelToken?'),
      ),
      Parameter(
        (p) => p
          ..name = _optionsParameter
          ..named = true
          ..type = Reference('$_dioPrefix.Options?'),
      ),
    ];

    return [
      ...parameters,
      ...extras,
    ].distinctParameters().sublist(parameters.length);
  }

  /// Names of Swagger 2 `in: formData` parameters with `type: file`.
  static Set<String> formDataFileNames({
    required SwaggerRequest swaggerRequest,
    required SwaggerPath swaggerPath,
    required SwaggerRoot root,
  }) {
    final definedParameters = <String, SwaggerRequestParameter>{
      ...root.parameters,
      ...?root.components?.parameters,
    };

    return [...swaggerRequest.parameters, ...swaggerPath.parameters]
        .map((p) => definedParameters[p.ref.split('/').last] ?? p)
        .where((p) => p.inParameter == kFormData && p.type == 'file')
        .map((p) => p.name.replaceAll('\$', ''))
        .toSet();
  }

  /// Builds the concrete private method from the Chopper style private
  /// method (annotated parameters, `swaggerMetaData` last). The
  /// [extraParameters] are inserted before `swaggerMetaData`.
  ///
  /// Path and query parameters whose type is one of [unionTypeNames] (union
  /// classes that keep their raw JSON) are sent as that raw JSON value.
  ///
  /// Run-time helpers used for parameters with a serialization (see
  /// [ParameterSerialization]) are recorded in [serializationHelpers].
  ///
  /// [listItemType] is the item type when [returnTypeName] is a typedef of a
  /// list, such as `Tag` for `TagList`. The name alone does not show it.
  Method buildPrivateMethod({
    required Method annotatedMethod,
    required List<Parameter> extraParameters,
    required String requestType,
    required String path,
    required String returnTypeName,
    String? listItemType,
    required List<String> consumes,
    required Set<String> formDataFileNames,
    required bool isUrlencoded,
    required SerializationHelpers serializationHelpers,
    Set<String> unionTypeNames = const {},
  }) {
    final described = annotatedMethod.optionalParameters
        .map(_describe)
        .toList();
    final metaData = described.last;
    final requestParameters = described.sublist(0, described.length - 1);

    return Method(
      (m) => m
        ..name = annotatedMethod.name
        ..docs.addAll(annotatedMethod.docs)
        ..returns = annotatedMethod.returns
        ..optionalParameters.addAll([
          ...requestParameters.map(
            (p) => p.parameter.copyWith(annotations: []),
          ),
          ...extraParameters,
          metaData.parameter.copyWith(annotations: []),
        ])
        ..modifier = MethodModifier.async
        ..body = Code(
          _privateMethodBody(
            parameters: requestParameters,
            metaDataName: metaData.parameter.name,
            cancelTokenName: extraParameters[0].name,
            optionsName: extraParameters[1].name,
            requestType: requestType,
            path: path,
            returnTypeName: returnTypeName,
            listItemType: listItemType,
            consumes: consumes,
            formDataFileNames: formDataFileNames,
            isUrlencoded: isUrlencoded,
            unionTypeNames: unionTypeNames,
            helpers: serializationHelpers,
          ),
        ),
    );
  }

  /// Builds the concrete service class.
  Class buildService({
    required String className,
    required String defaultBaseUrl,
    required List<Method> methods,
    required String docComment,
  }) {
    final baseUrl = options.withBaseUrl
        ? '(baseUrl ?? Uri.parse(${_literal(defaultBaseUrl)})).toString()'
        : "baseUrl?.toString() ?? ''";

    final createMethod = Method(
      (m) => m
        ..returns = Reference(className)
        ..name = 'create'
        ..static = true
        ..optionalParameters.addAll([
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('$_dioPrefix.Dio?')
              ..name = _clientField,
          ),
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('Uri?')
              ..name = 'baseUrl',
          ),
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('List<$_dioPrefix.Interceptor>?')
              ..name = 'interceptors',
          ),
        ])
        ..body = Code('''
    if (client != null) {
      return $className(client);
    }

    final newClient = $_dioPrefix.Dio($_dioPrefix.BaseOptions(baseUrl: $baseUrl));
    newClient.interceptors.addAll(interceptors ?? const []);
    return $className(newClient);
'''),
    );

    return Class(
      (c) => c
        ..docs.addAll([kDioServiceHeader, if (docComment.isNotEmpty) docComment])
        ..name = className
        ..constructors.add(
          Constructor(
            (k) => k.requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = _clientField
                  ..toThis = true,
              ),
            ),
          ),
        )
        ..fields.add(
          Field(
            (f) => f
              ..name = _clientField
              ..modifier = FieldModifier.final$
              ..type = Reference('$_dioPrefix.Dio'),
          ),
        )
        ..methods.addAll([createMethod, ...methods]),
    );
  }

  String _privateMethodBody({
    required List<_DescribedParameter> parameters,
    required String metaDataName,
    required String cancelTokenName,
    required String optionsName,
    required String requestType,
    required String path,
    required String returnTypeName,
    required String? listItemType,
    required List<String> consumes,
    required Set<String> formDataFileNames,
    required bool isUrlencoded,
    required Set<String> unionTypeNames,
    required SerializationHelpers helpers,
  }) {
    List<_DescribedParameter> ofKind(String kind) =>
        parameters.where((p) => p.kind == kind).toList();

    final pathParameters = ofKind(_Kind.path);
    final queryParameters = ofKind(_Kind.query);
    final headerParameters = ofKind(_Kind.header);
    final cookieParameters = ofKind(_Kind.cookie);
    // A Cookie header of the spec is merged with the cookie parameters.
    final cookieHeaderParameters = cookieParameters.isEmpty
        ? const <_DescribedParameter>[]
        : headerParameters
              .where((p) => p.name?.toLowerCase() == 'cookie')
              .toList();
    final bodyParameters = ofKind(_Kind.body);
    final fieldParameters = ofKind(_Kind.field);
    final partParameters = parameters
        .where((p) => p.kind == _Kind.part || p.kind == _Kind.partFile)
        .toList();

    final statements = StringBuffer();
    String? data;
    String? contentType;

    if (partParameters.isNotEmpty ||
        (fieldParameters.isNotEmpty &&
            consumes.contains(_multipartContentType))) {
      // multipart/form-data: OpenAPI 3 multipart request bodies (@Part,
      // @PartFile) and Swagger 2 formData parameters of multipart operations.
      statements.writeln('final \$formData = $_dioPrefix.FormData();');
      for (final p in [...partParameters, ...fieldParameters]) {
        final name = p.parameter.name;
        if (p.kind == _Kind.partFile) {
          statements.writeln(
            'await _dioAddFile(\$formData, ${_literal(name)}, $name);',
          );
        } else if (p.kind == _Kind.part && p.name == null) {
          statements.writeln('_dioAddJsonFields(\$formData, $name);');
        } else if (p.kind == _Kind.field &&
            formDataFileNames.contains(p.name)) {
          statements.writeln(
            'await _dioAddFile(\$formData, ${_literal(p.name!)}, $name);',
          );
        } else {
          statements.writeln(
            '_dioAddField(\$formData, ${_literal(p.name ?? name)}, $name);',
          );
        }
      }
      data = '\$formData';
    } else if (fieldParameters.isNotEmpty) {
      // Swagger 2 formData parameters.
      final isFormUrlencoded = consumes.contains(_urlencodedContentType);
      final entries = fieldParameters.map((p) {
        final name = p.parameter.name;
        final value = isFormUrlencoded ? '_dioParameterValue($name)' : name;
        return 'if ($name != null) ${_literal(p.name!)}: $value,';
      });
      data = '<String, dynamic>{${entries.join()}}';
      contentType = isFormUrlencoded
          ? _urlencodedContentType
          : _jsonContentType;
    } else if (bodyParameters.isNotEmpty) {
      final urlencodedBody = isUrlencoded
          ? bodyParameters.firstWhereOrNull(
              (p) => p.parameter.type?.symbol == options.urlencodedFileType,
            )
          : null;

      if (urlencodedBody != null) {
        data = urlencodedBody.parameter.name;
        contentType = _urlencodedContentType;
      } else {
        data = '_dioJsonBody(${bodyParameters.first.parameter.name})';
        contentType = _jsonContentType;
      }
    }

    final query = queryParameters.map((p) {
      final name = p.parameter.name;
      final key = _literal(p.name ?? name);
      final serialization = p.serialization;
      if (serialization != null) {
        final value = _unionJson(p.parameter, unionTypeNames) ?? name;
        final entries = serialization.dioQuerySpread(
          value,
          helpers,
          keepNulls: options.includeNullQueryVars,
        );
        return '$entries,';
      }
      if (options.includeNullQueryVars) {
        final value = _unionJson(p.parameter, unionTypeNames) ?? name;
        return "$key: _dioParameterValue($value) ?? '',";
      }
      final value =
          _unionJson(p.parameter, unionTypeNames, nullAware: false) ?? name;
      return 'if ($name != null) $key: _dioParameterValue($value),';
    }).join();

    final headers = [
      for (final p in headerParameters)
        if (!cookieHeaderParameters.contains(p)) _headerEntry(p, helpers),
      if (cookieParameters.isNotEmpty)
        _cookieEntries(
          cookieParameters: cookieParameters,
          cookieHeaderParameters: cookieHeaderParameters,
          optionsName: optionsName,
          unionTypeNames: unionTypeNames,
          helpers: helpers,
        ),
    ].join();

    final resultType = _resultType(returnTypeName);
    final responseType = _responseType(resultType);

    final requestOptions = [
      optionsName,
      "method: ${_literal(requestType.toUpperCase())}",
      'headers: <String, Object?>{$headers}',
      "extra: <String, Object?>{${_literal(kSwaggerMetaDataParameter)}: $metaDataName}",
      if (contentType != null) 'contentType: ${_literal(contentType)}',
      if (responseType != null) 'responseType: $responseType',
    ].join(', ');

    final requestArguments = [
      _pathExpression(path, pathParameters, unionTypeNames, helpers),
      if (data != null) 'data: $data',
      if (query.isNotEmpty) 'queryParameters: <String, dynamic>{$query}',
      'cancelToken: $cancelTokenName',
      'options: _dioRequestOptions($requestOptions,)',
    ].join(', ');

    // The public method decodes the body of the status it gets.
    if (options.resultPerStatus) {
      return '''
$statements
return _dioResponseOfAnyStatus(this.$_clientField.request<dynamic>($requestArguments,));
''';
    }

    final itemType = listItemType ?? itemTypeOf(resultType);
    final decode = '_dioDecodeResponse<$resultType, $itemType>(\$response)';
    final result = options.customReturnType.isNotEmpty
        ? '$decode.data as $resultType'
        : decode;

    return '''
$statements
final \$response = await this.$_clientField.request<dynamic>($requestArguments,);
return $result;
''';
  }

  /// Entry of the headers map for a header parameter.
  static String _headerEntry(
    _DescribedParameter p,
    SerializationHelpers helpers,
  ) {
    final name = p.parameter.name;
    final value = p.serialization?.listCall(name, helpers) ?? name;
    return 'if ($name != null) ${_literal(p.name ?? name)}: $value,';
  }

  /// Headers map entries with the `Cookie` header: the cookie parameters
  /// merged into the Cookie header of the client's `BaseOptions`, of the
  /// per-call `options` and of [cookieHeaderParameters] (the last one wins).
  static String _cookieEntries({
    required List<_DescribedParameter> cookieParameters,
    required List<_DescribedParameter> cookieHeaderParameters,
    required String optionsName,
    required Set<String> unionTypeNames,
    required SerializationHelpers helpers,
  }) {
    final cookies = <String, String>{};
    for (final p in cookieParameters) {
      final value = _unionJson(p.parameter, unionTypeNames) ?? p.parameter.name;
      // The same cookie declared twice (operation and path level): the
      // first one, of the operation, wins when it has a value.
      cookies.update(
        p.name ?? p.parameter.name,
        (first) => '($first) ?? ($value)',
        ifAbsent: () => value,
      );
    }
    final headers = [
      'this.$_clientField.options.headers',
      '$optionsName?.headers',
      for (final p in cookieHeaderParameters)
        "<String, dynamic>{'cookie': ${p.parameter.name}}",
    ];

    return '${ParameterSerialization.dioCookieSpread(cookies, headers, helpers)},';
  }

  /// Interpolated Dart string literal of [path] with URL encoded path
  /// parameters.
  String _pathExpression(
    String path,
    List<_DescribedParameter> pathParameters,
    Set<String> unionTypeNames,
    SerializationHelpers helpers,
  ) {
    final result = StringBuffer("'");
    var index = 0;

    for (final match in RegExp(r'\{([^{}]+)\}').allMatches(path)) {
      result.write(_escape(path.substring(index, match.start)));

      final parameter = pathParameters.firstWhereOrNull(
        (p) => p.name == match.group(1),
      );

      final unionJson = parameter == null
          ? null
          : _unionJson(parameter.parameter, unionTypeNames);

      final serialization = parameter?.serialization;

      if (parameter == null) {
        result.write(_escape(match.group(0)!));
      } else if (serialization != null) {
        final value = unionJson ?? parameter.parameter.name;
        result.write('\${${serialization.pathCall(value, helpers)}}');
      } else if (unionJson != null) {
        result.write(
          '\${Uri.encodeComponent(_dioParameterValue($unionJson).toString())}',
        );
      } else {
        result.write(
          '\${Uri.encodeComponent(${parameter.parameter.name}.toString())}',
        );
      }

      index = match.end;
    }

    result.write(_escape(path.substring(index)));
    result.write("'");

    return result.toString();
  }

  /// Raw JSON of a [parameter] typed as one of [unionTypeNames] (or a list of
  /// them), or `null` for other parameters. `toString()` of a union class
  /// would JSON-encode the value, a string branch would be sent with quotes.
  /// [nullAware] is `false` where the parameter is known not to be `null`.
  static String? _unionJson(
    Parameter parameter,
    Set<String> unionTypeNames, {
    bool nullAware = true,
  }) {
    final name = parameter.name;
    final type = _nonNullable(parameter.type?.symbol ?? '');
    final access = nullAware ? '?.' : '.';

    if (unionTypeNames.contains(type)) {
      return '$name${access}toJson()';
    }

    if (type.startsWith('List<') &&
        type.endsWith('>') &&
        unionTypeNames.contains(type.substring(5, type.length - 1))) {
      return '$name${access}map((e) => e.toJson()).toList()';
    }

    return null;
  }

  static String _resultType(String returnTypeName) =>
      returnTypeName.isEmpty ? kDynamic : returnTypeName;

  /// Mirrors the `Item` type argument of Chopper's `send<ResultType, Item>`.
  static String itemTypeOf(String resultType) {
    var result = _nonNullable(resultType);

    if (result.startsWith('List<') && result.endsWith('>')) {
      result = _nonNullable(result.substring(5, result.length - 1));
    }

    return result;
  }

  static String? _responseType(String resultType) {
    switch (_nonNullable(resultType).replaceAll(' ', '')) {
      case 'String':
      case kDateTimeType:
        return '$_dioPrefix.ResponseType.plain';
      case 'List<int>':
        return '$_dioPrefix.ResponseType.bytes';
      default:
        return null;
    }
  }

  static String _nonNullable(String type) {
    final result = type.trim();
    return result.endsWith('?')
        ? result.substring(0, result.length - 1)
        : result;
  }

  static String _escape(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$')
      .replaceAll('\n', r'\n');

  static String _literal(String value) => "'${_escape(value)}'";

  static _DescribedParameter _describe(Parameter parameter) {
    final annotation = parameter.annotations.firstOrNull;

    if (annotation is! InvokeExpression) {
      return _DescribedParameter(parameter, '', null);
    }

    final target = annotation.target;
    final argument = annotation.positionalArguments.firstOrNull;

    return _DescribedParameter(
      parameter,
      target is Reference ? target.symbol ?? '' : '',
      argument is LiteralExpression ? _unquote(argument.literal) : null,
      parameterSerializations[annotation],
    );
  }

  /// Reverses `literalString` of code_builder.
  static String _unquote(String literal) {
    if (literal.length < 2 ||
        !literal.startsWith("'") ||
        !literal.endsWith("'")) {
      return literal;
    }

    return literal
        .substring(1, literal.length - 1)
        .replaceAll(r"\'", "'")
        .replaceAll(r'\n', '\n');
  }

  /// Library private helpers used by the generated Dio methods. Emitted once
  /// per generated file.
  static const helpers = r'''
// ignore: unused_element
dio.Options _dioRequestOptions(
  dio.Options? options, {
  required String method,
  required Map<String, Object?> headers,
  required Map<String, Object?> extra,
  String? contentType,
  dio.ResponseType? responseType,
}) {
  final mergedHeaders = <String, Object?>{...?options?.headers, ...headers};
  if (contentType != null) {
    mergedHeaders.removeWhere(
      (key, _) => key.toLowerCase() == dio.Headers.contentTypeHeader,
    );
  }

  return (options ?? dio.Options()).copyWith(
    method: method,
    headers: mergedHeaders,
    extra: <String, Object?>{...?options?.extra, ...extra},
    contentType: contentType,
    responseType: responseType,
  );
}

// ignore: unused_element
dio.Response<ResultType> _dioDecodeResponse<ResultType, Item>(
  dio.Response<dynamic> response,
) {
  final statusCode = response.statusCode;
  final extra = <String, dynamic>{...response.extra};
  Object? data = response.data;

  if (statusCode != null && (statusCode < 200 || statusCode >= 300)) {
    // Only reachable with a relaxed validateStatus.
    extra['rawData'] = data;
    data = null;
  } else if (data == null ||
      (data is String && data.isEmpty) ||
      (data is List<int> && data.isEmpty)) {
    data = null;
  } else if (data is String && isTypeOf<ResultType, DateTime?>()) {
    data = DateTime.parse(data.replaceAll('"', ''));
  } else if (data is String && isTypeOf<String, ResultType>()) {
    // Plain text and untyped results are returned as is.
  } else if (data is List<int> && isTypeOf<ResultType, List<int>?>()) {
    final contentType =
        response.headers[dio.Headers.contentTypeHeader]?.join(',') ?? '';
    if (contentType.contains('json')) {
      data = $jsonDecoder.decode<Item>(jsonDecode(utf8.decode(data)));
    }
  } else {
    // A union whose JSON is not always an object (`oneOf: [string, integer]`,
    // or a union that can be an array itself) is built by its factory from
    // any JSON value.
    final factory = $jsonDecoder.factories[Item];
    final valueFactory =
        ResultType == Item && factory is Item Function(Object?) ? factory : null;

    // When Dio has decoded JSON already, a String is the value of the union.
    if (data is String &&
        !(valueFactory != null && _dioIsJsonResponse(response))) {
      // Dio only decodes JSON when the response has a JSON content type.
      // Decode it here when the server sent JSON without one.
      try {
        data = jsonDecode(data);
      } on FormatException {
        // Not JSON, passed to the decoder unchanged.
      }
    }
    data = valueFactory != null
        ? valueFactory(data)
        : $jsonDecoder.decode<Item>(data);
  }

  return dio.Response<ResultType>(
    data: data as ResultType?,
    requestOptions: response.requestOptions,
    statusCode: response.statusCode,
    statusMessage: response.statusMessage,
    isRedirect: response.isRedirect,
    redirects: response.redirects,
    extra: extra,
    headers: response.headers,
  );
}

// Whether Dio has decoded the response as JSON, as its transformers do.
// ignore: unused_element
bool _dioIsJsonResponse(dio.Response<dynamic> response) =>
    response.requestOptions.responseType == dio.ResponseType.json &&
    dio.Transformer.isJsonMimeType(
      response.headers[dio.Headers.contentTypeHeader]?.first,
    );

// ignore: unused_element
Object? _dioParameterValue(Object? value) {
  if (value == null || value is String) {
    return value;
  }
  if (value is DateTime) {
    return value.toUtc().toIso8601String();
  }
  if (value is Iterable) {
    return value.map(_dioParameterValue).toList();
  }
  if (value is Map) {
    return value.map((key, item) => MapEntry(key, _dioParameterValue(item)));
  }
  return value.toString();
}

// ignore: unused_element
Object? _dioJsonBody(Object? body) {
  if (body is String) {
    try {
      jsonDecode(body);
      return body;
    } on FormatException {
      return jsonEncode(body);
    }
  }
  return body;
}

// ignore: unused_element
Future<void> _dioAddFile(
  dio.FormData formData,
  String name,
  Object? value,
) async {
  if (value == null) {
    return;
  }
  if (value is dio.MultipartFile) {
    formData.files.add(MapEntry(name, value));
  } else if (value is List<int>) {
    formData.files.add(
      MapEntry(name, dio.MultipartFile.fromBytes(value, filename: name)),
    );
  } else if (value is String) {
    formData.files.add(MapEntry(name, await dio.MultipartFile.fromFile(value)));
  } else if (value is Iterable) {
    for (final item in value) {
      await _dioAddFile(formData, name, item);
    }
  } else {
    throw ArgumentError.value(
      value,
      name,
      'Unsupported file type. Use MultipartFile (package:dio), '
          'List<int> or a file path',
    );
  }
}

// ignore: unused_element
void _dioAddField(dio.FormData formData, String name, Object? value) {
  if (value == null) {
    return;
  }
  if (value is Iterable) {
    var index = 0;
    for (final item in value) {
      _dioAddField(formData, '$name[$index]', item);
      index++;
    }
  } else if (value is Map) {
    formData.fields.add(MapEntry(name, jsonEncode(value)));
  } else {
    formData.fields.add(MapEntry(name, _dioParameterValue(value) as String));
  }
}

// ignore: unused_element
void _dioAddJsonFields(dio.FormData formData, Object? value) {
  if (value == null) {
    return;
  }
  final Object? json = value is Map ? value : (value as dynamic).toJson();
  if (json is! Map) {
    throw ArgumentError.value(value, 'body', 'Expected a JSON object');
  }
  json.forEach((key, item) => _dioAddField(formData, key.toString(), item));
}
''';

  /// Helpers of the methods of `result_per_status`, emitted after [helpers].
  static const resultHelpers = r'''
// A response with a status that Dio rejects is a result as well. Failures
// without a response (connection error, timeout, cancel) are thrown as before.
// ignore: unused_element
Future<dio.Response<dynamic>> _dioResponseOfAnyStatus(
  Future<dio.Response<dynamic>> request,
) async {
  try {
    return await request;
  } on dio.DioException catch (error) {
    final response = error.response;
    if (error.type != dio.DioExceptionType.badResponse || response == null) {
      rethrow;
    }
    return response;
  }
}

// The body of a response of any status as ResultType. _dioDecodeResponse
// only decodes the body of a 2xx response, so it gets the body without the
// status code.
// ignore: unused_element
ResultType _dioDecodeBody<ResultType, Item>(dio.Response<dynamic> response) {
  var data = response.data;

  // An operation that returns a file reads the body of every status as bytes.
  if (data is List<int> && !isTypeOf<ResultType, List<int>?>()) {
    data = utf8.decode(data);
  }

  final body = dio.Response<dynamic>(
    data: data,
    headers: response.headers,
    requestOptions: response.requestOptions,
  );

  return _dioDecodeResponse<ResultType, Item>(body).data as ResultType;
}
''';
}

abstract final class _Kind {
  static const query = 'Query';
  static const path = 'Path';
  static const header = 'Header';
  static const cookie = 'Cookie';
  static const body = 'Body';
  static const field = kField;
  static const part = 'Part';
  static const partFile = 'PartFile';
}

class _DescribedParameter {
  _DescribedParameter(
    this.parameter,
    this.kind,
    this.name, [
    this.serialization,
  ]);

  /// Parameter of the private method, with its Chopper annotation.
  final Parameter parameter;

  /// Annotation name: Query, Path, Header, Body, Field, Part, PartFile, ...
  final String kind;

  /// Argument of the annotation, e.g. the wire name of a query parameter.
  final String? name;

  /// Serialization of parameters with a stated style or of cookies, `null`
  /// for all other parameters.
  final ParameterSerialization? serialization;
}

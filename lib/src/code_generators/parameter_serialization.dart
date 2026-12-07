import 'package:code_builder/code_builder.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_unions_generator.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';

/// Serialization of the generated parameters, keyed by the first annotation
/// of the built `Parameter` (`@Query('x')`, `@Path('x')`, `Cookie('x')`, ...).
///
/// Parameters are copied and renamed several times while a method is built,
/// but the annotation instances are carried over unchanged. No entry means
/// that the parameter is generated exactly as before.
final parameterSerializations = Expando<ParameterSerialization>(
  'parameterSerialization',
);

/// The serialization of [parameter], `null` for parameters without one.
ParameterSerialization? serializationOf(Parameter parameter) {
  final annotation = parameter.annotations.firstOrNull;

  return annotation == null ? null : parameterSerializations[annotation];
}

enum SerializationKind {
  /// Query array or object joined into one value (`ids=1,2,3`).
  queryList,

  /// Query object written as one key per property: `deepObject`
  /// (`filter[color]=red`) or exploded `form` (`color=red`).
  queryObject,

  /// Path value with `simple`, `label` or `matrix` style.
  path,

  /// Header array or object joined into one value.
  header,

  /// Value of the `Cookie` header.
  cookie,
}

enum _Shape { array, object, primitive }

/// How a request parameter is sent when the spec states a serialization
/// (OpenAPI 3 `style` / `explode`, Swagger 2 `collectionFormat`) that the
/// clients do not use by default, or when it is a cookie.
class ParameterSerialization {
  const ParameterSerialization._({
    required this.kind,
    required this.name,
    this.style = '',
    this.explode = false,
    this.delimiter = ',',
    this.isInlineObject = false,
  });

  final SerializationKind kind;

  /// Name of the parameter on the wire.
  final String name;

  /// `simple`, `label` or `matrix` for path parameters, `deepObject` or
  /// `form` for query objects.
  final String style;

  /// Path parameters (arrays and objects) and header objects only.
  final bool explode;

  /// Separator of joined query and header values and of `simple` path arrays.
  final String delimiter;

  /// Object schema declared inline (no `$ref`), typed as a `Map`.
  final bool isInlineObject;

  static const _queryStyles = [
    'form',
    'spaceDelimited',
    'pipeDelimited',
    'deepObject',
  ];
  static const _pathStyles = ['simple', 'label', 'matrix'];

  static const _swaggerDelimiters = {
    'csv': ',',
    'ssv': ' ',
    'tsv': '\t',
    'pipes': '|',
  };

  static const _dioListFormats = {
    ',': 'csv',
    ' ': 'ssv',
    '\t': 'tsv',
    '|': 'pipes',
  };

  /// Resolves the serialization of [parameter], or `null` when the parameter
  /// is generated as before. [schemas] are the reusable schemas of the spec.
  static ParameterSerialization? resolve(
    SwaggerRequestParameter parameter,
    Map<String, SwaggerSchema> schemas,
  ) {
    final location = parameter.inParameter;

    if (location != kQuery &&
        location != kPath &&
        location != kHeader &&
        location != kCookie) {
      return null;
    }

    final name = parameter.name.replaceAll('\$', '');
    final schema = parameter.schema;
    final shape = _shape(parameter, schemas);
    final isInlineObject =
        shape == _Shape.object && schema != null && schema.ref.isEmpty;
    final statesStyle = parameter.style != null || parameter.explode != null;
    final stated = statesStyle || parameter.collectionFormat.isNotEmpty;
    final swaggerDelimiter = _swaggerDelimiters[parameter.collectionFormat];

    final styles = location == kQuery ? _queryStyles : _pathStyles;
    final defaultStyle = location == kQuery || location == kCookie
        ? 'form'
        : 'simple';
    final style = styles.contains(parameter.style)
        ? parameter.style!
        : defaultStyle;
    final explode = parameter.explode ?? style == 'form';

    switch (location) {
      case kCookie:
        return ParameterSerialization._(
          kind: SerializationKind.cookie,
          name: name,
          isInlineObject: isInlineObject,
        );
      case kQuery:
        if (shape == _Shape.primitive ||
            (shape == _Shape.object && !statesStyle)) {
          return null;
        }

        // A style that is not a query style is not understood: as before.
        if (parameter.style != null &&
            !_queryStyles.contains(parameter.style)) {
          return null;
        }

        if (shape == _Shape.object &&
            (style == 'deepObject' || (style == 'form' && explode))) {
          return ParameterSerialization._(
            kind: SerializationKind.queryObject,
            name: name,
            style: style,
            isInlineObject: isInlineObject,
          );
        }

        final delimiter =
            (shape == _Shape.array ? swaggerDelimiter : null) ??
            switch (style) {
              'form' when !explode => ',',
              'spaceDelimited' when !explode => ' ',
              'pipeDelimited' when !explode => '|',
              _ => null,
            };

        return delimiter == null
            ? null
            : ParameterSerialization._(
                kind: SerializationKind.queryList,
                name: name,
                delimiter: delimiter,
                isInlineObject: isInlineObject,
              );
      case kPath:
        final isSpecial = switch (shape) {
          _Shape.array => true,
          _Shape.object => stated,
          _Shape.primitive => style != 'simple',
        };

        if (!isSpecial) {
          return null;
        }

        return ParameterSerialization._(
          kind: SerializationKind.path,
          name: name,
          style: style,
          // Only label / matrix arrays and objects depend on explode.
          explode:
              explode &&
              (shape == _Shape.object ||
                  (shape == _Shape.array && style != 'simple')),
          delimiter: style == 'simple' ? swaggerDelimiter ?? ',' : ',',
          isInlineObject: isInlineObject,
        );
      default:
        // kHeader
        if (shape == _Shape.array) {
          return ParameterSerialization._(
            kind: SerializationKind.header,
            name: name,
            delimiter: swaggerDelimiter ?? ',',
          );
        }

        if (shape == _Shape.object && stated) {
          return ParameterSerialization._(
            kind: SerializationKind.header,
            name: name,
            explode: explode,
            isInlineObject: isInlineObject,
          );
        }

        return null;
    }
  }

  static _Shape _shape(
    SwaggerRequestParameter parameter,
    Map<String, SwaggerSchema> schemas,
  ) {
    final schema = parameter.schema;
    final referenced = schema == null || schema.ref.isEmpty
        ? null
        : schemas[schema.ref.getUnformattedRef()];

    if (parameter.type == kArray ||
        parameter.items != null ||
        schema?.type == kArray ||
        schema?.items != null ||
        referenced?.type == kArray ||
        referenced?.items != null) {
      return _Shape.array;
    }

    if (schema != null &&
        schema.ref.isEmpty &&
        !schema.isUnion &&
        (schema.type == kObject ||
            schema.properties.isNotEmpty ||
            schema.rawJson?.containsKey(kAdditionalProperties) == true)) {
      return _Shape.object;
    }

    if (referenced != null && _isObjectSchema(referenced, schemas)) {
      return _Shape.object;
    }

    return _Shape.primitive;
  }

  /// Whether [schema] describes a JSON object: `type: object`, `properties`,
  /// or an `allOf` with such a member. An `allOf` that only wraps an enum or
  /// a primitive is not an object.
  static bool _isObjectSchema(
    SwaggerSchema schema,
    Map<String, SwaggerSchema> schemas, [
    int depth = 0,
  ]) {
    if (depth > 8 || schema.isEnum || schema.isUnion) {
      return false;
    }

    if (schema.type == kObject || schema.properties.isNotEmpty) {
      return true;
    }

    final referenced = schema.ref.isEmpty
        ? null
        : schemas[schema.ref.getUnformattedRef()];

    if (referenced != null) {
      return _isObjectSchema(referenced, schemas, depth + 1);
    }

    return schema.allOf.any(
      (member) => _isObjectSchema(member, schemas, depth + 1),
    );
  }

  /// Joined value: `_$parameterList(value, ',')`. Chopper query values and
  /// header values of both clients.
  String listCall(
    String value,
    SerializationHelpers helpers, {
    bool keepNulls = false,
  }) {
    helpers.use(SerializationHelpers.parameterList);

    return '_\$parameterList($value, ${dartString(delimiter)}'
        '${keepNulls ? ', keepNulls: true' : ''}'
        '${explode ? ', explode: true' : ''})';
  }

  /// Path segment text: `_$pathParameter('id', value, style: 'label')`.
  String pathCall(String value, SerializationHelpers helpers) {
    helpers.use(SerializationHelpers.pathParameter);

    return '_\$pathParameter(${dartString(name)}, $value'
        '${style != 'simple' ? ', style: ${dartString(style)}' : ''}'
        '${explode ? ', explode: true' : ''}'
        // Written percent-encoded (%20, %09, %7C), the comma stays literal.
        '${delimiter != ',' ? ', delimiter: ${dartString(Uri.encodeComponent(delimiter))}' : ''})';
  }

  /// Chopper `@QueryMap` entries: `..._$queryObject(value, name: 'filter')`.
  String queryObjectSpread(
    String value,
    SerializationHelpers helpers, {
    bool keepNulls = false,
  }) {
    helpers.use(SerializationHelpers.queryObject);

    return '..._\$queryObject($value'
        '${style == 'deepObject' ? ', name: ${dartString(name)}' : ''}'
        '${keepNulls ? ', keepNulls: true' : ''})';
  }

  /// Dio `queryParameters` entries.
  String dioQuerySpread(
    String value,
    SerializationHelpers helpers, {
    bool keepNulls = false,
  }) {
    final keepNullsArgument = keepNulls ? ', keepNulls: true' : '';

    if (kind == SerializationKind.queryObject) {
      helpers.use(SerializationHelpers.dioQueryObject);
      final nameArgument = style == 'deepObject' ? dartString(name) : 'null';

      return '..._dioQueryObject($nameArgument, $value$keepNullsArgument)';
    }

    helpers.use(SerializationHelpers.dioQueryList);

    return '..._dioQueryList(${dartString(name)}, $value, '
        'dio.ListFormat.${_dioListFormats[delimiter]}$keepNullsArgument)';
  }

  /// `_$cookieHeader(<String, Object?>{'a': a}, existing)`.
  static String cookieCall(
    Map<String, String> cookies,
    SerializationHelpers helpers, [
    String? existing,
  ]) {
    helpers.use(SerializationHelpers.cookieHeader);
    final entries = cookies.entries
        .map((e) => '${dartString(e.key)}: ${e.value}')
        .join(', ');

    return '_\$cookieHeader(<String, Object?>{$entries}'
        '${existing == null ? '' : ', $existing'})';
  }

  /// `..._dioCookieHeader(<String, Object?>{'a': a}, [headers])`.
  static String dioCookieSpread(
    Map<String, String> cookies,
    List<String> headers,
    SerializationHelpers helpers,
  ) {
    helpers.use(SerializationHelpers.dioCookieHeader);
    final entries = cookies.entries
        .map((e) => '${dartString(e.key)}: ${e.value}')
        .join(', ');

    return '..._dioCookieHeader(<String, Object?>{$entries}, [${headers.join(', ')}])';
  }

  /// Dart string literal of [value].
  static String dartString(String value) {
    final escaped = value
        .replaceAll(r'\', r'\\')
        .replaceAll("'", r"\'")
        .replaceAll(r'$', r'\$')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r')
        .replaceAll('\t', r'\t');

    return "'$escaped'";
  }
}

/// Collects the run-time helpers used by one generated file and emits their
/// source, each at most once, in a fixed order.
class SerializationHelpers {
  static const parameterText = r'_$parameterText';
  static const parameterJson = r'_$parameterJson';
  static const parameterItems = r'_$parameterItems';
  static const parameterList = r'_$parameterList';
  static const pathParameter = r'_$pathParameter';
  static const queryObject = r'_$queryObject';
  static const cookieHeader = r'_$cookieHeader';
  static const dioQueryList = '_dioQueryList';
  static const dioQueryObject = '_dioQueryObject';
  static const dioCookieHeader = '_dioCookieHeader';

  static const _dependencies = <String, List<String>>{
    parameterText: [parameterJson],
    parameterItems: [parameterText, parameterJson],
    parameterList: [parameterItems],
    pathParameter: [parameterItems, parameterJson],
    queryObject: [parameterJson],
    cookieHeader: [parameterItems],
    dioQueryList: [parameterItems],
    dioQueryObject: [parameterJson],
    dioCookieHeader: [cookieHeader],
  };

  final _used = <String>{};

  bool get isEmpty => _used.isEmpty;

  void clear() => _used.clear();

  void use(String helper) {
    if (_used.add(helper)) {
      _dependencies[helper]?.forEach(use);
    }
  }

  /// Source of the used helpers, empty when none is used.
  String get source => _sources.entries
      .where((e) => _used.contains(e.key))
      .map((e) => '// ignore: unused_element\n${e.value}')
      .join('\n');

  static const _sources = <String, String>{
    parameterText: r'''
String _$parameterText(Object? value) {
  // A union is written as its JSON value, not as the JSON text of toString().
  final json = _$parameterJson(value);
  if (json is DateTime) {
    return json.toUtc().toIso8601String();
  }
  return (json is Map || json is Iterable ? value : json).toString();
}
''',
    parameterJson: r'''
Object? _$parameterJson(Object? value) {
  if (value == null ||
      value is Map ||
      value is Iterable ||
      value is String ||
      value is num ||
      value is bool ||
      value is DateTime ||
      value is Enum) {
    return value;
  }
  // Generated models and unions.
  try {
    return (value as dynamic).toJson();
  } on NoSuchMethodError {
    // No toJson(), e.g. a model left out of generate_to_json_for: sent as
    // its toString(), as before.
    return value;
  }
}
''',
    parameterItems: r'''
List<String> _$parameterItems(
  Object? value, {
  bool keepNulls = false,
  bool explode = false,
  String Function(String text)? encode,
}) {
  String text(Object? item) {
    final result = item == null ? '' : _$parameterText(item);
    return encode == null ? result : encode(result);
  }

  final json = _$parameterJson(value);
  final result = <String>[];
  if (json is Map) {
    json.forEach((key, item) {
      if (item == null && !keepNulls) {
        return;
      }
      if (explode) {
        result.add('${text(key)}=${text(item)}');
      } else {
        result
          ..add(text(key))
          ..add(text(item));
      }
    });
  } else if (json is Iterable) {
    for (final item in json) {
      if (item != null || keepNulls) {
        result.add(text(item));
      }
    }
  } else if (json != null) {
    result.add(text(json));
  }
  return result;
}
''',
    parameterList: r'''
String? _$parameterList(
  Object? value,
  String delimiter, {
  bool keepNulls = false,
  bool explode = false,
}) {
  if (value == null) {
    return null;
  }
  return _$parameterItems(
    value,
    keepNulls: keepNulls,
    explode: explode,
  ).join(delimiter);
}
''',
    pathParameter: r'''
String _$pathParameter(
  String name,
  Object? value, {
  String style = 'simple',
  bool explode = false,
  String delimiter = ',',
}) {
  final json = _$parameterJson(value);
  final items = json == null
      ? const ['null']
      : _$parameterItems(json, explode: explode, encode: Uri.encodeComponent);
  final key = Uri.encodeComponent(name);
  switch (style) {
    case 'label':
      // Nothing to write for an empty array, and a segment that is only '.'
      // would be removed from the path as a dot segment.
      return items.isEmpty ? '' : '.${items.join(explode ? '.' : ',')}';
    case 'matrix':
      if (explode && items.isNotEmpty) {
        return items
            .map((item) => json is Map
                ? ';$item'
                : item.isEmpty
                    ? ';$key'
                    : ';$key=$item')
            .join();
      }
      final text = items.join(',');
      return text.isEmpty ? ';$key' : ';$key=$text';
    default:
      return items.join(delimiter);
  }
}
''',
    queryObject: r'''
Map<String, dynamic> _$queryObject(
  Object? value, {
  String? name,
  bool keepNulls = false,
}) {
  final result = <String, dynamic>{};
  void add(String? key, Object? item) {
    final json = _$parameterJson(item);
    if (json is Map) {
      json.forEach((property, child) {
        final encoded = Uri.encodeComponent('$property');
        add(key == null ? encoded : '$key[$encoded]', child);
      });
    } else if (key != null && (json != null || keepNulls)) {
      result[key] = json;
    }
  }

  add(name == null ? null : Uri.encodeComponent(name), value);
  return result;
}
''',
    cookieHeader: r'''
String? _$cookieHeader(Map<String, Object?> cookies, [Object? existing]) {
  // Percent-encodes what a cookie value can not carry (RFC 6265
  // cookie-octet) and '%'.
  String encode(String text) {
    final result = StringBuffer();
    for (final rune in text.runes) {
      final isCookieOctet = rune == 0x21 ||
          (rune >= 0x23 && rune <= 0x2B && rune != 0x25) ||
          (rune >= 0x2D && rune <= 0x3A) ||
          (rune >= 0x3C && rune <= 0x5B) ||
          (rune >= 0x5D && rune <= 0x7E);
      final character = String.fromCharCode(rune);
      result.write(isCookieOctet ? character : Uri.encodeComponent(character));
    }
    return result.toString();
  }

  final generated = <String, String>{};
  cookies.forEach((name, value) {
    if (value != null) {
      generated[name] = _$parameterItems(value, encode: encode).join(',');
    }
  });
  final existingText =
      existing is Iterable ? existing.join('; ') : existing?.toString();
  if (generated.isEmpty) {
    return existingText;
  }
  final kept = (existingText ?? '')
      .split(';')
      .map((pair) => pair.trim())
      .where((pair) =>
          pair.isNotEmpty &&
          !generated.containsKey(pair.split('=').first.trim()));
  return [
    ...kept,
    for (final cookie in generated.entries) '${cookie.key}=${cookie.value}',
  ].join('; ');
}
''',
    dioQueryList: r'''
Map<String, dynamic> _dioQueryList(
  String name,
  Object? value,
  dio.ListFormat format, {
  bool keepNulls = false,
}) {
  if (value == null) {
    return keepNulls ? <String, dynamic>{name: ''} : <String, dynamic>{};
  }
  final items = _$parameterItems(value, keepNulls: keepNulls);
  if (items.isEmpty && !keepNulls) {
    return <String, dynamic>{};
  }
  return <String, dynamic>{
    // Dio writes ListFormat.tsv as a literal backslash-t.
    name: format == dio.ListFormat.tsv
        ? items.join('\t')
        : dio.ListParam<String>(items, format),
  };
}
''',
    dioQueryObject: r'''
Map<String, dynamic> _dioQueryObject(
  String? name,
  Object? value, {
  bool keepNulls = false,
}) {
  // Dio writes a null as a key without '='. Nulls are left out, or sent as
  // empty values when keepNulls, also inside nested objects and lists.
  Object? convert(Object? item) {
    final json = _$parameterJson(item);
    if (json is Map) {
      return <String, dynamic>{
        for (final entry in json.entries)
          if (entry.value != null || keepNulls)
            '${entry.key}': convert(entry.value) ?? '',
      };
    }
    if (json is Iterable) {
      return [
        for (final element in json)
          if (element != null || keepNulls) convert(element) ?? '',
      ];
    }
    return _dioParameterValue(json);
  }

  final json = convert(value);
  if (json is Map<String, dynamic>) {
    return name == null ? json : <String, dynamic>{name: json};
  }
  // Not an object: nothing to explode, a deepObject is sent as one value.
  if (name == null || (json == null && !keepNulls)) {
    return <String, dynamic>{};
  }
  return <String, dynamic>{name: json ?? ''};
}
''',
    dioCookieHeader: r'''
Map<String, Object?> _dioCookieHeader(
  Map<String, Object?> cookies,
  List<Map<String, dynamic>?> headers,
) {
  // Like Dio, the last Cookie header wins, keys compared case-insensitively.
  Object? existing;
  for (final map in headers) {
    map?.forEach((key, value) {
      if (value != null && key.toLowerCase() == 'cookie') {
        existing = value;
      }
    });
  }
  final cookie = _$cookieHeader(cookies, existing);
  return cookie == null
      ? <String, Object?>{}
      : <String, Object?>{'cookie': cookie};
}
''',
  };
}

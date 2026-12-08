import 'package:collection/collection.dart';

/// A declared response of an operation, a variant of its result with
/// `result_per_status`.
class ResultVariant {
  ResultVariant(
    this.status, {
    this.valueType = '',
    this.itemType = '',
    this.docComment = '',
  });

  /// Key of the response in the spec, like `404`, `4XX` or `default`.
  final String status;

  /// Type of the decoded body, empty for a response without a body.
  final String valueType;

  /// The item type of [valueType] for the decoder, like the `Item` of
  /// Chopper's `send<ResultType, Item>`.
  final String itemType;

  /// The description of the response as `///` lines, or empty.
  final String docComment;

  bool get _isCode => RegExp(r'^[1-5]\d\d$').hasMatch(status);

  bool get _isRange =>
      RegExp(r'^[1-5]XX$', caseSensitive: false).hasMatch(status);
}

/// The result of an operation with `result_per_status`: a sealed class with
/// one variant per declared response, and the `switch` on the status code
/// that picks the variant in the generated method.
class OperationResult {
  /// Keys of [declared] that are no status code, no range and not `default`
  /// get no variant. Without a declared `default` the result gets one
  /// without a value, for every status that no other variant matches.
  OperationResult(
    this.baseName,
    List<ResultVariant> declared, {
    required this.isDio,
  }) : variants = [
         ...declared.where((variant) => variant._isCode),
         ...declared.where((variant) => variant._isRange),
         declared.firstWhereOrNull((variant) => variant.status == 'default') ??
             ResultVariant('default'),
       ];

  /// The name the classes of the operation start with, as in
  /// `PetsGet$Response`.
  final String baseName;

  /// In the order a status code is matched: exact codes, ranges, `default`.
  final List<ResultVariant> variants;

  final bool isDio;

  String get name => '$baseName\$Result';

  /// The sealed class and its variants.
  String classes() {
    final responseType = isDio ? 'dio.Response' : 'chopper.Response';
    final result = StringBuffer('''
sealed class $name {
  const $name(this.response);

  final $responseType response;
}
''');

    for (final variant in variants) {
      final className = _className(variant);

      if (variant.valueType.isEmpty) {
        result.write('''
${variant.docComment}final class $className extends $name {
  const $className(super.response);
}
''');
        continue;
      }

      // A body that does not fit its type makes the response a Default
      // without a value, see [switchCode].
      final valueType = variant.status == 'default'
          ? _nullable(variant.valueType)
          : variant.valueType;

      result.write('''
${variant.docComment}final class $className extends $name {
  const $className(super.response, this.value);

  final $valueType value;
}
''');
    }

    return result.toString();
  }

  /// Returns the variant for the status code of `$response`. When the body
  /// cannot be decoded as the type of that variant, returns the Default
  /// variant without a value.
  String switchCode() {
    final cases = variants.map((variant) {
      final arguments = variant.valueType.isEmpty
          ? r'$response'
          : '\$response, ${_decode(variant)}';

      return '${_pattern(variant)} => ${_className(variant)}($arguments),';
    });

    final code =
        'return switch (\$response.statusCode) {\n${cases.join('\n')}\n};';

    if (variants.every((variant) => variant.valueType.isEmpty)) {
      return code;
    }

    final fallback = variants.last;
    final arguments = fallback.valueType.isEmpty
        ? r'$response'
        : r'$response, null';

    return '''
// A body that does not fit the type declared for its status gives
// ${_className(fallback)}, as an undeclared status does.
try {
  $code
} catch (_) {
  return ${_className(fallback)}($arguments);
}''';
  }

  static String _nullable(String type) =>
      type.endsWith('?') || type == 'dynamic' ? type : '$type?';

  String _className(ResultVariant variant) {
    final suffix = variant.status == 'default'
        ? 'Default'
        : variant.status.toUpperCase();

    return '$baseName\$$suffix';
  }

  String _pattern(ResultVariant variant) {
    if (variant._isCode) {
      return variant.status;
    }

    if (variant._isRange) {
      final first = int.parse(variant.status[0]) * 100;
      final range = '>= $first && < ${first + 100}';

      // The status code of a Dio response is nullable.
      return isDio ? 'int() && $range' : range;
    }

    return '_';
  }

  String _decode(ResultVariant variant) {
    final types = '<${variant.valueType}, ${variant.itemType}>';

    if (isDio) {
      return '_dioDecodeBody$types(\$response)';
    }

    return 'await _chopperDecodeBody$types(this.client, \$response)';
  }

  /// Helper of the Chopper methods, emitted once per file.
  static const chopperHelper = r'''
// Chopper only decodes the body of a 2xx response. This decodes the body of
// a response of any status the same way, with the converter of the client.
// ignore: unused_element
Future<ResultType> _chopperDecodeBody<ResultType, Item>(
  chopper.ChopperClient client,
  chopper.Response response,
) async {
  final body = chopper.Response<String>(response.base, response.bodyString);
  final decoded = await client.converter!.convertResponse<ResultType, Item>(body);

  return decoded.body as ResultType;
}
''';
}

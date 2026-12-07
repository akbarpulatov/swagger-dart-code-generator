/// Numbers that JavaScript represents differently from the Dart VM.
///
/// Compiled to JavaScript, `1.0` is the same number as `1` and prints as
/// `1`, and integers beyond 2^53 lose precision. The generator turns some
/// numbers of a spec into text (enum values, for example), so for such
/// numbers the page can generate different code than the builder.
library;

import 'package:yaml/yaml.dart';

import 'spec_input.dart';

/// Whether this code runs compiled to JavaScript.
final bool runsAsJavaScript = identical(1, 1.0);

const _maxSafeInteger = 9007199254740991;

/// A number in the spec whose text the generator may print differently in
/// the browser.
class DriftingNumber {
  const DriftingNumber(this.text, this.position);

  /// The number as written in the spec, e.g. `1.0`.
  final String text;

  /// Where it is.
  final TextPosition position;
}

/// Numbers in [text] (a spec in [format]) written with a fraction or an
/// exponent but with an integral value (`1.0`, `2e3`), and integers beyond
/// 2^53. Returns at most [limit] of them.
List<DriftingNumber> findDriftingNumbers(
  String text,
  SpecFormat format, {
  int limit = 3,
}) {
  final found = <DriftingNumber>[];
  void check(String token, int offset) {
    if (found.length < limit && _drifts(token)) {
      found.add(DriftingNumber(token, positionOf(text, offset)));
    }
  }

  if (format == SpecFormat.json) {
    for (final match in _jsonToken.allMatches(text)) {
      final token = match[0]!;
      if (token.codeUnitAt(0) != 0x22 /* " */ ) {
        check(token, match.start);
        if (found.length >= limit) {
          break;
        }
      }
    }
    return found;
  }

  final YamlNode root;
  try {
    root = loadYamlNode(text);
  } catch (_) {
    return found;
  }
  final pending = <YamlNode>[root];
  while (pending.isNotEmpty && found.length < limit) {
    final node = pending.removeLast();
    if (node is YamlMap) {
      pending
        ..addAll(node.nodes.keys.cast<YamlNode>())
        ..addAll(node.nodes.values);
    } else if (node is YamlList) {
      pending.addAll(node.nodes);
    } else if (node is YamlScalar && node.value is num) {
      check(node.span.text, node.span.start.offset);
    }
  }
  found.sort((a, b) => a.position.offset.compareTo(b.position.offset));
  return found;
}

/// JSON strings (skipped) and numbers.
final _jsonToken = RegExp(
  r'"(?:[^"\\]|\\.)*"|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?',
);

bool _drifts(String token) {
  final lower = token.toLowerCase();
  if (lower.contains('0x') || lower.contains('0o')) {
    // YAML hexadecimal / octal integers ("0x1E" is not an exponent).
    return false;
  }
  final value = num.tryParse(token);
  if (value == null || !value.isFinite) {
    return false;
  }
  final hasFractionOrExponent = token.contains(RegExp('[.eE]'));
  if (hasFractionOrExponent) {
    return value == value.truncateToDouble();
  }
  return value.abs() > _maxSafeInteger;
}

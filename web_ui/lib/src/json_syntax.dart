/// Locates the first syntax error in a JSON text.
///
/// `jsonDecode` compiled to JavaScript uses `JSON.parse`, whose
/// `FormatException` carries no offset, so the page finds the position
/// itself. The checker is only run after `jsonDecode` failed.
library;

/// A JSON syntax error: what is wrong and where.
class JsonSyntaxError {
  const JsonSyntaxError(this.message, this.offset);

  /// What is wrong, e.g. `Unexpected "}", expected a value`.
  final String message;

  /// Index in the text where the problem was found.
  final int offset;

  @override
  String toString() => 'JsonSyntaxError($message at $offset)';
}

const _quote = 0x22;
const _backslash = 0x5C;
const _comma = 0x2C;
const _colon = 0x3A;
const _openBrace = 0x7B;
const _closeBrace = 0x7D;
const _openBracket = 0x5B;
const _closeBracket = 0x5D;
const _minus = 0x2D;
const _plus = 0x2B;
const _dot = 0x2E;
const _zero = 0x30;
const _nine = 0x39;

/// Returns the first syntax error in [text] as strict JSON (RFC 8259, the
/// grammar of `JSON.parse` and `jsonDecode`), or `null` if it is valid.
JsonSyntaxError? findJsonSyntaxError(String text) => _JsonChecker(text).check();

enum _Container { object, array }

class _JsonChecker {
  _JsonChecker(this.text);

  final String text;
  final _stack = <_Container>[];
  int _index = 0;

  int get _length => text.length;

  JsonSyntaxError? check() {
    var expectValue = true;

    while (true) {
      _skipSpace();

      if (expectValue) {
        if (_index >= _length) {
          return _unexpected('a value');
        }
        final c = text.codeUnitAt(_index);

        if (c == _openBrace) {
          _index++;
          _skipSpace();
          if (_index < _length && text.codeUnitAt(_index) == _closeBrace) {
            _index++;
            expectValue = false;
            continue;
          }
          _stack.add(_Container.object);
          final error = _member();
          if (error != null) {
            return error;
          }
          continue;
        }

        if (c == _openBracket) {
          _index++;
          _skipSpace();
          if (_index < _length && text.codeUnitAt(_index) == _closeBracket) {
            _index++;
            expectValue = false;
            continue;
          }
          _stack.add(_Container.array);
          continue;
        }

        final error = _scalar();
        if (error != null) {
          return error;
        }
        expectValue = false;
        continue;
      }

      // After a value.
      if (_stack.isEmpty) {
        if (_index < _length) {
          return _unexpected('the end of the document');
        }
        return null;
      }

      final container = _stack.last;
      final close = container == _Container.object
          ? _closeBrace
          : _closeBracket;
      final expected = container == _Container.object
          ? '"," or "}"'
          : '"," or "]"';

      if (_index >= _length) {
        return _unexpected(expected);
      }
      final c = text.codeUnitAt(_index);

      if (c == _comma) {
        _index++;
        if (container == _Container.object) {
          final error = _member();
          if (error != null) {
            return error;
          }
        }
        expectValue = true;
        continue;
      }

      if (c == close) {
        _index++;
        _stack.removeLast();
        continue;
      }

      return _unexpected(expected);
    }
  }

  /// Reads `"name" :` of an object member, leaving the index at the value.
  JsonSyntaxError? _member() {
    _skipSpace();
    if (_index >= _length || text.codeUnitAt(_index) != _quote) {
      return _unexpected('a property name in double quotes');
    }
    final error = _string();
    if (error != null) {
      return error;
    }
    _skipSpace();
    if (_index >= _length || text.codeUnitAt(_index) != _colon) {
      return _unexpected('":" after the property name');
    }
    _index++;
    return null;
  }

  JsonSyntaxError? _scalar() {
    final c = text.codeUnitAt(_index);
    if (c == _quote) {
      return _string();
    }
    if (c == _minus || (c >= _zero && c <= _nine)) {
      return _number();
    }
    for (final literal in const ['true', 'false', 'null']) {
      if (text.startsWith(literal, _index)) {
        _index += literal.length;
        return null;
      }
    }
    return _unexpected('a value');
  }

  JsonSyntaxError? _string() {
    final start = _index;
    _index++; // Opening quote.
    while (_index < _length) {
      final c = text.codeUnitAt(_index);
      if (c == _quote) {
        _index++;
        return null;
      }
      if (c < 0x20) {
        return JsonSyntaxError(
          c == 0x0A
              ? 'Line break inside a string (write it as \\n, or close the '
                    'string)'
              : 'Control character U+${_hex4(c)} inside a string',
          _index,
        );
      }
      if (c == _backslash) {
        if (_index + 1 >= _length) {
          break;
        }
        final escaped = text.codeUnitAt(_index + 1);
        if (escaped == 0x75 /* u */ ) {
          for (var k = 2; k < 6; k++) {
            if (_index + k >= _length ||
                !_isHexDigit(text.codeUnitAt(_index + k))) {
              return JsonSyntaxError(
                'Invalid \\u escape: expected four hexadecimal digits',
                _index,
              );
            }
          }
          _index += 6;
          continue;
        }
        if (!'"\\/bfnrt'.codeUnits.contains(escaped)) {
          return JsonSyntaxError(
            'Invalid escape sequence \\${String.fromCharCode(escaped)}',
            _index,
          );
        }
        _index += 2;
        continue;
      }
      _index++;
    }
    return JsonSyntaxError('Unterminated string', start);
  }

  JsonSyntaxError? _number() {
    final start = _index;
    if (text.codeUnitAt(_index) == _minus) {
      _index++;
    }
    if (_index >= _length || !_isDigit(text.codeUnitAt(_index))) {
      return JsonSyntaxError('Invalid number', start);
    }
    if (text.codeUnitAt(_index) == _zero) {
      _index++;
    } else {
      _skipDigits();
    }
    if (_index < _length && text.codeUnitAt(_index) == _dot) {
      _index++;
      if (_index >= _length || !_isDigit(text.codeUnitAt(_index))) {
        return JsonSyntaxError(
          'Invalid number: digits expected after "."',
          start,
        );
      }
      _skipDigits();
    }
    if (_index < _length && (text.codeUnitAt(_index) | 0x20) == 0x65 /* e */ ) {
      _index++;
      if (_index < _length &&
          (text.codeUnitAt(_index) == _plus ||
              text.codeUnitAt(_index) == _minus)) {
        _index++;
      }
      if (_index >= _length || !_isDigit(text.codeUnitAt(_index))) {
        return JsonSyntaxError(
          'Invalid number: digits expected in the exponent',
          start,
        );
      }
      _skipDigits();
    }
    return null;
  }

  void _skipDigits() {
    while (_index < _length && _isDigit(text.codeUnitAt(_index))) {
      _index++;
    }
  }

  void _skipSpace() {
    while (_index < _length) {
      final c = text.codeUnitAt(_index);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
        _index++;
      } else {
        return;
      }
    }
  }

  JsonSyntaxError _unexpected(String expected) {
    if (_index >= _length) {
      return JsonSyntaxError(
        'Unexpected end of the text, expected $expected',
        _length,
      );
    }
    return JsonSyntaxError(
      'Unexpected ${_describe(_index)}, expected $expected',
      _index,
    );
  }

  String _describe(int index) {
    final c = text.codeUnitAt(index);
    if (c == _quote) {
      return "'\"'";
    }
    if (c > 0x20 && c < 0x7F) {
      return '"${String.fromCharCode(c)}"';
    }
    if (c >= 0xD800 && c <= 0xDBFF && index + 1 < _length) {
      final low = text.codeUnitAt(index + 1);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        final codePoint = 0x10000 + ((c - 0xD800) << 10) + (low - 0xDC00);
        return 'character U+${codePoint.toRadixString(16).toUpperCase()}';
      }
    }
    return 'character U+${_hex4(c)}';
  }
}

bool _isDigit(int c) => c >= _zero && c <= _nine;

bool _isHexDigit(int c) =>
    _isDigit(c) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66);

String _hex4(int c) => c.toRadixString(16).toUpperCase().padLeft(4, '0');

import 'dart:convert';

import 'package:swagger_dart_code_generator_web_ui/src/json_syntax.dart';
import 'package:test/test.dart';

/// Expects [text] to be valid JSON for both the checker and the VM parser.
void _expectValid(String text) {
  expect(
    findJsonSyntaxError(text),
    isNull,
    reason: 'checker rejected ${jsonEncode(text)}',
  );
  expect(
    () => jsonDecode(text),
    returnsNormally,
    reason: 'test input must be valid JSON',
  );
}

/// Expects the checker to report an error in [text] at [offset] whose
/// message matches [message]; the VM parser must reject [text] too.
JsonSyntaxError _expectError(String text, int offset, Object message) {
  expect(
    () => jsonDecode(text),
    throwsFormatException,
    reason: 'test input must be invalid JSON: ${jsonEncode(text)}',
  );
  final error = findJsonSyntaxError(text);
  expect(error, isNotNull, reason: 'no error found in ${jsonEncode(text)}');
  expect(error!.offset, offset, reason: '$error in ${jsonEncode(text)}');
  expect(error.message, message, reason: jsonEncode(text));
  expect(error.toString(), contains('${error.offset}'));
  return error;
}

void main() {
  group('valid JSON', () {
    test('objects and arrays', () {
      _expectValid('{}');
      _expectValid('[]');
      _expectValid('{ }');
      _expectValid('[ \n ]');
      _expectValid('{"a": 1}');
      _expectValid('{"a": 1, "b": [true, false, null], "c": {"d": "e"}}');
      _expectValid('[1, "two", [3], {"four": 4}]');
      _expectValid(' \t\r\n{"a" : [ 1 , 2 ] }\r\n ');
    });

    test('nested', () {
      _expectValid('{"a": {"b": {"c": [[[{}]], [[]]]}}}');
      _expectValid('[[[[[[[[[[]]]]]]]]]]');
      _expectValid('{"a": [{"b": [{"c": []}, {}]}]}');
    });

    test('numbers', () {
      for (final number in [
        '0',
        '-0',
        '1',
        '-1',
        '0.5',
        '-0.5',
        '10',
        '123456789',
        '1e10',
        '1E10',
        '1e+10',
        '1e-10',
        '-1.25E-3',
        '0e0',
        '3.14159',
        '1.0e400',
      ]) {
        _expectValid(number);
        _expectValid('[$number]');
        _expectValid('{"n": $number}');
      }
    });

    test('strings with escapes', () {
      _expectValid(r'"plain"');
      _expectValid(r'""');
      _expectValid(r'"\" \\ \/ \b \f \n \r \t"');
      _expectValid(r'"Aéé😀"');
      _expectValid(r'{"key \"quoted\"": "\\"}');
    });

    test('unicode text', () {
      _expectValid('{"ключ": "значение", "emoji": "😀", "ü": "ß"}');
      _expectValid('["\u007F", " ", "￿"]');
    });

    test('top-level scalars', () {
      _expectValid('"x"');
      _expectValid('1');
      _expectValid('-2.5');
      _expectValid('true');
      _expectValid('false');
      _expectValid('null');
      _expectValid('  null  ');
    });

    test('the pet store example specs', () {
      // A realistic document passes as well.
      const text = '''
{
  "swagger": "2.0",
  "info": {"title": "Pets", "version": "1.0.0"},
  "paths": {
    "/pets/{id}": {
      "get": {
        "parameters": [{"name": "id", "in": "path", "required": true,
          "type": "integer", "format": "int64", "minimum": -1e3}],
        "responses": {"200": {"description": "ok \\u00e9"}}
      }
    }
  }
}''';
      _expectValid(text);
    });
  });

  group('invalid JSON', () {
    test('trailing comma in an object', () {
      const text = '{"a": 1,}';
      _expectError(text, text.indexOf('}'), contains('property name'));
      _expectError(
        '{"a": 1, }',
        9,
        'Unexpected "}", expected a property name in double quotes',
      );
    });

    test('trailing comma in an array', () {
      _expectError('[1, 2,]', 6, 'Unexpected "]", expected a value');
    });

    test('missing comma', () {
      _expectError(
        '{"a": 1 "b": 2}',
        8,
        'Unexpected \'"\', expected "," or "}"',
      );
      _expectError('[1 2]', 3, 'Unexpected "2", expected "," or "]"');
    });

    test('missing colon', () {
      _expectError(
        '{"a" 1}',
        5,
        'Unexpected "1", expected ":" after the property name',
      );
      _expectError('{"a"}', 4, contains('":"'));
    });

    test('single-quoted strings', () {
      _expectError(
        "{'a': 1}",
        1,
        'Unexpected "\'", expected a property name in double quotes',
      );
      _expectError("[\"a\", 'b']", 6, 'Unexpected "\'", expected a value');
    });

    test('unquoted key', () {
      _expectError(
        '{a: 1}',
        1,
        'Unexpected "a", expected a property name in double quotes',
      );
    });

    test('unterminated string points at its start', () {
      _expectError('{"a": "bc', 6, 'Unterminated string');
      _expectError('{"a', 1, 'Unterminated string');
      _expectError('"abc\\', 0, 'Unterminated string');
      _expectError('["x", "y\\"]', 6, 'Unterminated string');
    });

    test('raw line break or control character in a string', () {
      final error = _expectError('{"a": "b\nc"}', 8, contains('Line break'));
      expect(error.message, contains(r'\n'));
      _expectError('["a\tb"]', 3, 'Control character U+0009 inside a string');
      _expectError('["a\u0000"]', 3, contains('U+0000'));
    });

    test('invalid escapes', () {
      _expectError(r'["a\x"]', 3, r'Invalid escape sequence \x');
      _expectError(r'["\a"]', 2, contains('escape'));
      _expectError("[\"\\'\"]", 2, r"Invalid escape sequence \'");
    });

    test('bad \\u escapes', () {
      _expectError(r'["\u12"]', 2, contains('four hexadecimal digits'));
      _expectError(r'["\u12G4"]', 2, contains(r'\u'));
      _expectError(r'["\u', 2, contains(r'\u'));
      _expectError(r'["ab\uXYZW"]', 4, contains(r'\u'));
    });

    test('leading zero', () {
      _expectError('01', 1, contains('"1"'));
      _expectError('[01]', 2, contains('"1"'));
      _expectError('-01', 2, contains('"1"'));
    });

    test('incomplete numbers', () {
      _expectError('1.', 0, contains('after "."'));
      _expectError('[1.]', 1, contains('after "."'));
      _expectError('-', 0, 'Invalid number');
      _expectError('[-]', 1, 'Invalid number');
      _expectError('-a', 0, 'Invalid number');
      _expectError('1e', 0, contains('exponent'));
      _expectError('1e+', 0, contains('exponent'));
      _expectError('[2E-]', 1, contains('exponent'));
      _expectError('.5', 0, 'Unexpected ".", expected a value');
      _expectError('+1', 0, 'Unexpected "+", expected a value');
    });

    test('literals that are not JSON', () {
      _expectError('NaN', 0, 'Unexpected "N", expected a value');
      _expectError('[Infinity]', 1, contains('"I"'));
      _expectError('tru', 0, 'Unexpected "t", expected a value');
      _expectError('[nul]', 1, contains('"n"'));
      _expectError('True', 0, contains('"T"'));
      _expectError('undefined', 0, contains('expected a value'));
    });

    test('garbage after the top-level value', () {
      _expectError(
        '{} x',
        3,
        'Unexpected "x", expected the end of the document',
      );
      _expectError('{"a": 1}}', 8, contains('end of the document'));
      _expectError('[1] [2]', 4, contains('end of the document'));
      _expectError('truex', 4, contains('end of the document'));
      _expectError('"a" "b"', 4, contains('end of the document'));
    });

    test('empty text and white space only', () {
      _expectError('', 0, 'Unexpected end of the text, expected a value');
      _expectError(
        '  \n\t ',
        5,
        'Unexpected end of the text, expected a value',
      );
    });

    test('unclosed object or array', () {
      _expectError('{', 1, contains('end of the text'));
      _expectError('[', 1, 'Unexpected end of the text, expected a value');
      _expectError(
        '{"a": 1',
        7,
        'Unexpected end of the text, expected "," or "}"',
      );
      _expectError(
        '[1, [2]',
        7,
        'Unexpected end of the text, expected "," or "]"',
      );
      _expectError('{"a": ', 6, 'Unexpected end of the text, expected a value');
      _expectError('{"a": [', 7, contains('expected a value'));
    });

    test('mismatched brackets', () {
      _expectError('[1}', 2, 'Unexpected "}", expected "," or "]"');
      _expectError('{"a": 1]', 7, 'Unexpected "]", expected "," or "}"');
      _expectError(']', 0, 'Unexpected "]", expected a value');
      _expectError('}', 0, 'Unexpected "}", expected a value');
    });

    test('non-ASCII and invisible characters are named by code point', () {
      _expectError('{"a": 1 😀}', 8, contains('U+1F600'));
      _expectError('[1,  2]', 3, contains('U+00A0'));
      _expectError('﻿{}', 0, contains('U+FEFF'));
    });

    test('the offset is in the right line for multi-line text', () {
      const text = '{\n  "a": 1,\n  "b": 2\n  "c": 3\n}';
      final error = _expectError(
        text,
        text.indexOf('"c"'),
        contains('expected "," or "}"'),
      );
      expect(text.substring(0, error.offset).split('\n'), hasLength(4));
    });
  });

  group('agreement with jsonDecode', () {
    // Broken snippets: the checker must find an error exactly when
    // jsonDecode throws.
    const snippets = [
      '{"a": 1,}',
      '[1,]',
      '{"a" 1}',
      '{"a": 1 "b": 2}',
      "{'a': 1}",
      '{a: 1}',
      '{"a": "b',
      '{"a": "b\nc"}',
      r'["\x"]',
      r'["\u12"]',
      '01',
      '1.',
      '-',
      '1e',
      'NaN',
      'tru',
      '{} {}',
      '',
      '   ',
      '{',
      '[',
      '[}',
      '{"a": [1, 2}',
      '[1, , 2]',
      '{,}',
      '[,]',
      '{"a":: 1}',
      '{"a": 1,, "b": 2}',
      '{"a": .5}',
      '{"a": 0x10}',
      '{"a": +1}',
      '{"a": Infinity}',
      '{"a": undefined}',
      '["a" "b"]',
      '["\t"]',
      '/* comment */ {}',
      '{"a": 1} // comment',
      '{"a": 1}\u0000',
      ' {}',
      '{"a": -}',
      '{"a": 1e5.5}',
      '{"a": 1.5e}',
      '{"a": truefalse}',
      '{"a": nulll}',
      '{"\\u00zz": 1}',
      '{"a": "b"}}',
      '[[[]]',
      '[]]',
      // Valid snippets, to check agreement in the other direction.
      '{"a": 1}',
      '[1, 2.5e-3, -0, "x", true, false, null, {}, []]',
      '"\\u00e9\\n"',
      ' \r\n\t[ ] ',
      '{"": ""}',
      '{"a": {"a": {"a": {"a": [[[1]]]}}}}',
    ];

    for (final snippet in snippets) {
      test('agrees on ${jsonEncode(snippet)}', () {
        Object? vmError;
        try {
          jsonDecode(snippet);
        } on FormatException catch (e) {
          vmError = e;
        }
        final error = findJsonSyntaxError(snippet);
        expect(
          error != null,
          vmError != null,
          reason: 'checker: $error, jsonDecode: $vmError',
        );
        if (error != null) {
          expect(error.offset, inInclusiveRange(0, snippet.length));
          expect(error.message, isNotEmpty);
        }
      });
    }

    test('mutations of a valid document agree too', () {
      const valid =
          '{"openapi": "3.0.0", "info": {"title": "x", "version": "1"}, '
          '"paths": {"/a": {"get": {"responses": {"200": {"description": '
          '"ok"}}}}}, "n": [1, -2.5e3, true, null]}';
      expect(findJsonSyntaxError(valid), isNull);
      final disagreements = <String>[];
      // Delete each character, and replace each by a few others.
      for (var i = 0; i < valid.length; i++) {
        final variants = [
          valid.replaceRange(i, i + 1, ''),
          for (final c in const [',', ':', '"', '}', ']', 'x', '0', ' '])
            valid.replaceRange(i, i + 1, c),
        ];
        for (final text in variants) {
          var vmFails = false;
          try {
            jsonDecode(text);
          } on FormatException {
            vmFails = true;
          }
          if ((findJsonSyntaxError(text) != null) != vmFails) {
            disagreements.add(text);
          }
        }
      }
      expect(disagreements, isEmpty);
    });
  });

  group('robustness', () {
    test('100000 nested "[" do not overflow the stack', () {
      final open = '[' * 100000;
      final error = findJsonSyntaxError(open);
      expect(error, isNotNull);
      expect(error!.offset, open.length);
      expect(error.message, contains('end of the text'));

      final balanced = '${'[' * 100000}${']' * 100000}';
      expect(findJsonSyntaxError(balanced), isNull);

      final objects = '${'{"a":' * 100000}1${'}' * 100000}';
      expect(findJsonSyntaxError(objects), isNull);

      final broken = '${'{"a":[' * 50000}1,${']}' * 50000}';
      final brokenError = findJsonSyntaxError(broken);
      expect(brokenError, isNotNull);
      expect(brokenError!.offset, broken.indexOf(',') + 1);
    });

    test('a large valid document is accepted', () {
      final items = List.generate(
        20000,
        (i) => '{"id": $i, "name": "item $i", "tags": ["a", "b"]}',
      );
      expect(findJsonSyntaxError('[${items.join(', ')}]'), isNull);
    });
  });
}

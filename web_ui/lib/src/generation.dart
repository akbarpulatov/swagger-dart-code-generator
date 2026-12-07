/// Runs the generator for the page and turns every outcome into a
/// [GenerationResult].
library;

import 'dart:convert';

import 'package:yaml/yaml.dart';

import 'generator_api.dart';
import 'js_numbers.dart';
import 'json_syntax.dart';
import 'options.dart';
import 'spec_input.dart';

/// The issue tracker of the generator.
const issueTrackerUrl =
    'https://github.com/epam-cross-platform-lab/swagger-dart-code-generator/issues';

/// What the user entered.
class GenerationInput {
  const GenerationInput({
    required this.specText,
    required this.name,
    required this.formValues,
    this.optionsYaml = '',
    this.sourceFileName,
  });

  /// The spec, JSON or YAML.
  final String specText;

  /// The name of the spec, without extension (see [checkSpecName]).
  final String name;

  /// Values of the form controls by option key (see [formOptions]).
  final Map<String, Object?> formValues;

  /// The "More options" YAML.
  final String optionsYaml;

  /// The name of the opened file the spec came from, if it was not edited
  /// since.
  final String? sourceFileName;
}

/// The input field a problem is about.
enum InputField { spec, name, options, none }

/// How serious a [Notice] is.
enum NoticeKind { warning, info }

/// A message that does not stop the generation.
class Notice {
  const Notice(this.kind, this.message, {this.title, this.details});

  /// Warning or information.
  final NoticeKind kind;

  /// Short heading, if any.
  final String? title;

  /// The text.
  final String message;

  /// Longer text shown collapsed, if any.
  final String? details;

  @override
  String toString() =>
      '${kind.name}: ${title == null ? '' : '$title: '}$message';
}

/// Why the generation did not produce files.
class GenerationError {
  const GenerationError({
    required this.title,
    required this.message,
    this.details,
    this.field = InputField.none,
    this.offset,
    this.position,
    this.reportIssue = false,
  });

  /// Heading, e.g. "Invalid JSON".
  final String title;

  /// What is wrong.
  final String message;

  /// More text (a stack trace) to show collapsed.
  final String? details;

  /// The field to put the focus into.
  final InputField field;

  /// Where in [field] the problem is, to move the caret there.
  final int? offset;

  /// Line and column of [offset].
  final TextPosition? position;

  /// Whether to offer a link to the issue tracker.
  final bool reportIssue;

  @override
  String toString() => '$title: $message';
}

/// The outcome of [generate].
class GenerationResult {
  GenerationResult._({
    this.files = const {},
    this.error,
    this.notices = const [],
    this.names,
    this.options,
  });

  /// The generated files by name, in the order the generator returned them.
  final Map<String, String> files;

  /// Set when nothing was generated.
  final GenerationError? error;

  /// Warnings and information, also with an [error].
  final List<Notice> notices;

  /// The names used, when the name was valid.
  final SpecNames? names;

  /// The options used, when they were valid.
  final GeneratorOptions? options;

  /// Whether files were generated.
  bool get isSuccess => error == null;
}

/// Checks the input, runs the generator and maps every exception to a
/// [GenerationError]. Never throws.
///
/// [javaScriptNumbers] (default: whether this runs compiled to JavaScript)
/// adds a warning when the spec has numbers that JavaScript represents
/// differently from the Dart VM, see [findDriftingNumbers].
GenerationResult generate(GenerationInput input, {bool? javaScriptNumbers}) {
  try {
    return _generate(input, javaScriptNumbers ?? runsAsJavaScript);
  } catch (e, stack) {
    // Not expected: the steps below catch what they can raise.
    return GenerationResult._(
      error: GenerationError(
        title: 'The generator failed on this spec',
        message: '$e',
        details: '$stack',
        reportIssue: true,
      ),
    );
  }
}

GenerationResult _generate(GenerationInput input, bool javaScriptNumbers) {
  final notices = <Notice>[];

  GenerationResult failure(GenerationError error, {SpecNames? names}) =>
      GenerationResult._(error: error, notices: notices, names: names);

  var specText = input.specText;
  var bomLength = 0;
  if (specText.startsWith('﻿')) {
    specText = specText.substring(1);
    bomLength = 1;
  }

  if (specText.trim().isEmpty) {
    return failure(
      const GenerationError(
        title: 'No spec yet',
        message:
            'Paste a Swagger 2 or OpenAPI 3 spec (JSON or YAML), open a '
            'file, or load the sample.',
        field: InputField.spec,
      ),
    );
  }

  final format = detectSpecFormat(
    specText,
    sourceFileName: input.sourceFileName,
  );

  final nameCheck = checkSpecName(input.name, format: format);
  if (!nameCheck.isValid) {
    return failure(
      GenerationError(
        title: 'Invalid name',
        message: nameCheck.error!,
        field: InputField.name,
      ),
    );
  }
  final names = nameCheck.names!;

  // Options.
  final effective = mergeOptions(input.formValues, input.optionsYaml);
  for (final warning in effective.yaml.warnings) {
    notices.add(Notice(NoticeKind.warning, warning.message));
  }
  if (effective.yaml.ignoredBuilderKeys.isNotEmpty) {
    notices.add(
      Notice(
        NoticeKind.info,
        '${effective.yaml.ignoredBuilderKeys.join(', ')} '
        '${effective.yaml.ignoredBuilderKeys.length == 1 ? 'is' : 'are'} '
        'ignored here: this page reads no folders and fetches no URLs.',
      ),
    );
  }
  if (effective.errors.isNotEmpty) {
    final first = effective.errors.first;
    return failure(
      GenerationError(
        title: effective.errors.length == 1
            ? 'Problem in the options'
            : '${effective.errors.length} problems in the options',
        message: effective.errors.map((e) => e.message).join('\n'),
        field: InputField.options,
        offset: first.offset,
      ),
      names: names,
    );
  }

  // The spec.
  final decoded = _decodeSpec(specText, format, input.sourceFileName);
  if (decoded.error != null) {
    final error = decoded.error!;
    return failure(
      GenerationError(
        title: error.title,
        message: error.message,
        field: InputField.spec,
        offset: error.offset == null ? null : error.offset! + bomLength,
        position: error.position,
      ),
      names: names,
    );
  }
  final spec = decoded.map!;
  if (!spec.containsKey('swagger') && !spec.containsKey('openapi')) {
    notices.add(
      const Notice(
        NoticeKind.warning,
        'This does not look like a Swagger 2 or OpenAPI 3 document: it has '
        'neither a "swagger" nor an "openapi" key. It is generated as '
        'Swagger 2, as the builder would do.',
      ),
    );
  }
  if (javaScriptNumbers) {
    final drifting = findDriftingNumbers(specText, format);
    if (drifting.isNotEmpty) {
      notices.add(_numbersNotice(drifting));
    }
  }

  final GeneratorOptions options;
  try {
    options = GeneratorOptions.fromJson(effective.optionMap);
  } catch (e, stack) {
    // GeneratorOptions.fromJson throws an ArgumentError for an unknown
    // http_client (also checked before, with the line of the value).
    if (_isOptionArgumentError(e)) {
      return failure(
        GenerationError(
          title: 'Unsupported option value',
          message: _argumentErrorText(e as ArgumentError),
          field: InputField.options,
        ),
        names: names,
      );
    }
    return failure(
      GenerationError(
        title: 'The options could not be read',
        message: '$e',
        details: '$stack',
        field: InputField.options,
        reportIssue: true,
      ),
      names: names,
    );
  }

  final formatterWarnings = <String>[];
  final Map<String, String> files;
  try {
    files = generateSwaggerFiles(
      specContents: specText,
      fileName: names.inputFileName,
      options: options,
      onWarning: formatterWarnings.add,
    );
  } catch (e, stack) {
    // The generator throws an ArgumentError naming the option for options
    // it does not support together (SwaggerDioRequestsHelper
    // .validateOptions). Other errors, including RangeError and IndexError
    // (subclasses of ArgumentError), are failures on the spec.
    if (_isOptionArgumentError(e)) {
      return failure(
        GenerationError(
          title: 'These options cannot be combined',
          message: _argumentErrorText(e as ArgumentError),
          field: InputField.options,
        ),
        names: names,
      );
    }
    return failure(
      GenerationError(
        title: 'The generator failed on this spec',
        message: e is TypeError ? _typeErrorText(e) : '$e',
        details: '$stack',
        reportIssue: true,
      ),
      names: names,
    );
  }

  if (formatterWarnings.isNotEmpty) {
    notices.add(_formatterNotice(formatterWarnings, files, options));
  }

  return GenerationResult._(
    files: files,
    notices: notices,
    names: names,
    options: options,
  );
}

/// An [ArgumentError] about an option: not a [RangeError] / [IndexError],
/// and named after a known option.
bool _isOptionArgumentError(Object e) =>
    e is ArgumentError &&
    e is! RangeError &&
    e is! IndexError &&
    knownOptionKeys.contains(e.name);

/// Compiled to JavaScript, type names in a [TypeError] can be minified
/// (`minified:z<dynamic>`); the text explains the error without them.
String _typeErrorText(TypeError e) {
  final text = '$e'
      .replaceAll(RegExp(r"Instance of 'minified:[^']*'"), 'a value')
      .replaceAll(RegExp(r"'minified:[^']*'"), 'another type');
  return 'A value in the spec has a type the generator does not expect, for '
      'example a list where a map is expected.\n$text';
}

Notice _numbersNotice(List<DriftingNumber> numbers) => Notice(
  NoticeKind.warning,
  'In the browser, numbers such as '
  '${numbers.map((n) => '${n.text} (line ${n.position.line})').join(', ')} '
  'lose their decimal part or precision ("1.0" is read as 1, integers '
  'beyond 2^53 are rounded). Where the generator writes such numbers into '
  'the code, for example as enum values, the result differs from the '
  'builder. Run the builder for this spec if that matters.',
  title: 'Numbers may differ from the builder',
);

String _argumentErrorText(ArgumentError e) {
  final message = '${e.message ?? ''}'.trim();
  final name = e.name;
  final buffer = StringBuffer();
  if (name != null) {
    buffer.write('$name: ');
  }
  buffer.write(message.isEmpty ? 'invalid value' : message);
  if (e.invalidValue != null) {
    buffer.write(' (value: ${e.invalidValue})');
  }
  return buffer.toString();
}

Notice _formatterNotice(
  List<String> warnings,
  Map<String, String> files,
  GeneratorOptions options,
) {
  // The warnings do not name the file. A file the formatter failed on is
  // returned unformatted, so formatting it again fails again.
  final formatter = SwaggerFilesGenerator(options).formatter;
  final affected = <String>[];
  for (final file in files.entries) {
    try {
      formatter.format(file.value);
    } catch (_) {
      affected.add(file.key);
    }
  }

  final count = affected.isNotEmpty ? affected.length : warnings.length;
  final subject = affected.isNotEmpty
      ? affected.join(', ')
      : (count == 1 ? 'One file' : '$count files');
  final verb = count == 1 ? 'is' : 'are';

  return Notice(
    NoticeKind.warning,
    '$subject could not be formatted and $verb shown as generated. This '
    'usually means the generated code has a syntax error; please report it '
    'with the spec.',
    title: 'Formatting failed',
    details: warnings
        .map((w) => w.replaceAll(RegExp(r'\s*\n\s*'), '\n'))
        .join('\n\n'),
  );
}

class _DecodeError {
  const _DecodeError(this.title, this.message, this.offset, this.position);

  final String title;
  final String message;
  final int? offset;
  final TextPosition? position;
}

class _Decoded {
  const _Decoded.map(Map<String, dynamic> this.map) : error = null;
  const _Decoded.error(_DecodeError this.error) : map = null;

  final Map<String, dynamic>? map;
  final _DecodeError? error;
}

_Decoded _decodeSpec(String text, SpecFormat format, String? sourceFileName) {
  if (format == SpecFormat.json) {
    final Object? value;
    try {
      value = jsonDecode(text);
    } on FormatException catch (e) {
      // Compiled to JavaScript, the exception has no offset: find it.
      final syntax = findJsonSyntaxError(text);
      final offset = syntax?.offset ?? e.offset;
      final position = offset == null ? null : positionOf(text, offset);
      final reason = syntax?.message ?? e.message;
      final first = firstSignificantIndex(text);
      final extensionHint =
          sourceFileName != null && first >= 0 && text.codeUnitAt(first) != 0x7B
          ? ' The file name ends with '
                '"${sourceFileName.substring(sourceFileName.lastIndexOf('.'))}", '
                'so it is read as JSON, but the text does not start with "{". '
                'If it is YAML, give the file a .yaml extension, or paste the '
                'text instead.'
          : '';
      return _Decoded.error(
        _DecodeError(
          'Invalid JSON',
          '${sentenceAt(reason, position)}$extensionHint',
          offset,
          position,
        ),
      );
    } on StackOverflowError {
      return const _Decoded.error(_tooDeep);
    }
    if (value is! Map<String, dynamic>) {
      return _Decoded.error(
        _DecodeError(
          'Not a spec',
          'The JSON must be an object ({ … }) at the top level, but it is '
              '${_kind(value)}.',
          null,
          null,
        ),
      );
    }
    return _Decoded.map(value);
  }

  final Object? value;
  try {
    value = loadYaml(text);
  } on YamlException catch (e) {
    final start = e.span?.start;
    final position = start == null
        ? null
        : TextPosition(start.offset, start.line + 1, start.column + 1);
    return _Decoded.error(
      _DecodeError(
        'Invalid YAML',
        sentenceAt(e.message, position),
        start?.offset,
        position,
      ),
    );
  } on StackOverflowError {
    // package:yaml parses recursively.
    return const _Decoded.error(_tooDeep);
  }
  if (value is! YamlMap) {
    return _Decoded.error(
      _DecodeError(
        'Not a spec',
        'The spec must be a map (key: value pairs) at the top level, but it '
            'is ${_kind(value)}. JSON must start with "{".',
        null,
        null,
      ),
    );
  }
  return _Decoded.map({for (final key in value.keys) '$key': null});
}

const _tooDeep = _DecodeError(
  'Spec too deeply nested',
  'The spec is nested too deeply to be read here.',
  null,
  null,
);

String _kind(Object? value) {
  if (value == null) return 'empty';
  if (value is List) return 'a list';
  if (value is String) return 'a single string';
  if (value is num) return 'a number';
  if (value is bool) return 'a boolean';
  return 'not a map';
}

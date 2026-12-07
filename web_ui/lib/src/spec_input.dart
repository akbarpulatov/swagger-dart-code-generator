/// Spec format detection, output names and text positions.
library;

import 'generator_api.dart';

/// How the text of a spec is decoded.
enum SpecFormat {
  json('.json'),
  yaml('.yaml');

  const SpecFormat(this.extension);

  /// Extension of the input file name passed to the generator, which picks
  /// the decoder by it.
  final String extension;
}

/// The default name of the spec.
const defaultSpecName = 'api';

const _byteOrderMark = 0xFEFF;

/// Index of the first character of [text] that is neither white space nor a
/// byte order mark, or `-1`.
int firstSignificantIndex(String text) {
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c == _byteOrderMark || _isSpace(c)) {
      continue;
    }
    return i;
  }
  return -1;
}

bool _isSpace(int c) =>
    c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0B || c == 0x0C;

/// Picks the decoder for [text].
///
/// Text whose first significant character is `{` is JSON, anything else is
/// YAML. [sourceFileName] is the name of the opened file the text came from,
/// if it was not edited since: as in the builder, a `.json` or `.swagger`
/// file is always decoded as JSON and a `.yaml` / `.yml` file as YAML.
SpecFormat detectSpecFormat(String text, {String? sourceFileName}) {
  final source = sourceFileName?.toLowerCase();
  if (source != null) {
    if (source.endsWith('.json') || source.endsWith('.swagger')) {
      return SpecFormat.json;
    }
    if (source.endsWith('.yaml') || source.endsWith('.yml')) {
      return SpecFormat.yaml;
    }
  }

  final index = firstSignificantIndex(text);
  if (index >= 0 && text.codeUnitAt(index) == 0x7B /* { */ ) {
    return SpecFormat.json;
  }
  return SpecFormat.yaml;
}

/// The name the builder would derive from an input file called [fileName]:
/// directories, extensions and everything after the first dot removed, `-`
/// replaced by `_`.
String nameFromFileName(String fileName) =>
    removeFileExtension(getFileNameBase(fileName));

/// File and class names for one spec, as the builder derives them.
class SpecNames {
  SpecNames._(this.name, this.format)
    : inputFileName = getFileNameBase('$name${format.extension}'),
      className = getClassNameFromFileName(
        getFileNameBase('$name${format.extension}'),
      );

  /// The name as entered.
  final String name;

  /// The format of the spec.
  final SpecFormat format;

  /// The name of the input file passed to the generator, e.g. `api.yaml`.
  final String inputFileName;

  /// Name of the generated service class, e.g. `Api`.
  final String className;

  /// File names start with this, e.g. `api` for `api.swagger.dart`.
  String get baseName => removeFileExtension(inputFileName);

  /// The main generated file, e.g. `api.swagger.dart`.
  String get mainFileName => '$baseName$kOutputFileExtension';
}

/// Result of [checkSpecName]: either [names] or an [error].
class SpecNameCheck {
  const SpecNameCheck._(this.names, this.error);

  /// The names, when the name is valid.
  final SpecNames? names;

  /// Why the name cannot be used.
  final String? error;

  /// Whether the name can be used.
  bool get isValid => names != null;
}

final _allowedNameCharacters = RegExp(r'^[A-Za-z0-9_-]+$');
final _dartIdentifier = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');

/// Checks the name a user entered for the spec (no extension) and derives
/// the names of the generated file and class with the builder's functions.
SpecNameCheck checkSpecName(
  String name, {
  SpecFormat format = SpecFormat.json,
}) {
  final trimmed = name.trim();

  if (trimmed.isEmpty) {
    return const SpecNameCheck._(
      null,
      'Enter a name, for example "$defaultSpecName". It names the files and '
      'the service class.',
    );
  }

  if (!_allowedNameCharacters.hasMatch(trimmed)) {
    if (trimmed.contains('.')) {
      return const SpecNameCheck._(
        null,
        'Leave out the extension: the name must not contain a dot.',
      );
    }
    return const SpecNameCheck._(
      null,
      'Use only the letters A to Z, digits, "_" and "-" in the name.',
    );
  }

  final names = SpecNames._(trimmed, format);
  final className = names.className;

  if (className.isEmpty) {
    return const SpecNameCheck._(
      null,
      'The name needs at least one letter or digit besides "_" and "-".',
    );
  }

  if (!_dartIdentifier.hasMatch(className)) {
    return SpecNameCheck._(
      null,
      'The service class would be called "$className", which is not a valid '
      'Dart class name. Start the name with a letter.',
    );
  }

  return SpecNameCheck._(names, null);
}

/// A position in a text. [line] and [column] start at 1.
class TextPosition {
  const TextPosition(this.offset, this.line, this.column);

  /// Index of the character in the text, clamped to the text length.
  final int offset;

  /// Line number, starting at 1.
  final int line;

  /// Column number, starting at 1, counted in UTF-16 code units.
  final int column;

  @override
  String toString() => 'line $line, column $column';
}

/// [message] as a sentence, with [position] in parentheses before the final
/// full stop: `Duplicate mapping key (line 2, column 1).` A message ending
/// in "?" or "!" keeps it and gets no full stop.
String sentenceAt(String message, TextPosition? position) {
  var text = message.trim();
  var end = '.';
  if (text.endsWith('.')) {
    text = text.substring(0, text.length - 1);
  } else if (text.endsWith('?') || text.endsWith('!')) {
    end = '';
  }
  if (text.isNotEmpty) {
    text = text[0].toUpperCase() + text.substring(1);
  }
  return position == null ? '$text$end' : '$text ($position)$end';
}

/// The line and column of [offset] in [text].
TextPosition positionOf(String text, int offset) {
  final end = offset.clamp(0, text.length);
  var line = 1;
  var lineStart = 0;
  for (var i = 0; i < end; i++) {
    if (text.codeUnitAt(i) == 0x0A) {
      line++;
      lineStart = i + 1;
    }
  }
  return TextPosition(end, line, end - lineStart + 1);
}

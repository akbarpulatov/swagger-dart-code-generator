/// Generator options: the form, the "More options" YAML, their merge and the
/// validation of option values.
library;

import 'package:yaml/yaml.dart';

import 'generator_api.dart';
import 'spec_input.dart' show TextPosition, sentenceAt;

/// The options of the generator with their defaults, as the builder creates
/// them for an empty option map.
final GeneratorOptions defaultGeneratorOptions = GeneratorOptions(
  inputFolder: '',
  outputFolder: '',
);

/// [defaultGeneratorOptions] as an option map (snake_case keys).
final Map<String, Object?> defaultOptionMap = Map.unmodifiable(
  defaultGeneratorOptions.toJson(),
);

/// Every option key the generator reads.
final Set<String> knownOptionKeys = Set.unmodifiable(defaultOptionMap.keys);

/// Options only the builder uses (they name folders and URLs to read); the
/// page ignores them.
const Set<String> builderOnlyOptionKeys = {
  'input_folder',
  'output_folder',
  'input_urls',
};

/// How an option is shown in the form.
enum FormControlKind {
  /// `chopper` / `dio` radio buttons.
  httpClient,

  /// A checkbox.
  checkbox,

  /// Not set / true / false.
  triState,

  /// A text field.
  text,
}

/// The options that have a control in the form, in the order of the form.
const Map<String, FormControlKind> formOptions = {
  'http_client': FormControlKind.httpClient,
  'with_base_url': FormControlKind.checkbox,
  'with_converter': FormControlKind.checkbox,
  'separate_models': FormControlKind.checkbox,
  'enums_case_sensitive': FormControlKind.checkbox,
  'use_path_for_request_names': FormControlKind.checkbox,
  'build_only_models': FormControlKind.checkbox,
  'include_if_null': FormControlKind.triState,
  'multipart_file_type': FormControlKind.text,
};

/// The values of the form controls when the page opens: the generator
/// defaults.
Map<String, Object?> defaultFormValues() => {
  for (final key in formOptions.keys) key: defaultOptionMap[key],
};

/// A suggestion for `multipart_file_type`.
class TypeSuggestion {
  const TypeSuggestion(this.type, this.description);

  /// The Dart type.
  final String type;

  /// What it is and where it comes from.
  final String description;
}

/// Meaningful `multipart_file_type` values for [client]. The generated file
/// imports `MultipartFile` from package:http (Chopper) or package:dio (Dio).
List<TypeSuggestion> multipartFileTypeSuggestions(HttpClientType client) => [
  const TypeSuggestion('List<int>', 'bytes (default)'),
  switch (client) {
    HttpClientType.chopper => const TypeSuggestion(
      'MultipartFile',
      'MultipartFile of package:http',
    ),
    HttpClientType.dio => const TypeSuggestion(
      'MultipartFile',
      'MultipartFile of package:dio',
    ),
  },
  const TypeSuggestion('String', 'path of a file (not on the web)'),
];

/// An error or warning about the options.
class OptionProblem {
  const OptionProblem(this.message, {this.key, this.offset, this.line});

  /// Human readable text.
  final String message;

  /// The option it is about, if any.
  final String? key;

  /// Offset in the options YAML, if known.
  final int? offset;

  /// Line in the options YAML (starting at 1), if known.
  final int? line;

  @override
  String toString() => message;
}

/// The options found in the "More options" YAML.
class OptionsYaml {
  const OptionsYaml._({
    this.values = const {},
    this.errors = const [],
    this.warnings = const [],
    this.ignoredBuilderKeys = const [],
    this.source,
  });

  /// Known, valid options from the YAML (builder-only keys and unknown keys
  /// left out). A `null` value means "the generator default".
  final Map<String, Object?> values;

  /// Problems that stop the generation: YAML syntax, wrong value types.
  final List<OptionProblem> errors;

  /// Problems that do not stop it: unknown keys, missing options section.
  final List<OptionProblem> warnings;

  /// Builder-only keys found in the YAML, which are ignored.
  final List<String> ignoredBuilderKeys;

  /// Where in the YAML the options were found, e.g.
  /// `targets.$default.builders.swagger_dart_code_generator.options`, or
  /// `null` for a bare option map.
  final String? source;

  /// Every known option set in the YAML, valid or not.
  Set<String> get keys => {
    ...values.keys,
    ...errors.map((e) => e.key).nonNulls,
  };
}

/// Builder keys under which build.yaml files configure this generator.
const _builderKeys = [
  'swagger_dart_code_generator',
  'swagger_dart_code_generator:swagger_dart_code_generator',
  'swagger_dart_code_generator|swagger_dart_code_generator',
];

/// Keys a builder configuration in build.yaml can have besides `options`.
const _builderConfigKeys = {
  'enabled',
  'generate_for',
  'options',
  'dev_options',
  'release_options',
};

/// Reads the "More options" YAML: either a bare option map
/// (`with_converter: false`), a complete build.yaml, or its
/// `swagger_dart_code_generator:` or `options:` level alone.
OptionsYaml parseOptionsYaml(String text) {
  try {
    return _parseOptionsYaml(text);
  } on StackOverflowError {
    // package:yaml parses recursively.
    return const OptionsYaml._(
      errors: [OptionProblem('The options YAML is nested too deeply.')],
    );
  }
}

OptionsYaml _parseOptionsYaml(String text) {
  if (text.trim().isEmpty) {
    return const OptionsYaml._();
  }

  final YamlNode document;
  try {
    document = loadYamlNode(text);
  } on YamlException catch (e) {
    final start = e.span?.start;
    return OptionsYaml._(
      errors: [
        OptionProblem(
          'The options are not valid YAML. ${sentenceAt(e.message, start == null ? null : TextPosition(start.offset, start.line + 1, start.column + 1))}',
          offset: start?.offset,
          line: start == null ? null : start.line + 1,
        ),
      ],
    );
  }

  if (document is YamlScalar && document.value == null) {
    // Only comments.
    return const OptionsYaml._();
  }

  if (document is! YamlMap) {
    return OptionsYaml._(
      errors: [
        OptionProblem(
          'The options must be a YAML map, for example '
          '"with_converter: false", or a complete build.yaml.',
          offset: document.span.start.offset,
          line: document.span.start.line + 1,
        ),
      ],
    );
  }

  final warnings = <OptionProblem>[];
  final located = _locateOptions(document, warnings);
  if (located.error != null) {
    return OptionsYaml._(errors: [located.error!], warnings: warnings);
  }

  final options = located.options;
  if (options == null) {
    return OptionsYaml._(warnings: warnings, source: located.source);
  }

  final values = <String, Object?>{};
  final errors = <OptionProblem>[];
  final ignored = <String>[];

  for (final entry in options.nodes.entries) {
    final keyNode = entry.key as YamlNode;
    final key = '${keyNode.value}';
    final valueNode = entry.value;
    final value = _plain(valueNode);

    if (builderOnlyOptionKeys.contains(key)) {
      ignored.add(key);
      continue;
    }

    if (!knownOptionKeys.contains(key)) {
      warnings.add(
        OptionProblem(
          'Unknown option "$key" (line ${keyNode.span.start.line + 1}): the '
          'generator ignores it.${_suggestion(key)}',
          key: key,
          offset: keyNode.span.start.offset,
          line: keyNode.span.start.line + 1,
        ),
      );
      continue;
    }

    final problem = validateOptionValue(key, value);
    if (problem != null) {
      errors.add(
        OptionProblem(
          '$problem (line ${valueNode.span.start.line + 1}).',
          key: key,
          offset: valueNode.span.start.offset,
          line: valueNode.span.start.line + 1,
        ),
      );
      continue;
    }

    values[key] = value;
  }

  return OptionsYaml._(
    values: values,
    errors: errors,
    warnings: warnings,
    ignoredBuilderKeys: ignored,
    source: located.source,
  );
}

class _Located {
  const _Located(this.options, this.source, [this.error]);

  final YamlMap? options;
  final String? source;
  final OptionProblem? error;
}

_Located _locateOptions(YamlMap root, List<OptionProblem> warnings) {
  if (root.containsKey('targets') || root.containsKey('global_options')) {
    // A complete build.yaml.
    final candidates = <(YamlMap, String)>[];

    final targets = root['targets'];
    if (targets is YamlMap) {
      for (final target in targets.nodes.entries) {
        final targetValue = target.value;
        final builders = targetValue is YamlMap
            ? targetValue['builders']
            : null;
        if (builders is! YamlMap) {
          continue;
        }
        for (final builderKey in _builderKeys) {
          final builder = builders.nodes[builderKey];
          if (builder is YamlMap && builder.containsKey('options')) {
            final targetName = '${(target.key as YamlNode).value}';
            candidates.add((
              builder,
              'targets.$targetName.builders.$builderKey',
            ));
          }
        }
      }
    }

    final global = root['global_options'];
    if (candidates.isEmpty && global is YamlMap) {
      for (final builderKey in _builderKeys) {
        final builder = global.nodes[builderKey];
        if (builder is YamlMap && builder.containsKey('options')) {
          candidates.add((builder, 'global_options.$builderKey'));
        }
      }
    }

    if (candidates.isEmpty) {
      warnings.add(
        const OptionProblem(
          'This build.yaml has no options for swagger_dart_code_generator '
          '(targets.<target>.builders.swagger_dart_code_generator.options), '
          'so only the form is used.',
        ),
      );
      return const _Located(null, null);
    }

    final (builder, path) = candidates.first;
    if (candidates.length > 1) {
      warnings.add(
        OptionProblem(
          'This build.yaml configures swagger_dart_code_generator more than '
          'once; only $path.options is used.',
        ),
      );
    }
    return _optionsOf(builder, path, warnings);
  }

  // The `builders:` level of a target.
  final builders = root['builders'];
  if (builders is YamlMap) {
    for (final builderKey in _builderKeys) {
      final builder = builders.nodes[builderKey];
      if (builder is YamlMap) {
        return _optionsOf(builder, 'builders.$builderKey', warnings);
      }
    }
  }

  // The `swagger_dart_code_generator:` level.
  for (final builderKey in _builderKeys) {
    final builder = root.nodes[builderKey];
    if (builder == null) {
      continue;
    }
    final others = root.keys
        .map((key) => '$key')
        .where((key) => key != builderKey);
    if (others.isNotEmpty) {
      warnings.add(
        OptionProblem(
          'Only "$builderKey" is read; ignored: ${others.join(', ')}.',
        ),
      );
    }
    if (builder is YamlMap &&
        builder.keys.any((key) => knownOptionKeys.contains('$key'))) {
      // Options written directly under the builder key.
      return _Located(builder, builderKey);
    }
    if (builder is YamlMap) {
      return _optionsOf(builder, builderKey, warnings);
    }
    if (builder.value == null) {
      return _Located(null, builderKey);
    }
    return _Located(
      null,
      builderKey,
      OptionProblem(
        'Expected the options as a map under "$builderKey:" '
        '(line ${builder.span.start.line + 1}).',
        offset: builder.span.start.offset,
        line: builder.span.start.line + 1,
      ),
    );
  }

  // The `options:` level, possibly with the other keys of a builder.
  if (root.containsKey('options') &&
      root.keys.every((key) => _builderConfigKeys.contains('$key'))) {
    return _optionsOf(root, null, warnings);
  }

  return _Located(root, null);
}

/// The `options` map of the builder configuration [builder] found at [path].
_Located _optionsOf(
  YamlMap builder,
  String? path,
  List<OptionProblem> warnings,
) {
  final source = path == null ? 'options' : '$path.options';

  for (final keyNode in builder.nodes.keys.cast<YamlNode>()) {
    final key = '${keyNode.value}';
    if (key == 'dev_options' || key == 'release_options') {
      final start = keyNode.span.start;
      warnings.add(
        OptionProblem(
          '"$key" (line ${start.line + 1}) is ignored here; only "options" '
          'is used.',
          offset: start.offset,
          line: start.line + 1,
        ),
      );
    }
  }

  final options = builder.nodes['options'];
  if (options == null || options.value == null) {
    return _Located(null, source);
  }
  if (options is! YamlMap) {
    return _Located(
      null,
      source,
      OptionProblem(
        'Expected a map of options at $source '
        '(line ${options.span.start.line + 1}).',
        offset: options.span.start.offset,
        line: options.span.start.line + 1,
      ),
    );
  }
  return _Located(options, source);
}

String _suggestion(String key) {
  final normalized = key.toLowerCase().replaceAll('-', '_').trim();
  if (normalized != key && knownOptionKeys.contains(normalized)) {
    return ' Did you mean "$normalized"?';
  }
  String? best;
  var bestDistance = 3;
  for (final known in knownOptionKeys) {
    final distance = _editDistance(normalized, known, bestDistance);
    if (distance < bestDistance) {
      bestDistance = distance;
      best = known;
    }
  }
  return best == null ? '' : ' Did you mean "$best"?';
}

/// Levenshtein distance of [a] and [b], or [limit] if it is at least that.
int _editDistance(String a, String b, int limit) {
  if ((a.length - b.length).abs() >= limit) {
    return limit;
  }
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0)..[0] = i;
    var rowMin = current[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      current[j] = [
        previous[j] + 1,
        current[j - 1] + 1,
        previous[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (current[j] < rowMin) {
        rowMin = current[j];
      }
    }
    if (rowMin >= limit) {
      return limit;
    }
    previous = current;
  }
  return previous[b.length] < limit ? previous[b.length] : limit;
}

/// Converts YAML nodes to plain maps, lists and scalars, as the builder
/// receives them from build.yaml.
Object? _plain(YamlNode node) {
  if (node is YamlMap) {
    return <String, dynamic>{
      for (final entry in node.nodes.entries)
        '${(entry.key as YamlNode).value}': _plain(entry.value),
    };
  }
  if (node is YamlList) {
    return <dynamic>[for (final item in node.nodes) _plain(item)];
  }
  return node.value;
}

enum _OptionType {
  boolean,
  integer,
  string,
  stringList,
  mapList,
  scalarMap,

  /// Any list: an option the tables below do not list, with a list default.
  list,

  /// Any map: an option the tables below do not list, with a map default.
  map,
}

/// A field of the maps in a list option such as `default_values_map`.
class _Field {
  const _Field(this.name, {this.required = false, this.isList = false});

  final String name;
  final bool required;

  /// A list of strings instead of a string.
  final bool isList;
}

const _booleanOptions = {
  'use_path_for_request_names',
  'generate_first_succeed_response',
  'with_base_url',
  'add_base_path_to_requests',
  'include_null_query_vars',
  'override_to_string',
  'override_equals_and_hashcode',
  'with_converter',
  'separate_models',
  'use_required_attribute_for_headers',
  'ignore_headers',
  'enums_case_sensitive',
  'include_if_null',
  'build_only_models',
  'generate_doc_comments',
  'use_schema_default_values',
};

const _stringOptions = {
  'multipart_file_type',
  'urlencoded_file_type',
  'input_folder',
  'output_folder',
  'cut_from_model_names',
  'model_postfix',
  'custom_return_type',
  'http_client',
};

const _stringListOptions = {
  'generate_to_json_for',
  'additional_headers',
  'nullable_models',
  'classes_with_nullabe_lists',
  'include_paths',
  'import_paths',
  'exclude_paths',
  'include_tags',
  'exclude_tags',
};

/// Fields of the maps of the list options, as the generator reads them.
const _mapListOptions = <String, List<_Field>>{
  'overriden_models': [
    _Field('file_name', required: true),
    _Field('overriden_models', required: true, isList: true),
    _Field('import_url', required: true),
  ],
  'input_urls': [_Field('url', required: true), _Field('file_name')],
  'default_values_map': [_Field('type_name'), _Field('default_value')],
  'default_header_values_map': [_Field('header_name'), _Field('default_value')],
  'response_override_value_map': [
    _Field('url'),
    _Field('method'),
    _Field('overridden_value'),
  ],
  'custom_annotations': [_Field('type_name'), _Field('swagger_key')],
};

const _scalarFields = [
  _Field('type', required: true),
  _Field('deserialize', required: true),
  _Field('serialize'),
];

/// The type of option [key]: from the tables above or, for an option they
/// do not list (one added to the generator after this page was written),
/// from [defaultValue], the generator's default for it. So a new boolean,
/// string, list or map option is checked without a change here; only an
/// option whose default is `null` or a number stays unchecked until it is
/// added to the tables.
_OptionType? _typeOf(String key, Object? defaultValue) {
  if (_booleanOptions.contains(key)) return _OptionType.boolean;
  if (_stringOptions.contains(key)) return _OptionType.string;
  if (_stringListOptions.contains(key)) return _OptionType.stringList;
  if (_mapListOptions.containsKey(key)) return _OptionType.mapList;
  if (key == 'page_width') return _OptionType.integer;
  if (key == 'scalars') return _OptionType.scalarMap;
  return switch (defaultValue) {
    bool() => _OptionType.boolean,
    String() => _OptionType.string,
    List() => _OptionType.list,
    Map() => _OptionType.map,
    _ => null,
  };
}

/// Every key the tables above name. A subset of [knownOptionKeys] (checked
/// by a test); other known keys get their type from the generator default.
Set<String> get typedOptionKeys => {
  ..._booleanOptions,
  ..._stringOptions,
  ..._stringListOptions,
  ..._mapListOptions.keys,
  'page_width',
  'scalars',
};

/// Checks that [value] has the type the generator expects for option [key].
/// Returns a message, or `null` when the value is fine. `null` values are
/// fine for every option: the generator then uses its default.
///
/// Compiled to JavaScript, a type error inside `GeneratorOptions.fromJson`
/// would name minified types, so the page checks the values first.
///
/// [defaults] (default: [defaultOptionMap]) gives the type of options the
/// page has no table entry for.
String? validateOptionValue(
  String key,
  Object? value, {
  Map<String, Object?>? defaults,
}) {
  if (value == null) {
    return null;
  }
  final type = _typeOf(key, (defaults ?? defaultOptionMap)[key]);
  switch (type) {
    case null:
      return null;
    case _OptionType.boolean:
      return value is bool
          ? null
          : '"$key" must be true or false, but is ${_describe(value)}';
    case _OptionType.integer:
      return value is int && value > 0
          ? null
          : '"$key" must be a positive whole number, but is ${_describe(value)}';
    case _OptionType.string:
      if (value is! String) {
        return '"$key" must be a string, but is ${_describe(value)}';
      }
      if (key == 'http_client') {
        return _checkHttpClient(value);
      }
      return null;
    case _OptionType.stringList:
      return _checkStringList(value, '"$key"');
    case _OptionType.list:
      return value is List
          ? null
          : '"$key" must be a list, but is ${_describe(value)}';
    case _OptionType.map:
      return value is Map
          ? null
          : '"$key" must be a map, but is ${_describe(value)}';
    case _OptionType.mapList:
      if (value is! List) {
        return '"$key" must be a list of maps, but is ${_describe(value)}';
      }
      for (var i = 0; i < value.length; i++) {
        final problem = _checkFields(
          value[i],
          _mapListOptions[key]!,
          '"$key" item ${i + 1}',
        );
        if (problem != null) {
          return problem;
        }
      }
      return null;
    case _OptionType.scalarMap:
      if (value is! Map) {
        return '"$key" must be a map from a format name to '
            '{type, deserialize, serialize}, but is ${_describe(value)}';
      }
      for (final entry in value.entries) {
        final problem = _checkFields(
          entry.value,
          _scalarFields,
          '"$key" entry "${entry.key}"',
        );
        if (problem != null) {
          return problem;
        }
      }
      return null;
  }
}

/// Lets the generator check the `http_client` value, so its own message is
/// shown (with the line of the value).
String? _checkHttpClient(String value) {
  try {
    GeneratorOptions.fromJson({
      'input_folder': '',
      'output_folder': '',
      'http_client': value,
    });
    return null;
  } on ArgumentError catch (e) {
    return '"http_client": ${e.message ?? 'unsupported value'} '
        '(value: "$value")';
  }
}

String? _checkStringList(Object? value, String what) {
  if (value is! List) {
    return '$what must be a list of strings, but is ${_describe(value)}';
  }
  for (var i = 0; i < value.length; i++) {
    if (value[i] is! String) {
      return '$what must be a list of strings, but item ${i + 1} is '
          '${_describe(value[i])}';
    }
  }
  return null;
}

String? _checkFields(Object? item, List<_Field> fields, String what) {
  if (item is! Map) {
    return '$what must be a map with '
        '${fields.map((f) => f.name).join(', ')}, but is ${_describe(item)}';
  }
  for (final field in fields) {
    final value = item[field.name];
    if (value == null) {
      if (field.required) {
        return '$what needs "${field.name}"';
      }
      continue;
    }
    if (field.isList) {
      final problem = _checkStringList(value, '$what: "${field.name}"');
      if (problem != null) {
        return problem;
      }
    } else if (value is! String) {
      return '$what: "${field.name}" must be a string, but is '
          '${_describe(value)}';
    }
  }
  return null;
}

String _describe(Object? value) {
  if (value == null) return 'empty';
  if (value is bool) return 'the boolean $value';
  if (value is num) return 'the number $value';
  if (value is String) {
    final shown = value.length > 40 ? '${value.substring(0, 40)}…' : value;
    return 'the string "$shown"';
  }
  if (value is List) return 'a list';
  if (value is Map) return 'a map';
  return 'a ${value.runtimeType}';
}

/// The form values and the options YAML combined.
class EffectiveOptions {
  EffectiveOptions._(this.optionMap, this.yaml, this.formValues);

  /// The option map for [GeneratorOptions.fromJson]: the form values,
  /// overridden by the YAML, plus the required (and unused) folders.
  final Map<String, Object?> optionMap;

  /// What was read from the YAML.
  final OptionsYaml yaml;

  /// The form values that were used.
  final Map<String, Object?> formValues;

  /// Form options set in the YAML: their controls show the YAML value and
  /// are disabled.
  Set<String> get overriddenFormKeys =>
      yaml.keys.where(formOptions.containsKey).toSet();

  /// The value a form control should show: the YAML value (or the default
  /// for `null`) when the YAML sets the option, the form value otherwise.
  /// For an invalid YAML value, the result is `null` and
  /// [isInvalidInYaml] is true.
  Object? displayValue(String key) {
    if (yaml.values.containsKey(key)) {
      return yaml.values[key] ?? defaultOptionMap[key];
    }
    if (isInvalidInYaml(key)) {
      return null;
    }
    return formValues[key];
  }

  /// Whether the YAML sets [key] to a value of the wrong type.
  bool isInvalidInYaml(String key) => yaml.errors.any((e) => e.key == key);

  /// Errors that stop the generation.
  List<OptionProblem> get errors => yaml.errors;

  /// The effective `http_client` value, if it is a known client.
  HttpClientType? get httpClient {
    if (isInvalidInYaml('http_client')) {
      return null;
    }
    final value = optionMap['http_client'] ?? 'chopper';
    for (final client in HttpClientType.values) {
      if (client.name == value) {
        return client;
      }
    }
    return null;
  }

  /// The effective value of a boolean option.
  bool flag(String key) =>
      (optionMap[key] ?? defaultOptionMap[key]) as bool? ?? false;
}

/// Combines [formValues] (option key → value of the form control) with the
/// options YAML [yamlText]. Options set in the YAML win.
EffectiveOptions mergeOptions(
  Map<String, Object?> formValues,
  String yamlText,
) {
  final yaml = parseOptionsYaml(yamlText);
  final map = <String, Object?>{
    for (final entry in formValues.entries)
      if (formOptions.containsKey(entry.key)) entry.key: entry.value,
  };
  // An unset three-state option is not passed at all.
  if (map['include_if_null'] == null) {
    map.remove('include_if_null');
  }
  map.addAll(yaml.values);
  // Required by GeneratorOptions.fromJson, not used by the page.
  map['input_folder'] = '';
  map['output_folder'] = '';
  return EffectiveOptions._(map, yaml, Map.unmodifiable(formValues));
}

import 'package:collection/collection.dart';
import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_generator_base.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';

/// Signature of `fromJson` in unions whose JSON is not always an object.
///
/// The builder looks for it in the generated models to decide whether
/// `$CustomJsonDecoder` has to hand non-object values to a factory.
const kValueUnionFromJsonSignature = '.fromJson(Object? json)';

extension SwaggerUnionSchemaExtension on SwaggerSchema {
  List<SwaggerSchema> get _unionCandidates => oneOf.isNotEmpty ? oneOf : anyOf;

  bool get _isNullBranch => type.toLowerCase() == 'null';

  /// Whether a `oneOf` / `anyOf` entry describes a value. Entries that only
  /// add constraints to the parent (for example `{required: [a]}`) do not.
  bool get _describesValue =>
      hasRef ||
      type.isNotEmpty ||
      properties.isNotEmpty ||
      items != null ||
      isEnum ||
      oneOf.isNotEmpty ||
      anyOf.isNotEmpty ||
      allOf.isNotEmpty;

  /// Branches of a `oneOf` / `anyOf`, without `null` branches and
  /// constraint-only entries.
  List<SwaggerSchema> get unionBranches =>
      _unionCandidates.where((e) => !e._isNullBranch && e._describesValue).toList();

  /// Whether `null` is one of the allowed branches.
  bool get unionHasNullBranch => _unionCandidates.any((e) => e._isNullBranch);

  /// Whether the schema is a pure `oneOf` / `anyOf` union: it has branches and
  /// declares nothing of its own. Objects that use `oneOf` / `anyOf` only to
  /// constrain their own properties, and primitives, are not unions.
  bool get isUnion =>
      !isEnum &&
      !hasRef &&
      (type.isEmpty || type == kObject) &&
      properties.isEmpty &&
      allOf.isEmpty &&
      unionBranches.isNotEmpty;

  /// Whether an inline (property or array item) schema gets a union class of
  /// its own. A single branch resolves to that branch's type instead, and
  /// unions of inline schemas only keep their previous `dynamic` / `Object`
  /// typing.
  bool get isInlineUnion =>
      isUnion && unionBranches.length > 1 && unionBranches.any((e) => e.hasRef);

  String get _unionKeyword => oneOf.isNotEmpty ? 'oneOf' : 'anyOf';
}

enum _BranchKind {
  model,

  /// Nested union whose JSON is always an object.
  union,

  /// Nested union that accepts any JSON value.
  valueUnion,
  enumeration,
  string,
  integer,
  number,
  boolean,
  list,
  modelList,
  map,
}

class _UnionBranch {
  const _UnionBranch({
    required this.kind,
    required this.dartType,
    required this.suffix,
    this.requiredKeys = const [],
    this.hasToJson = true,
    this.enumName = '',
    this.itemType = '',
  });

  final _BranchKind kind;

  /// Dart type the branch decodes to.
  final String dartType;

  /// Suffix of the `as*` getter and the `from*` constructor.
  final String suffix;

  /// Required properties of a model branch.
  final List<String> requiredKeys;

  final bool hasToJson;

  /// Name of the enum, without the `enums.` prefix.
  final String enumName;

  /// Item type of a [_BranchKind.modelList] branch.
  final String itemType;

  /// Whether the JSON of the branch is always an object.
  bool get jsonIsMap =>
      kind == _BranchKind.model || kind == _BranchKind.union || kind == _BranchKind.map;
}

class _SealedMembership {
  const _SealedMembership({
    required this.unionClassName,
    required this.propertyName,
    required this.value,
  });

  final String unionClassName;
  final String propertyName;

  /// Discriminator value that selects the member.
  final String value;
}

class _SealedUnion {
  const _SealedUnion({
    required this.propertyName,
    required this.cases,
    required this.memberClassNames,
  });

  final String propertyName;

  /// Discriminator value -> member class name, in declaration order.
  final Map<String, String> cases;

  final List<String> memberClassNames;
}

class _UnionContext {
  _UnionContext(this.fileName);

  final String fileName;

  /// Unions generated as a sealed class, by schema identity.
  final Map<SwaggerSchema, _SealedUnion> sealedUnions = Map.identity();

  /// Sealed unions each model class is a member of, by schema identity.
  final Map<SwaggerSchema, List<_SealedMembership>> memberships = Map.identity();
}

/// Generates Dart types for `oneOf` / `anyOf` schemas.
///
/// * With a `discriminator` and model-only branches the union becomes a
///   `sealed` class: `fromJson` picks the member by the discriminator value
///   and every member model `implements` the union.
/// * Any other union becomes a wrapper around the raw JSON with `as*` getters
///   that decode a branch on demand.
mixin SwaggerUnionsGenerator on SwaggerGeneratorBase {
  final Expando<_UnionContext> _unionContexts = Expando<_UnionContext>();

  bool _isOverriddenModel(String className, String fileName) {
    return options.overridenModels
            .firstWhereOrNull((e) => e.fileName == fileName)
            ?.overridenModels
            .contains(getValidatedClassName(className)) ==
        true;
  }

  /// Name of the class generated for the schema stored under [key].
  String _declaredClassName(String key) {
    return '${getValidatedClassName(key.pascalCase)}${options.modelPostfix}';
  }

  /// Name a `$ref` resolves to, the way model properties spell it.
  String _refTypeName(String ref) {
    return getValidatedClassName(getValidatedClassName(ref.getUnformattedRef().pascalCase));
  }

  MapEntry<String, SwaggerSchema>? _resolveRef(String ref, Map<String, SwaggerSchema> classes) {
    final name = ref.getUnformattedRef();

    final candidates = <String>{
      name,
      getValidatedClassName(name),
      name.pascalCase,
      getValidatedClassName(name.pascalCase),
    };

    for (final candidate in candidates) {
      final schema = classes[candidate];

      if (schema != null) {
        return MapEntry(candidate, schema);
      }
    }

    return null;
  }

  /// Whether [schema] is generated as a regular `@JsonSerializable` class.
  bool _isPlainModelClass(String key, SwaggerSchema schema, String fileName) {
    return !_isOverriddenModel(key.pascalCase, fileName) &&
        !schema.isEnum &&
        !schema.hasRef &&
        !kBasicSwaggerTypes.contains(schema.type.toLowerCase()) &&
        !schema.isListEnum &&
        !schema.isUnion &&
        schema.anyOf.isEmpty &&
        schema.type != kArray &&
        !isTypedMap(schema);
  }

  bool _generatesToJson(String className) {
    return options.generateToJsonFor.isEmpty || options.generateToJsonFor.contains(className);
  }

  _UnionContext _unionContext(Map<String, SwaggerSchema> classes, String fileName) {
    final cached = _unionContexts[classes];

    if (cached != null && cached.fileName == fileName) {
      return cached;
    }

    final context = _UnionContext(fileName);

    classes.forEach((key, schema) {
      if (!schema.isUnion || _isOverriddenModel(key.pascalCase, fileName)) {
        return;
      }

      final sealedUnion = _resolveSealedUnion(schema, classes, fileName);

      if (sealedUnion == null) {
        return;
      }

      context.sealedUnions[schema] = sealedUnion.union;

      final unionClassName = _declaredClassName(key);

      sealedUnion.members.forEach((memberSchema, value) {
        context.memberships
            .putIfAbsent(memberSchema, () => [])
            .add(
              _SealedMembership(
                unionClassName: unionClassName,
                propertyName: sealedUnion.union.propertyName,
                value: value,
              ),
            );
      });
    });

    _unionContexts[classes] = context;

    return context;
  }

  /// Resolves the members of a discriminated union, or returns `null` when
  /// the union can not be a sealed class: no discriminator, or a branch that
  /// is not a model generated in this file.
  ({_SealedUnion union, Map<SwaggerSchema, String> members})? _resolveSealedUnion(
    SwaggerSchema schema,
    Map<String, SwaggerSchema> classes,
    String fileName,
  ) {
    final propertyName = schema.discriminator?.propertyName ?? '';

    if (propertyName.isEmpty) {
      return null;
    }

    final cases = <String, String>{};
    final members = Map<SwaggerSchema, String>.identity();
    final memberClassNames = <String>[];

    void addCase(String value, MapEntry<String, SwaggerSchema> member) {
      final className = _declaredClassName(member.key);

      cases.putIfAbsent(value, () => className);
      members.putIfAbsent(member.value, () => value);

      if (!memberClassNames.contains(className)) {
        memberClassNames.add(className);
      }
    }

    final branches = <MapEntry<String, SwaggerSchema>>[];

    for (final branch in schema.unionBranches) {
      if (!branch.hasRef) {
        return null;
      }

      final member = _resolveRef(branch.ref, classes);

      if (member == null || !_isPlainModelClass(member.key, member.value, fileName)) {
        return null;
      }

      branches.add(member);
    }

    schema.discriminator!.mapping.forEach((value, ref) {
      final member = _resolveRef(ref, classes);

      if (member != null && _isPlainModelClass(member.key, member.value, fileName)) {
        addCase(value, member);
      }
    });

    // Without an explicit mapping the schema name is the discriminator value.
    for (var i = 0; i < branches.length; i++) {
      addCase(schema.unionBranches[i].ref.getUnformattedRef(), branches[i]);
    }

    return (
      union: _SealedUnion(
        propertyName: propertyName,
        cases: cases,
        memberClassNames: memberClassNames,
      ),
      members: members,
    );
  }

  /// Resolves the unions of [allClasses]. Has to run before the first class
  /// is generated, because members of a sealed union are declared with
  /// `implements` no matter where they are in the map.
  void prepareUnions({required Map<String, SwaggerSchema> allClasses, required String fileName}) {
    _unionContext(allClasses, fileName);
  }

  /// ` implements A, B` for a model that is a member of sealed unions.
  String generateUnionInterfaces({
    required SwaggerSchema schema,
    required Map<String, SwaggerSchema> allClasses,
  }) {
    final memberships = _unionContexts[allClasses]?.memberships[schema] ?? [];

    if (memberships.isEmpty) {
      return '';
    }

    final names = memberships.map((e) => e.unionClassName).toSet();

    return ' implements ${names.join(', ')}';
  }

  /// Makes `toJson` of a sealed union member write the discriminator when the
  /// member schema does not declare that property itself. Without it the
  /// encoded value could not be decoded as the union again.
  String addUnionDiscriminatorToJson({
    required String toJson,
    required String validatedClassName,
    required SwaggerSchema schema,
    required Map<String, SwaggerSchema> properties,
    required Map<String, SwaggerSchema> allClasses,
  }) {
    final memberships = _unionContexts[allClasses]?.memberships[schema] ?? [];

    final entries = <String, String>{};

    for (final membership in memberships) {
      if (!properties.containsKey(membership.propertyName)) {
        entries.putIfAbsent(membership.propertyName, () => membership.value);
      }
    }

    if (entries.isEmpty) {
      return toJson;
    }

    final entriesString = entries.entries
        .map((e) => '${stringLiteral(e.key)}: ${stringLiteral(e.value)}')
        .join(', ');

    final call = '_\$${validatedClassName}ToJson(this)';

    return toJson.replaceFirst('toJson() => $call;', 'toJson() => {...$call, $entriesString};');
  }

  /// Type of a property (or of the items of an array property) declared as an
  /// inline union, or `null` when the property is not one.
  String? getInlineUnionTypeName({
    required String className,
    required String propertyKey,
    required SwaggerSchema prop,
  }) {
    // Same key the models generator registers the inline class under, so the
    // property refers to exactly the name the class is declared with.
    final innerKey = getValidatedClassName(
      '${getValidatedClassName(className)}\$${getValidatedClassName(propertyKey)}',
    );

    if (prop.isInlineUnion) {
      return _declaredClassName(innerKey);
    }

    final items = prop.items;

    if (items != null && items.isInlineUnion && (prop.type == kArray || prop.type.isEmpty)) {
      return 'List<${_declaredClassName('$innerKey\$Item')}>';
    }

    return null;
  }

  /// Class for a `oneOf` / `anyOf` schema, see [SwaggerUnionsGenerator].
  String generateUnionClassString({
    required String className,
    required SwaggerSchema schema,
    required Map<String, SwaggerSchema> allClasses,
    required List<String> allEnumNames,
    required String fileName,
  }) {
    final validatedClassName = '${getValidatedClassName(className)}${options.modelPostfix}';

    final context = _unionContext(allClasses, fileName);

    final sealedUnion = context.sealedUnions[schema];

    final description = _generateUnionDescription(schema);

    if (sealedUnion != null) {
      return description + _generateSealedUnion(validatedClassName, sealedUnion);
    }

    final enumNames = allEnumNames.map((e) => e.replaceFirst('enums.', '')).toSet();

    final branches = <_UnionBranch>[];
    var isMap = true;

    for (final branchSchema in schema.unionBranches) {
      final branch = _resolveBranch(
        branchSchema,
        allClasses,
        enumNames,
        fileName,
        Set<SwaggerSchema>.identity()..add(schema),
      );

      if (branch == null) {
        isMap = false;
        continue;
      }

      isMap = isMap && branch.jsonIsMap;

      final sameSuffix = branches.where((e) => e.suffix == branch.suffix);

      if (sameSuffix.isEmpty) {
        branches.add(branch);
      }
    }

    return description +
        _generateWrapperUnion(
          validatedClassName: validatedClassName,
          schema: schema,
          branches: branches,
          isMap: isMap,
        );
  }

  /// Doc comment from the `description` of [schema], put in front of the
  /// comment every union class gets. An empty `///` line keeps them apart.
  String _generateUnionDescription(SwaggerSchema schema) {
    final docComment = generateDocComment(schema.description);

    if (docComment.isEmpty) {
      return '';
    }

    return '$docComment///\n';
  }

  /// Resolves what a `oneOf` / `anyOf` entry decodes to, or `null` when no
  /// typed access can be offered for it. [path] holds the schemas that are
  /// being expanded, to stop on circular references.
  _UnionBranch? _resolveBranch(
    SwaggerSchema branch,
    Map<String, SwaggerSchema> classes,
    Set<String> enumNames,
    String fileName,
    Set<SwaggerSchema> path,
  ) {
    if (branch.hasRef) {
      final typeName = _refTypeName(branch.ref);
      final resolved = _resolveRef(branch.ref, classes);

      if (resolved == null) {
        if (enumNames.contains(typeName)) {
          return _enumBranch(typeName);
        }

        return null;
      }

      final schema = resolved.value;

      if (path.contains(schema)) {
        return null;
      }

      final nestedPath = Set<SwaggerSchema>.identity()
        ..addAll(path)
        ..add(schema);

      if (schema.hasRef) {
        return _resolveBranch(schema, classes, enumNames, fileName, nestedPath);
      }

      if (schema.isEnum) {
        if (enumNames.contains(typeName)) {
          return _enumBranch(typeName);
        }

        return _primitiveBranch(schema.type);
      }

      final primitive = _primitiveBranch(schema.type);

      if (primitive != null) {
        return primitive;
      }

      if (schema.isListEnum) {
        return _listBranch(null, classes, enumNames, fileName, nestedPath);
      }

      if (schema.type == kArray) {
        return _listBranch(schema.items, classes, enumNames, fileName, nestedPath);
      }

      final className = _declaredClassName(resolved.key);

      if (_isOverriddenModel(resolved.key.pascalCase, fileName)) {
        return _UnionBranch(kind: _BranchKind.model, dartType: className, suffix: typeName);
      }

      if (schema.isUnion) {
        final sealedUnion = _resolveSealedUnion(schema, classes, fileName);

        final isMap =
            sealedUnion != null ||
            schema.unionBranches.every(
              (e) => _resolveBranch(e, classes, enumNames, fileName, nestedPath)?.jsonIsMap == true,
            );

        return _UnionBranch(
          kind: isMap ? _BranchKind.union : _BranchKind.valueUnion,
          dartType: className,
          suffix: typeName,
          hasToJson:
              sealedUnion == null || sealedUnion.union.memberClassNames.every(_generatesToJson),
        );
      }

      if (schema.anyOf.isNotEmpty) {
        // Kept as `typedef X = Object` / `Map<String, dynamic>`.
        return null;
      }

      if (isTypedMap(schema)) {
        // A typedef, read as a plain map like an inline object branch.
        return const _UnionBranch(
          kind: _BranchKind.map,
          dartType: 'Map<String, dynamic>',
          suffix: 'Map',
        );
      }

      return _UnionBranch(
        kind: _BranchKind.model,
        dartType: className,
        suffix: typeName,
        requiredKeys: _requiredKeys(schema, classes),
        hasToJson: _generatesToJson(className),
      );
    }

    final primitive = _primitiveBranch(branch.type);

    if (primitive != null) {
      return primitive;
    }

    if (branch.type == kArray || branch.items != null) {
      return _listBranch(branch.items, classes, enumNames, fileName, path);
    }

    if (branch.type == kObject || branch.properties.isNotEmpty) {
      return const _UnionBranch(
        kind: _BranchKind.map,
        dartType: 'Map<String, dynamic>',
        suffix: 'Map',
      );
    }

    return null;
  }

  _UnionBranch _enumBranch(String enumName) {
    return _UnionBranch(
      kind: _BranchKind.enumeration,
      dartType: 'enums.$enumName',
      suffix: enumName,
      enumName: enumName,
    );
  }

  _UnionBranch? _primitiveBranch(String type) {
    switch (type.toLowerCase()) {
      case 'string':
        return const _UnionBranch(kind: _BranchKind.string, dartType: 'String', suffix: 'String');
      case 'integer':
      case 'int':
        return const _UnionBranch(kind: _BranchKind.integer, dartType: 'int', suffix: 'Int');
      case 'number':
      case 'num':
      case 'double':
      case 'float':
        return const _UnionBranch(kind: _BranchKind.number, dartType: 'double', suffix: 'Double');
      case 'boolean':
      case 'bool':
        return const _UnionBranch(kind: _BranchKind.boolean, dartType: 'bool', suffix: 'Bool');
      default:
        return null;
    }
  }

  _UnionBranch _listBranch(
    SwaggerSchema? items,
    Map<String, SwaggerSchema> classes,
    Set<String> enumNames,
    String fileName,
    Set<SwaggerSchema> path,
  ) {
    if (items != null && items.hasRef) {
      final item = _resolveBranch(items, classes, enumNames, fileName, path);

      if (item != null &&
          item.hasToJson &&
          (item.kind == _BranchKind.model || item.kind == _BranchKind.union)) {
        return _UnionBranch(
          kind: _BranchKind.modelList,
          dartType: 'List<${item.dartType}>',
          suffix: '${item.suffix}List',
          itemType: item.dartType,
        );
      }
    }

    return const _UnionBranch(kind: _BranchKind.list, dartType: 'List<dynamic>', suffix: 'List');
  }

  List<String> _requiredKeys(
    SwaggerSchema schema,
    Map<String, SwaggerSchema> classes, [
    int depth = 0,
  ]) {
    final result = <String>{...schema.required};

    if (depth < 5) {
      for (final parent in schema.allOf) {
        result.addAll(parent.required);

        if (parent.hasRef) {
          final resolved = _resolveRef(parent.ref, classes);

          if (resolved != null) {
            result.addAll(_requiredKeys(resolved.value, classes, depth + 1));
          }
        }
      }
    }

    return result.toList();
  }

  String stringLiteral(String value) {
    final escaped = value
        .replaceAll('\\', '\\\\')
        .replaceAll('\'', '\\\'')
        .replaceAll('\$', '\\\$')
        .replaceAll('\n', '\\n')
        .replaceAll('\r', '\\r');

    return "'$escaped'";
  }

  String _generateEquality(String className) {
    if (!options.overrideEqualsAndHashcode) {
      return '';
    }

    return '''
  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is $className &&
            const DeepCollectionEquality().equals(other.json, json));
  }

  @override
  int get hashCode =>
      const DeepCollectionEquality().hash(json) ^ runtimeType.hashCode;
''';
  }

  String _generateToString() {
    if (!options.overrideToString) {
      return '';
    }

    return '''
  @override
  String toString() => jsonEncode(this);
''';
  }

  String _generateSealedUnion(String className, _SealedUnion union) {
    final unknownClassName =
        '${className.substring(0, className.length - options.modelPostfix.length)}'
        '\$Unknown${options.modelPostfix}';

    final property = stringLiteral(union.propertyName);

    final cases = union.cases.entries
        .map((e) => '      ${stringLiteral(e.key)} => ${e.value}.fromJson(json),')
        .join('\n');

    final members = union.memberClassNames.map((e) => '[$e]').join(', ');

    final hasToJson = union.memberClassNames.every(_generatesToJson);

    final toJson = hasToJson ? '\n  Map<String, dynamic> toJson();\n' : '';

    return '''
/// Union of $members, selected by the `${union.propertyName}` property.
///
/// [$className.fromJson] returns the member the discriminator points to.
/// When the value is missing or not known to this client it returns
/// [$unknownClassName], which keeps the raw JSON.
sealed class $className {
  const $className();

  factory $className.fromJson(Map<String, dynamic> json) {
    return switch (json[$property]?.toString()) {
$cases
      _ => $unknownClassName(json),
    };
  }

  static const fromJsonFactory = $className.fromJson;
$toJson}

/// [$className] with a `${union.propertyName}` this client does not know.
class $unknownClassName extends $className {
  const $unknownClassName(this.json);

  /// Raw JSON, exactly as received.
  final Map<String, dynamic> json;

  ${hasToJson ? '@override\n  ' : ''}Map<String, dynamic> toJson() => json;

${_generateEquality(unknownClassName)}
${_generateToString()}
}
''';
  }

  String _generateWrapperUnion({
    required String validatedClassName,
    required SwaggerSchema schema,
    required List<_UnionBranch> branches,
    required bool isMap,
  }) {
    final jsonType = isMap ? 'Map<String, dynamic>' : 'Object?';

    final fromJsonSignature = isMap
        ? '.fromJson(Map<String, dynamic> json)'
        : kValueUnionFromJsonSignature;

    final constructors = branches
        .map((e) => _generateBranchConstructor(validatedClassName, e, isMap))
        .where((e) => e.isNotEmpty)
        .join('\n');

    final getters = branches.map((e) => _generateBranchGetter(e, isMap)).join('\n');

    final branchTypes = branches.map((e) => '[${e.dartType}]').join(', ');

    final description = branchTypes.isEmpty
        ? 'Union declared with `${schema._unionKeyword}`.'
        : 'Union of $branchTypes, declared with `${schema._unionKeyword}`.';

    final match = schema.oneOf.isNotEmpty
        ? 'The value is expected to fit exactly one branch.'
        : 'The value may fit several branches at once.';

    return '''
/// $description
///
/// Keeps the raw JSON in [json] and decodes a branch on demand: the `as*`
/// getters return `null` when the value does not fit.
/// $match
class $validatedClassName {
  const $validatedClassName(this.json);

  factory $validatedClassName$fromJsonSignature => $validatedClassName(json);

$constructors
  /// Raw JSON, exactly as received.
  final $jsonType json;

  static const fromJsonFactory = $validatedClassName.fromJson;

  $jsonType toJson() => json;

$getters
${_generateEquality(validatedClassName)}
${_generateToString()}
}
''';
  }

  String _generateBranchConstructor(String className, _UnionBranch branch, bool isMap) {
    final name = '$className.from${branch.suffix}';

    if (name == '$className.fromJson') {
      return '';
    }

    final String value;

    switch (branch.kind) {
      case _BranchKind.model:
      case _BranchKind.union:
      case _BranchKind.valueUnion:
        if (!branch.hasToJson) {
          return '';
        }

        value = 'value.toJson()';
      case _BranchKind.enumeration:
        value = 'value.value';
      case _BranchKind.modelList:
        value = 'value.map((e) => e.toJson()).toList()';
      case _BranchKind.string:
      case _BranchKind.integer:
      case _BranchKind.number:
      case _BranchKind.boolean:
      case _BranchKind.list:
      case _BranchKind.map:
        value = 'value';
    }

    return '''
  $name(${branch.dartType} value) : json = $value;
''';
  }

  String _generateBranchGetter(_UnionBranch branch, bool isMap) {
    final name = 'as${branch.suffix}';
    final type = branch.dartType;

    final String body;

    switch (branch.kind) {
      case _BranchKind.model:
        final requiredCheck = branch.requiredKeys.isEmpty
            ? ''
            : '''
    if (!const [${branch.requiredKeys.map(stringLiteral).join(', ')}].every(json.containsKey)) {
      return null;
    }
''';

        body =
            '''
${_mapGuard(isMap)}$requiredCheck    try {
      return $type.fromJson(json);
    } catch (_) {
      return null;
    }''';
      case _BranchKind.union:
        body = '${_mapGuard(isMap)}    return $type.fromJson(json);';
      case _BranchKind.valueUnion:
        body = '    return $type.fromJson(json);';
      case _BranchKind.enumeration:
        body = '    return ${branch.enumName.camelCase}NullableFromJson(json);';
      case _BranchKind.modelList:
        body =
            '''
    final json = this.json;
    if (json is! List) {
      return null;
    }
    try {
      return json
          .map((e) => ${branch.itemType}.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return null;
    }''';
      case _BranchKind.number:
        body = '''
    final json = this.json;
    return json is num ? json.toDouble() : null;''';
      case _BranchKind.map:
        body = isMap
            ? '    return json;'
            : '''
    final json = this.json;
    return json is $type ? json : null;''';
      case _BranchKind.string:
      case _BranchKind.integer:
      case _BranchKind.boolean:
      case _BranchKind.list:
        final check = branch.kind == _BranchKind.list ? 'List' : type;

        body = '''
    final json = this.json;
    return json is $check ? json : null;''';
    }

    return '''
  /// [json] as [$type], or `null` when it does not fit.
  $type? get $name {
$body
  }
''';
  }

  String _mapGuard(bool isMap) {
    if (isMap) {
      return '';
    }

    return '''
    final json = this.json;
    if (json is! Map<String, dynamic>) {
      return null;
    }
''';
  }
}

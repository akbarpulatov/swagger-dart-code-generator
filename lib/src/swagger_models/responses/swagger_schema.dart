import 'package:json_annotation/json_annotation.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';

part 'swagger_schema.g.dart';

@JsonSerializable()
class SwaggerSchema {
  SwaggerSchema({
    dynamic type = '',
    this.originalRef = '',
    this.enumValuesObj = const [],
    this.properties = const {},
    this.items,
    this.ref = '',
    this.defaultValue,
    this.format = '',
    this.schema,
    this.oneOf = const [],
    this.anyOf = const [],
    this.allOf = const [],
    this.required = const [],
    this.description = '',
    this.enumNames,
    this.isNullable,
    this.hasAdditionalProperties = false,
    this.msEnum,
    this.title = '',
    this.readOnly = false,
    this.writeOnly = false,
    this.deprecated = false,
    this.rawJson,
    this.discriminator,
  }) : _type = type;

  @JsonKey(name: 'readOnly')
  bool readOnly;

  @JsonKey(name: 'writeOnly')
  bool writeOnly;

  @JsonKey(name: 'rawJson')
  Map<String, dynamic>? rawJson;

  @JsonKey(name: 'type')
  dynamic _type;
  String get type {
    if (_type is String?) return _type as String? ?? '';
    if (_type is List) {
      for (final types in _type as List) {
        if ((types as String?) != 'null') return types ?? '';
      }
    }
    return '';
  }

  set type(dynamic value) {
    _type = value;
  }

  @JsonKey(name: 'deprecated')
  bool deprecated;

  @JsonKey(name: 'title')
  String title;

  @JsonKey(name: 'format')
  String format;

  @JsonKey(name: 'default')
  Object? defaultValue;

  @JsonKey(name: 'originalRef')
  String originalRef;

  bool get hasOriginalRef => originalRef.isNotEmpty;

  @JsonKey(name: '\$ref')
  String ref;

  bool get hasRef => ref.isNotEmpty;

  @JsonKey(name: 'description')
  String description;

  @JsonKey(name: 'enum')
  List<Object?> enumValuesObj;

  @JsonKey(name: 'x-ms-enum')
  MsEnum? msEnum;

  List<String> get enumValues {
    final values = (msEnum?.values.isNotEmpty == true
            ? msEnum?.values.map((e) => e.value)
            : enumValuesObj) ??
        [];

    return values.map((e) => e.toString()).toList();
  }

  bool get isEnum => enumValuesObj.isNotEmpty;

  bool get isListEnum => type == 'array' && items != null && items!.isEnum;

  @JsonKey(name: 'required', fromJson: _requiredFromJson)
  List<String> required;

  @JsonKey(name: 'items')
  SwaggerSchema? items;

  @JsonKey(name: 'properties')
  Map<String, SwaggerSchema> properties;

  @JsonKey(name: 'nullable')
  bool? isNullable;

  bool get shouldBeNullable =>
      isNullable == true ||
      readOnly ||
      writeOnly ||
      (_type is List && (_type as List).contains('null'));

  @JsonKey(name: 'schema')
  SwaggerSchema? schema;

  List<SwaggerSchema> oneOf;

  @JsonKey(name: 'anyOf')
  List<SwaggerSchema> anyOf;

  @JsonKey(name: 'allOf')
  List<SwaggerSchema> allOf;

  /// Polymorphism hint for `oneOf` / `anyOf` schemas.
  ///
  /// OpenAPI 3 declares it as an object (`propertyName` + optional `mapping`),
  /// Swagger 2 as a plain string holding the property name. Both forms are
  /// accepted.
  @JsonKey(name: 'discriminator', fromJson: _discriminatorFromJson)
  SwaggerDiscriminator? discriminator;

  @JsonKey(name: 'additionalProperties', fromJson: _additionalsFromJson)
  bool hasAdditionalProperties;

  /// Schema of the values when `additionalProperties` is a schema.
  @JsonKey(includeFromJson: false, includeToJson: false)
  SwaggerSchema? additionalPropertiesSchema;

  List<String>? enumNames;

  factory SwaggerSchema.fromJson(Map<String, dynamic> json) =>
      _$SwaggerSchemaFromJson(json)
        ..rawJson = json
        ..enumNames = ((json[kEnumNames] ?? json[kEnumVarnames]) as List?)
            ?.map((e) => e as String)
            .toList()
        ..isNullable = (json[kIsNullable] ?? json[kNullable] ?? false) as bool
        ..additionalPropertiesSchema =
            _additionalPropertiesSchemaFromJson(json[kAdditionalProperties]);

  Map<String, dynamic> toJson() => {
        ..._$SwaggerSchemaToJson(this),
        if (enumNames != null) kEnumNames: enumNames,
      };
}

bool _additionalsFromJson(dynamic value) => value != false;

SwaggerSchema? _additionalPropertiesSchemaFromJson(Object? value) {
  if (value is Map<String, dynamic>) {
    return SwaggerSchema.fromJson(value);
  }

  return null;
}

List<String> _requiredFromJson(dynamic value) {
  if (value is List) {
    return value.map((e) => e as String).toList();
  }

  return [];
}

SwaggerDiscriminator? _discriminatorFromJson(Object? value) {
  if (value is String) {
    return value.isEmpty ? null : SwaggerDiscriminator(propertyName: value);
  }

  if (value is Map) {
    return SwaggerDiscriminator.fromJson(
      value.map((key, value) => MapEntry(key.toString(), value)),
    );
  }

  return null;
}

Map<String, String> _discriminatorMappingFromJson(Object? value) {
  if (value is Map) {
    return value.map(
      (key, value) => MapEntry(key.toString(), value.toString()),
    );
  }

  return {};
}

@JsonSerializable()
class SwaggerDiscriminator {
  /// Name of the property whose value selects the concrete schema.
  @JsonKey(name: 'propertyName', defaultValue: '')
  final String propertyName;

  /// Discriminator value -> schema reference (or bare schema name).
  @JsonKey(name: 'mapping', fromJson: _discriminatorMappingFromJson)
  final Map<String, String> mapping;

  const SwaggerDiscriminator({
    this.propertyName = '',
    this.mapping = const {},
  });

  Map<String, dynamic> toJson() => _$SwaggerDiscriminatorToJson(this);

  factory SwaggerDiscriminator.fromJson(Map<String, dynamic> json) =>
      _$SwaggerDiscriminatorFromJson(json);
}

@JsonSerializable()
class MsEnum {
  @JsonKey(name: 'values')
  final List<MsEnumValue> values;

  const MsEnum({
    this.values = const [],
  });

  Map<String, dynamic> toJson() => _$MsEnumToJson(this);

  factory MsEnum.fromJson(Map<String, dynamic> json) => _$MsEnumFromJson(json);
}

@JsonSerializable()
class MsEnumValue {
  @JsonKey(name: 'value')
  final Object? value;

  const MsEnumValue({this.value = const []});

  Map<String, dynamic> toJson() => _$MsEnumValueToJson(this);

  factory MsEnumValue.fromJson(Map<String, dynamic> json) =>
      _$MsEnumValueFromJson(json);
}

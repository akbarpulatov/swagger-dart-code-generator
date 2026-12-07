// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'swagger_server.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SwaggerServer _$SwaggerServerFromJson(Map<String, dynamic> json) =>
    SwaggerServer(
      url: json['url'] as String? ?? '',
      variables:
          (json['variables'] as Map<String, dynamic>?)?.map(
            (k, e) => MapEntry(
              k,
              SwaggerServerVariable.fromJson(e as Map<String, dynamic>),
            ),
          ) ??
          const {},
    );

Map<String, dynamic> _$SwaggerServerToJson(SwaggerServer instance) =>
    <String, dynamic>{'url': instance.url, 'variables': instance.variables};

SwaggerServerVariable _$SwaggerServerVariableFromJson(
  Map<String, dynamic> json,
) => SwaggerServerVariable(
  defaultValue: json['default'] == null
      ? ''
      : _defaultFromJson(json['default'] as Object),
);

Map<String, dynamic> _$SwaggerServerVariableToJson(
  SwaggerServerVariable instance,
) => <String, dynamic>{'default': instance.defaultValue};

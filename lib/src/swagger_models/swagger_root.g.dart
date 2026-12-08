// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'swagger_root.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SwaggerRoot _$SwaggerRootFromJson(Map<String, dynamic> json) => SwaggerRoot(
  openapiVersion: json['openapi'] as String?,
  basePath: json['basePath'] as String? ?? '',
  components: json['components'] == null
      ? null
      : SwaggerComponents.fromJson(json['components'] as Map<String, dynamic>),
  info: json['info'] == null
      ? null
      : SwaggerInfo.fromJson(json['info'] as Map<String, dynamic>),
  host: json['host'] as String? ?? '',
  paths: _mapPaths(json['paths'] as Map<String, dynamic>?),
  tags:
      (json['tags'] as List<dynamic>?)
          ?.map((e) => SwaggerTag.fromJson(e as Map<String, dynamic>))
          .toList() ??
      [],
  schemes:
      (json['schemes'] as List<dynamic>?)?.map((e) => e as String).toList() ??
      [],
  parameters:
      (json['parameters'] as Map<String, dynamic>?)?.map(
        (k, e) => MapEntry(
          k,
          SwaggerRequestParameter.fromJson(e as Map<String, dynamic>),
        ),
      ) ??
      {},
  definitions:
      (json['definitions'] as Map<String, dynamic>?)?.map(
        (k, e) =>
            MapEntry(k, SwaggerSchema.fromJson(e as Map<String, dynamic>)),
      ) ??
      {},
  securityDefinitions: _mapSecurityDefinitions(
    json['securityDefinitions'] as Map<String, dynamic>?,
  ),
  servers:
      (json['servers'] as List<dynamic>?)
          ?.map((e) => SwaggerServer.fromJson(e as Map<String, dynamic>))
          .toList() ??
      [],
  security: json['security'] == null
      ? []
      : securityFromJson(json['security'] as List),
  responses:
      (json['responses'] as Map<String, dynamic>?)?.map(
        (k, e) =>
            MapEntry(k, SwaggerResponse.fromJson(e as Map<String, dynamic>)),
      ) ??
      {},
);

Map<String, dynamic> _$SwaggerRootToJson(SwaggerRoot instance) =>
    <String, dynamic>{
      'openapi': instance.openapiVersion,
      'info': instance.info,
      'host': instance.host,
      'basePath': instance.basePath,
      'tags': instance.tags,
      'schemes': instance.schemes,
      'paths': instance.paths,
      'definitions': instance.definitions,
      'parameters': instance.parameters,
      'responses': instance.responses,
      'components': instance.components,
      'securityDefinitions': instance.securityDefinitions,
      'servers': instance.servers,
      'security': instance.security,
    };

import 'package:json_annotation/json_annotation.dart';

part 'swagger_server.g.dart';

@JsonSerializable()
class SwaggerServer {
  SwaggerServer({this.url = '', this.variables = const {}});

  factory SwaggerServer.fromJson(Map<String, dynamic> json) =>
      _$SwaggerServerFromJson(json);

  @JsonKey(name: 'url')
  String url;

  @JsonKey(name: 'variables')
  Map<String, SwaggerServerVariable> variables;

  Map<String, dynamic> toJson() => _$SwaggerServerToJson(this);
}

@JsonSerializable()
class SwaggerServerVariable {
  SwaggerServerVariable({this.defaultValue = ''});

  factory SwaggerServerVariable.fromJson(Map<String, dynamic> json) =>
      _$SwaggerServerVariableFromJson(json);

  // YAML specs often write numbers such as `default: 8080` without quotes.
  @JsonKey(name: 'default', fromJson: _defaultFromJson)
  String defaultValue;

  Map<String, dynamic> toJson() => _$SwaggerServerVariableToJson(this);
}

String _defaultFromJson(Object value) => value.toString();

import 'dart:convert';

import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

// Options as build_runner hands them over: a YAML map from build.yaml.
const _buildYamlOptions = '''
input_folder: "input_folder/"
output_folder: "lib/generated/"
with_base_url: false
add_base_path_to_requests: true
with_converter: false
ignore_headers: true
separate_models: true
classes_with_nullabe_lists:
  - "Pet"
build_only_models: true
default_values_map:
  - type_name: int
    default_value: "36"
default_header_values_map:
  - header_name: "X-Tenant"
    default_value: "main"
response_override_value_map:
  - url: "/store/inventory"
    method: get
    overridden_value: "Map<String, int>"
enums_case_sensitive: false
use_required_attribute_for_headers: false
use_path_for_request_names: false
include_if_null: false
model_postfix: "Dto"
custom_return_type: "Future"
include_paths:
  - "^/pet"
import_paths:
  - "package:uuid/uuid.dart"
exclude_paths:
  - "/user"
include_tags:
  - "pet"
exclude_tags:
  - "internal"
input_urls:
  - url: "https://example.com/swagger.json"
    file_name: "remote"
  - url: "https://example.com/other.json"
nullable_models:
  - "Order"
cut_from_model_names: "Dto"
additional_headers:
  - "Cache-Control"
override_equals_and_hashcode: false
override_to_string: false
page_width: 120
scalars:
  uuid:
    type: Uuid
    deserialize: Uuid.parse
  date:
    type: Date
    deserialize: Date.parse
    serialize: dateToString
overriden_models:
  - file_name: "pet_service"
    import_url: "../overriden_models.dart"
    overriden_models:
      - "Pet"
generate_to_json_for:
  - "Pet"
include_null_query_vars: true
multipart_file_type: "MultipartFile"
urlencoded_file_type: "Map<String, Object>"
generate_first_succeed_response: false
custom_annotations:
  - type_name: "JsonDescription"
    swagger_key: "x-description"
http_client: dio
''';

GeneratorOptions _parseYaml(String yaml) =>
    GeneratorOptions.fromJson(Map<String, dynamic>.from(loadYaml(yaml) as Map));

void main() {
  group('Generator options', () {
    test('Should use defaults when only folders are set', () {
      final options = GeneratorOptions.fromJson({
        'input_folder': 'in/',
        'output_folder': 'out/',
      });

      expect(options.inputFolder, 'in/');
      expect(options.outputFolder, 'out/');
      expect(options.withBaseUrl, isTrue);
      expect(options.addBasePathToRequests, isFalse);
      expect(options.withConverter, isTrue);
      expect(options.ignoreHeaders, isFalse);
      expect(options.separateModels, isFalse);
      expect(options.classesWithNullabeLists, isEmpty);
      expect(options.buildOnlyModels, isFalse);
      expect(options.defaultValuesMap, isEmpty);
      expect(options.defaultHeaderValuesMap, isEmpty);
      expect(options.responseOverrideValueMap, isEmpty);
      expect(options.enumsCaseSensitive, isTrue);
      expect(options.useRequiredAttributeForHeaders, isTrue);
      expect(options.usePathForRequestNames, isTrue);
      expect(options.includeIfNull, isNull);
      expect(options.modelPostfix, '');
      expect(options.customReturnType, '');
      expect(options.includePaths, isEmpty);
      expect(options.importPaths, isEmpty);
      expect(options.excludePaths, isEmpty);
      expect(options.includeTags, isEmpty);
      expect(options.excludeTags, isEmpty);
      expect(options.inputUrls, isEmpty);
      expect(options.nullableModels, isEmpty);
      expect(options.cutFromModelNames, '');
      expect(options.additionalHeaders, isEmpty);
      expect(options.overrideEqualsAndHashcode, isTrue);
      expect(options.overrideToString, isTrue);
      expect(options.pageWidth, isNull);
      expect(options.scalars, isEmpty);
      expect(options.overridenModels, isEmpty);
      expect(options.generateToJsonFor, isEmpty);
      expect(options.includeNullQueryVars, isFalse);
      expect(options.multipartFileType, 'List<int>');
      expect(options.urlencodedFileType, 'Map<String, String>');
      expect(options.generateFirstSucceedResponse, isTrue);
      expect(options.customAnnotations, isEmpty);
      expect(options.httpClient, HttpClientType.chopper);
    });

    test('Should read every option from build.yaml', () {
      final options = _parseYaml(_buildYamlOptions);

      expect(options.inputFolder, 'input_folder/');
      expect(options.outputFolder, 'lib/generated/');
      expect(options.withBaseUrl, isFalse);
      expect(options.addBasePathToRequests, isTrue);
      expect(options.withConverter, isFalse);
      expect(options.ignoreHeaders, isTrue);
      expect(options.separateModels, isTrue);
      expect(options.classesWithNullabeLists, ['Pet']);
      expect(options.buildOnlyModels, isTrue);
      expect(options.enumsCaseSensitive, isFalse);
      expect(options.useRequiredAttributeForHeaders, isFalse);
      expect(options.usePathForRequestNames, isFalse);
      expect(options.includeIfNull, isFalse);
      expect(options.modelPostfix, 'Dto');
      expect(options.customReturnType, 'Future');
      expect(options.includePaths, ['^/pet']);
      expect(options.importPaths, ['package:uuid/uuid.dart']);
      expect(options.excludePaths, ['/user']);
      expect(options.includeTags, ['pet']);
      expect(options.excludeTags, ['internal']);
      expect(options.nullableModels, ['Order']);
      expect(options.cutFromModelNames, 'Dto');
      expect(options.additionalHeaders, ['Cache-Control']);
      expect(options.overrideEqualsAndHashcode, isFalse);
      expect(options.overrideToString, isFalse);
      expect(options.pageWidth, 120);
      expect(options.generateToJsonFor, ['Pet']);
      expect(options.includeNullQueryVars, isTrue);
      expect(options.multipartFileType, 'MultipartFile');
      expect(options.urlencodedFileType, 'Map<String, Object>');
      expect(options.generateFirstSucceedResponse, isFalse);
      expect(options.httpClient, HttpClientType.dio);
    });

    test('Should read option lists of objects from build.yaml', () {
      final options = _parseYaml(_buildYamlOptions);

      expect(options.defaultValuesMap.single.typeName, 'int');
      expect(options.defaultValuesMap.single.defaultValue, '36');
      expect(options.defaultHeaderValuesMap.single.headerName, 'X-Tenant');
      expect(options.defaultHeaderValuesMap.single.defaultValue, 'main');
      expect(options.responseOverrideValueMap.single.url, '/store/inventory');
      expect(options.responseOverrideValueMap.single.method, 'get');
      expect(
        options.responseOverrideValueMap.single.overriddenValue,
        'Map<String, int>',
      );
      expect(options.inputUrls.map((e) => e.url), [
        'https://example.com/swagger.json',
        'https://example.com/other.json',
      ]);
      expect(options.inputUrls.map((e) => e.fileName), ['remote', null]);
      expect(options.overridenModels.single.fileName, 'pet_service');
      expect(
        options.overridenModels.single.importUrl,
        '../overriden_models.dart',
      );
      expect(options.overridenModels.single.overridenModels, ['Pet']);
      expect(options.customAnnotations.single.typeName, 'JsonDescription');
      expect(options.customAnnotations.single.swaggerKey, 'x-description');
    });

    test('Should read scalars with and without serialize', () {
      final options = _parseYaml(_buildYamlOptions);

      expect(options.scalars.keys, ['uuid', 'date']);
      expect(options.scalars['uuid']?.type, 'Uuid');
      expect(options.scalars['uuid']?.deserialize, 'Uuid.parse');
      expect(options.scalars['uuid']?.serialize, '');
      expect(options.scalars['date']?.serialize, 'dateToString');
    });

    test('Should fill missing fields of option objects with empty strings', () {
      final options = GeneratorOptions.fromJson({
        'input_folder': '',
        'output_folder': '',
        'default_values_map': [<String, dynamic>{}],
        'default_header_values_map': [<String, dynamic>{}],
        'response_override_value_map': [<String, dynamic>{}],
        'custom_annotations': [<String, dynamic>{}],
      });

      expect(options.defaultValuesMap.single.typeName, '');
      expect(options.defaultValuesMap.single.defaultValue, '');
      expect(options.defaultHeaderValuesMap.single.headerName, '');
      expect(options.responseOverrideValueMap.single.url, '');
      expect(options.responseOverrideValueMap.single.method, '');
      expect(options.responseOverrideValueMap.single.overriddenValue, '');
      expect(options.customAnnotations.single.typeName, '');
      expect(options.customAnnotations.single.swaggerKey, '');
    });

    test('Should write options that read back to the same options', () {
      final options = _parseYaml(_buildYamlOptions);

      final json = jsonDecode(jsonEncode(options)) as Map<String, dynamic>;
      final copy = GeneratorOptions.fromJson(json);

      expect(json['http_client'], 'dio');
      expect(json['scalars'], {
        'uuid': {'type': 'Uuid', 'deserialize': 'Uuid.parse', 'serialize': ''},
        'date': {
          'type': 'Date',
          'deserialize': 'Date.parse',
          'serialize': 'dateToString',
        },
      });
      expect(json['input_urls'], [
        {'url': 'https://example.com/swagger.json', 'file_name': 'remote'},
        {'url': 'https://example.com/other.json', 'file_name': null},
      ]);
      expect(json['overriden_models'], [
        {
          'file_name': 'pet_service',
          'overriden_models': ['Pet'],
          'import_url': '../overriden_models.dart',
        },
      ]);
      expect(json['default_values_map'], [
        {'type_name': 'int', 'default_value': '36'},
      ]);
      expect(json['default_header_values_map'], [
        {'header_name': 'X-Tenant', 'default_value': 'main'},
      ]);
      expect(json['response_override_value_map'], [
        {
          'url': '/store/inventory',
          'method': 'get',
          'overridden_value': 'Map<String, int>',
        },
      ]);
      expect(json['custom_annotations'], [
        {'type_name': 'JsonDescription', 'swagger_key': 'x-description'},
      ]);
      expect(jsonEncode(copy), jsonEncode(options));
    });
  });
}

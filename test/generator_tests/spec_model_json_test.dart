import 'dart:convert';
import 'dart:io';

import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_response.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

const _openApi3Spec = '''
{
  "openapi": "3.0.1",
  "info": {
    "title": "Shop",
    "version": "2.1.0",
    "description": "Shop API",
    "termsOfService": "https://example.com/terms"
  },
  "tags": [{ "name": "orders", "description": "Order operations" }],
  "paths": {
    "/orders/{orderId}": {
      "parameters": [
        { "name": "orderId", "in": "path", "required": true, "schema": { "type": "string" } }
      ],
      "get": {
        "operationId": "getOrder",
        "summary": "Get an order",
        "tags": ["orders"],
        "deprecated": true,
        "security": [{ "bearer": [] }, { "apiKey": [] }],
        "parameters": [{ "\$ref": "#/components/parameters/Expand" }],
        "responses": {
          "200": {
            "description": "ok",
            "content": {
              "application/json": { "schema": { "\$ref": "#/components/schemas/Order" } }
            }
          },
          "404": { "\$ref": "#/components/responses/NotFound" }
        }
      },
      "options": { "responses": { "200": { "description": "ok" } } },
      "x-internal": true
    },
    "/orders": {
      "post": {
        "requestBody": { "\$ref": "#/components/requestBodies/NewOrder" },
        "responses": { "201": { "description": "created" } }
      },
      "put": {
        "requestBody": {
          "content": {
            "multipart/form-data": {
              "schema": { "type": "object", "properties": { "file": { "type": "string", "format": "binary" } } }
            }
          }
        },
        "responses": { "204": { "description": "no content" } }
      },
      "patch": {
        "requestBody": {
          "content": {
            "application/x-www-form-urlencoded": {
              "schema": { "type": "object", "properties": { "note": { "type": "string" } } }
            }
          }
        },
        "responses": { "204": { "description": "no content" } }
      },
      "delete": {
        "requestBody": {
          "content": {
            "application/json": { "schema": { "\$ref": "#/components/schemas/Order" } },
            "multipart/form-data": { "schema": { "\$ref": "#/components/schemas/Order" } }
          }
        },
        "responses": { "204": { "description": "no content" } }
      }
    }
  },
  "components": {
    "parameters": {
      "Expand": {
        "name": "expand",
        "in": "query",
        "schema": { "type": "array", "items": { "type": "string", "enum": ["items", "customer"] } }
      }
    },
    "responses": {
      "NotFound": {
        "description": "not found",
        "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Error" } } }
      },
      "Plain": { "type": "string" },
      "Mixed": {
        "content": {
          "text/plain": { "schema": { "type": "string" } },
          "application/json": { "schema": { "\$ref": "#/components/schemas/Error" } }
        }
      },
      "Empty": null
    },
    "requestBodies": {
      "NewOrder": {
        "content": { "application/json": { "schema": { "\$ref": "#/components/schemas/Order" } } }
      }
    },
    "schemas": {
      "Order": {
        "type": "object",
        "required": ["id"],
        "properties": {
          "id": { "type": "string", "format": "uuid", "readOnly": true },
          "note": { "type": ["string", "null"], "deprecated": true },
          "status": {
            "type": "integer",
            "enum": [1, 2],
            "x-enumNames": ["Open", "Closed"],
            "default": 1
          },
          "extra": { "type": "object", "additionalProperties": true }
        }
      },
      "Error": {
        "type": "object",
        "title": "Error",
        "description": "Error payload",
        "additionalProperties": false,
        "properties": { "message": { "type": "string", "nullable": true } }
      },
      "Pet": {
        "oneOf": [{ "\$ref": "#/components/schemas/Cat" }, { "\$ref": "#/components/schemas/Dog" }],
        "discriminator": {
          "propertyName": "kind",
          "mapping": { "cat": "#/components/schemas/Cat", "dog": "#/components/schemas/Dog" }
        }
      },
      "Cat": { "type": "object", "properties": { "kind": { "type": "string" } } },
      "Dog": { "type": "object", "properties": { "kind": { "type": "string" } } },
      "Color": {
        "type": "string",
        "enum": ["red", "green"],
        "x-ms-enum": { "name": "Color", "values": [{ "value": "RED" }, { "value": "GREEN" }] }
      }
    }
  }
}
''';

Map<String, dynamic> _jsonRoundTrip(Object value) =>
    jsonDecode(jsonEncode(value)) as Map<String, dynamic>;

void main() {
  group('Swagger 2 document', () {
    final root = SwaggerRoot.parse(
      File('example/input_folder/pet_service_json.json').readAsStringSync(),
    );

    test('Should read info, host, base path, schemes and tags', () {
      expect(root.openapiVersion, isNull);
      expect(root.info?.title, 'Swagger Petstore');
      expect(root.info?.version, '1.0.0');
      expect(root.info?.termsOfService, 'http://swagger.io/terms/');
      expect(root.info?.description, startsWith('This is a sample server'));
      expect(root.host, 'petstore.swagger.io');
      expect(root.basePath, '/v2');
      expect(root.schemes, ['https', 'http']);
      expect(root.tags.map((e) => e.name), ['pet', 'store', 'user']);
      expect(root.tags.first.description, 'Everything about your Pets');
    });

    test('Should read requests with body parameters and security', () {
      final addPet = root.paths['/pet']!.requests['post']!;

      expect(root.paths['/pet']!.requests.keys, ['post', 'put']);
      expect(addPet.operationId, 'addPet');
      expect(addPet.summary, 'Add a new pet to the store');
      expect(addPet.tags, ['pet']);
      expect(addPet.consumes, ['application/json', 'application/xml']);
      expect(addPet.produces, ['application/xml', 'application/json']);
      expect(addPet.security, ['petstore_auth']);
      expect(addPet.deprecated, isFalse);
      expect(addPet.requestBody, isNull);
      expect(addPet.parameters.single.inParameter, 'body');
      expect(addPet.parameters.single.isRequired, isTrue);
      expect(addPet.parameters.single.schema?.ref, '#/definitions/Pet');
      expect(addPet.responses['405']?.description, 'Invalid input');
    });

    test('Should read query parameters with enum items', () {
      final findByStatus = root.paths['/pet/findByStatus']!.requests['get']!;
      final status = findByStatus.parameters.single;

      expect(status.inParameter, 'query');
      expect(status.type, 'array');
      expect(status.collectionFormat, 'multi');
      expect(status.items?.type, 'string');
      expect(status.items?.enumValues, ['available', 'pending', 'sold']);
      expect(status.items?.hasRef, isFalse);
      expect(
        findByStatus.responses['200']?.schema?.items?.ref,
        '#/definitions/Pet',
      );
    });

    test('Should read security definitions', () {
      expect(root.securityDefinitions.keys, ['petstore_auth', 'api_key']);
      expect(root.securityDefinitions['api_key']?.name, 'api_key');
      expect(root.securityDefinitions['api_key']?.inParameter, 'header');
      expect(root.securityDefinitions['petstore_auth']?.type, 'oauth2');
    });

    test('Should read definitions with required properties and enums', () {
      final pet = root.definitions['Pet']!;

      expect(root.definitions.keys, [
        'Order',
        'Category',
        'User',
        'Tag',
        'Pet',
        'ApiResponse',
      ]);
      expect(pet.type, 'object');
      expect(pet.required, ['name', 'photoUrls']);
      expect(pet.properties['id']?.format, 'int64');
      expect(pet.properties['category']?.ref, '#/definitions/Category');
      expect(pet.properties['photoUrls']?.items?.type, 'string');
      expect(pet.properties['status']?.isEnum, isTrue);
      expect(pet.properties['status']?.enumValues, [
        'available',
        'pending',
        'sold',
      ]);
      expect(pet.properties['status']?.description, 'pet status in the store');
    });

    test('Should read global parameters and path parameters', () {
      final root = SwaggerRoot.parse('''
{
  "swagger": "2.0",
  "parameters": {
    "Limit": { "name": "limit", "in": "query", "type": "integer", "default": 10 }
  },
  "paths": {
    "/items/{id}": {
      "parameters": [{ "name": "id", "in": "path", "required": true, "type": "string" }],
      "get": {
        "parameters": [{ "\$ref": "#/parameters/Limit" }],
        "responses": { "200": { "description": "ok" } }
      }
    }
  }
}
''');

      expect(root.parameters['Limit']?.name, 'limit');
      expect(root.parameters['Limit']?.type, 'integer');
      expect(root.paths['/items/{id}']!.parameters.single.name, 'id');
      expect(root.paths['/items/{id}']!.parameters.single.isRequired, isTrue);
      expect(
        root.paths['/items/{id}']!.requests['get']!.parameters.single.ref,
        '#/parameters/Limit',
      );
    });
  });

  group('OpenAPI 3 document', () {
    final root = SwaggerRoot.parse(_openApi3Spec);

    test('Should read version, info and tags', () {
      expect(root.openapiVersion, '3.0.1');
      expect(root.info?.title, 'Shop');
      expect(root.info?.description, 'Shop API');
      expect(root.info?.termsOfService, 'https://example.com/terms');
      expect(root.tags.single.description, 'Order operations');
      expect(root.host, '');
      expect(root.basePath, '');
      expect(root.securityDefinitions, isEmpty);
    });

    test('Should keep only supported operations of a path', () {
      final path = root.paths['/orders/{orderId}']!;

      expect(path.requests.keys, ['get', 'options']);
      expect(path.parameters.single.name, 'orderId');
      expect(path.parameters.single.schema?.type, 'string');
      expect(root.paths['/orders']!.requests.keys, [
        'post',
        'put',
        'patch',
        'delete',
      ]);
    });

    test('Should read security requirements of an operation', () {
      final getOrder = root.paths['/orders/{orderId}']!.requests['get']!;

      expect(getOrder.security, ['bearer', 'apiKey']);
      expect(getOrder.deprecated, isTrue);
      expect(getOrder.parameters.single.ref, '#/components/parameters/Expand');
    });

    test('Should read response content and response references', () {
      final responses =
          root.paths['/orders/{orderId}']!.requests['get']!.responses;

      expect(
        responses['200']?.content?.schema?.ref,
        '#/components/schemas/Order',
      );
      expect(responses['200']?.content?.hasRef, isFalse);
      expect(responses['404']?.ref, '#/components/responses/NotFound');
      expect(responses['404']?.content, isNull);
    });

    test('Should read request bodies by content type', () {
      final requests = root.paths['/orders']!.requests;

      final post = requests['post']!.requestBody!;
      expect(post.hasRef, isTrue);
      expect(post.ref, '#/components/requestBodies/NewOrder');
      expect(post.content, isNull);

      final multipart = requests['put']!.requestBody!.content!;
      expect(multipart.isMultipart, isTrue);
      expect(multipart.isUrlencoded, isNull);
      expect(multipart.schema?.properties['file']?.format, 'binary');

      final urlencoded = requests['patch']!.requestBody!.content!;
      expect(urlencoded.isUrlencoded, isTrue);
      expect(urlencoded.isMultipart, isNull);
      expect(urlencoded.schema?.properties.keys, ['note']);

      final mixed = requests['delete']!.requestBody!.content!;
      expect(mixed.isMultipart, isNull);
      expect(mixed.schema?.ref, '#/components/schemas/Order');
    });

    test('Should read component parameters, responses and request bodies', () {
      final components = root.components!;

      expect(components.parameters['Expand']?.inParameter, 'query');
      expect(components.parameters['Expand']?.schema?.items?.enumValues, [
        'items',
        'customer',
      ]);
      expect(
        components.responses['NotFound']?.ref,
        '#/components/schemas/Error',
      );
      expect(components.responses['Plain']?.type, 'string');
      expect(components.responses['Mixed']?.ref, '#/components/schemas/Error');
      expect(components.responses.containsKey('Empty'), isFalse);
      expect(
        components.requestBodies['NewOrder']?.ref,
        '#/components/schemas/Order',
      );
    });

    test('Should read nullable, read-only and deprecated properties', () {
      final order = root.components!.schemas['Order']!;

      expect(order.properties['id']?.readOnly, isTrue);
      expect(order.properties['id']?.shouldBeNullable, isTrue);
      expect(order.properties['note']?.type, 'string');
      expect(order.properties['note']?.shouldBeNullable, isTrue);
      expect(order.properties['note']?.deprecated, isTrue);
      expect(
        root.components!.schemas['Error']!.properties['message']?.isNullable,
        isTrue,
      );
      expect(order.properties['extra']?.hasAdditionalProperties, isTrue);
      expect(
        root.components!.schemas['Error']!.hasAdditionalProperties,
        isFalse,
      );
      expect(root.components!.schemas['Error']!.title, 'Error');
    });

    test('Should read integer enums with x-enumNames and a default', () {
      final status = root.components!.schemas['Order']!.properties['status']!;

      expect(status.enumValues, ['1', '2']);
      expect(status.enumNames, ['Open', 'Closed']);
      expect(status.defaultValue, 1);
    });

    test('Should prefer x-ms-enum values over enum', () {
      final color = root.components!.schemas['Color']!;

      expect(color.enumValuesObj, ['red', 'green']);
      expect(color.msEnum?.values.map((e) => e.value), ['RED', 'GREEN']);
      expect(color.enumValues, ['RED', 'GREEN']);
    });

    test('Should read discriminator with mapping', () {
      final pet = root.components!.schemas['Pet']!;

      expect(pet.oneOf.map((e) => e.ref), [
        '#/components/schemas/Cat',
        '#/components/schemas/Dog',
      ]);
      expect(pet.discriminator?.propertyName, 'kind');
      expect(pet.discriminator?.mapping, {
        'cat': '#/components/schemas/Cat',
        'dog': '#/components/schemas/Dog',
      });
    });
  });

  group('Schema JSON', () {
    test('Should read Swagger 2 discriminator given as a string', () {
      final schema = SwaggerSchema.fromJson({'discriminator': 'kind'});

      expect(schema.discriminator?.propertyName, 'kind');
      expect(schema.discriminator?.mapping, isEmpty);
    });

    test('Should ignore an empty or malformed discriminator', () {
      expect(
        SwaggerSchema.fromJson({'discriminator': ''}).discriminator,
        isNull,
      );
      expect(
        SwaggerSchema.fromJson({'discriminator': 1}).discriminator,
        isNull,
      );
      expect(
        SwaggerSchema.fromJson({
          'discriminator': {'propertyName': 'kind', 'mapping': 'cat'},
        }).discriminator?.mapping,
        isEmpty,
      );
    });

    test('Should ignore a boolean required flag on a property', () {
      final schema = SwaggerSchema.fromJson({
        'type': 'string',
        'required': true,
      });

      expect(schema.required, isEmpty);
    });

    test('Should read x-enum-varnames and x-nullable', () {
      final schema = SwaggerSchema.fromJson({
        'type': 'string',
        'enum': ['a', 'b'],
        'x-enum-varnames': ['First', 'Second'],
        'x-nullable': true,
      });

      expect(schema.enumNames, ['First', 'Second']);
      expect(schema.isNullable, isTrue);
      expect(schema.shouldBeNullable, isTrue);
    });

    test('Should take the first non-null type of a type list', () {
      expect(
        SwaggerSchema.fromJson({
          'type': ['null', 'integer'],
        }).type,
        'integer',
      );
      expect(
        SwaggerSchema.fromJson({
          'type': ['null'],
        }).type,
        '',
      );
      expect(SwaggerSchema.fromJson({'type': 1}).type, '');
    });

    test('Should change the type with the setter', () {
      final schema = SwaggerSchema(type: 'array')..type = 'object';

      expect(schema.type, 'object');
    });

    test('Should detect list enums', () {
      final schema = SwaggerSchema.fromJson({
        'type': 'array',
        'items': {
          'type': 'string',
          'enum': ['a'],
        },
      });

      expect(schema.isListEnum, isTrue);
      expect(schema.isEnum, isFalse);
    });

    test('Should write a schema that reads back to the same schema', () {
      final schema = SwaggerSchema.fromJson({
        'type': 'object',
        'title': 'Thing',
        'description': 'A thing',
        'required': ['id'],
        'properties': {
          'id': {'type': 'string', 'format': 'uuid', 'readOnly': true},
          'tags': {
            'type': 'array',
            'items': {'type': 'string'},
          },
          'size': {
            'type': 'string',
            'enum': ['S', 'M'],
            'x-enumNames': ['Small', 'Medium'],
            'default': 'S',
          },
          'kind': {
            'type': 'string',
            'x-ms-enum': {
              'values': [
                {'value': 'A'},
              ],
            },
          },
        },
        'oneOf': [
          {r'$ref': '#/components/schemas/A'},
        ],
        'anyOf': [
          {r'$ref': '#/components/schemas/B'},
        ],
        'allOf': [
          {r'$ref': '#/components/schemas/C'},
        ],
        'discriminator': {
          'propertyName': 'kind',
          'mapping': {'a': '#/components/schemas/A'},
        },
        'additionalProperties': false,
      });

      final json = _jsonRoundTrip(schema);
      final copy = SwaggerSchema.fromJson(json);

      expect(json['enumNames'], isNull);
      expect(json['properties']['size']['x-enumNames'], ['Small', 'Medium']);
      expect(json['discriminator'], {
        'propertyName': 'kind',
        'mapping': {'a': '#/components/schemas/A'},
      });
      expect(json['properties']['kind']['x-ms-enum'], {
        'values': [
          {'value': 'A'},
        ],
      });
      expect(copy.title, 'Thing');
      expect(copy.description, 'A thing');
      expect(copy.required, ['id']);
      expect(copy.properties['id']?.format, 'uuid');
      expect(copy.properties['id']?.readOnly, isTrue);
      expect(copy.properties['tags']?.items?.type, 'string');
      expect(copy.properties['size']?.enumNames, ['Small', 'Medium']);
      expect(copy.properties['size']?.defaultValue, 'S');
      expect(copy.properties['kind']?.enumValues, ['A']);
      expect(copy.oneOf.single.ref, '#/components/schemas/A');
      expect(copy.anyOf.single.ref, '#/components/schemas/B');
      expect(copy.allOf.single.ref, '#/components/schemas/C');
      expect(copy.discriminator?.mapping, {'a': '#/components/schemas/A'});
      expect(copy.hasAdditionalProperties, isFalse);
    });

    test('Should use defaults for an empty x-ms-enum', () {
      const msEnum = MsEnum();
      const value = MsEnumValue();

      expect(msEnum.values, isEmpty);
      expect(value.value, isEmpty);
      expect(SwaggerSchema(msEnum: msEnum, enumValuesObj: ['x']).enumValues, [
        'x',
      ]);
    });
  });

  group('Request JSON', () {
    test('Should write a request with its parameters, body and responses', () {
      final request = SwaggerRequest.fromJson({
        'summary': 'Upload',
        'description': 'Uploads a file',
        'operationId': 'upload',
        'deprecated': true,
        'tags': ['files'],
        'consumes': ['multipart/form-data'],
        'produces': ['application/json'],
        'security': [
          {'oauth': <String>[]},
        ],
        'parameters': [
          {
            'name': 'ids',
            'in': 'query',
            'type': 'array',
            'items': {
              'type': 'integer',
              'enum': ['1', '2'],
            },
          },
        ],
        'requestBody': {
          'content': {
            'multipart/form-data': {
              'schema': {'type': 'object'},
            },
          },
        },
        'responses': {
          '200': {
            'description': 'ok',
            'content': {
              'application/json': {
                'schema': {'type': 'string'},
              },
            },
          },
        },
      });

      final json = _jsonRoundTrip(request);

      expect(json['summary'], 'Upload');
      expect(json['description'], 'Uploads a file');
      expect(json['operationId'], 'upload');
      expect(json['deprecated'], isTrue);
      expect(json['tags'], ['files']);
      expect(json['consumes'], ['multipart/form-data']);
      expect(json['produces'], ['application/json']);
      expect(json['security'], ['oauth']);
      expect(json['parameters'][0]['items'], {
        'type': 'integer',
        'enum': ['1', '2'],
        r'$ref': '',
      });
      expect(json['requestBody']['content']['isMultipart'], isTrue);
      expect(json['requestBody']['content']['schema']['type'], 'object');
      expect(json['requestBody'][r'$ref'], '');
      expect(json['responses']['200']['description'], 'ok');
      expect(json['responses']['200']['content']['schema']['type'], 'string');
    });

    test(
      'Should read a request body content that is neither form nor multipart',
      () {
        final body = RequestBody.fromJson({
          'content': {
            'application/octet-stream': {
              'schema': {'type': 'string', 'format': 'binary'},
            },
          },
        });

        expect(body.content?.isMultipart, isNull);
        expect(body.content?.isUrlencoded, isNull);
        expect(body.content?.schema?.format, 'binary');
        expect(
          RequestBody.fromJson({'content': <String, dynamic>{}}).content,
          isNull,
        );
      },
    );

    test('Should read back a request content written as JSON', () {
      final content = RequestContent(
        isUrlencoded: true,
        schema: SwaggerSchema(type: 'object'),
      );

      final copy = RequestContent.fromJson(_jsonRoundTrip(content));

      expect(copy.isUrlencoded, isTrue);
      expect(copy.isMultipart, isNull);
      expect(copy.schema?.type, 'object');
    });
  });

  group('Parameter JSON', () {
    test('Should read back a parameter written as JSON', () {
      final parameter = SwaggerRequestParameter.fromJson({
        'name': 'sort',
        'in': 'query',
        'description': 'Sort order',
        'required': true,
        'type': 'string',
        'format': 'password',
        'collectionFormat': 'csv',
        'enum': ['asc', 1],
        'key': 'Sort',
        'item': {
          'type': 'string',
          'enum': ['asc'],
          'default': 'asc',
        },
        'schema': {'type': 'string'},
      });

      final copy = SwaggerRequestParameter.fromJson(_jsonRoundTrip(parameter));

      expect(parameter.enumValues, ['asc', '1']);
      expect(copy.name, 'sort');
      expect(copy.inParameter, 'query');
      expect(copy.description, 'Sort order');
      expect(copy.isRequired, isTrue);
      expect(copy.type, 'string');
      expect(copy.format, 'password');
      expect(copy.collectionFormat, 'csv');
      expect(copy.enumValuesObj, ['asc', 1]);
      expect(copy.key, 'Sort');
      expect(copy.item?.type, 'string');
      expect(copy.item?.enumValues, ['asc']);
      expect(copy.item?.defaultValue, 'asc');
      expect(copy.schema?.type, 'string');
    });
  });

  group('Response JSON', () {
    test('Should read back a Swagger 2 response written as JSON', () {
      final response = SwaggerResponse.fromJson({
        'description': 'ok',
        'type': 'string',
        'enumValue': ['a', 'b'],
        'schema': {'type': 'string'},
      });

      final copy = SwaggerResponse.fromJson(_jsonRoundTrip(response));

      expect(copy.description, 'ok');
      expect(copy.type, 'string');
      expect(copy.enumValue, ['a', 'b']);
      expect(copy.schema?.type, 'string');
      expect(copy.ref, '');
    });

    test('Should write the content of a response', () {
      final response = SwaggerResponse.fromJson({
        'content': {
          'application/json': {
            'type': 'array',
            'responseType': 'array',
            'ref': 'Pet',
            'items': {'type': 'string'},
            'schema': {'type': 'array'},
          },
        },
      });

      final content = _jsonRoundTrip(response)['content'];

      expect(response.content?.hasRef, isTrue);
      expect(content['responseType'], 'array');
      expect(content['type'], 'array');
      expect(content['ref'], 'Pet');
      expect(content['items']['type'], 'string');
      expect(content['schema']['type'], 'array');
    });
  });

  group('Document JSON', () {
    test('Should write the whole document', () {
      final root = SwaggerRoot.parse(_openApi3Spec);

      final json = _jsonRoundTrip(root);

      expect(json['openapi'], '3.0.1');
      expect(json['info'], {
        'description': 'Shop API',
        'version': '2.1.0',
        'title': 'Shop',
        'termsOfService': 'https://example.com/terms',
      });
      expect(json['tags'], [
        {'name': 'orders', 'description': 'Order operations'},
      ]);
      expect(json['host'], '');
      expect(json['basePath'], '');
      expect(json['schemes'], isEmpty);
      expect(json['definitions'], isEmpty);
      expect(json['parameters'], isEmpty);
      expect(json['securityDefinitions'], isEmpty);
      expect(
        json['paths']['/orders/{orderId}']['parameters'][0]['name'],
        'orderId',
      );
      expect(
        json['paths']['/orders/{orderId}']['requests']['get']['operationId'],
        'getOrder',
      );
      expect(json['components']['parameters']['Expand']['name'], 'expand');
      expect(json['components']['schemas'].keys, contains('Order'));
      expect(json['components']['responses']['Plain']['type'], 'string');
      expect(
        json['components']['requestBodies']['NewOrder'][r'$ref'],
        '#/components/schemas/Order',
      );
    });

    test('Should read back a path written as JSON', () {
      final path = SwaggerPath(
        requests: {'get': SwaggerRequest(operationId: 'list')},
        parameters: [SwaggerRequestParameter(name: 'id', inParameter: 'path')],
      );

      final copy = SwaggerPath.fromJson(_jsonRoundTrip(path));

      expect(copy.requests['get']?.operationId, 'list');
      expect(copy.parameters.single.name, 'id');
      expect(SwaggerPath.fromJson({}).requests, isEmpty);
    });

    test('Should use empty defaults for an empty document', () {
      final root = SwaggerRoot.empty;

      expect(root.paths, isEmpty);
      expect(root.definitions, isEmpty);
      expect(root.tags, isEmpty);
      expect(root.components, isNull);
      expect(root.info, isNull);
    });
  });
}

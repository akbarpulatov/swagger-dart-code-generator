import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

import 'spec_test_helpers.dart';

/// The `Pets` service of a GET /pets operation with the given JSON fields.
String _petsService(String fields, {GeneratorOptions? options}) {
  return generateRequests(
    openApiPaths('''
{
  "/pets": {
    "get": { $fields, "responses": { "200": { "description": "ok" } } }
  }
}
'''),
    options: options,
  );
}

void main() {
  group('Metadata texts', () {
    test('Should escape a dollar sign in a tag', () {
      final result = _petsService(r'"tags": ["$special"]');

      expect(result, contains(r'tags: ["\$special"],'));
    });

    test('Should escape quotes and backslashes in tags', () {
      final result = _petsService(r'"tags": ["say \"hi\"", "back\\slash"]');

      expect(result, contains(r'tags: ["say \"hi\"", "back\\slash"],'));
    });

    test('Should escape a line break in a tag', () {
      final result = _petsService(r'"tags": ["line\nbreak"]');

      expect(result, contains(r'tags: ["line\nbreak"],'));
    });

    test('Should escape a dollar sign and a quote in the operationId', () {
      final result = _petsService(r'''"operationId": "list$Pet's"''');

      expect(result, contains(r"operationId: 'list\$Pet\'s',"));
    });

    test('Should escape a dollar sign in a security name', () {
      final result = _petsService(r'"security": [{ "api$key": [] }]');

      expect(result, contains(r'security: ["api\$key"],'));
    });

    test('Should escape a dollar sign and a backslash in the description', () {
      final result = _petsService(r'"description": "Costs $5, \\d+"');

      expect(result, contains(r"description: 'Costs \$5, \\d+',"));
    });

    test('Should escape a dollar sign in a multiline summary', () {
      final result = _petsService(r'"summary": "Costs\n$5"');

      expect(result, contains("summary: '''Costs\n\\\$5''',"));
    });

    test('Should escape a carriage return in the summary', () {
      final result = _petsService(r'"summary": "One\rline"');

      expect(result, contains(r"summary: 'One\rline',"));
    });

    test('Should keep line ends of a multiline description as they are', () {
      final result = _petsService(r'"description": "Lists\r\npets."');

      expect(result, contains("description: '''Lists\r\npets.''',"));
    });

    test('Should keep a description that starts with a line break', () {
      final result = _petsService(r'"description": "\nLists pets."');

      expect(result, contains("description: '''\nLists pets.''',"));
    });

    test('Should escape tags in Dio metadata', () {
      final result = _petsService(
        r'"tags": ["$special"]',
        options: GeneratorOptions(
          inputFolder: '',
          outputFolder: '',
          httpClient: HttpClientType.dio,
        ),
      );

      expect(result, contains(r'tags: ["\$special"],'));
    });
  });

  group('Metadata of Swagger 2 operations', () {
    final result = generateRequests(
      swaggerPaths(r'''
{
  "/pets": {
    "post": {
      "consumes": ["text/plain; charset=\"utf-8\""],
      "produces": ["application/x-$custom"],
      "responses": { "200": { "description": "ok" } }
    }
  }
}
'''),
    );

    test('Should escape quotes in consumes', () {
      expect(result, contains(r'consumes: ["text/plain; charset=\"utf-8\""],'));
    });

    test('Should escape a dollar sign in produces', () {
      expect(result, contains(r'produces: ["application/x-\$custom"],'));
    });
  });
}

import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:test/test.dart';

String _compact(String code) => code.replaceAll(RegExp(r'\s+'), '');

Matcher _containsCode(String code) => contains(_compact(code));

void main() {
  group('Enum class', () {
    test('Should generate a string enum with an unknown value', () {
      const model = EnumModel(
        name: 'PetStatus',
        values: ['available', 'sold'],
        isInteger: false,
        enumNames: [],
      );

      final result = _compact(model.toString());

      expect(result, _containsCode('enum PetStatus {'));
      expect(
        result,
        _containsCode('@JsonValue(null) swaggerGeneratedUnknown(null),'),
      );
      expect(
        result,
        _containsCode(
          "@JsonValue('available') available('available'), "
          "@JsonValue('sold') sold('sold');",
        ),
      );
      expect(result, _containsCode('final String? value;'));
      expect(result, _containsCode('const PetStatus(this.value);'));
    });

    test('Should generate an integer enum named by x-enumNames', () {
      const model = EnumModel(
        name: 'Priority',
        values: ['1', '2'],
        isInteger: true,
        enumNames: ['Low', 'High'],
      );

      final result = _compact(model.toString());

      expect(
        result,
        _containsCode('@JsonValue(1) low(1), @JsonValue(2) high(2);'),
      );
      expect(result, _containsCode('final int? value;'));
    });

    test('Should escape quotes and dollar signs in values', () {
      const model = EnumModel(
        name: 'Price',
        values: [r"it's $5"],
        isInteger: false,
        enumNames: [],
      );

      expect(
        model.toString(),
        contains(
          r"@JsonValue('it\'s \$5')"
          '\n\t'
          r"itS5('it\'s \$5')",
        ),
      );
    });

    test('Should prefix names that collide after normalizing', () {
      const model = EnumModel(
        name: 'Mode',
        values: ['a-b', 'a_b', 'A B'],
        isInteger: false,
        enumNames: [],
      );

      final result = model.toString();

      expect(result, contains("aB('a-b')"));
      expect(result, contains(r"$aB('a_b')"));
      expect(result, contains(r"$$aB('A B')"));
    });
  });

  group('Enum field names', () {
    test('Should prefix names that start with a digit', () {
      final result = EnumModel.getValidatedEnumFieldName(
        '1st',
        '1st',
        false,
        [],
      );

      expect(result, "value_1st('1st')");
    });

    test('Should name an empty value null', () {
      final result = EnumModel.getValidatedEnumFieldName('', '', false, []);

      expect(result, r"$null('')");
    });

    test('Should name a value without letters or digits undefined', () {
      final result = EnumModel.getValidatedEnumFieldName('--', '--', false, []);

      expect(result, "undefined('--')");
    });

    test('Should keep integer values unquoted', () {
      final result = EnumModel.getValidatedEnumFieldName('Two', '2', true, []);

      expect(result, 'two(2)');
    });
  });

  group('Enum JSON helpers', () {
    test('Should compare string values case sensitively by default', () {
      const model = EnumModel(
        name: 'PetStatus',
        values: ['available'],
        isInteger: false,
        enumNames: [],
      );

      final result = _compact(model.generateFromJsonToJson());

      expect(
        result,
        _containsCode(
          'String? petStatusNullableToJson(enums.PetStatus? petStatus) '
          '{ return petStatus?.value; }',
        ),
      );
      expect(
        result,
        _containsCode(
          'return enums.PetStatus.values.firstWhereOrNull((e) => e.value == petStatus) '
          '?? defaultValue ?? enums.PetStatus.swaggerGeneratedUnknown;',
        ),
      );
      expect(
        result,
        _containsCode(
          'return petStatus.map((e) => petStatusFromJson(e.toString())).toList();',
        ),
      );
      expect(result, isNot(contains('toLowerCase')));
    });

    test('Should compare string values ignoring case when asked', () {
      const model = EnumModel(
        name: 'PetStatus',
        values: ['available'],
        isInteger: false,
        enumNames: [],
      );

      final result = _compact(model.generateFromJsonToJson(false));

      expect(
        result,
        _containsCode(
          'enums.PetStatus.values.firstWhereOrNull((e) => '
          'e.value.toString().toLowerCase() == petStatus?.toString().toLowerCase())',
        ),
      );
      expect(
        result,
        _containsCode(
          'enums.PetStatus.values.firstWhereOrNull((e) => '
          'e.value.toString().toLowerCase() == petStatus.toString().toLowerCase())',
        ),
      );
    });

    test('Should compare integer values exactly even when case is ignored', () {
      const model = EnumModel(
        name: 'Priority',
        values: ['1'],
        isInteger: true,
        enumNames: [],
      );

      final result = _compact(model.generateFromJsonToJson(false));

      expect(
        result,
        _containsCode('int? priorityToJson(enums.Priority priority)'),
      );
      expect(result, _containsCode('List<int> priorityListToJson('));
      expect(result, _containsCode('e.value == priority'));
      expect(
        result,
        _containsCode(
          'return priority.map((e) => priorityFromJson(e)).toList();',
        ),
      );
      expect(result, isNot(contains('toLowerCase')));
    });
  });
}

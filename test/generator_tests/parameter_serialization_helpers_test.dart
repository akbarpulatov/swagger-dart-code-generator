import 'dart:convert';
import 'dart:isolate';

import 'package:swagger_dart_code_generator/src/code_generators/parameter_serialization.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_dio_requests_helper.dart';
import 'package:test/test.dart';

/// Runs the run-time helpers shared by both clients (they only need
/// `dart:core`) in an isolate and checks what they return. Each case is an
/// expression of the generated code and its expected value.
const _cases = <String, Object?>{
  // _$parameterText
  r"_$parameterText(DateTime.utc(2020, 1, 2, 3, 4, 5).toLocal())":
      '2020-01-02T03:04:05.000Z',
  r'_$parameterText(5)': '5',
  // A union is written as its JSON value, not as its toString().
  r"_$parameterText(const Union('a'))": 'a',
  r'_$parameterText(const Union(5))': '5',
  r"_$parameterList([const Union('a'), const Union(5)], ',')": 'a,5',
  r"_$pathParameter('id', [const Union('a b')])": 'a%20b',

  // _$parameterList: joined, not encoded (Chopper encodes query values).
  r"_$parameterList([1, 2, 3], ',')": '1,2,3',
  r"_$parameterList(['a,b', 'c d', 'ü'], ',')": 'a,b,c d,ü',
  r"_$parameterList([1, 2, 3], '\t')": '1\t2\t3',
  r"_$parameterList(null, ',')": null,
  r"_$parameterList(<int>[], ',')": '',
  r"_$parameterList([1, null, 3], ',')": '1,3',
  r"_$parameterList([1, null, 3], ',', keepNulls: true)": '1,,3',
  r"_$parameterList([DateTime.utc(2020, 1, 2, 3, 4, 5)], ',')":
      '2020-01-02T03:04:05.000Z',
  r"_$parameterList(['available', 'sold'], '|')": 'available|sold',
  r"_$parameterList({'limit': 10, 'offset': null}, ',')": 'limit,10',
  r"_$parameterList({'limit': 10, 'offset': null}, ',', keepNulls: true)":
      'limit,10,offset,',
  r"_$parameterList(const Color(100, 200), ',')": 'R,100,G,200',
  r"_$parameterList(const Color(100, 200), ',', explode: true)": 'R=100,G=200',
  // A model without toJson() (generate_to_json_for) is sent as its toString().
  r"_$parameterList(const NoJson(), ',')": 'NoJson!',
  r"_$pathParameter('id', const NoJson(), style: 'label')": '.NoJson!',
  // (Chopper writes the toString() of the value; an object can not be sent
  // out of the test isolate.)
  r"_$queryObject(const NoJson(), name: 'filter').toString()":
      '{filter: NoJson!}',

  // _$pathParameter: percent-encoded segments.
  r"_$pathParameter('id', [3, 4, 5])": '3,4,5',
  r"_$pathParameter('id', ['a,b', 'c d', 'ü/x'])": 'a%2Cb,c%20d,%C3%BC%2Fx',
  r"_$pathParameter('id', [1, 2, 3], delimiter: '%7C')": '1%7C2%7C3',
  r"_$pathParameter('id', 'a b')": 'a%20b',
  r"_$pathParameter('id', 5, style: 'label')": '.5',
  r"_$pathParameter('id', [3, 4, 5], style: 'label')": '.3,4,5',
  r"_$pathParameter('id', [3, 4, 5], style: 'label', explode: true)": '.3.4.5',
  r"_$pathParameter('id', 5, style: 'matrix')": ';id=5',
  r"_$pathParameter('id', [3, 4, 5], style: 'matrix')": ';id=3,4,5',
  r"_$pathParameter('id', [3, 4, 5], style: 'matrix', explode: true)":
      ';id=3;id=4;id=5',
  r"_$pathParameter('id', {'R': 100, 'G': 200})": 'R,100,G,200',
  r"_$pathParameter('id', const Color(100, 200), explode: true)": 'R=100,G=200',
  r"_$pathParameter('id', const Color(100, 200), style: 'label')":
      '.R,100,G,200',
  r"_$pathParameter('id', const Color(100, 200), style: 'label', explode: true)":
      '.R=100.G=200',
  r"_$pathParameter('id', const Color(100, 200), style: 'matrix')":
      ';id=R,100,G,200',
  r"_$pathParameter('id', const Color(100, 200), style: 'matrix', explode: true)":
      ';R=100;G=200',
  r"_$pathParameter('id', {'a b': 'c/d'}, explode: true)": 'a%20b=c%2Fd',
  r"_$pathParameter('id', null)": 'null',
  r"_$pathParameter('id', [1, null, 3])": '1,3',
  r"_$pathParameter('id', <int>[])": '',
  // Not '.', a path segment of one dot is removed from the URL.
  r"_$pathParameter('id', <int>[], style: 'label')": '',
  r"_$pathParameter('id', <int>[], style: 'label', explode: true)": '',
  r"_$pathParameter('id', <int>[], style: 'matrix')": ';id',
  r"_$pathParameter('id', <int>[], style: 'matrix', explode: true)": ';id',
  r"_$pathParameter('id', DateTime.utc(2020, 1, 2, 3, 4, 5), style: 'label')":
      '.2020-01-02T03%3A04%3A05.000Z',

  // _$queryObject: Chopper @QueryMap entries, keys encoded.
  r"_$queryObject(const Filter('red blue', 5), name: 'filter')": {
    'filter[color]': 'red blue',
    'filter[size]': 5,
  },
  r"_$queryObject({'limit': 10, 'offset': 20})": {'limit': 10, 'offset': 20},
  r"_$queryObject({'a b': 'x', 'x&y=z': 1, 'ü': 'ü'}, name: 'f')": {
    'f[a%20b]': 'x',
    'f[x%26y%3Dz]': 1,
    'f[%C3%BC]': 'ü',
  },
  r"_$queryObject({'a': {'b': 1}, 'tags': ['x', 'y']}, name: 'f')": {
    'f[a][b]': 1,
    'f[tags]': ['x', 'y'],
  },
  r"_$queryObject(const Filter(null, 5), name: 'filter')": {'filter[size]': 5},
  r"_$queryObject(const Filter(null, 5), name: 'filter', keepNulls: true)": {
    'filter[color]': null,
    'filter[size]': 5,
  },
  r"_$queryObject(null, name: 'filter')": <String, Object?>{},
  r"_$queryObject(null, name: 'filter', keepNulls: true)": {'filter': null},
  r'_$queryObject(null, keepNulls: true)': <String, Object?>{},

  // _$cookieHeader
  r"_$cookieHeader({'session': 'abc123', 'theme': 'dark'})":
      'session=abc123; theme=dark',
  r"_$cookieHeader({'a': 'a b;c,ü', 'b': 'x+/='})":
      'a=a%20b%3Bc%2C%C3%BC; b=x+/=',
  r"""_$cookieHeader({'a': '%\"\\'})""": 'a=%25%22%5C',
  r"_$cookieHeader({'a': '\u{1F600}'})": 'a=%F0%9F%98%80',
  r"_$cookieHeader({'a': [3, 4, 5], 'b': ['a,b', 'c']})": 'a=3,4,5; b=a%2Cb,c',
  r"_$cookieHeader({'a': const Color(100, 200)})": 'a=R,100,G,200',
  r"_$cookieHeader({'a': DateTime.utc(2020, 1, 2, 3, 4, 5)})":
      'a=2020-01-02T03:04:05.000Z',
  r"_$cookieHeader({'session': 'new'}, 'a=1; session=old')": 'a=1; session=new',
  r"_$cookieHeader({'session': null}, 'a=1; session=old')": 'a=1; session=old',
  r"_$cookieHeader({'session': null})": null,
  r"_$cookieHeader({'b': '2'}, ['a=1', 'c=3'])": 'a=1; c=3; b=2',
};

/// Cases of the Dio helpers, run with a stub of the two Dio types they use.
/// `plain` turns a ListParam into a map, it can not be sent out of the
/// isolate.
const _dioCases = <String, Object?>{
  // _dioQueryList: not encoded (Dio encodes), the format is kept.
  r"plain(_dioQueryList('ids', [1, 2, 3], dio.ListFormat.csv))": {
    'ids': {
      'list': ['1', '2', '3'],
      'format': 'csv',
    },
  },
  r"plain(_dioQueryList('ids', [1, 2, 3], dio.ListFormat.ssv))": {
    'ids': {
      'list': ['1', '2', '3'],
      'format': 'ssv',
    },
  },
  r"plain(_dioQueryList('ids', [1, 2, 3], dio.ListFormat.pipes))": {
    'ids': {
      'list': ['1', '2', '3'],
      'format': 'pipes',
    },
  },
  // Dio writes tsv as a backslash-t, the helper joins with a real tab.
  r"plain(_dioQueryList('ids', [1, 2, 3], dio.ListFormat.tsv))": {
    'ids': '1\t2\t3',
  },
  r"plain(_dioQueryList('ids', null, dio.ListFormat.csv))": <String, Object?>{},
  r"plain(_dioQueryList('ids', null, dio.ListFormat.csv, keepNulls: true))": {
    'ids': '',
  },
  r"plain(_dioQueryList('ids', <int>[], dio.ListFormat.csv))":
      <String, Object?>{},
  r"plain(_dioQueryList('ids', <int>[], dio.ListFormat.csv, keepNulls: true))":
      {
        'ids': {'list': <String>[], 'format': 'csv'},
      },
  r"plain(_dioQueryList('ids', [1, null, 3], dio.ListFormat.csv))": {
    'ids': {
      'list': ['1', '3'],
      'format': 'csv',
    },
  },
  r"plain(_dioQueryList('ids', [1, null, 3], dio.ListFormat.csv, keepNulls: true))":
      {
        'ids': {
          'list': ['1', '', '3'],
          'format': 'csv',
        },
      },
  r"plain(_dioQueryList('at', [DateTime.utc(2020, 1, 2, 3, 4, 5).toLocal()], dio.ListFormat.csv))":
      {
        'at': {
          'list': ['2020-01-02T03:04:05.000Z'],
          'format': 'csv',
        },
      },
  r"plain(_dioQueryList('ids', ['a,b', 'c d'], dio.ListFormat.csv))": {
    'ids': {
      'list': ['a,b', 'c d'],
      'format': 'csv',
    },
  },

  // _dioQueryObject: values pass through _dioParameterValue (strings).
  r"_dioQueryObject('filter', const Filter('red', 5))": {
    'filter': {'color': 'red', 'size': '5'},
  },
  r"_dioQueryObject(null, const Filter('red', 5))": {
    'color': 'red',
    'size': '5',
  },
  r"_dioQueryObject('f', {'a': null, 'b': {'c': null, 'd': 1}, 'e': [1, null]})":
      {
        'f': {
          'b': {'d': '1'},
          'e': ['1'],
        },
      },
  r"_dioQueryObject('f', {'a': null, 'b': {'c': null, 'd': 1}, 'e': [1, null]}, keepNulls: true)":
      {
        'f': {
          'a': '',
          'b': {'c': '', 'd': '1'},
          'e': ['1', ''],
        },
      },
  r"_dioQueryObject('filter', null)": <String, Object?>{},
  r"_dioQueryObject('filter', null, keepNulls: true)": {'filter': ''},
  r'_dioQueryObject(null, null, keepNulls: true)': <String, Object?>{},
  r"_dioQueryObject('filter', 5)": {'filter': '5'},
  r'_dioQueryObject(null, 5)': <String, Object?>{},
  r"_dioQueryObject('filter', const NoJson())": {'filter': 'NoJson!'},
  r"_dioQueryObject('f', {'at': DateTime.utc(2020, 1, 2, 3, 4, 5).toLocal()})":
      {
        'f': {'at': '2020-01-02T03:04:05.000Z'},
      },

  // _dioCookieHeader: the last Cookie header wins, keys compared
  // case-insensitively.
  r"_dioCookieHeader({'session': 'abc'}, [null, null])": {
    'cookie': 'session=abc',
  },
  r"_dioCookieHeader({'b': '2'}, [{'Cookie': 'a=1'}, {'COOKIE': 'c=3'}])": {
    'cookie': 'c=3; b=2',
  },
  r"_dioCookieHeader({'b': '2'}, [{'cookie': 'a=1'}, {'cookie': null}])": {
    'cookie': 'a=1; b=2',
  },
  r"_dioCookieHeader({'b': '2'}, [{'cookie': 'a=1'}, null])": {
    'cookie': 'a=1; b=2',
  },
  r"_dioCookieHeader({'a': 'new'}, [{'cookie': 'a=old; x=1'}])": {
    'cookie': 'x=1; a=new',
  },
  r"_dioCookieHeader({'a': null}, [{'cookie': 'a=1'}])": {'cookie': 'a=1'},
  r"_dioCookieHeader({'a': null}, [null])": <String, Object?>{},
  r"_dioCookieHeader({'b': '2'}, [{'cookie': ['a=1', 'c=3']}])": {
    'cookie': 'a=1; c=3; b=2',
  },
};

/// The two types of Dio 5 the Dio helpers use, imported `as dio`.
const _dioStub = '''
enum ListFormat { csv, ssv, tsv, pipes, multi, multiCompatible }

class ListParam<T> {
  ListParam(this.value, this.format);
  final List<T> value;
  final ListFormat format;
}
''';

const _plain = r'''
Map<String, Object?> plain(Map<String, dynamic> query) => query.map(
      (key, value) => MapEntry(
        key,
        value is dio.ListParam
            ? {'list': value.value, 'format': value.format.name}
            : value,
      ),
    );
''';

const _models = r'''
class Color {
  const Color(this.r, this.g);
  final int? r;
  final int? g;
  Map<String, dynamic> toJson() => {'R': r, 'G': g, 'B': null};
}

class NoJson {
  const NoJson();
  @override
  String toString() => 'NoJson!';
}

class Filter {
  const Filter(this.color, this.size);
  final String? color;
  final int? size;
  Map<String, dynamic> toJson() => {'color': color, 'size': size};
}

class Union {
  const Union(this.value);
  final Object? value;
  Object? toJson() => value;
  @override
  String toString() => 'Union($value)';
}
''';

String _helpersSource() {
  final helpers = SerializationHelpers()
    ..use(SerializationHelpers.parameterList)
    ..use(SerializationHelpers.pathParameter)
    ..use(SerializationHelpers.queryObject)
    ..use(SerializationHelpers.cookieHeader);

  return helpers.source;
}

/// The Dio helpers with the real `_dioParameterValue`, cut out of the older
/// Dio helpers (the others need much more of Dio than the stub).
String _dioHelpersSource() {
  final helpers = SerializationHelpers()
    ..use(SerializationHelpers.dioQueryList)
    ..use(SerializationHelpers.dioQueryObject)
    ..use(SerializationHelpers.dioCookieHeader);

  const dioHelpers = SwaggerDioRequestsHelper.helpers;
  final start = dioHelpers.indexOf('Object? _dioParameterValue(');
  if (start == -1) {
    throw StateError(
      '_dioParameterValue not found in SwaggerDioRequestsHelper.helpers',
    );
  }
  // Up to the closing brace of the function, the first one in column 0.
  final end = dioHelpers.indexOf('\n}\n', start) + 3;

  return '${helpers.source}\n${dioHelpers.substring(start, end)}';
}

/// Evaluates the expressions of [cases] in an isolate built from [source]
/// (imports and helpers) and [_models]. The results are keyed by index.
Future<Map<Object?, Object?>> _evaluate(
  Map<String, Object?> cases,
  String source,
) async {
  final entries = cases.keys.indexed.map((e) => '${e.$1}: ${e.$2},').join('\n');
  final program =
      '''
import 'dart:isolate';
$source

$_models

void main(List<String> args, SendPort port) {
  port.send(<int, Object?>{
$entries
  });
}
''';

  final port = ReceivePort();
  final errors = ReceivePort();
  await Isolate.spawnUri(
    Uri.dataFromString(program, mimeType: 'application/dart', encoding: utf8),
    const [],
    port.sendPort,
    onError: errors.sendPort,
  );
  final first = await Future.any([
    port.first,
    errors.first.then((e) => throw StateError('$e')),
  ]);
  errors.close();
  return first as Map<Object?, Object?>;
}

void main() {
  late Map<Object?, Object?> results;

  setUpAll(() async {
    results = await _evaluate(_cases, _helpersSource());
  });

  test('Should emit every shared helper and no Dio helper', () {
    final source = _helpersSource();

    for (final helper in [
      SerializationHelpers.parameterText,
      SerializationHelpers.parameterJson,
      SerializationHelpers.parameterItems,
      SerializationHelpers.parameterList,
      SerializationHelpers.pathParameter,
      SerializationHelpers.queryObject,
      SerializationHelpers.cookieHeader,
    ]) {
      expect('$helper('.allMatches(source).isNotEmpty, true, reason: helper);
    }
    expect(source, isNot(contains('_dio')));
    expect(source, isNot(contains('dart:convert')));
    expect(source, isNot(contains('jsonEncode')));
  });

  for (final (index, entry) in _cases.entries.indexed) {
    test('Should evaluate ${entry.key}', () {
      expect(results[index], entry.value);
    });
  }

  group('Dio helpers', () {
    late Map<Object?, Object?> dioResults;

    setUpAll(() async {
      final stub = Uri.dataFromString(
        _dioStub,
        mimeType: 'application/dart',
        encoding: utf8,
      );
      dioResults = await _evaluate(
        _dioCases,
        "import '$stub' as dio;\n\n${_dioHelpersSource()}\n$_plain",
      );
    });

    for (final (index, entry) in _dioCases.entries.indexed) {
      test('Should evaluate ${entry.key}', () {
        expect(dioResults[index], entry.value);
      });
    }
  });
}

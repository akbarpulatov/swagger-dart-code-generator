import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:swagger_dart_code_generator_web_ui/src/zip_writer.dart';
import 'package:test/test.dart';

void main() {
  group('crc32', () {
    test('known vectors', () {
      expect(crc32(const []), 0);
      expect(crc32(ascii.encode('a')), 0xE8B7BE43);
      expect(crc32(ascii.encode('123456789')), 0xCBF43926);
      expect(
        crc32(ascii.encode('The quick brown fox jumps over the lazy dog')),
        0x414FA339,
      );
    });

    test('Uint8List and plain List give the same result', () {
      final bytes = utf8.encode('Grüße, ß ü — ✓');
      expect(crc32(bytes.toList()), crc32(bytes));
      expect(crc32(bytes), _bitwiseCrc32(bytes));
    });

    test('1 MB buffer matches a table-less bitwise implementation', () {
      final buffer = _pseudoRandomBytes(1 << 20, seed: 0x9E3779B9);
      expect(crc32(buffer), _bitwiseCrc32(buffer));
      // Also all byte values in a row, and a buffer of 0xFF bytes.
      final all = Uint8List.fromList(List.generate(256, (i) => i));
      expect(crc32(all), _bitwiseCrc32(all));
      expect(crc32(all), 0x29058C73);
      final ones = Uint8List(4096)..fillRange(0, 4096, 0xFF);
      expect(crc32(ones), _bitwiseCrc32(ones));
    });

    test('result is an unsigned 32-bit value', () {
      for (var seed = 1; seed < 50; seed++) {
        final crc = crc32(_pseudoRandomBytes(seed * 7, seed: seed));
        expect(crc, inInclusiveRange(0, 0xFFFFFFFF));
      }
    });
  });

  group('createZip structure', () {
    final modified = DateTime(2024, 5, 17, 13, 45, 58);
    final entries = [
      ZipEntry.text('pubspec.yaml', 'name: pets\n'),
      ZipEntry.text('lib/pet_service.dart', 'class PetService {}\n'),
      ZipEntry('lib/src/data.bin', [0, 1, 2, 254, 255]),
      ZipEntry.text('lib/pet_ß_ü.dart', '// Grüße ✓\n'),
      ZipEntry('empty.txt', const []),
    ];

    late Uint8List zip;
    late _ParsedZip parsed;

    setUp(() {
      zip = createZip(entries, modified: modified);
      parsed = _ParsedZip.parse(zip);
    });

    test('end of central directory record is consistent', () {
      expect(parsed.entryCount, entries.length);
      expect(
        parsed.centralDirectoryOffset + parsed.centralDirectorySize,
        zip.length - 22,
      );
      expect(parsed.centralEntries, hasLength(entries.length));
      expect(parsed.localEntries, hasLength(entries.length));
    });

    test('local headers', () {
      var expectedOffset = 0;
      for (var i = 0; i < entries.length; i++) {
        final local = parsed.localEntries[i];
        final entry = entries[i];
        expect(local.offset, expectedOffset, reason: entry.name);
        expect(local.versionNeeded, 10);
        expect(local.flags, 0x0800);
        expect(local.method, 0);
        expect(local.name, entry.name);
        expect(local.nameBytes, utf8.encode(entry.name));
        expect(local.crc, crc32(entry.bytes));
        expect(local.compressedSize, entry.bytes.length);
        expect(local.uncompressedSize, entry.bytes.length);
        expect(local.extraLength, 0);
        expect(local.data, entry.bytes);
        expectedOffset = local.dataEnd;
      }
      // The central directory follows the last file directly.
      expect(parsed.centralDirectoryOffset, expectedOffset);
    });

    test('central directory matches the local headers', () {
      for (var i = 0; i < entries.length; i++) {
        final central = parsed.centralEntries[i];
        final local = parsed.localEntries[i];
        expect(central.name, local.name);
        expect(central.versionMadeBy, 0x0314); // UNIX, spec 2.0
        expect(central.versionMadeBy >> 8, 3);
        expect(central.versionNeeded, 10);
        expect(central.flags, 0x0800);
        expect(central.method, 0);
        expect(central.time, local.time);
        expect(central.date, local.date);
        expect(central.crc, local.crc);
        expect(central.compressedSize, local.compressedSize);
        expect(central.uncompressedSize, local.uncompressedSize);
        expect(central.extraLength, 0);
        expect(central.commentLength, 0);
        expect(central.diskNumberStart, 0);
        expect(central.externalAttributes, 0x81A40000);
        expect(central.externalAttributes >> 16, 0x81A4); // -rw-r--r--
        expect(central.localHeaderOffset, local.offset);
      }
    });

    test('files are at the archive root and keep their order', () {
      expect(parsed.centralEntries.map((e) => e.name), [
        for (final e in entries) e.name,
      ]);
      expect(parsed.localEntries.map((e) => e.name), [
        for (final e in entries) e.name,
      ]);
    });

    test('empty file entry', () {
      final empty = parsed.localEntries.last;
      expect(empty.name, 'empty.txt');
      expect(empty.crc, 0);
      expect(empty.compressedSize, 0);
      expect(empty.uncompressedSize, 0);
      expect(empty.data, isEmpty);
    });

    test('empty archive is a bare end record', () {
      final empty = createZip(const [], modified: modified);
      expect(empty, [
        0x50, 0x4b, 0x05, 0x06, // signature
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      ]);
    });

    test('entries can be any Iterable and are read once', () {
      var reads = 0;
      Iterable<ZipEntry> gen() sync* {
        reads++;
        yield ZipEntry.text('a.txt', 'a');
        yield ZipEntry.text('b.txt', 'b');
      }

      final result = _ParsedZip.parse(createZip(gen(), modified: modified));
      expect(reads, 1);
      expect(result.centralEntries.map((e) => e.name), ['a.txt', 'b.txt']);
    });

    test('ZipEntry constructors', () {
      final fromList = ZipEntry('a', [1, 2, 3]);
      expect(fromList.bytes, isA<Uint8List>());
      expect(fromList.bytes, [1, 2, 3]);
      final text = ZipEntry.text('b', 'ß');
      expect(text.bytes, [0xC3, 0x9F]);
    });
  });

  group('DOS timestamp', () {
    int timeOf(Uint8List zip) =>
        ByteData.sublistView(zip).getUint16(10, Endian.little);
    int dateOf(Uint8List zip) =>
        ByteData.sublistView(zip).getUint16(12, Endian.little);
    Uint8List zipAt(DateTime? t) =>
        createZip([ZipEntry.text('a.txt', 'a')], modified: t);

    test('2024-05-17 13:45:58', () {
      final zip = zipAt(DateTime(2024, 5, 17, 13, 45, 58));
      // 13 << 11 | 45 << 5 | 58 / 2
      expect(timeOf(zip), 0x6DBD);
      // (2024 - 1980) << 9 | 5 << 5 | 17
      expect(dateOf(zip), 0x58B1);
    });

    test('odd seconds are rounded down to 2 seconds', () {
      final zip = zipAt(DateTime(2024, 5, 17, 13, 45, 59, 999));
      expect(timeOf(zip), 0x6DBD);
    });

    test('UTC values are written as they are', () {
      final zip = zipAt(DateTime.utc(2024, 5, 17, 13, 45, 58));
      expect(timeOf(zip), 0x6DBD);
      expect(dateOf(zip), 0x58B1);
    });

    test('clamped to 1980-01-01 .. 2107-12-31', () {
      final early = zipAt(DateTime(1970, 6, 1, 12));
      expect(timeOf(early), 0);
      expect(dateOf(early), 0x0021); // 1980-01-01
      final tooLate = zipAt(DateTime(2200, 6, 1, 12));
      expect(timeOf(tooLate), 0xBF7D); // 23:59:58
      expect(dateOf(tooLate), 0xFF9F); // 2107-12-31
      final last = zipAt(DateTime(2107, 12, 31, 23, 59, 59));
      expect(timeOf(last), 0xBF7D);
      expect(dateOf(last), 0xFF9F);
    });

    test('defaults to now', () {
      final before = DateTime.now();
      final zip = zipAt(null);
      final after = DateTime.now();
      final time = timeOf(zip);
      final date = dateOf(zip);
      final written = DateTime(
        (date >> 9) + 1980,
        (date >> 5) & 0x0F,
        date & 0x1F,
        time >> 11,
        (time >> 5) & 0x3F,
        (time & 0x1F) * 2,
      );
      final low = before.subtract(const Duration(seconds: 2));
      expect(written.isBefore(low), isFalse, reason: '$written < $before');
      expect(written.isAfter(after), isFalse, reason: '$written > $after');
    });
  });

  group('invalid input', () {
    void expectRejected(List<ZipEntry> entries) {
      expect(() => createZip(entries), throwsArgumentError);
    }

    test('duplicate names', () {
      expectRejected([
        ZipEntry.text('a.txt', '1'),
        ZipEntry.text('a.txt', '2'),
      ]);
    });

    test('".." segments', () {
      expectRejected([ZipEntry.text('../x', '')]);
      expectRejected([ZipEntry.text('lib/../../x', '')]);
      expectRejected([ZipEntry.text('lib/..', '')]);
    });

    test('absolute paths', () {
      expectRejected([ZipEntry.text('/abs', '')]);
    });

    test('backslashes', () {
      expectRejected([ZipEntry.text(r'a\b', '')]);
    });

    test('empty name', () {
      expectRejected([ZipEntry.text('', '')]);
    });

    test('dots inside names are fine', () {
      final zip = createZip([
        ZipEntry.text('a..b.txt', ''),
        ZipEntry.text('.hidden/..x', ''),
      ]);
      expect(_ParsedZip.parse(zip).entryCount, 2);
    });

    test('too many entries', () {
      final entries = [
        for (var i = 0; i < 0xFFFF; i++) ZipEntry('$i', const []),
      ];
      expect(() => createZip(entries), throwsArgumentError);
      expect(
        _ParsedZip.parse(createZip(entries.take(0xFFFE))).entryCount,
        0xFFFE,
      );
    });
  });

  group('system unzip', () {
    final unzipError = _unzipUnavailable();
    late Directory temp;
    late String zipPath;

    final entries = [
      ZipEntry.text('pubspec.yaml', 'name: pets\n'),
      ZipEntry.text('lib/pet_service.dart', 'class PetService {}\n'),
      ZipEntry.text('lib/pet_ß_ü.dart', '// Grüße — ✓ 🐾\nclass Pet {}\n'),
      ZipEntry('lib/src/data.bin', List.generate(256, (i) => i)),
      ZipEntry('empty.txt', const []),
      ZipEntry('big.txt', utf8.encode('x' * 300000 + 'ü\n')),
    ];

    setUp(() {
      temp = Directory.systemTemp.createTempSync('zip_writer_test');
      zipPath = '${temp.path}${Platform.pathSeparator}out.zip';
      File(zipPath).writeAsBytesSync(
        createZip(entries, modified: DateTime(2024, 5, 17, 13, 45, 58)),
      );
    });

    tearDown(() {
      temp.deleteSync(recursive: true);
    });

    test('unzip -t reports no errors', () {
      final result = Process.runSync('unzip', ['-t', zipPath]);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('No errors detected'));
    }, skip: unzipError);

    test('unzip -Z1 lists the names byte for byte in order', () {
      final result = Process.runSync('unzip', [
        '-Z1',
        zipPath,
      ], stdoutEncoding: null);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final listed = _splitLines(result.stdout as List<int>);
      expect(listed, hasLength(entries.length));
      for (var i = 0; i < entries.length; i++) {
        // Info-ZIP builds without UNICODE_SUPPORT (such as the one in macOS)
        // print every byte that is not printable in the current locale as
        // '?', so bytes >= 0x80 may show up as '?'. Everything else, and the
        // byte count, must match the UTF-8 name exactly.
        final expected = utf8.encode(entries[i].name);
        final actual = listed[i];
        expect(actual, hasLength(expected.length), reason: entries[i].name);
        for (var j = 0; j < expected.length; j++) {
          if (expected[j] < 0x80 || actual[j] != _questionMark) {
            expect(actual[j], expected[j], reason: '${entries[i].name} [$j]');
          }
        }
      }
    }, skip: unzipError);

    test('unzip -Z shows UNIX -rw-r--r-- entries and the timestamp', () {
      final result = Process.runSync('unzip', ['-Z', zipPath]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final lines = (result.stdout as String)
          .split('\n')
          .where((l) => l.contains('pubspec.yaml'));
      expect(lines, hasLength(1));
      expect(lines.single, startsWith('-rw-r--r--'));
      expect(lines.single, contains('unx'));
      expect(lines.single, contains('stor'));
      expect(lines.single, contains('24-May-17 13:45'));
    }, skip: unzipError);

    test('unzip -p returns the exact bytes of every entry', () {
      for (final entry in entries) {
        final result = Process.runSync('unzip', [
          '-p',
          zipPath,
          entry.name,
        ], stdoutEncoding: null);
        expect(result.exitCode, 0, reason: '${entry.name}: ${result.stderr}');
        expect(result.stdout, entry.bytes, reason: entry.name);
      }
    }, skip: unzipError);

    test('unzip -o -d extracts files with their content and mode', () {
      final out = Directory('${temp.path}${Platform.pathSeparator}out');
      final result = Process.runSync('unzip', [
        '-o',
        '-q',
        zipPath,
        '-d',
        out.path,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      for (final entry in entries) {
        final file = File(
          '${out.path}/${entry.name}'.replaceAll('/', Platform.pathSeparator),
        );
        expect(file.existsSync(), isTrue, reason: entry.name);
        expect(file.readAsBytesSync(), entry.bytes, reason: entry.name);
        expect(file.statSync().modeString(), 'rw-r--r--', reason: entry.name);
      }
      // The names on disk are exactly the UTF-8 names from the archive.
      final names = out
          .listSync(recursive: true)
          .whereType<File>()
          .map(
            (f) => f.path
                .substring(out.path.length + 1)
                .replaceAll(Platform.pathSeparator, '/'),
          )
          .toSet();
      expect(names, {for (final e in entries) e.name});
    }, skip: unzipError);
  });
}

const _questionMark = 0x3F;

List<List<int>> _splitLines(List<int> bytes) {
  final lines = <List<int>>[];
  var start = 0;
  for (var i = 0; i < bytes.length; i++) {
    if (bytes[i] == 0x0A) {
      lines.add(bytes.sublist(start, i));
      start = i + 1;
    }
  }
  if (start < bytes.length) lines.add(bytes.sublist(start));
  return lines;
}

/// Returns a skip reason when `unzip` cannot be run, otherwise `false`.
Object _unzipUnavailable() {
  try {
    final result = Process.runSync('unzip', ['-v']);
    return result.exitCode == 0 ? false : '`unzip -v` failed';
  } on ProcessException {
    return '`unzip` is not on the PATH';
  }
}

/// Deterministic pseudo-random bytes (xorshift32).
Uint8List _pseudoRandomBytes(int length, {required int seed}) {
  final bytes = Uint8List(length);
  var x = seed & 0xFFFFFFFF;
  if (x == 0) x = 1;
  for (var i = 0; i < length; i++) {
    x ^= (x << 13) & 0xFFFFFFFF;
    x ^= x >> 17;
    x ^= (x << 5) & 0xFFFFFFFF;
    bytes[i] = x & 0xFF;
  }
  return bytes;
}

/// CRC-32 computed bit by bit, most significant bit first, with the
/// non-reflected polynomial 0x04C11DB7 and explicit bit reflection: an
/// implementation that shares no table or shortcut with the one under test.
int _bitwiseCrc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= _reflect(byte & 0xFF, 8) << 24;
    for (var k = 0; k < 8; k++) {
      final top = crc & 0x80000000;
      crc = (crc << 1) & 0xFFFFFFFF;
      if (top != 0) crc ^= 0x04C11DB7;
    }
  }
  return _reflect(crc, 32) ^ 0xFFFFFFFF;
}

int _reflect(int value, int bits) {
  var result = 0;
  for (var i = 0; i < bits; i++) {
    if ((value >> i) & 1 != 0) result |= 1 << (bits - 1 - i);
  }
  return result;
}

class _LocalEntry {
  _LocalEntry(this.offset, ByteData d, Uint8List zip) {
    expect(
      d.getUint32(offset, Endian.little),
      0x04034b50,
      reason: 'at $offset',
    );
    versionNeeded = d.getUint16(offset + 4, Endian.little);
    flags = d.getUint16(offset + 6, Endian.little);
    method = d.getUint16(offset + 8, Endian.little);
    time = d.getUint16(offset + 10, Endian.little);
    date = d.getUint16(offset + 12, Endian.little);
    crc = d.getUint32(offset + 14, Endian.little);
    compressedSize = d.getUint32(offset + 18, Endian.little);
    uncompressedSize = d.getUint32(offset + 22, Endian.little);
    final nameLength = d.getUint16(offset + 26, Endian.little);
    extraLength = d.getUint16(offset + 28, Endian.little);
    final nameStart = offset + 30;
    nameBytes = zip.sublist(nameStart, nameStart + nameLength);
    name = utf8.decode(nameBytes);
    final dataStart = nameStart + nameLength + extraLength;
    dataEnd = dataStart + compressedSize;
    data = zip.sublist(dataStart, dataEnd);
  }

  final int offset;
  late final int versionNeeded;
  late final int flags;
  late final int method;
  late final int time;
  late final int date;
  late final int crc;
  late final int compressedSize;
  late final int uncompressedSize;
  late final int extraLength;
  late final Uint8List nameBytes;
  late final String name;
  late final Uint8List data;
  late final int dataEnd;
}

class _CentralEntry {
  _CentralEntry(int offset, ByteData d, Uint8List zip) {
    expect(
      d.getUint32(offset, Endian.little),
      0x02014b50,
      reason: 'at $offset',
    );
    versionMadeBy = d.getUint16(offset + 4, Endian.little);
    versionNeeded = d.getUint16(offset + 6, Endian.little);
    flags = d.getUint16(offset + 8, Endian.little);
    method = d.getUint16(offset + 10, Endian.little);
    time = d.getUint16(offset + 12, Endian.little);
    date = d.getUint16(offset + 14, Endian.little);
    crc = d.getUint32(offset + 16, Endian.little);
    compressedSize = d.getUint32(offset + 20, Endian.little);
    uncompressedSize = d.getUint32(offset + 24, Endian.little);
    final nameLength = d.getUint16(offset + 28, Endian.little);
    extraLength = d.getUint16(offset + 30, Endian.little);
    commentLength = d.getUint16(offset + 32, Endian.little);
    diskNumberStart = d.getUint16(offset + 34, Endian.little);
    externalAttributes = d.getUint32(offset + 38, Endian.little);
    localHeaderOffset = d.getUint32(offset + 42, Endian.little);
    name = utf8.decode(zip.sublist(offset + 46, offset + 46 + nameLength));
    end = offset + 46 + nameLength + extraLength + commentLength;
  }

  late final int versionMadeBy;
  late final int versionNeeded;
  late final int flags;
  late final int method;
  late final int time;
  late final int date;
  late final int crc;
  late final int compressedSize;
  late final int uncompressedSize;
  late final int extraLength;
  late final int commentLength;
  late final int diskNumberStart;
  late final int externalAttributes;
  late final int localHeaderOffset;
  late final String name;
  late final int end;
}

/// An independent reader for the archives under test: it locates the end
/// record from the end of the file and walks the local headers from the start.
class _ParsedZip {
  _ParsedZip._(
    this.entryCount,
    this.centralDirectoryOffset,
    this.centralDirectorySize,
    this.centralEntries,
    this.localEntries,
  );

  factory _ParsedZip.parse(Uint8List zip) {
    final d = ByteData.sublistView(zip);
    // No archive comment, so the end record is the last 22 bytes.
    final end = zip.length - 22;
    expect(end, greaterThanOrEqualTo(0));
    expect(d.getUint32(end, Endian.little), 0x06054b50);
    expect(d.getUint16(end + 4, Endian.little), 0, reason: 'disk number');
    expect(d.getUint16(end + 6, Endian.little), 0, reason: 'central dir disk');
    final onDisk = d.getUint16(end + 8, Endian.little);
    final count = d.getUint16(end + 10, Endian.little);
    expect(onDisk, count);
    final size = d.getUint32(end + 12, Endian.little);
    final offset = d.getUint32(end + 16, Endian.little);
    expect(d.getUint16(end + 20, Endian.little), 0, reason: 'comment length');
    expect(offset + size, end);

    final central = <_CentralEntry>[];
    var pos = offset;
    for (var i = 0; i < count; i++) {
      final entry = _CentralEntry(pos, d, zip);
      central.add(entry);
      pos = entry.end;
    }
    expect(pos, end, reason: 'central directory size');

    final local = <_LocalEntry>[];
    pos = 0;
    while (pos < offset) {
      final entry = _LocalEntry(pos, d, zip);
      local.add(entry);
      pos = entry.dataEnd;
    }
    expect(pos, offset, reason: 'files end where the central directory starts');
    return _ParsedZip._(count, offset, size, central, local);
  }

  final int entryCount;
  final int centralDirectoryOffset;
  final int centralDirectorySize;
  final List<_CentralEntry> centralEntries;
  final List<_LocalEntry> localEntries;
}

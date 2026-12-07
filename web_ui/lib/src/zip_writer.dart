/// A minimal ZIP writer that stores files without compression.
///
/// Pure Dart (no `dart:io`), so it also works when compiled to JavaScript.
/// All integer arithmetic stays within unsigned 32 bits, which keeps results
/// identical on the Dart VM and under dart2js.
library;

import 'dart:convert';
import 'dart:typed_data';

/// A file to put into a ZIP archive.
class ZipEntry {
  /// An entry named [name] (a relative path with `/` separators) holding
  /// [bytes]. A [Uint8List] is used as is, without copying.
  ZipEntry(this.name, List<int> bytes)
    : bytes = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);

  /// An entry named [name] holding [text] encoded as UTF-8.
  ZipEntry.text(this.name, String text) : bytes = utf8.encode(text);

  /// Path of the file inside the archive, e.g. `lib/pet_service.dart`.
  final String name;

  /// File content.
  final Uint8List bytes;
}

/// Builds a ZIP archive. Entries keep their order.
///
/// Throws [ArgumentError] on an empty name, a name starting with '/',
/// containing '\\' or '..' segments, or duplicate names, and when the archive
/// would exceed the limits of the classic (non-ZIP64) format.
///
/// [modified] (default: `DateTime.now()`) is the modification time of every
/// entry. Its calendar fields are written as is, since DOS times carry no
/// time zone, so pass a local time. It is clamped to 1980-01-01 .. 2107-12-31
/// and has a resolution of 2 seconds.
Uint8List createZip(Iterable<ZipEntry> entries, {DateTime? modified}) {
  final list = entries.toList(growable: false);
  // 0xFFFF in the end record means "see the ZIP64 record", so it is excluded.
  if (list.length >= 0xFFFF) {
    throw ArgumentError.value(
      list.length,
      'entries',
      'A ZIP archive without ZIP64 holds at most 65534 entries',
    );
  }

  final seen = <String>{};
  final names = List<Uint8List>.filled(list.length, _empty);
  final crcs = List<int>.filled(list.length, 0);
  final offsets = List<int>.filled(list.length, 0);

  var offset = 0;
  var centralSize = 0;
  for (var i = 0; i < list.length; i++) {
    final entry = list[i];
    _checkName(entry.name);
    if (!seen.add(entry.name)) {
      throw ArgumentError.value(entry.name, 'entries', 'Duplicate name');
    }
    final name = utf8.encode(entry.name);
    if (name.length > 0xFFFF) {
      throw ArgumentError.value(entry.name, 'entries', 'Name is too long');
    }
    if (entry.bytes.length >= 0xFFFFFFFF) {
      throw ArgumentError.value(entry.name, 'entries', 'File is too large');
    }
    if (offset >= 0xFFFFFFFF) {
      throw ArgumentError('The archive is too large for ZIP without ZIP64');
    }
    names[i] = name;
    offsets[i] = offset;
    offset += _localHeaderSize + name.length + entry.bytes.length;
    centralSize += _centralHeaderSize + name.length;
  }
  final centralOffset = offset;
  if (centralOffset >= 0xFFFFFFFF || centralSize >= 0xFFFFFFFF) {
    throw ArgumentError('The archive is too large for ZIP without ZIP64');
  }

  final (dosTime, dosDate) = _dosDateTime(modified ?? DateTime.now());
  final out = Uint8List(centralOffset + centralSize + _endRecordSize);
  final data = ByteData.view(out.buffer, out.offsetInBytes, out.length);

  // Local file headers, each followed by the stored file data.
  var pos = 0;
  for (var i = 0; i < list.length; i++) {
    final bytes = list[i].bytes;
    final name = names[i];
    final crc = crcs[i] = crc32(bytes);
    data.setUint32(pos, 0x04034b50, Endian.little);
    data.setUint16(pos + 4, _versionNeeded, Endian.little);
    data.setUint16(pos + 6, _flagUtf8, Endian.little);
    data.setUint16(pos + 8, _methodStored, Endian.little);
    data.setUint16(pos + 10, dosTime, Endian.little);
    data.setUint16(pos + 12, dosDate, Endian.little);
    data.setUint32(pos + 14, crc, Endian.little);
    data.setUint32(pos + 18, bytes.length, Endian.little); // compressed
    data.setUint32(pos + 22, bytes.length, Endian.little); // uncompressed
    data.setUint16(pos + 26, name.length, Endian.little);
    data.setUint16(pos + 28, 0, Endian.little); // extra field length
    pos += _localHeaderSize;
    out.setRange(pos, pos + name.length, name);
    pos += name.length;
    out.setRange(pos, pos + bytes.length, bytes);
    pos += bytes.length;
  }

  // Central directory.
  for (var i = 0; i < list.length; i++) {
    final size = list[i].bytes.length;
    final name = names[i];
    data.setUint32(pos, 0x02014b50, Endian.little);
    data.setUint16(pos + 4, _versionMadeBy, Endian.little);
    data.setUint16(pos + 6, _versionNeeded, Endian.little);
    data.setUint16(pos + 8, _flagUtf8, Endian.little);
    data.setUint16(pos + 10, _methodStored, Endian.little);
    data.setUint16(pos + 12, dosTime, Endian.little);
    data.setUint16(pos + 14, dosDate, Endian.little);
    data.setUint32(pos + 16, crcs[i], Endian.little);
    data.setUint32(pos + 20, size, Endian.little); // compressed
    data.setUint32(pos + 24, size, Endian.little); // uncompressed
    data.setUint16(pos + 28, name.length, Endian.little);
    data.setUint16(pos + 30, 0, Endian.little); // extra field length
    data.setUint16(pos + 32, 0, Endian.little); // file comment length
    data.setUint16(pos + 34, 0, Endian.little); // disk number start
    data.setUint16(pos + 36, 0, Endian.little); // internal attributes
    data.setUint32(pos + 38, _externalAttributes, Endian.little);
    data.setUint32(pos + 42, offsets[i], Endian.little);
    pos += _centralHeaderSize;
    out.setRange(pos, pos + name.length, name);
    pos += name.length;
  }

  // End of central directory record.
  data.setUint32(pos, 0x06054b50, Endian.little);
  data.setUint16(pos + 4, 0, Endian.little); // number of this disk
  data.setUint16(pos + 6, 0, Endian.little); // disk with central directory
  data.setUint16(pos + 8, list.length, Endian.little); // entries on disk
  data.setUint16(pos + 10, list.length, Endian.little); // entries in total
  data.setUint32(pos + 12, centralSize, Endian.little);
  data.setUint32(pos + 16, centralOffset, Endian.little);
  data.setUint16(pos + 20, 0, Endian.little); // comment length
  return out;
}

/// CRC-32 (IEEE 802.3, the one ZIP uses).
int crc32(List<int> bytes) {
  final table = _crcTable;
  // `crc` always stays within 0 .. 0xFFFFFFFF, so `>>` never sees a negative
  // number and dart2js computes the same values as the VM.
  var crc = 0xFFFFFFFF;
  if (bytes is Uint8List) {
    // Same loop as below; the promoted type lets compilers index directly.
    for (var i = 0; i < bytes.length; i++) {
      crc = table[(crc ^ bytes[i]) & 0xFF] ^ (crc >> 8);
    }
  } else {
    for (var i = 0; i < bytes.length; i++) {
      crc = table[(crc ^ bytes[i]) & 0xFF] ^ (crc >> 8);
    }
  }
  return crc ^ 0xFFFFFFFF;
}

const _localHeaderSize = 30;
const _centralHeaderSize = 46;
const _endRecordSize = 22;

/// Version needed to extract: 1.0. Entries are stored (method 0) with no
/// data descriptor, encryption, directories or ZIP64, which is exactly what
/// 1.0 covers; the UTF-8 name flag is not tied to a version (Java's
/// `ZipOutputStream` writes 10 for stored UTF-8 entries too).
const _versionNeeded = 10;

/// Version made by: host 3 (UNIX) in the high byte, so readers take the
/// permissions from the high 16 bits of the external attributes; spec 2.0.
const _versionMadeBy = (3 << 8) | 20;

/// General purpose flag bit 11: the name is encoded as UTF-8.
const _flagUtf8 = 0x0800;
const _methodStored = 0;

/// Regular file (`S_IFREG`), permissions rw-r--r-- (0644).
const _externalAttributes = 0x81A4 << 16;

final _empty = Uint8List(0);

/// Table for the reflected CRC-32 polynomial 0xEDB88320 (built on first use).
final Uint32List _crcTable = () {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}();

void _checkName(String name) {
  String? problem;
  if (name.isEmpty) {
    problem = 'Name is empty';
  } else if (name.startsWith('/')) {
    problem = 'Name must be relative';
  } else if (name.contains(r'\')) {
    problem = r'Name must use "/" as separator, not "\"';
  } else if (name.split('/').contains('..')) {
    problem = 'Name must not contain ".." segments';
  }
  if (problem != null) {
    throw ArgumentError.value(name, 'entries', problem);
  }
}

/// Returns the (time, date) words of the MS-DOS timestamp for [dateTime].
(int, int) _dosDateTime(DateTime dateTime) {
  var year = dateTime.year;
  var month = dateTime.month;
  var day = dateTime.day;
  var hour = dateTime.hour;
  var minute = dateTime.minute;
  var second = dateTime.second;
  if (year < 1980) {
    (year, month, day, hour, minute, second) = (1980, 1, 1, 0, 0, 0);
  } else if (year > 2107) {
    (year, month, day, hour, minute, second) = (2107, 12, 31, 23, 59, 59);
  }
  final time = (hour << 11) | (minute << 5) | (second >> 1);
  final date = ((year - 1980) << 9) | (month << 5) | day;
  return (time, date);
}

import 'dart:typed_data';
import 'biff_records.dart';

/// BIFF8 SST reader preserving record boundaries. Encoding flags occur only
/// when character data continues, not between strings or in formatting data.
class SstParser {
  final List<String> _strings = [];
  void parse(BiffRecord record) {
    _strings.clear();
    final cursor = _SstCursor(record);
    cursor.uint(4); // Total references, not the number of unique strings.
    final count = cursor.uint(4);
    for (var i = 0; i < count; i++) {
      final length = cursor.uint(2);
      final flags = cursor.uint(1);
      var wide = (flags & 1) != 0;
      final runs = (flags & 8) != 0 ? cursor.uint(2) : 0;
      final ext = (flags & 4) != 0 ? cursor.uint(4) : 0;
      final chars = <int>[];
      for (var j = 0; j < length; j++) {
        if (cursor.atBoundary) {
          final encoding = cursor.uint(1);
          if (encoding != 0 && encoding != 1) {
            throw const FormatException('Invalid SST continuation encoding');
          }
          wide = encoding == 1;
        }
        if (wide && cursor.boundaries.contains(cursor.position + 1)) {
          throw const FormatException('Split UTF-16 code unit in SST');
        }
        chars.add(cursor.uint(wide ? 2 : 1));
      }
      cursor.skip(runs * 4 + ext);
      _strings.add(String.fromCharCodes(chars));
    }
  }

  String? getString(int index) =>
      index < 0 || index >= _strings.length ? null : _strings[index];
  List<String> get strings => List.unmodifiable(_strings);
  int get count => _strings.length;
}

class _SstCursor {
  final Uint8List data;
  final Set<int> boundaries;
  int position = 0;
  _SstCursor(BiffRecord record)
    : data = record.data,
      boundaries = record.continuationOffsets.toSet();
  bool get atBoundary => boundaries.contains(position);
  void require(int length) {
    if (length < 0 || length > data.length - position) {
      throw const FormatException('Truncated Excel shared string table');
    }
  }

  int uint(int length) {
    require(length);
    var value = 0;
    for (var i = 0; i < length; i++) {
      value |= data[position++] << (8 * i);
    }
    return value;
  }

  void skip(int length) {
    require(length);
    position += length;
  }
}

/// Utility for reading Unicode strings from BIFF records.
class BiffStringReader {
  /// Reads a Unicode string from a BIFF record at the given offset.
  static StringReadResult readString(Uint8List data, int offset) {
    if (offset + 3 > data.length) {
      return StringReadResult('', 0);
    }

    final charCount = data[offset] | (data[offset + 1] << 8);
    final optionFlags = data[offset + 2];
    final isUnicode = (optionFlags & 0x01) != 0;

    int pos = offset + 3;

    String value;
    if (isUnicode) {
      final chars = <int>[];
      for (int i = 0; i < charCount && pos + 2 <= data.length; i++) {
        chars.add(data[pos] | (data[pos + 1] << 8));
        pos += 2;
      }
      value = String.fromCharCodes(chars);
    } else {
      final endPos =
          pos + charCount > data.length ? data.length : pos + charCount;
      value = String.fromCharCodes(data.sublist(pos, endPos));
      pos = endPos;
    }

    return StringReadResult(value, pos - offset);
  }

  /// Reads a byte string (non-Unicode) from a BIFF record.
  static String readByteString(Uint8List data, int offset, int length) {
    if (offset + length > data.length) {
      length = data.length - offset;
    }
    return String.fromCharCodes(data.sublist(offset, offset + length));
  }
}

/// Result of reading a string from BIFF data.
class StringReadResult {
  final String value;
  final int bytesRead;

  StringReadResult(this.value, this.bytesRead);
}

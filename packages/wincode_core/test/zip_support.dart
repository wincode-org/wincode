import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// What the central directory of the archive [file] says about each entry, read here by hand so that the writer is not
/// judged by the reader of the same package.
Map<String, ({int mode, int flags, int method, int time, int date, int madeBy})>
centralDirectory(File file) {
  final bytes = file.readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  var end = bytes.length - 22;
  while (data.getUint32(end, Endian.little) != 0x06054B50) {
    end--;
  }
  final count = data.getUint16(end + 10, Endian.little);
  var at = data.getUint32(end + 16, Endian.little);
  final entries =
      <
        String,
        ({int mode, int flags, int method, int time, int date, int madeBy})
      >{};
  for (var i = 0; i < count; i++) {
    if (data.getUint32(at, Endian.little) != 0x02014B50) {
      throw StateError('not a central directory entry at $at');
    }
    final nameLength = data.getUint16(at + 28, Endian.little);
    final extra = data.getUint16(at + 30, Endian.little);
    final comment = data.getUint16(at + 32, Endian.little);
    final name = utf8.decode(bytes.sublist(at + 46, at + 46 + nameLength));
    entries[name] = (
      mode: (data.getUint32(at + 38, Endian.little) >> 16) & 0xFFFF,
      flags: data.getUint16(at + 8, Endian.little),
      method: data.getUint16(at + 10, Endian.little),
      time: data.getUint16(at + 12, Endian.little),
      date: data.getUint16(at + 14, Endian.little),
      madeBy: data.getUint16(at + 4, Endian.little),
    );
    at += 46 + nameLength + extra + comment;
  }
  return entries;
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'zip.dart' show crc32;

/// The mode of a file and of a folder in an archive, as `zip` makes them with the usual umask.
const zipFileMode = 420; // 0644
const zipExecutableMode = 493; // 0755
const zipFolderMode = 493; // 0755

/// Writes a zip archive, such as an IPA, one entry at a time, with nothing in it that depends on the machine or the
/// moment: every entry has the time 1980-01-01 00:00:00 (the first that the format can say), no extra fields and no
/// comments, and the bytes depend only on the names, modes and contents given and on zlib's deflate. The same entries
/// in the same order give the same file.
///
/// A file is deflated at level 6, and stored when deflating does not make it smaller. Archives over 4 GB, with more than
/// 65,535 entries, or with a name that is not safe (empty, absolute, with a backslash, or with `.` or `..` as a part)
/// are refused: a [FormatException] for a size, an [ArgumentError] for a name.
class ZipWriter {
  ZipWriter(File file) : _out = file.openSync(mode: FileMode.writeOnly);

  final RandomAccessFile _out;
  final _central = BytesBuilder(copy: false);
  final _names = <String>{};
  var _offset = 0;
  var _count = 0;
  var _closed = false;

  /// A folder entry. [name] ends in `/`.
  void addFolder(String name, {int mode = zipFolderMode}) {
    if (!name.endsWith('/')) {
      throw ArgumentError.value(name, 'name', 'a folder name ends in /');
    }
    _add(name, Uint8List(0), mode: mode, folder: true);
  }

  /// A file entry. [name] does not end in `/`.
  void addFile(String name, Uint8List bytes, {int mode = zipFileMode}) {
    if (name.endsWith('/')) {
      throw ArgumentError.value(name, 'name', 'a file name does not end in /');
    }
    _add(name, bytes, mode: mode, folder: false);
  }

  /// Closes the file with no central directory, for a build that stopped: what was written is not an archive.
  void abort() {
    if (_closed) return;
    _closed = true;
    _out.closeSync();
  }

  /// Writes the central directory and closes the file. Nothing can be added after it.
  void close() {
    if (_closed) return;
    _closed = true;
    final directory = _central.takeBytes();
    final end = ByteData(22)
      ..setUint32(0, 0x06054B50, Endian.little)
      ..setUint16(8, _count, Endian.little)
      ..setUint16(10, _count, Endian.little)
      ..setUint32(12, directory.length, Endian.little)
      ..setUint32(16, _offset, Endian.little);
    _write(directory);
    _write(end.buffer.asUint8List());
    _out.closeSync();
  }

  void _add(
    String name,
    Uint8List bytes, {
    required int mode,
    required bool folder,
  }) {
    if (_closed) throw StateError('the archive is closed');
    final parts = (folder ? name.substring(0, name.length - 1) : name).split(
      '/',
    );
    if (name.contains(r'\') ||
        parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw ArgumentError.value(name, 'name', 'is not a safe archive name');
    }
    if (!_names.add(name)) {
      throw ArgumentError.value(name, 'name', 'is in the archive twice');
    }
    if (_count == 0xFFFF) {
      throw const FormatException('an archive holds at most 65,535 entries');
    }

    final nameBytes = utf8.encode(name);
    final deflated = bytes.isEmpty
        ? bytes
        : Uint8List.fromList(ZLibCodec(level: 6, raw: true).encode(bytes));
    final store = bytes.isEmpty || deflated.length >= bytes.length;
    final data = store ? bytes : deflated;
    if (_offset + 30 + nameBytes.length + data.length > 0xFFFFFFFF) {
      throw const FormatException('an archive over 4 GB needs Zip64');
    }
    final crc = crc32(bytes);
    final method = store ? 0 : 8;
    final flags = nameBytes.length == name.length ? 0 : 0x0800;
    const dosDate = 0x0021; // 1980-01-01; the time of day is 0
    final version = store ? 10 : 20;

    final local = ByteData(30)
      ..setUint32(0, 0x04034B50, Endian.little)
      ..setUint16(4, version, Endian.little)
      ..setUint16(6, flags, Endian.little)
      ..setUint16(8, method, Endian.little)
      ..setUint16(12, dosDate, Endian.little)
      ..setUint32(14, crc, Endian.little)
      ..setUint32(18, data.length, Endian.little)
      ..setUint32(22, bytes.length, Endian.little)
      ..setUint16(26, nameBytes.length, Endian.little);
    final central = ByteData(46)
      ..setUint32(0, 0x02014B50, Endian.little)
      ..setUint16(4, 0x0314, Endian.little) // made on Unix, by version 2.0
      ..setUint16(6, version, Endian.little)
      ..setUint16(8, flags, Endian.little)
      ..setUint16(10, method, Endian.little)
      ..setUint16(14, dosDate, Endian.little)
      ..setUint32(16, crc, Endian.little)
      ..setUint32(20, data.length, Endian.little)
      ..setUint32(24, bytes.length, Endian.little)
      ..setUint16(28, nameBytes.length, Endian.little)
      ..setUint32(
        38,
        ((folder ? 0x4000 : 0x8000) | mode) << 16 | (folder ? 0x10 : 0),
        Endian.little,
      )
      ..setUint32(42, _offset, Endian.little);

    _write(local.buffer.asUint8List());
    _write(nameBytes);
    _write(data);
    _central
      ..add(central.buffer.asUint8List())
      ..add(nameBytes);
    _count++;
  }

  void _write(List<int> bytes) {
    _out.writeFromSync(bytes);
    _offset += bytes.length;
  }
}

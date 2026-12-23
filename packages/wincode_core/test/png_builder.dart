// Builds PNG files for the tests, from the PNG specification (https://www.w3.org/TR/png-3/). It shares no code with
// lib/src/png.dart: it has its own CRC-32, and it writes what the decoder reads.
import 'dart:io';
import 'dart:typed_data';

const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];

/// The CRC-32 of the PNG specification, bit by bit.
int pngCrc(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final byte in bytes) {
    c ^= byte;
    for (var k = 0; k < 8; k++) {
      c = c & 1 != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}

List<int> u32(int value) => [
  value >> 24 & 255,
  value >> 16 & 255,
  value >> 8 & 255,
  value & 255,
];

/// Length, type, data, CRC.
List<int> chunk(String type, [List<int> data = const []]) {
  final body = [...type.codeUnits, ...data];
  return [...u32(data.length), ...body, ...u32(pngCrc(body))];
}

List<int> ihdr(
  int width,
  int height,
  int colourType, {
  int bitDepth = 8,
  int interlace = 0,
}) => chunk('IHDR', [
  ...u32(width),
  ...u32(height),
  bitDepth,
  colourType,
  0,
  0,
  interlace,
]);

/// An `IDAT` chunk: [scanlines], each row's filter type and filtered bytes, as a zlib stream.
List<int> idat(List<int> scanlines) => chunk('IDAT', zlib.encode(scanlines));

Uint8List pngFile(List<List<int>> chunks) =>
    Uint8List.fromList([...pngSignature, for (final c in chunks) ...c]);

/// The pass of Adam7 that each pixel of an 8 x 8 block belongs to, as the specification draws it.
const _adam7Pattern = [
  '16462646',
  '77777777',
  '56565656',
  '77777777',
  '36463646',
  '77777777',
  '56565656',
  '77777777',
];

/// A PNG of [samples], row by row, with the channels of [colourType] for each pixel, each of [bitDepth] bits (8 or
/// fewer). Row n of the image, or of a pass, is filtered with `filters[n % filters.length]`.
Uint8List buildPng(
  int width,
  int height,
  int colourType,
  List<int> samples, {
  int bitDepth = 8,
  List<int> filters = const [0],
  bool interlaced = false,
  List<List<int>> before = const [],
}) {
  final bpp = const {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[colourType]!;
  final scanlines = <int>[];
  for (var pass = 1; pass <= (interlaced ? 7 : 1); pass++) {
    final rows = [
      for (var y = 0; y < height; y++)
        [
          for (var x = 0; x < width; x++)
            if (!interlaced || _adam7Pattern[y % 8][x % 8] == '$pass')
              ...samples.sublist(
                (y * width + x) * bpp,
                (y * width + x + 1) * bpp,
              ),
        ],
    ]..removeWhere((row) => row.isEmpty);
    var above = <int>[];
    for (var n = 0; n < rows.length; n++) {
      final row = _packed(rows[n], bitDepth);
      final filter = filters[n % filters.length];
      scanlines.add(filter);
      for (var i = 0; i < row.length; i++) {
        final a = i < bpp ? 0 : row[i - bpp];
        final b = n == 0 ? 0 : above[i];
        final c = n == 0 || i < bpp ? 0 : above[i - bpp];
        final p = a + b - c;
        final (pa, pb, pc) = ((p - a).abs(), (p - b).abs(), (p - c).abs());
        final predicted = switch (filter) {
          0 => 0,
          1 => a,
          2 => b,
          3 => (a + b) ~/ 2,
          _ =>
            pa <= pb && pa <= pc
                ? a
                : pb <= pc
                ? b
                : c,
        };
        scanlines.add((row[i] - predicted) & 255);
      }
      above = row;
    }
  }
  return pngFile([
    ihdr(
      width,
      height,
      colourType,
      bitDepth: bitDepth,
      interlace: interlaced ? 1 : 0,
    ),
    ...before,
    idat(scanlines),
    chunk('IEND'),
  ]);
}

/// A row of [samples] of [bitDepth] bits, the leftmost in the high bits of each byte. The bits after the last sample
/// mean nothing: they are set, so that a reader that takes them for a pixel shows.
List<int> _packed(List<int> samples, int bitDepth) {
  final bits = [
    for (final sample in samples)
      sample.toRadixString(2).padLeft(bitDepth, '0'),
  ].join();
  final whole = bits.padRight((bits.length + 7) ~/ 8 * 8, '1');
  return [
    for (var at = 0; at < whole.length; at += 8)
      int.parse(whole.substring(at, at + 8), radix: 2),
  ];
}

/// The chunks of a file that was written, each with its CRC checked.
List<(String, List<int>)> readChunks(Uint8List file) {
  if (file.sublist(0, 8).join(' ') != pngSignature.join(' ')) {
    throw StateError('no PNG signature');
  }
  final view = ByteData.sublistView(file);
  final chunks = <(String, List<int>)>[];
  for (var at = 8; at < file.length;) {
    final end = at + 8 + view.getUint32(at);
    final body = file.sublist(at + 4, end);
    final type = String.fromCharCodes(body, 0, 4);
    if (pngCrc(body) != view.getUint32(end)) {
      throw StateError('a wrong CRC in $type');
    }
    chunks.add((type, body.sublist(4)));
    at = end + 4;
  }
  return chunks;
}

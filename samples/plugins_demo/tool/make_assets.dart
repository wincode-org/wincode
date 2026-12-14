// Writes the sample's three generated images, which are committed (no art, no text):
// - the app icon: 1,024 pixels square, RGB with no alpha, a plain gradient;
// - the local plugin's image, 48 points at 2x, in light mode (a light square on a dark ring) and in dark mode (reversed).
//
// Run it from samples/plugins_demo: dart run tool/make_assets.dart
import 'dart:io';
import 'dart:typed_data';

void main() {
  _png('ios/Runner/Assets.xcassets/AppIcon.appiconset/icon-1024.png', 1024, 2, (x, y) => [x ~/ 4, y ~/ 4, 128]);
  const plugin = 'packages/demo_assets/ios/demo_assets/Sources/demo_assets/Assets.xcassets/DemoImage.imageset';
  _png('$plugin/light@2x.png', 96, 6, (x, y) => _ring(x, y, inside: [240, 220, 120, 255], outside: [40, 60, 120, 255]));
  _png('$plugin/dark@2x.png', 96, 6, (x, y) => _ring(x, y, inside: [40, 60, 120, 255], outside: [240, 220, 120, 255]));
}

List<int> _ring(int x, int y, {required List<int> inside, required List<int> outside}) =>
    (x - 48).abs() < 30 && (y - 48).abs() < 30 ? inside : outside;

/// A PNG of [n] x [n] pixels: colour type 2 (RGB) or 6 (RGBA), 8 bits, no interlace, rows unfiltered.
void _png(String path, int n, int colourType, List<int> Function(int x, int y) pixel) {
  final rows = BytesBuilder();
  for (var y = 0; y < n; y++) {
    rows.addByte(0);
    for (var x = 0; x < n; x++) {
      rows.add(pixel(x, y));
    }
  }
  final header = ByteData(13)
    ..setUint32(0, n)
    ..setUint32(4, n)
    ..setUint8(8, 8)
    ..setUint8(9, colourType);
  File(path).writeAsBytesSync([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
    ..._chunk('IHDR', header.buffer.asUint8List()),
    ..._chunk('IDAT', ZLibCodec(level: 9).encode(rows.takeBytes())),
    ..._chunk('IEND', const []),
  ]);
}

List<int> _chunk(String kind, List<int> data) {
  final typed = [...kind.codeUnits, ...data];
  final length = ByteData(4)..setUint32(0, data.length);
  final crc = ByteData(4)..setUint32(0, _crc32(typed));
  return [...length.buffer.asUint8List(), ...typed, ...crc.buffer.asUint8List()];
}

int _crc32(List<int> bytes) {
  var c = 0xffffffff;
  for (final b in bytes) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1;
    }
  }
  return c ^ 0xffffffff;
}

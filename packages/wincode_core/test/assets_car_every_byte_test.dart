// The Assets.car reader (ADR-0018) accounts for every byte: change any one of a file, and it stops with one of its two
// errors, or reports something else. The files are those of test/car_builder.dart, from docs/formats/assets-car.md.
@Timeout(Duration(minutes: 2))
library;

import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import 'car_builder.dart';

/// All that the reader reports of a file.
String said(AssetsCar car) => [
  car.mainVersion,
  car.assetStorageVersion,
  car.authoringTool,
  car.platformVersion,
  for (final asset in car.assets) ...[
    (asset.name, asset.kind, asset.identifier),
    for (final rendition in asset.renditions)
      switch (rendition) {
        CarBitmap() => (
          (rendition.idiom, rendition.scale, rendition.fileName),
          (rendition.width, rendition.height),
          (rendition.grey, rendition.opaque),
          Object.hashAll(rendition.pixels),
        ),
        CarColour(:final red, :final green, :final blue, :final alpha) => (
          (rendition.idiom, rendition.scale),
          (red, green, blue, alpha),
        ),
      },
  ],
].join('\n');

/// The offsets in [places] where a change of [file] is not noticed: one bit where the byte is zero, and each of the
/// eight where it is not.
List<int> unnoticed(Uint8List file, Iterable<int> places) {
  final before = said(readAssetsCar(file));
  final silent = <int>[];
  for (final at in places) {
    for (final bit in file[at] == 0 ? [at % 8] : List.generate(8, (b) => b)) {
      file[at] ^= 1 << bit;
      try {
        if (said(readAssetsCar(file)) == before) silent.add(at);
      } on FormatException {
        // damaged
      } on UnsupportedCarException {
        // a form that is not read
      }
      file[at] ^= 1 << bit;
    }
  }
  return silent;
}

void main() {
  test('of a file with a colour and images', () {
    final file = smallCatalog().build();
    // The one thing left over: in lzfse's source, the opcode that ends an LZVN block is followed by seven bytes that no
    // decoder looks at. They are in the last rendition: 288 to its payload, 16 and 20 to its stream, 12 to the block's
    // first opcode and 7 to the end of the last.
    final parts = CarParts(file);
    final (last, _) = parts.pair(parts.pairs('RENDITIONS').last.$2);
    final afterTheEnd = last + 288 + 16 + 20 + 12 + 7;
    expect(unnoticed(file, Iterable.generate(file.length)), [
      for (var i = 0; i < 7; i++) afterTheEnd + i,
    ]);
  });

  // Its pixels, its leaves, its colour and the texts of its tools are left out: the small file has the same, and each
  // read decodes four megabytes.
  test('of what an app icon adds', () {
    final file = phoneCatalog().build();
    final parts = CarParts(file);
    final pixels = parts.pairs('RENDITIONS')[2].$2;
    final (header, _) = parts.pair(pixels);
    final leftOut = {
      pixels,
      parts.pairs('RENDITIONS')[0].$2,
      for (final (name, number) in parts.variables)
        if (name == 'CARHEADER' || name == 'EXTENDED_METADATA') number,
    };
    // The stream of a chunk: bvx-, the length, the pixels, bvx$.
    var chunk = header + 184 + 104 + 16;
    final around = <int>[for (var at = header; at < chunk; at++) at];
    for (final rows in [341, 341, 341, 1]) {
      final end = chunk + 20 + 8 + rows * 4096;
      around.addAll([
        for (var at = chunk; at < chunk + 28; at++) at,
        for (var at = end; at < end + 4; at++) at,
      ]);
      chunk = end + 4;
    }
    expect(
      unnoticed(file, [
        ...around,
        for (var number = 1; number <= parts.blockCount; number++)
          if (!leftOut.contains(number))
            if (parts.pair(number) case (final offset, final length)
                when length < 1024)
              for (var i = 0; i < length; i++) offset + i,
      ]),
      isEmpty,
    );
  });
}

// The Assets.car writer (ADR-0018, work order step 4) at its public function. What a file must hold is
// docs/formats/assets-car.md: the numbers here are written down from it, with its section, and never from what the
// writer wrote. Whether Apple's readers accept the files is not tested here; compare mode's macOS run does that.
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/testing.dart' show sha256Hex;
import 'package:wincode_core/wincode_core.dart';

import 'car_builder.dart';
import 'png_builder.dart' as png;

/// The sets of a catalog as the tests write them: for the phone and the pad, with the version 1.2.3.
CarParts written(List<CatalogSet> sets, {bool ipad = true}) => CarParts(
  writeAssetsCar(sets, deploymentTarget: '15.0', ipad: ipad, version: '1.2.3'),
);

/// The colour of the public sample (section 10).
final launchBackground = ColourSet(
  'LaunchBackground',
  red: 0.2,
  green: 0.4,
  blue: 0.6,
  alpha: 1,
);

/// An image whose pixel at (x, y) is [pixel]: red, green, blue and alpha, not premultiplied.
PngImage image(
  int width,
  int height,
  List<int> Function(int x, int y) pixel, {
  bool grey = false,
}) => PngImage(
  width,
  height,
  Uint8List.fromList([
    for (var y = 0; y < height; y++)
      for (var x = 0; x < width; x++) ...pixel(x, y),
  ]),
  grey: grey,
  hasAlpha: true,
);

/// A 1,024-pixel icon, the same in every test: opaque, or with an alpha that falls from 255 to 0.
PngImage icon({bool opaque = true, bool grey = false}) {
  final rgba = Uint8List(1024 * 1024 * 4);
  for (var i = 0; i < rgba.length; i += 4) {
    final (x, y) = (i ~/ 4 % 1024, i ~/ 4 ~/ 1024);
    rgba[i] = x;
    rgba[i + 1] = grey ? x : y;
    rgba[i + 2] = grey ? x : x + y;
    rgba[i + 3] = opaque ? 255 : 255 - y ~/ 4;
  }
  return PngImage(1024, 1024, rgba, grey: grey, hasAlpha: true);
}

void main() {
  group('a catalog of one colour set', () {
    final car = written([launchBackground]);

    test('has the seven variables of section 3, in its order', () {
      expect(
        [for (final (name, _) in car.variables) name],
        [
          'CARHEADER', 'RENDITIONS', 'FACETKEYS', 'APPEARANCEKEYS', //
          'KEYFORMAT', 'EXTENDED_METADATA', 'BITMAPKEYS',
        ],
      );
    });

    test('has a CARHEADER that counts one rendition and names winCode', () {
      expect(car.named('CARHEADER'), [
        ...'RATC'.codeUnits,
        ...le32s([975, 17, 0, 1]),
        ...field('winCode 1.2.3', 128),
        ...field('winCode 1.2.3', 256),
        ...zeros(20),
        ...le32s([2, 1, 2]),
      ]);
    });

    test('has the platform, its version and winCode in EXTENDED_METADATA', () {
      expect(car.named('EXTENDED_METADATA'), [
        ...'META'.codeUnits,
        ...zeros(256),
        ...field('15.0', 256),
        ...field('ios', 256),
        ...field('winCode 1.2.3', 256),
      ]);
    });

    test('has the eight base attributes in KEYFORMAT', () {
      expect(car.named('KEYFORMAT'), [
        ...'tmfk'.codeUnits,
        ...le32s([0, 8, 7, 13, 12, 15, 16, 17, 1, 2]),
      ]);
    });

    test('has the one appearance, any', () {
      expect(car.entries('APPEARANCEKEYS'), [
        ['UIAppearanceAny'.codeUnits, le16(0)],
      ]);
    });

    test('has a facet with the element, the part and the identifier', () {
      expect(car.entries('FACETKEYS'), [
        [
          'LaunchBackground'.codeUnits,
          le16s([0, 0, 3, 1, 85, 2, 217, 17, 1]),
        ],
      ]);
    });

    test('has a mask of each attribute\'s values in BITMAPKEYS', () {
      expect(car.numbered('BITMAPKEYS'), [
        [
          1,
          le32s([1, 0, 36, 8, -1, 1, 2, 1, 1, -1, -1, -1]),
        ],
      ]);
    });

    test('has the colour as one rendition, rounded to float32', () {
      expect(car.entries('RENDITIONS'), [
        [
          le16s([0, 0, 1, 0, 0, 1, 85, 217]),
          [
            ...'ISTC'.codeUnits,
            ...le32s([1, 0, 0, 0, 0, 0, 0, 0, 1009]),
            ...field('LaunchBackground', 128),
            ...le32s([28, 1, 0, 48]),
            ...le32s([1004, 8, 0, 0]),
            ...le32s([1006, 4, 1]),
            ...'RLOC'.codeUnits,
            ...le32s([1, 1, 4]),
            ...f64(0.20000000298023224),
            ...f64(0.4000000059604645),
            ...f64(0.6000000238418579),
            ...f64(1),
          ],
        ],
      ]);
    });
  });

  group('the container of a catalog of one colour set', () {
    final car = written([launchBackground]);

    // The 18 blocks, each rounded up to 16: CARHEADER 448; RENDITIONS 272 + 16 + 4,112 + 32; FACETKEYS 32 + 16 + 4,112 +
    // 32; APPEARANCEKEYS 16 + 16 + 4,112 + 32; KEYFORMAT 48; EXTENDED_METADATA 1,040; BITMAPKEYS 48 + 1,024 + 32. From
    // 512 on, that ends at 15,952. The variables are there, and the table at the next multiple of 16 after them.
    test('starts with its header, then zeros up to 512', () {
      expect(car.file.sublist(0, 512), [
        ...'BOMStore'.codeUnits,
        ...be32s([1, 18, 16080, 2072, 15952, 117]),
        ...zeros(480),
      ]);
      expect(car.file.length, 16080 + 2072);
    });

    test('has blocks from 512 on, each at the next multiple of 16', () {
      var end = 512;
      for (var n = 1; n <= 18; n++) {
        final (offset, length) = car.pair(n);
        expect(offset, (end + 15) ~/ 16 * 16, reason: 'block $n');
        expect(length, greaterThan(0), reason: 'block $n');
        expect(car.file.sublist(end, offset), everyElement(0));
        end = offset + length;
      }
      expect(car.file.sublist(end, 15952), everyElement(0));
    });

    test('has a table of 256 pairs, of which 18 are blocks', () {
      final table = car.file.sublist(16080);
      expect(table.sublist(0, 12), be32s([256, 0, 0]), reason: 'pair 0');
      expect(table.sublist(4 + 8 * 19), everyElement(0));
    });

    test('has the variables, their names without a NUL', () {
      final numbers = [for (final (_, number) in car.variables) number];
      expect(car.file.sublist(15952, 16080), [
        ...be32(7),
        for (final (i, name) in [
          'CARHEADER', 'RENDITIONS', 'FACETKEYS', 'APPEARANCEKEYS', //
          'KEYFORMAT', 'EXTENDED_METADATA', 'BITMAPKEYS',
        ].indexed) ...[...be32(numbers[i]), name.length, ...name.codeUnits],
        ...zeros(11),
      ]);
    });

    test('uses every block once', () {
      final trees = [
        'RENDITIONS', 'FACETKEYS', 'APPEARANCEKEYS', 'BITMAPKEYS', //
      ];
      final used = [
        for (final (_, number) in car.variables) number,
        for (final tree in trees) ...[
          ByteData.sublistView(car.named(tree)).getUint32(8),
          for (final (key, value) in car.pairs(tree)) ...[
            if (tree != 'BITMAPKEYS') key,
            value,
          ],
        ],
      ];
      expect(used..sort(), [for (var n = 1; n <= 18; n++) n]);
    });

    test('has trees of one leaf, which repeats keys of one length', () {
      for (final (name, keyLength) in [
        ('RENDITIONS', 16),
        ('FACETKEYS', 16),
        ('APPEARANCEKEYS', 15),
      ]) {
        final tree = car.named(name);
        final root = ByteData.sublistView(tree).getUint32(8);
        expect(tree, [
          ...'tree'.codeUnits,
          ...be32s([1, root, 4096, 1]),
          0,
          ...be32s([keyLength, 0]),
        ], reason: name);
        final (key, value) = car.pairs(name).single;
        expect(car.leaf(name), [
          ...be16(1), // a leaf
          ...be16(1), // of one entry
          ...be32s([0, 0, value, key, 0]),
          ...car.block(key),
          ...zeros(4096 - 24),
        ], reason: name);
      }
    });

    test('has a BITMAPKEYS tree whose leaf holds the number itself', () {
      final tree = car.named('BITMAPKEYS');
      final root = ByteData.sublistView(tree).getUint32(8);
      expect(tree, [
        ...'tree'.codeUnits,
        ...be32s([1, root, 1024, 1]),
        1,
        ...be32s([0, 0]),
      ]);
      final (_, value) = car.pairs('BITMAPKEYS').single;
      expect(car.leaf('BITMAPKEYS'), [
        ...be16(1),
        ...be16(1),
        ...be32s([0, 0, value, 1, 0]),
        ...zeros(1024 - 24),
      ]);
    });
  });

  group('an image set', () {
    test('of one opaque image at 2x has the fields of section 10', () {
      final car = written([
        ImageSet('DemoImage', {
          2: (
            fileName: 'light@2x.png',
            image: image(96, 96, (x, y) => [x, y, 200 + (x + y) % 50, 255]),
          ),
        }),
      ]);
      expect(car.entries('FACETKEYS'), [
        [
          'DemoImage'.codeUnits,
          le16s([0, 0, 3, 1, 85, 2, 181, 17, 1]),
        ],
      ]);
      expect(car.numbered('BITMAPKEYS'), [
        [
          1,
          le32s([1, 0, 36, 8, -1, 1, 4, 1, 1, -1, -1, -1]),
        ],
      ]);
      expect(car.named('KEYFORMAT'), [
        ...'tmfk'.codeUnits,
        ...le32s([0, 8, 7, 13, 12, 15, 16, 17, 1, 2]),
      ]);
      // Stored B, G, R, A.
      List<int> rows(int from) => [
        for (var y = from; y < from + 32; y++)
          for (var x = 0; x < 96; x++) ...[200 + (x + y) % 50, y, x, 255],
      ];
      const payload = 16 + 3 * (20 + 12 + 32 * 384);
      expect(car.entries('RENDITIONS'), [
        [
          le16s([0, 0, 2, 0, 0, 1, 85, 181]),
          [
            ...'ISTC'.codeUnits,
            ...le32s([1, 16, 96, 96, 200]),
            ...'BGRA'.codeUnits,
            ...le32s([1, 0, 12]),
            ...field('light@2x.png', 128),
            ...le32s([104, 1, 0, payload]),
            ...le32s([1001, 20, 1, 0, 0, 96, 96]),
            ...le32s([1003, 28, 1, 0, 0, 0, 0, 96, 96]),
            ...le32s([1004, 8, 0]), 0, 0, 0x80, 0x3F, // 1.0
            ...le32s([1006, 4, 1]),
            ...le32s([1007, 4, 384]),
            ...'MLEC'.codeUnits,
            ...le32s([3, 4, 3]), // opaque and lzfse; lzfse; three chunks
            ...uncompressedChunk(32, rows(0)),
            ...uncompressedChunk(32, rows(32)),
            ...uncompressedChunk(32, rows(64)),
          ],
        ],
      ]);
    });
  });

  group('a bitmap', () {
    /// The one rendition of an image set that holds [image] at 1x.
    BitmapParts bitmap(PngImage image) => BitmapParts(
      written([
        ImageSet('Image', {1: (fileName: 'a.png', image: image)}),
      ]).entries('RENDITIONS').single[1],
    );

    test('has its colours premultiplied by alpha, rounded', () {
      // Stored = (colour x alpha + 127) / 255, in integers: 200 x 130 is 101.96 of 255, so 102.
      const pixels = [
        [200, 100, 1, 130], [255, 254, 128, 1], [9, 200, 255, 0], //
        [127, 0, 255, 255], [1, 1, 2, 127],
      ];
      final parts = bitmap(image(5, 1, (x, y) => pixels[x]));
      expect(parts.chunks.single.$2.sublist(0, 20), [
        1, 51, 102, 130, //
        1, 1, 1, 1, //
        0, 0, 0, 0, //
        255, 0, 127, 255, //
        1, 0, 0, 127, //
      ]);
      expect(parts.payload, (1, 4), reason: 'lzfse, and not opaque');
    });

    test('is opaque only when every pixel is, whatever the file has', () {
      expect(bitmap(image(3, 1, (x, y) => [0, 0, 9, 255])).payload, (3, 4));
      for (var clear = 0; clear < 3; clear++) {
        final parts = bitmap(
          image(3, 1, (x, y) => [0, 0, 9, x == clear ? 254 : 255]),
        );
        expect(parts.payload, (1, 4), reason: 'pixel $clear');
      }
    });

    test('has rows padded with zeros to a multiple of 32 bytes', () {
      // The first three are the examples of section 10.
      for (final (width, length) in [
        (700, 2816),
        (180, 736),
        (122, 512),
        (48, 192),
        (8, 32),
        (1, 32),
      ]) {
        final parts = bitmap(image(width, 2, (x, y) => [1, 2, 3, 255]));
        expect(parts.rowLength, length, reason: '$width pixels');
        final row = [
          for (var x = 0; x < width; x++) ...[3, 2, 1, 255],
          ...zeros(length - 4 * width),
        ];
        expect(parts.chunks.single.$1, 2, reason: '$width pixels');
        expect(parts.chunks.single.$2, [...row, ...row]);
      }
    });

    test('is cut into chunks of a third of its rows, or of 32', () {
      for (final (height, rows) in [
        // The heights that were observed.
        (1024, [341, 341, 341, 1]),
        (102, [34, 34, 34]),
        (184, [61, 61, 61, 1]),
        (64, [32, 32]),
        (126, [42, 42, 42]),
        (170, [56, 56, 56, 2]),
        (180, [60, 60, 60]),
        (272, [90, 90, 90, 2]),
        // Where the rule changes, and below it, where nothing was observed.
        (99, [33, 33, 33]),
        (98, [32, 32, 32, 2]),
        (65, [32, 32, 1]),
        (48, [32, 16]),
        (33, [32, 1]),
        (32, [32]),
        (2, [2]),
        (1, [1]),
      ]) {
        final parts = bitmap(
          image(1, height, (x, y) => [y & 255, y >> 8, 9, 255]),
        );
        expect(
          [for (final (count, _) in parts.chunks) count],
          rows,
          reason: '$height rows',
        );
        // Every row is there once, from the top down.
        expect(
          [for (final (_, bytes) in parts.chunks) ...bytes],
          [
            for (var y = 0; y < height; y++) ...[
              ...[9, y >> 8, y & 255, 255],
              ...zeros(28),
            ],
          ],
          reason: '$height rows',
        );
      }
    });
  });

  group('a grey image with transparent pixels', () {
    test('is stored as Flutter\'s launch image is, in section 14', () {
      final clear = image(1, 1, (x, y) => [200, 200, 200, 0], grey: true);
      final car = written([
        ImageSet('LaunchImage', {
          for (final (scale, name) in [
            (1, 'LaunchImage.png'),
            (2, 'LaunchImage@2x.png'),
            (3, 'LaunchImage@3x.png'),
          ])
            scale: (fileName: name, image: clear),
        }),
      ]);
      expect(car.numbered('BITMAPKEYS'), [
        [
          1,
          le32s([1, 0, 36, 8, -1, 1, 14, 1, 1, -1, -1, -1]),
        ],
      ]);
      const payload = 16 + 20 + 12 + 32;
      expect(car.entries('RENDITIONS'), [
        for (final (scale, name) in [
          (1, 'LaunchImage.png'),
          (2, 'LaunchImage@2x.png'),
          (3, 'LaunchImage@3x.png'),
        ])
          [
            le16s([0, 0, scale, 0, 0, 1, 85, 181]),
            [
              ...'ISTC'.codeUnits,
              ...le32s([1, 16, 1, 1, scale * 100]),
              ...' 8AG'.codeUnits, // GA8 and a space, as one number
              ...le32s([2, 0, 12]), // gray gamma 22
              ...field(name, 128),
              ...le32s([104, 1, 0, payload]),
              ...le32s([1001, 20, 1, 0, 0, 1, 1]),
              ...le32s([1003, 28, 1, 0, 0, 0, 0, 1, 1]),
              ...le32s([1004, 8, 0]), 0, 0, 0x80, 0x3F,
              ...le32s([1006, 4, 1]),
              ...le32s([1007, 4, 32]),
              ...'MLEC'.codeUnits,
              ...le32s([1, 4, 1]), // lzfse and not opaque; lzfse; one chunk
              ...uncompressedChunk(1, zeros(32)),
            ],
          ],
      ]);
    });

    test('has the grey, premultiplied, and then the alpha of each pixel', () {
      const pixels = [(200, 130), (255, 1), (9, 0), (127, 255), (1, 127)];
      final car = written([
        ImageSet('Image', {
          1: (
            fileName: 'a.png',
            image: image(5, 2, (x, y) {
              final (level, alpha) = pixels[y == 0 ? x : 4 - x];
              return [level, level, level, alpha];
            }, grey: true),
          ),
        }),
      ]);
      final parts = BitmapParts(car.entries('RENDITIONS').single[1]);
      expect(parts.header, (16, 5, 2, 100, ' 8AG', 2));
      expect(parts.rowLength, 32);
      expect(parts.payload, (1, 4));
      expect(parts.chunks.single.$2, [
        ...[102, 130, 1, 1, 0, 0, 127, 255, 0, 127], ...zeros(22), //
        ...[0, 127, 127, 255, 0, 0, 1, 1, 102, 130], ...zeros(22), //
      ]);
    });

    test('has rows of 2 bytes a pixel, padded to a multiple of 32', () {
      // 1,024 pixels are the example of section 10.
      for (final (width, length) in [(1024, 2048), (17, 64), (16, 32)]) {
        final car = written([
          ImageSet('Image', {
            1: (
              fileName: 'a.png',
              image: image(width, 1, (x, y) => [8, 8, 8, 254], grey: true),
            ),
          }),
        ]);
        final parts = BitmapParts(car.entries('RENDITIONS').single[1]);
        expect(parts.rowLength, length, reason: '$width pixels');
        expect(parts.chunks.single.$2, hasLength(length));
      }
    });
  });

  group('the app catalog of the public sample', () {
    // Section 9's table, with winCode's identifiers: 1 for AppIcon and 2 for LaunchBackground.
    final car = written([
      launchBackground,
      AppIconSet('AppIcon', (fileName: 'icon-1024.png', image: icon())),
    ]);
    final renditions = car.entries('RENDITIONS');

    test('has dimension2 among its nine attributes', () {
      expect(car.named('KEYFORMAT'), [
        ...'tmfk'.codeUnits,
        ...le32s([0, 9, 7, 13, 12, 15, 16, 9, 17, 1, 2]),
      ]);
    });

    test('counts five renditions, keyed as in section 9, in its order', () {
      expect(car.named('CARHEADER').sublist(16, 20), le32(5));
      expect(
        [for (final [key, _] in renditions) key],
        [
          le16s([0, 0, 1, 0, 0, 0, 2, 85, 217]),
          le16s([0, 0, 1, 1, 0, 0, 1, 85, 218]),
          le16s([0, 0, 1, 1, 0, 1, 1, 85, 220]),
          le16s([0, 0, 1, 2, 0, 0, 1, 85, 218]),
          le16s([0, 0, 1, 2, 0, 1, 1, 85, 220]),
        ],
      );
    });

    test('has a facet and a BITMAPKEYS entry for each name', () {
      expect(car.entries('FACETKEYS'), [
        [
          'AppIcon'.codeUnits,
          le16s([0, 0, 3, 1, 85, 2, 220, 17, 1]),
        ],
        [
          'LaunchBackground'.codeUnits,
          le16s([0, 0, 3, 1, 85, 2, 217, 17, 2]),
        ],
      ]);
      expect(car.numbered('BITMAPKEYS'), [
        [
          1,
          le32s([1, 0, 40, 9, -1, 1, 2, 6, 1, 3, -1, -1, -1]),
        ],
        [
          2,
          le32s([1, 0, 40, 9, -1, 1, 2, 1, 1, 1, -1, -1, -1]),
        ],
      ]);
    });

    test('has the size list of one size, for each device', () {
      for (final at in [1, 3]) {
        expect(renditions[at][1], [
          ...'ISTC'.codeUnits,
          ...le32s([1, 0, 0, 0, 0, 0, 0, 0, 1010]),
          ...field('AppIcon', 128),
          ...le32s([28, 1, 0, 24]),
          ...le32s([1004, 8, 0, 0]),
          ...le32s([1006, 4, 1]),
          ...'SISM'.codeUnits,
          ...le32s([1, 1, 1024, 1024, 1]),
        ]);
      }
    });

    test('has the icon of 1,024 pixels, for each device', () {
      const payload = 16 + 4 * (20 + 12) + 1024 * 4096;
      for (final at in [2, 4]) {
        final bytes = renditions[at][1];
        expect(bytes.sublist(0, 304), [
          ...'ISTC'.codeUnits,
          ...le32s([1, 0, 1024, 1024, 100]),
          ...'BGRA'.codeUnits,
          ...le32s([1, 0, 12]),
          ...field('icon-1024.png', 128),
          ...le32s([104, 1, 0, payload]),
          ...le32s([1001, 20, 1, 0, 0, 1024, 1024]),
          ...le32s([1003, 28, 1, 0, 0, 0, 0, 1024, 1024]),
          ...le32s([1004, 8, 0]),
          0,
          0,
          0x80,
          0x3F,
          ...le32s([1006, 4, 1]),
          ...le32s([1007, 4, 4096]),
          ...'MLEC'.codeUnits,
          ...le32s([3, 4, 4]),
        ]);
        expect(bytes, hasLength(184 + 104 + payload));
        var y = 0;
        for (final (rows, stored) in BitmapParts(bytes).chunks) {
          for (var i = 0; i < stored.length; i += 4) {
            final (x, row) = (i ~/ 4 % 1024, y + i ~/ 4096);
            final pixel = [(x + row) & 255, row & 255, x & 255, 255];
            for (var c = 0; c < 4; c++) {
              if (stored[i + c] != pixel[c]) fail('($x, $row): byte $c');
            }
          }
          y += rows;
        }
        expect(y, 1024);
      }
    });

    test('has two keys of different lengths, so no copy of them', () {
      final root = ByteData.sublistView(car.named('FACETKEYS')).getUint32(8);
      expect(car.named('FACETKEYS'), [
        ...'tree'.codeUnits,
        ...be32s([1, root, 4096, 2]),
        0,
        ...be32s([0xFFFFFFFF, 0]),
      ]);
      expect(car.leaf('FACETKEYS'), hasLength(4096));
      expect(car.leaf('FACETKEYS').sublist(12 + 2 * 8), everyElement(0));
      expect(car.leaf('RENDITIONS'), hasLength(4096 + 5 * 18));
    });

    test('has the size of S1\'s, but for what its icons\' pixels take', () {
      // S1's file has 29 blocks, and its variables at 168,256. Its two icons take 75,744 bytes each there, compressed,
      // and here 184 + 104 + 4,194,448, which is a multiple of 16.
      const variables = 168256 - 2 * 75744 + 2 * 4194736;
      expect(car.blockCount, 29);
      expect(car.variablesOffset, variables);
      expect(car.tableOffset, variables + 128);
      expect(car.file.length, variables + 128 + 2072);
    });
  });

  group('an app icon', () {
    CarParts iconCar(PngImage image, {bool ipad = true}) => written([
      AppIconSet('AppIcon', (fileName: 'icon.png', image: image)),
    ], ipad: ipad);

    test('for the phone alone has only the phone\'s two renditions', () {
      final both = iconCar(icon());
      final phone = iconCar(icon(), ipad: false);
      expect(phone.named('CARHEADER').sublist(16, 20), le32(2));
      expect(
        [for (final [key, _] in phone.entries('RENDITIONS')) key],
        [
          le16s([0, 0, 1, 1, 0, 0, 1, 85, 218]),
          le16s([0, 0, 1, 1, 0, 1, 1, 85, 220]),
        ],
      );
      expect(phone.numbered('BITMAPKEYS'), [
        [
          1,
          le32s([1, 0, 40, 9, -1, 1, 2, 2, 1, 3, -1, -1, -1]),
        ],
      ]);
      // Section 2: the phone's icon is the same bytes as with the pad.
      expect(
        sha256Hex(phone.entries('RENDITIONS')[1][1]),
        sha256Hex(both.entries('RENDITIONS')[1][1]),
      );
    });

    test('with transparent pixels is not opaque', () {
      final parts = BitmapParts(
        iconCar(icon(opaque: false), ipad: false).entries('RENDITIONS')[1][1],
      );
      expect(parts.header, (0, 1024, 1024, 100, 'BGRA', 1));
      expect(parts.payload, (1, 4));
      // The pixel (200, 400): red 200, green 144 and blue 88, with an alpha of 155.
      final (_, second) = parts.chunks[1];
      final at = (400 - 341) * 4096 + 200 * 4;
      expect(second.sublist(at, at + 4), [53, 88, 122, 155]);
    });

    test('in grey with transparent pixels takes 2 bytes a pixel', () {
      final parts = BitmapParts(
        iconCar(
          icon(opaque: false, grey: true),
          ipad: false,
        ).entries('RENDITIONS')[1][1],
      );
      expect(parts.header, (0, 1024, 1024, 100, ' 8AG', 2));
      expect(parts.rowLength, 2048);
      final (_, second) = parts.chunks[1];
      final at = (400 - 341) * 2048 + 200 * 2;
      expect(second.sublist(at, at + 2), [122, 155]);
    });
  });

  group('a catalog that is out of scope is refused:', () {
    ColourSet colour(String name, {double red = 0.5, double alpha = 1}) =>
        ColourSet(name, red: red, green: 0, blue: 1, alpha: alpha);
    ImageSet images(String name, Map<int, PngImage> images) => ImageSet(name, {
      for (final MapEntry(key: scale, value: image) in images.entries)
        scale: (fileName: '$name@${scale}x.png', image: image),
    });
    final dot = image(1, 1, (x, y) => [1, 2, 3, 255]);
    final solidGrey = image(2, 2, (x, y) => [7, 7, 7, 255], grey: true);
    AppIconSet appIcon(String name, PngImage image) =>
        AppIconSet(name, (fileName: 'icon.png', image: image));
    final long = 'n' * 128;

    // What it is, its sets, and what the reason must say.
    for (final (what, sets, reason) in [
      (
        'an image in opaque grey',
        [
          images('Photo', {2: solidGrey}),
        ],
        ['Photo', 'Photo@2x.png', 'grey'],
      ),
      (
        'an app icon in opaque grey',
        [appIcon('AppIcon', icon(grey: true))],
        ['AppIcon', 'icon.png', 'grey'],
      ),
      ('a colour with alpha', [colour('Veil', alpha: 0.5)], ['Veil', '0.5']),
      ('a component below 0', [colour('Dim', red: -0.01)], ['Dim', '-0.01']),
      ('a component above 1', [colour('Lit', red: 1.01)], ['Lit', '1.01']),
      (
        'a component that is no number',
        [colour('Odd', red: double.nan)],
        ['Odd', 'NaN'],
      ),
      (
        'an app icon that is not 1,024 pixels wide',
        [
          appIcon('AppIcon', image(1023, 1024, (x, y) => const [1, 0, 0, 255])),
        ],
        ['AppIcon', 'icon.png', '1023 x 1024'],
      ),
      (
        'an app icon that is not 1,024 pixels high',
        [
          appIcon('AppIcon', image(1024, 1023, (x, y) => const [1, 0, 0, 255])),
        ],
        ['AppIcon', 'icon.png', '1024 x 1023'],
      ),
      (
        'two app icon sets',
        [appIcon('AppIcon', icon()), appIcon('AppIconDev', icon())],
        ['AppIconDev', 'AppIcon'],
      ),
      (
        'an app icon set that is not named AppIcon',
        [appIcon('BrandIcon', icon())],
        ['BrandIcon', 'AppIcon'],
      ),
      (
        'two sets with one name',
        [
          colour('Sky'),
          colour('Sea'),
          images('Sky', {1: dot}),
        ],
        ['Sky'],
      ),
      (
        'an image at 4x',
        [
          images('Big', {4: dot}),
        ],
        ['Big', '4'],
      ),
      (
        'an image at 0x',
        [
          images('None', {0: dot}),
        ],
        ['None', '0'],
      ),
      (
        'a set without images beside one that has something',
        [colour('Sky'), images('Empty', {})],
        ['Empty'],
      ),
      ('a set without a name', [colour('')], ['name', 'empty']),
      ('a set name outside ASCII', [colour('Glück')], ['Glück', 'ASCII']),
      (
        'a set name with a line break',
        [colour('A\nB')],
        [r'A\x0aB', 'control'],
      ),
      ('a set name with a DEL', [colour('A\x7FB')], [r'A\x7fB', 'control']),
      ('a set name of 128 bytes', [colour(long)], [long, '127']),
      (
        'a file name outside ASCII',
        [
          ImageSet('Luck', {1: (fileName: 'glück.png', image: dot)}),
        ],
        ['Luck', 'glück.png', 'ASCII'],
      ),
      (
        'a file name of 128 bytes',
        [
          ImageSet('Luck', {1: (fileName: long, image: dot)}),
        ],
        ['Luck', long, '127'],
      ),
      (
        'an icon\'s file name with a tab',
        [AppIconSet('AppIcon', (fileName: 'a\tb.png', image: icon()))],
        ['AppIcon', r'a\x09b.png', 'control'],
      ),
    ]) {
      test(what, () {
        expect(
          () => written(sets),
          throwsA(
            isA<CatalogOutOfScopeException>().having(
              (e) => e.reason,
              'reason',
              stringContainsInOrder(reason),
            ),
          ),
        );
      });
    }

    // Section 1: colour type 2, 3 or 6 with red, green and blue equal in every pixel, by the values that the file stores.
    test('a colour PNG with only grey pixels, whatever its form', () {
      const rgb = 2, palette = 3, rgba = 6;
      final forms = {
        'RGB': png.buildPng(2, 1, rgb, const [7, 7, 7, 200, 200, 200]),
        'RGB of 16 bits': png.pngFile([
          png.ihdr(1, 1, rgb, bitDepth: 16),
          png.idat(const [0, 9, 9, 9, 9, 9, 9]),
          png.chunk('IEND'),
        ]),
        'a palette whose colour is not used': png.buildPng(
          2,
          1,
          palette,
          const [0, 2],
          bitDepth: 2,
          before: [
            png.chunk('PLTE', const [0, 0, 0, 255, 0, 0, 90, 90, 90]),
          ],
        ),
        'RGBA, clear everywhere': png.buildPng(1, 1, rgba, const [0, 0, 0, 0]),
        'RGBA, black on a clear ground': png.buildPng(2, 1, rgba, const [
          0, 0, 0, 255, 0, 0, 0, 0, //
        ]),
      };
      for (final MapEntry(key: form, value: file) in forms.entries) {
        expect(
          () => written([
            images('Logo', {3: decodePng(file)}),
          ]),
          throwsA(
            isA<CatalogOutOfScopeException>().having(
              (e) => e.reason,
              'reason',
              stringContainsInOrder(['Logo', 'Logo@3x.png', 'only grey']),
            ),
          ),
          reason: form,
        );
      }
    });

    test('but one pixel that is not grey is enough, even a clear one', () {
      for (final odd in const [
        [1, 0, 0, 0],
        [0, 1, 0, 0],
        [0, 0, 1, 0],
      ]) {
        final file = png.buildPng(2, 1, 6, [0, 0, 0, 255, ...odd]);
        written([
          images('Logo', {1: decodePng(file)}),
        ]);
      }
    });

    test('any deployment target but 15.0', () {
      for (final target in ['14.0', '15', '15.0.0', '15.1', '16.0', '']) {
        expect(
          () => writeAssetsCar(
            [launchBackground],
            deploymentTarget: target,
            ipad: true,
            version: '1.2.3',
          ),
          throwsA(
            isA<CatalogOutOfScopeException>().having(
              (e) => e.reason,
              'reason',
              contains('"$target"'),
            ),
          ),
        );
      }
    });

    test('more sets than one block table holds, saying how many blocks', () {
      List<CatalogSet> colours(int count) => [
        for (var i = 0; i < count; i++) colour('c${'$i'.padLeft(3, '0')}'),
      ];
      Matcher takes(int blocks) => throwsA(
        isA<CatalogOutOfScopeException>().having(
          (e) => e.reason,
          'reason',
          stringContainsInOrder(['$blocks blocks', '255']),
        ),
      );
      // 13 blocks, 2 for each rendition and 3 for each name, of at most 255 (section 3).
      expect(written(colours(48)).blockCount, 13 + 48 * 5);
      expect(() => written(colours(49)), takes(258));
      expect(() => written(colours(600)), takes(13 + 600 * 5));
      ImageSet photo(int i) => images('i$i', {1: dot, 2: dot, 3: dot});
      expect(
        written([for (var i = 10; i < 36; i++) photo(i)]).blockCount,
        13 + 26 * 9,
      );
      expect(
        () => written([for (var i = 10; i < 37; i++) photo(i)]),
        takes(13 + 27 * 9),
      );
      // The most: 47 colours and an image at two scales, which make 255.
      final full = [
        ...colours(47),
        images('i', {1: dot, 2: dot}),
      ];
      expect(written(full).blockCount, 255);
      expect(() => written([...full, colour('last')]), takes(260));
      // An app icon has two renditions for each device.
      final appIcon = AppIconSet('AppIcon', (
        fileName: 'icon.png',
        image: icon(),
      ));
      expect(
        written([appIcon, ...colours(46)]).blockCount,
        13 + 3 + 4 * 2 + 46 * 5,
      );
      expect(() => written([appIcon, ...colours(47)]), takes(259));
      expect(
        written([appIcon, ...colours(47)], ipad: false).blockCount,
        13 + 3 + 2 * 2 + 47 * 5,
      );
      expect(() => written([appIcon, ...colours(48)], ipad: false), takes(260));
    });

    test('images that would make a file of 4 GiB', () {
      // One image of 58 MB in 78 slots: 4.5 GB. An offset has 32 bits.
      final large = PngImage(
        3800,
        3800,
        Uint8List(3800 * 3800 * 4)..[0] = 1, // not only grey pixels
        grey: false,
        hasAlpha: true,
      );
      expect(
        () => written([
          for (var i = 0; i < 26; i++)
            images('i$i', {1: large, 2: large, 3: large}),
        ]),
        throwsA(
          isA<CatalogOutOfScopeException>().having(
            (e) => e.reason,
            'reason',
            contains('4000000000 bytes'),
          ),
        ),
      );
    });

    test('but a name of 127 bytes and any printable ASCII are fine', () {
      final name = ' !"#~'.padRight(127, 'n');
      final car = written([
        ImageSet(name, {1: (fileName: name, image: dot)}),
      ]);
      expect(car.entries('FACETKEYS').single[0], name.codeUnits);
      final value = car.entries('RENDITIONS').single[1];
      expect(value.sublist(40, 168), [...name.codeUnits, 0]);
    });
  });

  group('writeAssetsCar', () {
    test('writes the same bytes whatever the order of the sets', () {
      final sets = <CatalogSet>[
        launchBackground,
        ColourSet('Accent', red: 1, green: 0, blue: 0, alpha: 1),
        ImageSet('Photo', {
          for (final scale in [1, 2, 3])
            scale: (
              fileName: 'photo@${scale}x.png',
              image: image(scale, 1, (x, y) => [x, 0, 9, 255]),
            ),
        }),
        ImageSet('Dot', {
          for (final scale in [3, 1])
            scale: (
              fileName: 'dot@${scale}x.png',
              image: image(1, scale, (x, y) => [0, y, 9, 100]),
            ),
        }),
      ];
      final file = written(sets).file;
      expect(written(sets).file, file, reason: 'a second time');
      expect(written(sets.reversed.toList()).file, file);
      final photo = sets[2] as ImageSet;
      final turned = ImageSet('Photo', {
        for (final scale in [3, 2, 1]) scale: photo.images[scale]!,
      });
      expect(written([turned, sets[3], sets[1], sets[0]]).file, file);
    });

    test('puts the shorter first when one name starts the other', () {
      // Section 1, "Until observed": no file that was observed holds such a pair.
      final car = written([
        for (final name in ['Logo2', 'LogoDark', 'Logo', 'A'])
          ColourSet(name, red: 0, green: 0, blue: 0, alpha: 1),
      ]);
      expect(
        [
          for (final [key, value] in car.entries('FACETKEYS'))
            (String.fromCharCodes(key), value[16]),
        ],
        [('A', 1), ('Logo', 2), ('Logo2', 3), ('LogoDark', 4)],
      );
    });

    test('needs something to store, and a version to name', () {
      expect(() => written([]), throwsArgumentError);
      expect(() => written([ImageSet('Empty', {})]), throwsArgumentError);
      for (final version in ['', '1.0 ü', '1.0\n', '1' * 120]) {
        expect(
          () => writeAssetsCar(
            [launchBackground],
            deploymentTarget: '15.0',
            ipad: true,
            version: version,
          ),
          throwsArgumentError,
          reason: version,
        );
      }
      final longest = '1' * (127 - 'winCode '.length);
      final car = CarParts(
        writeAssetsCar(
          [launchBackground],
          deploymentTarget: '15.0',
          ipad: true,
          version: longest,
        ),
      );
      expect(car.named('CARHEADER').sublist(20, 148), [
        ...'winCode $longest'.codeUnits,
        0,
      ]);
    });
  });
}

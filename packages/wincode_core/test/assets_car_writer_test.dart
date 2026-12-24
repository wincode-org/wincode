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
CarParts written(
  List<CatalogSet> sets, {
  Set<CarIdiom> devices = const {CarIdiom.phone, CarIdiom.pad},
}) => CarParts(
  writeAssetsCar(
    sets,
    deploymentTarget: '15.0',
    devices: devices,
    version: '1.2.3',
  ),
);

/// The colour of the public sample, in the numbers that section 10 gives for it.
final launchBackground = ColourSet(
  'LaunchBackground',
  red: 0.20000000298023224,
  green: 0.4000000059604645,
  blue: 0.6000000238418579,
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

/// The 19 entries of Flutter's template (section 1): the idiom, the points and the scale.
final flutterEntries = [
  for (final (idiom, points, scales) in [
    (CarIdiom.phone, 20, [2, 3]),
    (CarIdiom.phone, 29, [1, 2, 3]),
    (CarIdiom.phone, 40, [2, 3]),
    (CarIdiom.phone, 60, [2, 3]),
    (CarIdiom.pad, 20, [1, 2]),
    (CarIdiom.pad, 29, [1, 2]),
    (CarIdiom.pad, 40, [1, 2]),
    (CarIdiom.pad, 76, [1, 2]),
    (CarIdiom.pad, 83.5, [2]),
    (CarIdiom.marketing, 1024, [1]),
  ])
    for (final scale in scales) (idiom, points, scale),
];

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

    test('has the colour as one rendition, each number as a float64', () {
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
      // The encoder is compared with Apple's own in lzfse_test.dart.
      final streams = [
        for (final from in [0, 32, 64])
          lzfseEncode(Uint8List.fromList(rows(from))),
      ];
      for (final stream in streams) {
        expect(stream.take(4), 'bvx2'.codeUnits);
      }
      final payload =
          16 + streams.fold<int>(0, (sum, stream) => sum + 20 + stream.length);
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
            ...le32s([3, 4, 3]), // opaque and in chunks; lzfse; three chunks
            for (final stream in streams) ...chunk(32, stream),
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
      expect(parts.rows.sublist(0, 20), [
        1, 51, 102, 130, //
        1, 1, 1, 1, //
        0, 0, 0, 0, //
        255, 0, 127, 255, //
        1, 0, 0, 127, //
      ]);
      expect(parts.payload, (0, 4), reason: 'one stream, and not opaque');
    });

    test('is opaque only when every pixel is, whatever the file has', () {
      expect(bitmap(image(3, 1, (x, y) => [0, 0, 9, 255])).payload, (2, 4));
      for (var clear = 0; clear < 3; clear++) {
        final parts = bitmap(
          image(3, 1, (x, y) => [0, 0, 9, x == clear ? 254 : 255]),
        );
        expect(parts.payload, (0, 4), reason: 'pixel $clear');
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
        expect(parts.rows, [...row, ...row], reason: '$width pixels');
      }
    });

    // Section 10, "What the compiler writes": a third of the rows, or as many as hold 2,048 pixels, to a chunk, and one
    // stream without chunks when a chunk would hold them all.
    test('is cut into chunks by its height and its width', () {
      for (final (width, height, rows) in const [
        // The sizes that the section names.
        (1024, 1024, [341, 341, 341, 1]),
        (184, 184, [61, 61, 61, 1]),
        (102, 102, [34, 34, 34]),
        (87, 87, [29, 29, 29]),
        (64, 64, [32, 32]),
        (40, 40, <int>[]),
        (1, 1, <int>[]),
        // The other heights that were observed.
        (126, 126, [42, 42, 42]),
        (170, 170, [56, 56, 56, 2]),
        (180, 180, [60, 60, 60]),
        (272, 272, [90, 90, 90, 2]),
        // Where the number of pixels decides: 2,048 / 60 is 34.1, so 35 rows.
        (60, 60, [35, 25]),
        (48, 48, [43, 5]),
        (46, 46, [45, 1]),
        (45, 45, <int>[]),
        // Wide and tall.
        (2048, 3, [1, 1, 1]),
        (2048, 2, [1, 1]),
        (2047, 2, <int>[]),
        (3000, 1, <int>[]),
        (1, 2048, <int>[]),
        (1, 2049, [2048, 1]),
        (1, 6147, [2049, 2049, 2049]),
      ]) {
        final what = '$width x $height';
        for (final alpha in [255, 254]) {
          final parts = bitmap(
            image(width, height, (x, y) => [y & 255, y >> 8, 9, alpha]),
          );
          expect(
            [for (final (count, _) in parts.chunks) count],
            rows,
            reason: what,
          );
          // The flags: 1 for chunks and 2 for opaque.
          expect(parts.payload, (
            (rows.isEmpty ? 0 : 1) + (alpha == 255 ? 2 : 0),
            4,
          ), reason: what);
        }
      }
    });

    test('has every row once, from the top down, in chunks or not', () {
      for (final height in [3, 2048, 2049, 5000]) {
        expect(
          bitmap(image(1, height, (x, y) => [y & 255, y >> 8, 9, 255])).rows,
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
      // What Apple's library makes of 32 zeros (tool/lzfse_encode_once.c): a block of LZVN, 32 raw bytes in 16.
      final stream = [
        ...'bvxn'.codeUnits,
        ...le32s([32, 16]),
        ...[0x68, 0x01, 0x00, 0xF0, 0x05, 0xE2, 0x00, 0x00],
        ...[0x06, 0, 0, 0, 0, 0, 0, 0],
        ...r'bvx$'.codeUnits,
      ];
      const payload = 16 + 32;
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
              ...le32s([0, 4, 32]), // no flag; lzfse; the stream's length
              ...stream,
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
      expect(parts.payload, (0, 4));
      expect(parts.rows, [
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
        expect(parts.rows, hasLength(length));
      }
    });
  });

  // Section 10: 2 bytes a pixel, the grey level and then 255.
  group('an opaque grey image', () {
    test('has the grey and 255 of each pixel, and the opaque flag', () {
      final car = written([
        ImageSet('Image', {
          3: (
            fileName: 'a.png',
            image: image(17, 2, (x, y) {
              final level = 15 * x + y;
              return [level, level, level, 255];
            }, grey: true),
          ),
        }),
      ]);
      final parts = BitmapParts(car.entries('RENDITIONS').single[1]);
      expect(parts.header, (16, 17, 2, 300, ' 8AG', 2));
      expect(parts.rowLength, 64, reason: '34 bytes, rounded up');
      expect(parts.payload, (2, 4));
      expect(parts.rows, [
        for (final y in [0, 1]) ...[
          for (var x = 0; x < 17; x++) ...[15 * x + y, 255],
          ...zeros(30),
        ],
      ]);
    });

    test('is an app icon as well, in chunks', () {
      final car = written([
        AppIconSet('AppIcon', (fileName: 'i.png', image: icon(grey: true))),
      ]);
      final [_, phone, _, pad] = car.entries('RENDITIONS');
      expect(phone[1], pad[1]);
      final parts = BitmapParts(phone[1]);
      expect(parts.header, (0, 1024, 1024, 100, ' 8AG', 2));
      expect(parts.rowLength, 2048);
      expect(parts.payload, (3, 4));
      expect([for (final (rows, _) in parts.chunks) rows], [341, 341, 341, 1]);
      expect(parts.rows.sublist(0, 6), [0, 255, 1, 255, 2, 255]);
    });
  });

  // Section 1, "A colour PNG with only grey pixels": the forms in scope give the grey PNG's file, byte for byte.
  group('a colour PNG with only grey pixels', () {
    CarParts carOf(Uint8List file) => written([
      ImageSet('Logo', {3: (fileName: 'Logo@3x.png', image: decodePng(file))}),
    ]);
    const greyType = 0, rgb = 2, palette = 3, greyAlpha = 4, rgba = 6;
    final srgb = png.chunk('sRGB', const [0]);
    final gamma = png.chunk('gAMA', png.u32(45455));
    final primaries = png.chunk('cHRM', [
      for (final value in const [
        ...[31270, 32900, 64000, 33000, 30000, 60000, 15000, 6000], //
      ])
        ...png.u32(value),
    ]);

    test('of colour type 2 is stored as the opaque grey one', () {
      final grey = carOf(png.buildPng(2, 1, greyType, const [7, 200])).file;
      const pixels = [7, 7, 7, 200, 200, 200];
      expect(carOf(png.buildPng(2, 1, rgb, pixels)).file, grey);
      expect(carOf(png.buildPng(2, 1, rgb, pixels, before: [srgb])).file, grey);
      expect(
        carOf(png.buildPng(2, 1, rgb, pixels, interlaced: true)).file,
        grey,
      );
    });

    test(
      'of colour type 6 with a pixel that is not solid, as grey with alpha',
      () {
        for (final (pixels, asGrey) in const [
          ([7, 7, 7, 254, 200, 200, 200, 255], [7, 254, 200, 255]),
          ([0, 0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0]),
          ([0, 0, 0, 255, 90, 90, 90, 0], [0, 255, 90, 0]),
        ]) {
          final grey = carOf(png.buildPng(2, 1, greyAlpha, asGrey)).file;
          expect(carOf(png.buildPng(2, 1, rgba, pixels)).file, grey);
          expect(
            carOf(png.buildPng(2, 1, rgba, pixels, before: [srgb])).file,
            grey,
          );
        }
      },
    );

    test('of colour type 6 with every pixel solid, as the opaque one', () {
      final grey = carOf(png.buildPng(2, 1, greyType, const [7, 200])).file;
      const pixels = [7, 7, 7, 255, 200, 200, 200, 255];
      expect(carOf(png.buildPng(2, 1, rgba, pixels)).file, grey);
      expect(
        carOf(png.buildPng(2, 1, rgba, pixels, before: [srgb])).file,
        grey,
      );
    });

    test('of a palette of 8 bits whose colours are all grey', () {
      final grey = carOf(png.buildPng(2, 1, greyType, const [7, 200])).file;
      // The colour in the middle is grey too, and no pixel uses it.
      final colours = png.chunk('PLTE', const [
        7,
        7,
        7,
        9,
        9,
        9,
        200,
        200,
        200,
      ]);
      for (final before in [
        [colours],
        [srgb, colours],
      ]) {
        expect(
          carOf(png.buildPng(2, 1, palette, const [0, 2], before: before)).file,
          grey,
        );
      }
    });

    test('of colour type 2 with a grey tRNS that some pixels have', () {
      final grey = carOf(
        png.buildPng(
          2,
          1,
          greyType,
          const [7, 200],
          before: [
            png.chunk('tRNS', const [0, 7]),
          ],
        ),
      ).file;
      final clear = png.chunk('tRNS', const [0, 7, 0, 7, 0, 7]);
      for (final before in [
        [clear],
        [srgb, clear],
      ]) {
        expect(
          carOf(
            png.buildPng(2, 1, rgb, const [
              7,
              7,
              7,
              200,
              200,
              200,
            ], before: before),
          ).file,
          grey,
        );
      }
    });

    test('of case (c), with an sRGB and a gAMA', () {
      expect(
        carOf(
          png.buildPng(
            2,
            1,
            rgb,
            const [7, 7, 7, 200, 200, 200],
            before: [srgb, gamma],
          ),
        ).file,
        carOf(png.buildPng(2, 1, greyType, const [7, 200])).file,
      );
    });

    // Section 1, "A colour PNG whose only pixels that are not grey are fully clear".
    test(
      'of colour type 6, where the colour of a clear pixel does not count',
      () {
        for (final odd in const [
          [1, 0, 0, 0],
          [0, 1, 0, 0],
          [0, 0, 1, 0],
          [255, 0, 90, 0],
        ]) {
          final two = carOf(png.buildPng(2, 1, greyAlpha, [90, 200, 0, 0]))
              .file;
          final pixels = [90, 90, 90, 200, ...odd];
          expect(carOf(png.buildPng(2, 1, rgba, pixels)).file, two);
          expect(
            carOf(png.buildPng(2, 1, rgba, pixels, before: [srgb])).file,
            two,
          );
          expect(
            carOf(png.buildPng(1, 1, rgba, odd)).file,
            carOf(png.buildPng(1, 1, greyAlpha, const [0, 0])).file,
          );
        }
      },
    );

    // The last rows of the table: the palettes, the tRNS and the cases (a) to (i) that no run has shown, and the 16 bits
    // that a run has shown to be stored otherwise.
    for (final (what, file) in [
      (
        'of a palette of 4 bits',
        png.buildPng(
          2,
          1,
          palette,
          const [0, 1],
          bitDepth: 4,
          before: [
            png.chunk('PLTE', const [0, 0, 0, 90, 90, 90]),
          ],
        ),
      ),
      (
        'of a palette of 8 bits whose colour is not used',
        png.buildPng(
          2,
          1,
          palette,
          const [0, 2],
          before: [
            png.chunk('PLTE', const [0, 0, 0, 255, 0, 0, 90, 90, 90]),
          ],
        ),
      ),
      (
        'of a palette whose colour is not used',
        png.buildPng(
          2,
          1,
          palette,
          const [0, 2],
          bitDepth: 2,
          before: [
            png.chunk('PLTE', const [0, 0, 0, 255, 0, 0, 90, 90, 90]),
          ],
        ),
      ),
      (
        'of a palette with a clear entry',
        png.buildPng(
          2,
          1,
          palette,
          const [0, 1],
          before: [
            png.chunk('PLTE', const [0, 0, 0, 90, 90, 90]),
            png.chunk('tRNS', const [0]),
          ],
        ),
      ),
      (
        'of 16 bits',
        png.pngFile([
          png.ihdr(1, 1, rgb, bitDepth: 16),
          png.idat(const [0, 9, 9, 9, 9, 9, 9]),
          png.chunk('IEND'),
        ]),
      ),
      (
        'of colour type 2 with a tRNS that no pixel has',
        png.buildPng(
          1,
          1,
          rgb,
          const [7, 7, 7],
          before: [
            png.chunk('tRNS', const [0, 1, 0, 1, 0, 1]),
          ],
        ),
      ),
      (
        'of colour type 2 with a tRNS in a colour, that no pixel has',
        png.buildPng(
          1,
          1,
          rgb,
          const [7, 7, 7],
          before: [
            png.chunk('tRNS', const [0, 7, 0, 7, 0, 8]),
          ],
        ),
      ),
      for (final (name, chunks) in [
        ('a gAMA', [gamma]),
        ('an sRGB, a gAMA and a cHRM', [srgb, gamma, primaries]),
        ('a gAMA and a cHRM', [gamma, primaries]),
      ])
        (
          'of colour type 2 with $name',
          png.buildPng(1, 1, rgb, const [7, 7, 7], before: chunks),
        ),
      (
        'of colour type 2 with an sBIT',
        png.buildPng(
          1,
          1,
          rgb,
          const [7, 7, 7],
          before: [
            png.chunk('sBIT', const [8, 8, 8]),
          ],
        ),
      ),
    ]) {
      test('$what stays out of scope', () {
        expect(
          () => carOf(file),
          throwsA(
            isA<CatalogOutOfScopeException>().having(
              (e) => e.reason,
              'reason',
              stringContainsInOrder(['Logo', 'Logo@3x.png', 'only grey']),
            ),
          ),
        );
      });
    }

    test('and a colour in fully clear pixels only stays out of scope in a palette and with a tRNS', () {
      for (final odd in const [
        [1, 0, 0],
        [0, 1, 0],
        [0, 0, 1],
      ]) {
        for (final file in [
          png.buildPng(
            2,
            1,
            palette,
            const [0, 1],
            before: [
              png.chunk('PLTE', [...odd, 90, 90, 90]),
              png.chunk('tRNS', const [0]),
            ],
          ),
          png.buildPng(
            2,
            1,
            rgb,
            [...odd, 90, 90, 90],
            before: [
              png.chunk('tRNS', [
                for (final level in odd) ...[0, level],
              ]),
            ],
          ),
        ]) {
          expect(
            () => carOf(file),
            throwsA(
              isA<CatalogOutOfScopeException>().having(
                (e) => e.reason,
                'reason',
                stringContainsInOrder(['Logo', 'Logo@3x.png', 'fully clear']),
              ),
            ),
          );
        }
      }
    });

    test(
      'but one colour that shows, however faint, makes it a colour image',
      () {
        final parts = BitmapParts(
          carOf(png.buildPng(2, 1, rgba, const [0, 0, 0, 255, 1, 0, 0, 1]))
              .entries('RENDITIONS')
              .single[1],
        );
        expect(parts.header.$5, 'BGRA');
      },
    );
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
      for (final at in [2, 4]) {
        final bytes = renditions[at][1];
        final payload =
            16 +
            BitmapParts(bytes).streams
                .fold<int>(0, (sum, stream) => sum + 20 + stream.length);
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
      // S1's file has 29 blocks, and its variables at 168,256. Its two icons take 75,744 bytes each there. Here they are
      // cut into other chunks, and their picture is another one. A block takes a multiple of 16 bytes.
      final icon = car.entries('RENDITIONS')[2][1].length;
      final variables = 168256 - 2 * 75744 + 2 * ((icon + 15) & ~15);
      expect(car.blockCount, 29);
      expect(car.variablesOffset, variables);
      expect(car.tableOffset, variables + 128);
      expect(car.file.length, variables + 128 + 2072);
    });
  });

  group('an app icon', () {
    const phoneOnly = {CarIdiom.phone};
    CarParts iconCar(
      PngImage image, {
      Set<CarIdiom> devices = const {CarIdiom.phone, CarIdiom.pad},
      String name = 'AppIcon',
    }) => written([
      AppIconSet(name, (fileName: 'icon.png', image: image)),
    ], devices: devices);

    test('for the phone alone has only the phone\'s two renditions', () {
      final both = iconCar(icon());
      final phone = iconCar(icon(), devices: phoneOnly);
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

    test('for the pad alone has only the pad\'s two renditions', () {
      final both = iconCar(icon());
      final pad = iconCar(icon(), devices: {CarIdiom.pad});
      expect(pad.named('CARHEADER').sublist(16, 20), le32(2));
      expect(
        [for (final [key, _] in pad.entries('RENDITIONS')) key],
        [
          le16s([0, 0, 1, 2, 0, 0, 1, 85, 218]),
          le16s([0, 0, 1, 2, 0, 1, 1, 85, 220]),
        ],
      );
      expect(pad.numbered('BITMAPKEYS'), [
        [
          1,
          le32s([1, 0, 40, 9, -1, 1, 2, 4, 1, 3, -1, -1, -1]),
        ],
      ]);
      // Section 2: each is the same bytes as with the phone.
      for (final i in [0, 1]) {
        expect(
          sha256Hex(pad.entries('RENDITIONS')[i][1]),
          sha256Hex(both.entries('RENDITIONS')[i + 2][1]),
        );
      }
    });

    // Section 2, "With another app icon name".
    test('of another name differs in its name only', () {
      final car = iconCar(icon(), name: 'BrandIcon');
      final usual = iconCar(icon());
      expect(car.entries('FACETKEYS'), [
        [
          'BrandIcon'.codeUnits,
          le16s([0, 0, 3, 1, 85, 2, 220, 17, 1]),
        ],
      ]);
      final [list, bitmap, ...] = car.entries('RENDITIONS');
      final [usualList, usualBitmap, ...] = usual.entries('RENDITIONS');
      expect(sha256Hex(bitmap[1]), sha256Hex(usualBitmap[1]));
      expect(list[1].sublist(40, 168), field('BrandIcon', 128));
      expect([...list[1]]..setAll(40, field('AppIcon', 128)), usualList[1]);
    });

    test('with transparent pixels is not opaque', () {
      final parts = BitmapParts(
        iconCar(
          icon(opaque: false),
          devices: phoneOnly,
        ).entries('RENDITIONS')[1][1],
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
          devices: phoneOnly,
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
    ColourSet colour(String name) =>
        ColourSet(name, red: 0.5, green: 0, blue: 1, alpha: 1);
    ImageSet images(String name, Map<int, PngImage> images) => ImageSet(name, {
      for (final MapEntry(key: scale, value: image) in images.entries)
        scale: (fileName: '$name@${scale}x.png', image: image),
    });
    final dot = image(1, 1, (x, y) => [1, 2, 3, 255]);
    AppIconSet appIcon(String name, PngImage image) =>
        AppIconSet(name, (fileName: 'icon.png', image: image));
    // What it is, its sets, and what the reason must say.
    for (final (what, sets, reason) in [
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
        'an icon for one size alone, which is neither list of section 1',
        [
          AppIconSet.perSize('AppIcon', {
            (CarIdiom.phone, 29, 1): (fileName: 'small.png', image: dot),
          }),
        ],
        ['AppIcon', 'none of the two lists'],
      ),
      (
        'an icon of other pixels than its size has',
        [
          AppIconSet.perSize('AppIcon', {
            for (final entry in flutterEntries)
              entry: (fileName: 'dot.png', image: dot),
          }),
        ],
        ['AppIcon', 'dot.png', '1 x 1 pixels, not 40 x 40'],
      ),
      (
        'two app icon sets',
        [appIcon('AppIcon', icon()), appIcon('AppIconDev', icon())],
        ['AppIconDev', 'AppIcon'],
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
        'a set without images that has another one\'s name',
        [colour('Sky'), images('Sky', {})],
        ['Sky', 'name'],
      ),
      ('a set without a name', [colour('')], ['name', 'empty']),
      ('a set name outside ASCII', [colour('Glück')], ['Glück', 'ASCII']),
      (
        'a set name with a line break',
        [colour('A\nB')],
        [r'A\x0aB', 'control'],
      ),
      ('a set name with a DEL', [colour('A\x7FB')], [r'A\x7fB', 'control']),
      (
        'a file name outside ASCII',
        [
          ImageSet('Luck', {1: (fileName: 'glück.png', image: dot)}),
        ],
        ['Luck', 'glück.png', 'ASCII'],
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

    test('a deployment target that is not from 13.0 to 26.5, or written in another way', () {
      for (final target in [
        ...['12.9', '12.5', '26.6', '26.10', '27.0', '9.0', '130.0'],
        ...['12', '27', '12.9.9', '26.5.1', '26.6.0', '9.99.99'],
        ...['', '15.', '.0', '15,0', ' 15.0', '15.0 ', '15.0.', '15..1'],
        ...['015.0', '15.00', '15.0.00', '15.0.01', '015', '15.0.0.0'],
        ...['+15.0', '-15.0', 'ios15.0', '1e1.0', '15.0\n'],
        ...['15.99999999999999999999', '99999999999999999999'],
      ]) {
        expect(
          () => writeAssetsCar(
            [launchBackground],
            deploymentTarget: target,
            devices: const {CarIdiom.phone},
            version: '1.2.3',
          ),
          throwsA(
            isA<CatalogOutOfScopeException>().having(
              (e) => e.reason,
              'reason',
              stringContainsInOrder(['"$target"', '13.0', '26.5']),
            ),
          ),
          reason: target,
        );
      }
    });

    test('more than 126 names, saying how many', () {
      expect(
        () => written([for (var i = 0; i < 127; i++) colour('c$i')]),
        throwsA(
          isA<CatalogOutOfScopeException>().having(
            (e) => e.reason,
            'reason',
            stringContainsInOrder(['127 names', '126']),
          ),
        ),
      );
    });

    test('images that would make a file of 4 GiB', () {
      // One image of 58 MB in 78 slots: 4.5 GB. An offset has 32 bits.
      final large = PngImage(
        3800,
        3800,
        Uint8List(3800 * 3800 * 4)
          ..[0] = 1
          ..[3] = 1, // not only grey pixels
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

    test('but a name in any printable ASCII is fine', () {
      final car = written([
        ImageSet(r' !"#~\', {1: (fileName: r' !"#~\', image: dot)}),
      ]);
      expect(car.entries('FACETKEYS').single[0], r' !"#~\'.codeUnits);
    });
  });

  // Section 2, "What winCode does": the file is the one that the other sets alone give.
  test('a set without an image adds nothing to the others', () {
    final photo = ImageSet('Photo', {
      1: (fileName: 'photo.png', image: image(1, 1, (x, y) => [1, 2, 3, 255])),
    });
    final appIcon = AppIconSet('AppIcon', (
      fileName: 'icon.png',
      image: icon(),
    ));
    final noIcon = AppIconSet('AppIcon', null);
    // Its name would come first, and take the first identifier.
    final noImage = ImageSet('A', {});
    for (final (more, sets) in [
      ([noIcon], [launchBackground]),
      ([noIcon], [photo]),
      ([noIcon, noImage], [launchBackground, photo]),
      ([noImage], [launchBackground]),
      ([noImage, ImageSet('Z', {})], [appIcon, launchBackground, photo]),
    ]) {
      expect(written([...more, ...sets]).file, written(sets).file);
    }
  });

  // Section 10, "The colour payload".
  test('a colour has its numbers as they are, and no alpha in them', () {
    final car = written([
      ColourSet('C', red: 1 / 255, green: -0.5, blue: 1.25, alpha: 0.5),
    ]);
    expect(car.entries('RENDITIONS').single[1].sublist(212 + 16), [
      ...[0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x70, 0x3F], // 1 ÷ 255
      ...f64(-0.5),
      ...f64(1.25),
      ...f64(0.5),
    ]);
  });

  // Sections 7 and 10: the facet's key holds the whole name, and the header's field its first 127 bytes and a NUL.
  test('a long name is whole in the facet and cut in the header', () {
    final file = image(1, 1, (x, y) => [1, 2, 3, 255]);
    for (final length in [127, 128, 130, 300]) {
      final name = 'n'.padRight(length, 'abcdefg');
      final car = written([
        AppIconSet('A$name', (fileName: 'f$name', image: icon())),
        ColourSet('C$name', red: 0, green: 0, blue: 0, alpha: 1),
        ImageSet('I$name', {1: (fileName: 'f$name', image: file)}),
      ]);
      expect(
        [for (final [key, _] in car.entries('FACETKEYS')) key],
        [
          for (final kind in ['A', 'C', 'I']) '$kind$name'.codeUnits,
        ],
      );
      final headers = {
        for (final [_, value] in car.entries('RENDITIONS'))
          String.fromCharCodes(value.sublist(40, 168)),
      };
      expect(headers, {
        for (final kind in ['A', 'C', 'f'])
          '${'$kind$name'.substring(0, 127)}\x00',
      });
    }
  });

  // Section 4: only the version text differs.
  test('the deployment target is written as it was asked for', () {
    CarParts at(String target) => CarParts(
      writeAssetsCar(
        [launchBackground],
        deploymentTarget: target,
        devices: const {CarIdiom.phone},
        version: '1.2.3',
      ),
    );
    final file = at('15.0').file;
    for (final target in [
      ...['13.0', '14.5', '15.10', '26.0', '26.5'],
      ...['13', '15', '26', '13.0.0', '15.0.1', '15.10.20', '26.5.0'],
    ]) {
      final other = at(target);
      expect(other.named('EXTENDED_METADATA').sublist(260, 516), [
        ...field(target, 256),
      ]);
      expect(other.file, hasLength(file.length));
      final from = other.pair(other.number('EXTENDED_METADATA')).$1 + 260;
      final same = [...other.file]..setAll(from, field('15.0', 256));
      expect(same, file, reason: target);
    }
  });

  // Section 3. The rows are the section's own examples, and what its rule gives where they stop.
  group('the block table', () {
    List<CatalogSet> colours(int count) => [
      for (var i = 0; i < count; i++)
        ColourSet('c$i', red: 0, green: 0, blue: 0, alpha: 1),
    ];
    final dot = image(1, 1, (x, y) => [1, 2, 3, 255]);
    ImageSet photo(int i) => ImageSet('i$i', {
      for (final scale in [1, 2, 3])
        scale: (fileName: 'a$scale.png', image: dot),
    });
    final appIcon = AppIconSet('AppIcon', (
      fileName: 'icon.png',
      image: icon(),
    ));
    for (final (what, sets, blocks, pairs, region) in [
      ('48 colour sets', colours(48), 253, 256, 2072),
      ('49 colour sets', colours(49), 258, 264, 2136),
      (
        'an icon and 25 image sets',
        [appIcon, for (var i = 0; i < 25; i++) photo(i)],
        249,
        256,
        2072,
      ),
      ('50 colour sets', colours(50), 263, 264, 2136),
      ('51 colour sets', colours(51), 268, 272, 2200),
      (
        '126 image sets at three scales',
        [for (var i = 0; i < 126; i++) photo(i)],
        1147,
        1152,
        9240,
      ),
    ]) {
      test('of $what has $pairs pairs', () {
        final car = written(sets);
        final file = ByteData.sublistView(car.file);
        expect(car.blockCount, blocks);
        expect(file.getUint32(car.tableOffset), pairs);
        expect(file.getUint32(20), region);
        expect(car.tableOffset + region, car.file.length);
        expect(car.pair(0), (0, 0));
        for (var i = 1; i < pairs; i++) {
          expect(car.pair(i).$2, i <= blocks ? isPositive : 0);
        }
        expect(car.file.sublist(car.file.length - 20), zeros(20));
        // One node to a tree: every entry of 8 bytes, after 12 and before 4 that are zero.
        for (final (name, size) in [
          ('RENDITIONS', 4096),
          ('FACETKEYS', 4096),
          ('BITMAPKEYS', 1024),
        ]) {
          final entries = car.pairs(name).length;
          expect(12 + 8 * entries + 4, lessThanOrEqualTo(size));
          expect(car.leaf(name).sublist(0, 2), be16(1));
        }
      });
    }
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
            devices: const {CarIdiom.phone},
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
          devices: const {CarIdiom.phone},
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

// The Assets.car reader (ADR-0018), at its interface: readAssetsCar on files that test/car_builder.dart builds from
// docs/formats/assets-car.md, with the numbers that the spec records of the public sample's two catalogs (S1).
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import 'car_builder.dart';

/// The errors of the reader, each with [text] in its message.
Matcher damaged(String text) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', contains(text)),
);
Matcher unsupported(String text) => throwsA(
  isA<UnsupportedCarException>().having(
    (e) => e.reason,
    'reason',
    contains(text),
  ),
);

/// [file] with [bytes] in it at [at].
Uint8List changed(Uint8List file, int at, List<int> bytes) =>
    Uint8List.fromList(file)..setAll(at, bytes);

/// The small catalog as a file, with the means to change it block by block.
class SmallFile {
  final bytes = smallCatalog().build();
  late final parts = CarParts(bytes);

  int numberOf(String variable) =>
      parts.variables.firstWhere((v) => v.$1 == variable).$2;

  /// The block number of the leaf of the tree [name].
  int leafOf(String name) =>
      ByteData.sublistView(parts.named(name)).getUint32(8);

  /// The file with [change] at [at] in the block [number].
  Uint8List inBlock(int number, int at, List<int> change) =>
      changed(bytes, parts.pair(number).$1 + at, change);

  /// The file with a block [number] of another length, which the zeros after it have to allow.
  Uint8List resized(int number, int length) =>
      changed(bytes, parts.tableOffset + 4 + 8 * number + 4, be32(length));
}

/// A catalog of black colour sets, whose facets are in the order of [names] and whose identifiers count from 1.
CarContent colours(List<String> names) => CarContent(
  keyFormat: [7, 13, 12, 15, 16, 17, 1, 2],
  renditions: [
    for (final (i, name) in names.indexed)
      (le16s([0, 0, 1, 0, 0, i + 1, 85, 217]), colour(name, [0, 0, 0, 1])),
  ],
  facets: [
    for (final (i, name) in names.indexed) (name.codeUnits, facet(217, i + 1)),
  ],
  bitmapKeys: [
    for (final (i, _) in names.indexed)
      (i + 1, masks([-1, 1, 2, 1, 1, -1, -1, -1])),
  ],
);

/// The icons of the two per-size lists, from the tables of sections 1 and 9: the idiom's number, the scale, the pixels of a
/// side, the index and the subtype. The last one is the 180 px copy.
const flutterIcons = [
  ...[(1, 2, 40, 1, 0), (1, 3, 60, 1, 0), (1, 1, 29, 2, 0), (1, 2, 58, 2, 0)],
  ...[(1, 3, 87, 2, 0), (1, 2, 80, 3, 0), (1, 3, 120, 3, 0), (1, 2, 120, 4, 0)],
  ...[(1, 3, 180, 4, 0), (2, 1, 20, 1, 0), (2, 2, 40, 1, 0), (2, 1, 29, 2, 0)],
  ...[(2, 2, 58, 2, 0), (2, 1, 40, 3, 0), (2, 2, 80, 3, 0), (2, 1, 76, 5, 0)],
  ...[(2, 2, 152, 5, 0), (2, 2, 167, 6, 0), (6, 1, 1024, 8, 0)],
  (1, 2, 180, 7, 1792),
];
const launcherIcons = [
  ...[(1, 2, 40, 1, 0), (1, 3, 60, 1, 0), (1, 1, 29, 2, 0), (1, 2, 58, 2, 0)],
  ...[(1, 3, 87, 2, 0), (1, 2, 80, 3, 0), (1, 3, 120, 3, 0), (1, 1, 57, 5, 0)],
  ...[(1, 2, 114, 5, 0), (1, 2, 120, 6, 0), (1, 3, 180, 6, 0)],
  ...[(2, 1, 20, 1, 0), (2, 2, 40, 1, 0), (2, 1, 29, 2, 0), (2, 2, 58, 2, 0)],
  ...[(2, 1, 40, 3, 0), (2, 2, 80, 3, 0), (2, 1, 50, 4, 0), (2, 2, 100, 4, 0)],
  ...[(2, 1, 72, 7, 0), (2, 2, 144, 7, 0), (2, 1, 76, 8, 0), (2, 2, 152, 8, 0)],
  ...[(2, 2, 167, 9, 0), (6, 1, 1024, 11, 0)],
  (1, 2, 180, 10, 1792),
];

/// Their size lists: the idiom's number, the subtype, and the width, the height and the index of each size.
const flutterSizes = [
  (1, 0, [(20, 20, 1), (29, 29, 2), (40, 40, 3), (60, 60, 4)]),
  (1, 1792, [(90, 90, 7)]),
  (2, 0, [(20, 20, 1), (29, 29, 2), (40, 40, 3), (76, 76, 5), (83, 83, 6)]),
  (6, 0, [(1024, 1024, 8)]),
];
const launcherSizes = [
  (1, 0, [(20, 20, 1), (29, 29, 2), (40, 40, 3), (57, 57, 5), (60, 60, 6)]),
  (1, 1792, [(90, 90, 10)]),
  (
    2,
    0,
    [
      ...[(20, 20, 1), (29, 29, 2), (40, 40, 3), (50, 50, 4), (72, 72, 7)],
      ...[(76, 76, 8), (83, 83, 9)],
    ],
  ),
  (6, 0, [(1024, 1024, 11)]),
];

/// A catalog of an app icon set with an icon for each size, whose pixels are grey levels: each icon's is its place in
/// [icons]. [dimension2] is the mask of the indexes.
CarContent perSizeCatalog(
  List<(int, int, int, int, int)> icons,
  List<(int, int, List<(int, int, int)>)> sizes,
  int dimension2,
) {
  final renditions = [
    for (final (idiom, subtype, list) in sizes)
      (
        le16s([0, 0, 1, idiom, subtype, 0, 7, 85, 218]),
        sizeList('AppIcon', list),
      ),
    for (final (i, (idiom, scale, side, index, subtype)) in icons.indexed)
      (
        le16s([0, 0, scale, idiom, subtype, index, 7, 85, 220]),
        bitmap(
          'icon-$i.png',
          width: side,
          height: side,
          scale: 100 * scale,
          pixelFormat: ' 8AG',
          colourSpace: 2,
          rowLength: (2 * side + 31) ~/ 32 * 32,
          payload: mlecWhole(
            uncompressedStream([
              for (var y = 0; y < side; y++) ...[
                for (var x = 0; x < side; x++) ...[i, 255],
                ...zeros((2 * side + 31) ~/ 32 * 32 - 2 * side),
              ],
            ]),
            flags: 2,
          ),
        ),
      ),
  ];
  int compare(List<int> a, List<int> b) {
    final at = [for (var i = 0; i < a.length; i++) i]
        .firstWhere((i) => a[i] != b[i], orElse: () => 0);
    return a[at] - b[at];
  }

  return CarContent(
    keyFormat: [7, 13, 12, 15, 16, 9, 17, 1, 2],
    renditions: renditions..sort((a, b) => compare(a.$1, b.$1)),
    facets: [('AppIcon'.codeUnits, facet(220, 7))],
    bitmapKeys: [
      (7, masks([-1, 1, 14, 70, 65537, dimension2, -1, -1, -1])),
    ],
  );
}

void main() {
  test('the app catalog of the public sample reads as section 9 lists it', () {
    final car = readAssetsCar(CarContent.app(iconPayload()).build());
    expect(car.mainVersion, '@(#)PROGRAM:CoreUI  PROJECT:CoreUI-975');
    expect(
      car.assetStorageVersion,
      'Xcode 26.6 (17F113) via AssetCatalogSimulatorAgent',
    );
    expect(
      car.authoringTool,
      '@(#)PROGRAM:CoreThemeDefinition  PROJECT:CoreThemeDefinition-653.4  '
      '[IIO-2784.5.4]',
    );
    expect(car.platformVersion, '15.0');

    final [appIcon, launchBackground] = car.assets;
    expect(appIcon.name, 'AppIcon');
    expect(appIcon.identifier, 6849);
    expect(appIcon.kind, CarKind.appIcon);
    expect(
      [for (final icon in appIcon.renditions) icon.idiom],
      [CarIdiom.phone, CarIdiom.pad],
    );
    for (final icon in appIcon.renditions.cast<CarBitmap>()) {
      expect(icon.scale, 1);
      expect(icon.fileName, 'icon-1024.png');
      expect((icon.width, icon.height), (1024, 1024));
      expect((icon.grey, icon.opaque), (false, true));
      expect(icon.pixels, hasLength(1024 * 4096));
      const at = (500 * 1024 + 300) * 4; // (300, 500)
      expect(icon.pixels.sublist(at, at + 4), [500 - 256, 32, 44, 255]);
    }

    expect(launchBackground.name, 'LaunchBackground');
    expect(launchBackground.identifier, 995);
    expect(launchBackground.kind, CarKind.colour);
    final colour = launchBackground.renditions.single as CarColour;
    expect((colour.idiom, colour.scale), (CarIdiom.universal, 1));
    expect(
      (colour.red, colour.green, colour.blue, colour.alpha),
      (0.20000000298023224, 0.4000000059604645, 0.6000000238418579, 1.0),
    );
  });

  test(
    'an image set reads as its bitmaps, without the padding of the rows',
    () {
      final [demo, colour, mist] = readAssetsCar(smallCatalog().build()).assets;

      expect(
        (demo.name, demo.kind, demo.identifier),
        ('DemoImage', CarKind.image, 24344),
      );
      final light = demo.renditions.single as CarBitmap;
      expect((light.idiom, light.scale), (CarIdiom.universal, 2));
      expect(light.fileName, 'light@2x.png');
      expect((light.width, light.height), (10, 2));
      expect((light.grey, light.opaque), (false, false));
      expect(light.pixels, [
        for (var x = 0; x < 10; x++) ...[x, 2 * x, 3 * x, 100 + x],
        for (var x = 0; x < 10; x++) ...[9 - x, 0, 100, 255],
      ]);

      expect(colour.renditions.single, isA<CarColour>());

      expect(
        (mist.name, mist.kind, mist.identifier),
        ('Mist', CarKind.image, 7),
      );
      final [mist1, mist3] = mist.renditions.cast<CarBitmap>().toList();
      expect((mist1.scale, mist1.fileName), (1, 'mist.png'));
      expect((mist1.width, mist1.height), (3, 2));
      expect((mist1.grey, mist1.opaque), (true, false));
      expect(mist1.pixels, [10, 20, 0, 0, 255, 255, 1, 1, 2, 200, 3, 3]);
      expect((mist3.scale, mist3.fileName), (3, 'mist@3x.png'));
      expect((mist3.width, mist3.height), (1, 1));
      expect((mist3.grey, mist3.opaque), (true, false));
      expect(mist3.pixels, [0, 0]);
    },
  );

  group('the container:', () {
    final file = smallCatalog().build();
    final parts = CarParts(file);
    final CarParts(:blockCount, :tableOffset, :variablesOffset) = parts;
    int pairAt(int number) => tableOffset + 4 + 8 * number;
    final (first, firstLength) = parts.pair(1);

    for (final (what, bytes, error) in [
      // The header.
      ('an empty file', Uint8List(0), damaged('cut short')),
      (
        'a file that ends in its header',
        file.sublist(0, 500),
        damaged('cut short'),
      ),
      (
        'another start',
        changed(file, 0, 'BOMstore'.codeUnits),
        damaged('BOMStore'),
      ),
      ('another number at 8', changed(file, 8, be32(2)), unsupported('header')),
      (
        'one block fewer than the table has',
        changed(file, 12, be32(blockCount - 1)),
        damaged('block $blockCount'),
      ),
      (
        'one block more than the table has',
        changed(file, 12, be32(blockCount + 1)),
        damaged('block ${blockCount + 1}'),
      ),
      (
        'more blocks than the table has pairs',
        changed(file, 12, be32(256)),
        unsupported('a block table of 2072 bytes for 256 blocks'),
      ),
      (
        'a table that does not end with the file',
        Uint8List.fromList([...file, 0]),
        damaged('the block table does not end with the file'),
      ),
      (
        'a table that is longer than the file',
        changed(file, 20, be32(2080)),
        damaged('the block table does not end with the file'),
      ),
      (
        'a table that starts after the end of the file',
        changed(file, 16, be32(file.length)),
        damaged('block table'),
      ),
      (
        'a longer table',
        changed(Uint8List.fromList([...file, ...zeros(8)]), 20, be32(2080)),
        unsupported('a block table of 2080 bytes for $blockCount blocks'),
      ),
      (
        'variables after the end of the file',
        changed(file, 24, be32(file.length)),
        damaged('the variables'),
      ),
      (
        'variables inside a block',
        changed(file, 24, be32(first)),
        damaged('the variables'),
      ),
      (
        'variables of one byte less',
        changed(file, 28, be32(116)),
        damaged('the variables'),
      ),
      (
        'variables of one byte more',
        changed(file, 28, be32(118)),
        damaged('the variables'),
      ),
      for (final at in [32, 511])
        (
          'a byte in the header at $at',
          changed(file, at, [1]),
          damaged('zero'),
        ),

      // The block table.
      (
        'a table of 255 pairs',
        changed(file, tableOffset, be32(255)),
        damaged('255 pairs'),
      ),
      ('a block 0', changed(file, pairAt(0) + 3, [16]), damaged('block 0')),
      (
        'an empty block',
        changed(file, pairAt(1) + 4, be32(0)),
        damaged('block 1 is empty'),
      ),
      (
        'a block after the last',
        changed(file, pairAt(255) + 7, [1]),
        damaged('block 255'),
      ),
      for (final at in [pairAt(256), file.length - 1])
        (
          'a byte after the pairs at $at',
          changed(file, at, [1]),
          damaged('zero'),
        ),
      (
        'a block that starts after the end of the file',
        changed(file, pairAt(1), be32(file.length + 16)),
        damaged('block 1'),
      ),
      (
        'a block that ends after the end of the file',
        changed(file, pairAt(1) + 4, be32(file.length)),
        damaged('block 1'),
      ),
      (
        'a block that runs into the next',
        changed(file, pairAt(1) + 4, be32(firstLength + 13)),
        damaged('overlap'),
      ),
      (
        'a block that starts in the header',
        changed(file, pairAt(1), be32(first - 16)),
        damaged('overlap'),
      ),
      (
        'a byte between two blocks',
        changed(file, first + firstLength, [1]),
        damaged('zero'),
      ),
      (
        'blocks at multiples of 8',
        smallCatalog().build(alignment: 8),
        unsupported('multiple of 16'),
      ),

      // The variables.
      (
        'six variables',
        changed(file, variablesOffset, be32(6)),
        unsupported('6 variables'),
      ),
      (
        'an eighth variable',
        smallCatalog().build(
          unused: [
            [1],
          ],
          moreVariables: [('EXTERNALKEYS', blockCount + 1)],
        ),
        unsupported('8 variables'),
      ),
      (
        'another name for a variable',
        changed(file, variablesOffset + 4 + 5, 'CARHEADEX'.codeUnits),
        unsupported('CARHEADEX'),
      ),
      for (final number in [0, blockCount + 1])
        (
          'a variable that is block $number',
          changed(file, variablesOffset + 4, be32(number)),
          damaged('CARHEADER is block $number'),
        ),

      // What the blocks are for.
      (
        'a block that nothing uses',
        smallCatalog().build(
          unused: [
            [1],
          ],
        ),
        damaged('block ${blockCount + 1} is not used'),
      ),
      (
        'a block that is used twice',
        changed(file, variablesOffset + 4, be32(2)),
        damaged('block 2 is used twice'),
      ),
    ]) {
      test(what, () => expect(() => readAssetsCar(bytes), error));
    }

    // Section 3: 49 colour sets take 258 blocks, whose table has 264 pairs.
    test('a file of more than 255 blocks is read', () {
      final names = [for (var i = 10; i < 59; i++) 'c$i'];
      final file = colours(names).build();
      expect(CarParts(file).blockCount, 258);
      expect(ByteData.sublistView(file).getUint32(20), 2136);
      expect([for (final a in readAssetsCar(file).assets) a.name], names);
      expect(
        () =>
            readAssetsCar(changed(file, CarParts(file).tableOffset, be32(256))),
        damaged('256 pairs'),
      );
    });

    test('blocks may lie in the file in any order', () {
      final backwards = smallCatalog().build(backwards: true);
      expect(CarParts(backwards).pair(1).$1, greaterThan(first));
      final [demo, ...] = readAssetsCar(backwards).assets;
      expect((demo.renditions.single as CarBitmap).fileName, 'light@2x.png');
    });
  });

  group('a tree:', () {
    final small = SmallFile();
    Uint8List head(String name, int at, List<int> change) =>
        small.inBlock(small.numberOf(name), at, change);
    Uint8List leaf(String name, int at, List<int> change) =>
        small.inBlock(small.leafOf(name), at, change);
    final facets = small.parts.leaf('FACETKEYS');

    for (final (what, bytes, error) in [
      // The tree's own block of 29 bytes.
      (
        'another start',
        head('FACETKEYS', 0, [0]),
        damaged('FACETKEYS: no tree'),
      ),
      (
        'another number at 4',
        head('FACETKEYS', 4, be32(2)),
        unsupported('FACETKEYS: 2 at offset 4'),
      ),
      (
        'a root that is no block',
        head('FACETKEYS', 8, be32(0)),
        damaged('the root of FACETKEYS is block 0'),
      ),
      (
        'another node size',
        head('FACETKEYS', 12, be32(1024)),
        unsupported('FACETKEYS: 1024 at offset 12'),
      ),
      (
        'another node size for numbers',
        head('BITMAPKEYS', 12, be32(4096)),
        unsupported('BITMAPKEYS: 4096 at offset 12'),
      ),
      (
        'one entry more than its leaf has',
        head('FACETKEYS', 16, be32(4)),
        damaged('FACETKEYS: 4 entries, and its leaf has 3'),
      ),
      (
        'numbers for keys',
        head('FACETKEYS', 20, [1]),
        unsupported('FACETKEYS: keys of the form 1'),
      ),
      (
        'blocks for keys in BITMAPKEYS',
        head('BITMAPKEYS', 20, [0]),
        unsupported('BITMAPKEYS: keys of the form 0'),
      ),
      (
        'one key length, where they differ',
        head('FACETKEYS', 21, be32(9)),
        damaged('FACETKEYS: a key length of 9'),
      ),
      (
        'no key length, where there is one',
        head('RENDITIONS', 21, be32(0xFFFFFFFF)),
        damaged('RENDITIONS: a key length of 4294967295'),
      ),
      (
        'another key length than the keys have',
        head('RENDITIONS', 21, be32(18)),
        damaged('RENDITIONS: a key length of 18'),
      ),
      (
        'a key length for numbers',
        head('BITMAPKEYS', 21, be32(4)),
        damaged('BITMAPKEYS: a key length of 4'),
      ),
      (
        'another number at 25',
        head('FACETKEYS', 25, be32(1)),
        unsupported('FACETKEYS: 1 at offset 25'),
      ),
      (
        'a block of 28 bytes',
        small.resized(small.numberOf('FACETKEYS'), 28),
        damaged('FACETKEYS: cut short'),
      ),
      (
        'a block of 30 bytes',
        small.resized(small.numberOf('FACETKEYS'), 30),
        damaged('FACETKEYS: 1 bytes too many'),
      ),
      (
        'no entries',
        (smallCatalog()..facets = []).build(),
        unsupported('FACETKEYS: no entries'),
      ),

      // The leaf.
      (
        'a branch for its root',
        leaf('RENDITIONS', 0, be16(0)),
        unsupported('RENDITIONS: more than one node'),
      ),
      (
        'a node of another kind',
        leaf('RENDITIONS', 0, be16(2)),
        damaged('RENDITIONS: a node of kind 2'),
      ),
      (
        'a leaf of one entry less',
        leaf('RENDITIONS', 2, be16(3)),
        damaged('RENDITIONS: 4 entries, and its leaf has 3'),
      ),
      for (final at in [4, 8])
        (
          'a link to another leaf at $at',
          leaf('RENDITIONS', at, be32(5)),
          damaged('RENDITIONS: a link'),
        ),
      (
        'a number after the entries',
        leaf('RENDITIONS', 12 + 4 * 8, be32(1)),
        damaged('zero'),
      ),
      (
        'a second copy of a key that differs',
        leaf('RENDITIONS', 12 + 4 * 8 + 4 + 3 * 16 + 8, [9]),
        damaged('RENDITIONS: the second copy of a key'),
      ),
      for (final (name, last) in [
        ('RENDITIONS', 4096 + 4 * 16 - 1),
        ('FACETKEYS', 4096 - 1),
        ('BITMAPKEYS', 1024 - 1),
      ])
        ('a byte at the end of $name', leaf(name, last, [1]), damaged('zero')),
      for (final length in [4096 + 14, 4096 + 16])
        (
          'a leaf of $length bytes for one key of 15',
          small.resized(small.leafOf('APPEARANCEKEYS'), length),
          damaged('APPEARANCEKEYS: a leaf of $length bytes, not 4111'),
        ),
      (
        'entries in another order',
        leaf('FACETKEYS', 12, [
          ...facets.sublist(20, 28), ...facets.sublist(12, 20), //
        ]),
        damaged('FACETKEYS: its keys are not in order'),
      ),
      (
        'numbers in another order',
        leaf('BITMAPKEYS', 16, be32(996)),
        damaged('BITMAPKEYS: its keys are not in order'),
      ),
      (
        'one key twice',
        leaf('BITMAPKEYS', 16, be32(995)),
        damaged('BITMAPKEYS: its keys are not in order'),
      ),
      // Section 3: the shorter comes first when one name starts another.
      (
        'a name before the shorter one that starts it',
        colours(['LogoDark', 'Logo']).build(),
        damaged('FACETKEYS: its keys are not in order'),
      ),
    ]) {
      test(what, () => expect(() => readAssetsCar(bytes), error));
    }

    test('of names where one starts another has the shorter first', () {
      const names = ['Logo', 'LogoDark', 'Mark', 'MarkDark'];
      final car = readAssetsCar(colours(names).build());
      expect([for (final asset in car.assets) asset.name], names);
    });
  });

  group('the catalog blocks:', () {
    final small = SmallFile();
    Uint8List block(String name, int at, List<int> change) =>
        small.inBlock(small.numberOf(name), at, change);
    Uint8List length(String name, int length) =>
        small.resized(small.numberOf(name), length);

    /// The small file with [change] at [at] in the value of the entry [i] of the tree [name].
    Uint8List value(String name, int i, int at, List<int> change) =>
        small.inBlock(small.parts.pairs(name)[i].$2, at, change);

    for (final (what, bytes, error) in [
      // CARHEADER (section 4).
      (
        'another start of CARHEADER',
        block('CARHEADER', 0, [0]),
        damaged('CARHEADER: no RATC'),
      ),
      for (final (at, number) in [
        (4, 976), (8, 18), (12, 1), (424, 3), (428, 2), (432, 1), //
      ])
        (
          '$number in CARHEADER at $at',
          block('CARHEADER', at, le32(number)),
          unsupported('CARHEADER: $number at offset $at'),
        ),
      (
        'another number of renditions',
        block('CARHEADER', 16, le32(5)),
        damaged('CARHEADER: 5 renditions, and RENDITIONS has 4'),
      ),
      for (final at in [147, 403])
        (
          'a byte at the end of a text at $at',
          block('CARHEADER', at, [65]),
          damaged('CARHEADER: a text goes on after its NUL'),
        ),
      (
        'a text without a NUL',
        block('CARHEADER', 20, List.filled(128, 65)),
        unsupported('CARHEADER: a text without a NUL'),
      ),
      for (final byte in [10, 127, 195])
        (
          'a text with the byte $byte',
          block('CARHEADER', 20, [byte]),
          unsupported('CARHEADER: a text that is not printable ASCII'),
        ),
      for (final at in [404, 423])
        (
          'a byte in CARHEADER at $at',
          block('CARHEADER', at, [1]),
          damaged('CARHEADER: the 20 bytes'),
        ),
      (
        'a CARHEADER of 435 bytes',
        length('CARHEADER', 435),
        damaged('CARHEADER: cut short'),
      ),
      (
        'a CARHEADER of 437 bytes',
        length('CARHEADER', 437),
        damaged('CARHEADER: 1 bytes too many'),
      ),

      // EXTENDED_METADATA (section 4).
      (
        'another start of EXTENDED_METADATA',
        block('EXTENDED_METADATA', 0, [0]),
        damaged('EXTENDED_METADATA: no META'),
      ),
      (
        'a text in its first field',
        block('EXTENDED_METADATA', 4, [65]),
        unsupported('EXTENDED_METADATA: "A" in its first field'),
      ),
      (
        'another platform',
        block('EXTENDED_METADATA', 516, 'macosx'.codeUnits),
        unsupported('EXTENDED_METADATA: the platform "macosx"'),
      ),
      for (final at in [259, 515, 771, 1027])
        (
          'a byte in EXTENDED_METADATA at $at',
          block('EXTENDED_METADATA', at, [65]),
          damaged('EXTENDED_METADATA: a text goes on after its NUL'),
        ),
      (
        'an EXTENDED_METADATA of 1,029 bytes',
        length('EXTENDED_METADATA', 1029),
        damaged('EXTENDED_METADATA: 1 bytes too many'),
      ),

      // KEYFORMAT (section 5).
      (
        'another start of KEYFORMAT',
        block('KEYFORMAT', 0, [0]),
        damaged('KEYFORMAT: no tmfk'),
      ),
      (
        'another number in KEYFORMAT at 4',
        block('KEYFORMAT', 4, le32(1)),
        unsupported('KEYFORMAT: 1 at offset 4'),
      ),
      (
        'an attribute less than KEYFORMAT has',
        block('KEYFORMAT', 8, le32(7)),
        damaged('KEYFORMAT: 4 bytes too many'),
      ),
      (
        'an attribute more than KEYFORMAT has',
        block('KEYFORMAT', 8, le32(9)),
        damaged('KEYFORMAT: cut short'),
      ),
      (
        'the attribute displaygamut',
        (smallCatalog()..keyFormat = [7, 13, 12, 15, 16, 24, 17, 1, 2]).build(),
        unsupported(
          'KEYFORMAT: the attributes 7, 13, 12, 15, 16, 24, 17, 1, 2',
        ),
      ),
      (
        'the attributes in another order',
        (smallCatalog()..keyFormat = [13, 7, 12, 15, 16, 17, 1, 2]).build(),
        unsupported('KEYFORMAT: the attributes 13, 7'),
      ),

      // APPEARANCEKEYS (section 6).
      (
        'a dark appearance',
        (smallCatalog()
              ..appearances.add(('UIAppearanceDark'.codeUnits, le16(1))))
            .build(),
        unsupported('UIAppearanceDark'),
      ),
      (
        'another number for any appearance',
        value('APPEARANCEKEYS', 0, 0, le16(1)),
        unsupported('UIAppearanceAny'),
      ),
      (
        'another only appearance',
        (smallCatalog()..appearances = [('UIAppearanceAll'.codeUnits, le16(0))])
            .build(),
        unsupported('UIAppearanceAll'),
      ),
      (
        'an appearance of 4 bytes',
        (smallCatalog()..appearances = [('UIAppearanceAny'.codeUnits, le32(0))])
            .build(),
        damaged('APPEARANCEKEYS: 2 bytes too many'),
      ),

      // FACETKEYS (section 7). The first name is DemoImage.
      for (final (at, number) in [
        (0, 1), (2, 1), (4, 2), (6, 12), (8, 9), (10, 12), (14, 12), //
      ])
        (
          '$number in a facet at $at',
          value('FACETKEYS', 0, at, le16(number)),
          unsupported('the facet of "DemoImage"'),
        ),
      for (final part in [218, 182])
        (
          'a facet of the part $part',
          value('FACETKEYS', 0, 12, le16(part)),
          unsupported('"DemoImage" has the part $part'),
        ),
      (
        'the identifier 0',
        value('FACETKEYS', 0, 16, le16(0)),
        unsupported('"DemoImage" has the identifier 0'),
      ),
      (
        'two names with one identifier',
        value('FACETKEYS', 0, 16, le16(995)),
        unsupported('the identifier 995 of "LaunchBackground"'),
      ),
      (
        'a facet of 20 bytes',
        small.resized(small.parts.pairs('FACETKEYS')[0].$2, 20),
        damaged('the facet of "DemoImage": 2 bytes too many'),
      ),
      for (final byte in [9, 127, 195])
        (
          'a name with the byte $byte',
          small.inBlock(small.parts.pairs('FACETKEYS')[1].$1, 3, [byte]),
          unsupported('FACETKEYS: a name that is not printable ASCII'),
        ),

      // BITMAPKEYS (section 8). The first entry is that of Mist, 7.
      (
        'masks for a name that is not there',
        small.inBlock(small.leafOf('BITMAPKEYS'), 16, be32(8)),
        damaged('BITMAPKEYS'),
      ),
      (
        'no masks for a name',
        (smallCatalog()..bitmapKeys.removeLast()).build(),
        damaged('BITMAPKEYS'),
      ),
      (
        'masks for one name more',
        (smallCatalog()..bitmapKeys.add((30000, masks(List.filled(8, 1)))))
            .build(),
        damaged('BITMAPKEYS'),
      ),
      for (final (at, number) in [(0, 2), (4, 1)])
        (
          '$number in the masks at $at',
          value('BITMAPKEYS', 0, at, le32(number)),
          unsupported('the masks of "Mist": $number at offset $at'),
        ),
      for (final at in [8, 12, for (var i = 0; i < 8; i++) 16 + 4 * i])
        (
          'another number in the masks at $at',
          value('BITMAPKEYS', 0, at, le32(3)),
          damaged('the masks of "Mist": 3'),
        ),
      (
        'masks of 52 bytes for 8 attributes',
        (smallCatalog()
              ..bitmapKeys[0] = (
                7,
                [
                  ...masks([-1, 1, 10, 1, 1, -1, -1, -1]),
                  ...le32(-1),
                ],
              ))
            .build(),
        damaged('the masks of "Mist": 4 bytes too many'),
      ),
    ]) {
      test(what, () => expect(() => readAssetsCar(bytes), error));
    }

    test('another deployment target and other tools are reported', () {
      final car = readAssetsCar(
        block('EXTENDED_METADATA', 260, '16.4.1'.codeUnits),
      );
      expect(car.platformVersion, '16.4.1');
      final other = readAssetsCar(
        block('EXTENDED_METADATA', 772, field('winCode 1.0', 256)),
      );
      expect(other.authoringTool, 'winCode 1.0');
      expect(other.platformVersion, '15.0');
    });
  });

  // Sections 8 and 9.
  group('an app icon set with an icon for each size', () {
    CarContent flutter() => perSizeCatalog(flutterIcons, flutterSizes, 511);
    CarContent launcher() => perSizeCatalog(launcherIcons, launcherSizes, 4095);

    for (final (what, content, icons) in [
      ('Flutter\'s list', flutter(), flutterIcons),
      ('the list of flutter_launcher_icons', launcher(), launcherIcons),
    ]) {
      test('reads as its icons: $what', () {
        final set = readAssetsCar(content.build()).assets.single;
        expect((set.name, set.kind), ('AppIcon', CarKind.appIcon));
        const idioms = {
          1: CarIdiom.phone,
          2: CarIdiom.pad,
          6: CarIdiom.marketing,
        };
        expect(
          {
            for (final r in set.renditions.cast<CarBitmap>())
              (r.idiom, r.scale, r.width, r.height, r.fileName, r.pixels[0]),
          },
          {
            for (final (i, (idiom, scale, side, _, _)) in icons.indexed)
              (idioms[idiom], scale, side, side, 'icon-$i.png', i),
          },
        );
        expect(set.renditions, hasLength(icons.length));
      });
    }

    /// The place in [content] of the rendition that has [key].
    int at(CarContent content, List<int> key) => content.renditions.indexWhere(
      (r) => r.$1.join(' ') == le16s(key).join(' '),
    );
    const phone20 = [0, 0, 2, 1, 0, 1, 7, 85, 220];
    const padSizes = [0, 0, 1, 2, 0, 0, 7, 85, 218];
    const copy = [0, 0, 2, 1, 1792, 7, 7, 85, 220];
    CarContent without(List<int> key) {
      final content = flutter();
      return content..renditions.removeAt(at(content, key));
    }

    CarContent with_(List<int> key, List<int> Function(List<int> old) value) {
      final content = flutter();
      final i = at(content, key);
      final (stored, old) = content.renditions[i];
      return content..renditions[i] = (stored, value(old));
    }

    for (final (what, content, error) in [
      for (final (what, key) in [
        ('an icon', phone20),
        ('a size list', padSizes),
        ('the 180 px copy', copy),
      ])
        ('without $what', without(key), unsupported('"AppIcon"')),
      (
        'whose icon has another index',
        (() {
          final content = flutter();
          final i = at(content, copy);
          final value = content.renditions[i].$2;
          return content
            ..renditions[i] = (le16s([0, 0, 2, 1, 1792, 6, 7, 85, 220]), value);
        })(),
        unsupported('"AppIcon"'),
      ),
      (
        'whose icon has another number of pixels',
        with_(
          phone20,
          (_) => bitmap(
            'icon-0.png',
            width: 41,
            height: 40,
            scale: 200,
            payload: mlec([]),
          ),
        ),
        damaged('41 x 40 pixels'),
      ),
      (
        'whose size list has other sizes',
        with_(
          padSizes,
          (_) => sizeList('AppIcon', [
            ...[(20, 20, 1), (29, 29, 2), (40, 40, 3), (76, 76, 5)],
            (84, 84, 6),
          ]),
        ),
        unsupported('84'),
      ),
      (
        'whose size list has a size less',
        with_(
          padSizes,
          (_) => sizeList('AppIcon', [
            ...[(20, 20, 1), (29, 29, 2), (40, 40, 3), (76, 76, 5)],
          ]),
        ),
        unsupported('4'),
      ),
      (
        'whose mask of the subtype is not the one that was observed',
        flutter()
          ..bitmapKeys = [
            (7, masks([-1, 1, 14, 70, 1, 511, -1, -1, -1])),
          ],
        damaged('the masks of "AppIcon": 1 in the place of 65537'),
      ),
    ]) {
      test('is refused $what', () {
        expect(() => readAssetsCar(content.build()), error);
      });
    }
  });

  group('the keys of the renditions:', () {
    /// [content] with [key] for its rendition [i].
    Uint8List keyed(CarContent content, int i, List<int> key) =>
        (content..renditions[i] = (le16s(key), content.renditions[i].$2))
            .build();
    // The first and the last rendition of the small catalog are those of Mist, at 1x and 3x.
    Uint8List first(List<int> key) => keyed(smallCatalog(), 0, key);
    Uint8List last(List<int> key) => keyed(smallCatalog(), 3, key);
    // An app catalog whose icon has no pixels: its keys are read before them.
    CarContent app() => CarContent.app(mlec([]));

    for (final (what, bytes, error) in [
      ('dark', last([1, 0, 3, 0, 0, 7, 85, 181]), unsupported('appearance 1')),
      (
        'a localization',
        last([0, 1, 3, 0, 0, 7, 85, 181]),
        unsupported('localization 1'),
      ),
      (
        'an image at 0x',
        first([0, 0, 0, 0, 0, 7, 85, 181]),
        unsupported('scale 0'),
      ),
      (
        'an image at 4x',
        last([0, 0, 4, 0, 0, 7, 85, 181]),
        unsupported('scale 4'),
      ),
      (
        'an image for the phone',
        last([0, 0, 3, 1, 0, 7, 85, 181]),
        unsupported('"Mist": the idiom 1'),
      ),
      (
        'a subtype',
        last([0, 0, 3, 0, 1792, 7, 85, 181]),
        unsupported('subtype 1792'),
      ),
      ('an atlas', last([0, 0, 3, 0, 0, 0, 9, 181]), unsupported('element 9')),
      (
        'an identifier of no name',
        last([0, 0, 3, 0, 0, 8, 85, 181]),
        damaged('the identifier 8 is no name'),
      ),
      (
        'a part that is not known',
        last([0, 0, 3, 0, 0, 7, 85, 182]),
        unsupported('"Mist": the part 182'),
      ),
      for (final part in [217, 218, 220])
        (
          'the part $part for an image',
          last([0, 0, 3, 0, 0, 7, 85, part]),
          damaged('"Mist": the part $part'),
        ),
      (
        'a colour at 2x',
        keyed(colours(['Sky']), 0, [0, 0, 2, 0, 0, 1, 85, 217]),
        unsupported('"Sky": the scale 2'),
      ),
      (
        'a colour for the pad',
        keyed(colours(['Sky']), 0, [0, 0, 1, 2, 0, 1, 85, 217]),
        unsupported('"Sky": the idiom 2'),
      ),
      (
        'an image for a colour',
        keyed(colours(['Sky']), 0, [0, 0, 1, 0, 0, 1, 85, 181]),
        damaged('"Sky": the part 181'),
      ),
      (
        'nothing for a name',
        (colours(['Sea', 'Sky'])..renditions.removeLast()).build(),
        damaged('nothing is stored for "Sky"'),
      ),
      for (final (what, i, key, error) in [
        (
          'an icon at 2x',
          4,
          [0, 0, 2, 2, 0, 1, 6849, 85, 220],
          unsupported('"AppIcon": the scale 2'),
        ),
        (
          'a marketing icon',
          4,
          [0, 0, 1, 6, 0, 1, 6849, 85, 220],
          unsupported('"AppIcon": the idiom 6'),
        ),
        (
          'an icon of the index 2',
          4,
          [0, 0, 1, 2, 0, 2, 6849, 85, 220],
          unsupported('"AppIcon": the dimension2 2'),
        ),
        (
          'an icon of the index 0',
          3,
          [0, 0, 1, 2, 0, 0, 6849, 85, 220],
          unsupported('"AppIcon": the dimension2 0'),
        ),
        (
          'a size list of the index 1',
          4,
          [0, 0, 1, 2, 0, 1, 6849, 85, 218],
          unsupported('"AppIcon": the dimension2 1'),
        ),
        (
          'an icon without an idiom',
          1,
          [0, 0, 1, 0, 0, 1, 6849, 85, 220],
          unsupported('"AppIcon": the idiom 0'),
        ),
        (
          'a colour of an index',
          0,
          [0, 0, 1, 0, 0, 1, 995, 85, 217],
          unsupported('"LaunchBackground": the dimension2 1'),
        ),
      ])
        (what, keyed(app(), i, key), error),
      for (final (what, i) in [('a size list', 3), ('an icon', 4)])
        (
          'the pad without $what',
          (app()..renditions.removeAt(i)).build(),
          unsupported('"AppIcon": for the pad'),
        ),
      (
        'dimension2 without an app icon',
        (app()
              ..renditions.removeRange(1, 5)
              ..facets.removeAt(0)
              ..bitmapKeys.removeAt(1))
            .build(),
        unsupported('dimension2'),
      ),
      (
        'an app icon without dimension2',
        (app()
              ..keyFormat.remove(9)
              ..renditions = [
                for (final (key, value) in app().renditions)
                  ([...key.sublist(0, 10), ...key.sublist(12)], value),
              ])
            .build(),
        unsupported('dimension2'),
      ),
      (
        'keys of 18 bytes for 8 attributes',
        (smallCatalog()
              ..renditions = [
                for (final (key, value) in smallCatalog().renditions)
                  ([...key, 0, 0], value),
              ])
            .build(),
        damaged('a key of RENDITIONS: 2 bytes too many'),
      ),
    ]) {
      test(what, () => expect(() => readAssetsCar(bytes), error));
    }

    test('an icon for the phone alone, or for the pad alone, is read', () {
      final [phone, _] = readAssetsCar(phoneCatalog().build()).assets;
      expect(phone.renditions.single.idiom, CarIdiom.phone);
      final [pad, _] = readAssetsCar(
        (CarContent.app(iconPayload())
              ..renditions.removeRange(1, 3)
              ..bitmapKeys[1] = (6849, masks([-1, 1, 2, 4, 1, 3, -1, -1, -1])))
            .build(),
      ).assets;
      expect(pad.renditions.single.idiom, CarIdiom.pad);
    });
  });

  group('a rendition:', () {
    final small = SmallFile();

    /// The small file with [change] at [at] in its rendition [i]: 0 Mist at 1x, 1 the colour, 2 DemoImage, 3 Mist at 3x.
    Uint8List at(int i, int at, List<int> change) =>
        small.inBlock(small.parts.pairs('RENDITIONS')[i].$2, at, change);
    int lengthOf(int i) =>
        small.parts.pair(small.parts.pairs('RENDITIONS')[i].$2).$2;

    /// The small catalog with the rendition [value] for DemoImage.
    Uint8List demo(List<int> value) =>
        (smallCatalog()
              ..renditions[2] = (smallCatalog().renditions[2].$1, value))
            .build();

    /// DemoImage as [width] x [height] pixels at 2x, in [chunks] of rows that are padded already.
    Uint8List demoOf(
      int width,
      int height,
      List<List<int>> chunks, {
      int flags = 1,
    }) => demo(
      bitmap(
        'demo.png',
        width: width,
        height: height,
        flags: 16,
        scale: 200,
        rowLength: (4 * width + 31) ~/ 32 * 32,
        payload: mlec(chunks, flags: flags),
      ),
    );
    List<int> padded(List<int> row) => [...row, ...zeros(-row.length % 32)];

    /// DemoImage as [width] x [height] grey pixels at 2x, whose payload is all of [payload].
    Uint8List greyOf(int width, int height, List<int> payload) => demo(
      bitmap(
        'demo.png',
        width: width,
        height: height,
        flags: 16,
        scale: 200,
        pixelFormat: ' 8AG',
        colourSpace: 2,
        rowLength: (2 * width + 31) ~/ 32 * 32,
        payload: payload,
      ),
    );

    /// DemoImage as one ARGB pixel, whose payload is all of [payload].
    Uint8List pixelOf(List<int> payload) => demo(
      bitmap(
        'demo.png',
        width: 1,
        height: 1,
        flags: 16,
        scale: 200,
        rowLength: 32,
        payload: payload,
      ),
    );
    final clearPixel = uncompressedStream(padded([1, 2, 3, 4]));

    /// An app catalog with [change] at [at] in the phone's size list, before any pixel is read.
    Uint8List sizes(int at, List<int> change) {
      final app = CarContent.app(mlec([]));
      final (key, value) = app.renditions[1];
      app.renditions[1] = (key, [...value]..setAll(at, change));
      return app.build();
    }

    const demoImage = 'a rendition of "DemoImage"';
    for (final (what, bytes, error) in [
      // The header.
      ('another start', at(2, 0, [0]), damaged('$demoImage: no ISTC')),
      for (final (offset, number) in [
        (4, 2), (8, 0), (8, 17), (32, 1), (172, 2), (176, 1), //
      ])
        (
          '$number in the header at $offset',
          at(2, offset, le32(number)),
          unsupported('$demoImage: $number at offset $offset'),
        ),
      ('no width', at(2, 12, le32(0)), damaged('$demoImage: 0 x 2 pixels')),
      ('no height', at(2, 16, le32(0)), damaged('$demoImage: 10 x 0 pixels')),
      for (final (width, height) in [
        (8001, 8000), (0xFFFFFFFF, 0xFFFFFFFF), (64000001, 1), //
      ])
        (
          '$width x $height pixels',
          at(2, 12, le32s([width, height])),
          unsupported('$demoImage: $width x $height pixels'),
        ),
      ('another width', at(2, 12, le32(9)), damaged('TLVs of "DemoImage"')),
      ('another height', at(2, 16, le32(3)), damaged('TLVs of "DemoImage"')),
      (
        'another scale than its key has',
        at(2, 20, le32(100)),
        damaged('$demoImage: 100 for the scale 2'),
      ),
      for (final (format, space, shown) in [
        ('WBGR', 4, 'RGBW'),
        ('BGRA', 2, 'ARGB'),
        (' 8AG', 1, 'GA8 '),
        ('BGRA', 4, 'ARGB'),
      ])
        (
          'the pixel format "$shown" in the colour space $space',
          at(2, 24, [...format.codeUnits, ...le32(space)]),
          unsupported('$demoImage: the pixel format "$shown" in the colour'),
        ),
      for (final layout in [1003, 1004, 1009, 13])
        (
          'the layout $layout',
          at(2, 36, le32(layout)),
          unsupported('$demoImage: the layout $layout'),
        ),
      (
        'a byte after the file\'s name',
        at(2, 167, [1]),
        damaged('$demoImage: a text goes on'),
      ),
      (
        'another length of the TLVs',
        at(2, 168, le32(100)),
        damaged('$demoImage: 100 bytes of TLVs'),
      ),
      (
        'another length of the payload',
        at(2, 180, le32(lengthOf(2))),
        damaged('$demoImage: 104 bytes of TLVs'),
      ),
      (
        'TLVs that go on in the payload',
        demo([
          ...smallCatalog().renditions[2].$2.sublist(0, 168),
          ...le32s([108, 1, 0, lengthOf(2) - 184 - 108]),
          ...smallCatalog().renditions[2].$2.sublist(184),
        ]),
        damaged('the TLVs of "DemoImage": 4 bytes too many'),
      ),
      (
        'a rendition of 180 bytes',
        demo(zeros(180)..setAll(0, 'ISTC'.codeUnits)),
        unsupported('$demoImage: 0 at offset 4'),
      ),

      // The TLVs. Those of a bitmap start at 184, 212, 248, 264 and 276.
      (
        'a link into an atlas',
        at(2, 248, le32(1010)),
        unsupported('the TLV 1010 in the place of 1004'),
      ),
      for (final (offset, type) in [
        (184, 1001), (212, 1003), (248, 1004), (264, 1006), (276, 1007), //
      ])
        (
          'another length of the TLV $type',
          at(2, offset + 4, le32(12)),
          unsupported('the TLV $type of 12 bytes'),
        ),
      for (final offset in [
        ...[192, 196, 200], // 1001: 1, 0, 0
        ...[220, 224, 228, 232, 236], // 1003: 1, 0, 0, 0, 0
        ...[256, 260], // 1004: 0, 1.0
        284, // 1007: the row's length
      ])
        (
          'another number in the TLVs at $offset',
          at(2, offset, le32(96)),
          unsupported('the TLVs of "DemoImage": 96 at offset ${offset - 184}'),
        ),
      for (final offset in [204, 208, 240, 244])
        (
          'another size in the TLVs at $offset',
          at(2, offset, le32(96)),
          damaged('the TLVs of "DemoImage": 96 at offset ${offset - 184}'),
        ),
      (
        'an orientation',
        at(2, 272, le32(6)),
        unsupported('the TLVs of "DemoImage": 6 at offset 88'),
      ),

      // The payload of a bitmap starts at 288, and its first chunk at 304.
      ('another payload', at(2, 288, [0]), damaged('"DemoImage": no MLEC')),
      for (final flags in [4, 5, 8])
        (
          'the payload flags $flags',
          at(2, 292, le32(flags)),
          unsupported('"DemoImage": the flags $flags'),
        ),
      for (final compression in [1, 11])
        (
          'the compression $compression',
          at(2, 296, le32(compression)),
          unsupported('"DemoImage": the compression $compression'),
        ),
      // A body without chunks (section 10), whose length is where the number of chunks would be.
      (
        'chunks without their flag',
        at(2, 292, le32(0)),
        damaged('"DemoImage": a body of 2 bytes, where'),
      ),
      (
        'a stream that is longer than the body',
        pixelOf(mlecWhole(clearPixel)..[12] += 1),
        damaged('"DemoImage": a body of ${clearPixel.length + 1} bytes'),
      ),
      (
        'a byte after the one stream',
        pixelOf([...mlecWhole(clearPixel), 0]),
        damaged('"DemoImage": a body of ${clearPixel.length} bytes'),
      ),
      (
        'one stream of too few rows',
        pixelOf(mlecWhole(uncompressedStream(zeros(16)))),
        damaged('"DemoImage": 16 bytes for 1 rows of 32'),
      ),
      (
        'one stream of too many rows',
        pixelOf(mlecWhole(uncompressedStream(zeros(64)))),
        damaged('more than 32 bytes'),
      ),
      // A body without compression was observed in one form only: grey with transparency, without chunks.
      (
        'colour without compression',
        pixelOf(mlecWhole(padded([1, 2, 3, 4]), compression: 0)),
        unsupported('"DemoImage": the compression 0'),
      ),
      (
        'opaque grey without compression',
        greyOf(1, 1, mlecWhole(padded([9, 255]), compression: 0, flags: 2)),
        unsupported('"DemoImage": the compression 0'),
      ),
      (
        'chunks without compression',
        greyOf(
          1,
          1,
          mlec(
            [
              padded([9, 9]),
            ],
            compression: 0,
            flags: 1,
          ),
        ),
        unsupported('"DemoImage": the compression 0'),
      ),
      (
        'too few bytes without compression',
        greyOf(1, 2, mlecWhole(padded([9, 9]), compression: 0)),
        damaged('"DemoImage": 32 bytes for 2 rows of 32'),
      ),
      (
        'a byte in the padding without compression',
        greyOf(1, 1, mlecWhole(padded([9, 9, 1]), compression: 0)),
        damaged('"DemoImage": the padding of row 0'),
      ),
      (
        'one chunk less',
        at(2, 300, le32(1)),
        damaged('"DemoImage": 1 of 2 rows'),
      ),
      (
        'one chunk more',
        at(2, 300, le32(3)),
        damaged('"DemoImage": cut short'),
      ),
      ('another chunk', at(2, 304, [0]), damaged('"DemoImage": no KCBC')),
      for (final offset in [308, 312])
        (
          'another number in a chunk at $offset',
          at(2, offset, le32(1)),
          unsupported('"DemoImage": 1 at offset ${offset - 288}'),
        ),
      (
        'a chunk of no rows',
        at(2, 316, le32(0)),
        damaged('"DemoImage": a chunk of 0 rows, where 2 are left'),
      ),
      (
        'a chunk of more rows than the image has',
        at(2, 316, le32(3)),
        damaged('"DemoImage": a chunk of 3 rows, where 2 are left'),
      ),
      (
        'a chunk of more rows than its stream holds',
        at(2, 316, le32(2)),
        damaged('"DemoImage": 64 bytes for 2 rows'),
      ),
      (
        'a chunk of fewer rows than its stream holds',
        demoOf(8, 2, [uncompressedChunk(1, List.filled(64, 9))]),
        damaged('more than 32 bytes'),
      ),
      (
        'a chunk of more rows than the chunks before it leave',
        demoOf(8, 2, [
          uncompressedChunk(1, List.filled(32, 9)),
          uncompressedChunk(2, List.filled(64, 9)),
        ]),
        damaged('"DemoImage": a chunk of 2 rows, where 1 are left'),
      ),
      (
        'a stream that ends early',
        at(2, 320, le32(12 + 64 - 1)),
        throwsFormatException,
      ),
      ('a stream that is none', at(2, 324, [0]), throwsFormatException),
      (
        'a byte in the padding of a row',
        at(2, 332 + 40, [1]),
        damaged('"DemoImage": the padding of row 0'),
      ),
      (
        'a byte after the last chunk',
        demo([
          ...smallCatalog().renditions[2].$2.sublist(0, 180),
          ...le32(lengthOf(2) - 288 + 1),
          ...smallCatalog().renditions[2].$2.sublist(184),
          0,
        ]),
        damaged('"DemoImage": 1 bytes too many'),
      ),
      (
        'a colour above its alpha',
        demoOf(1, 1, [
          uncompressedChunk(1, padded([10, 11, 12, 11])),
        ]),
        damaged('"DemoImage": a colour above its alpha'),
      ),
      (
        'a grey above its alpha',
        at(0, 332, [21, 20]),
        damaged('"Mist": a colour above its alpha'),
      ),
      (
        'an opaque flag over clear pixels',
        demoOf(2, 1, flags: 3, [
          uncompressedChunk(1, padded([1, 2, 3, 255, 1, 2, 3, 254])),
        ]),
        damaged('"DemoImage": it is called opaque'),
      ),
      (
        'solid pixels without the opaque flag',
        demoOf(2, 1, [
          uncompressedChunk(1, padded([1, 2, 3, 255, 1, 2, 3, 255])),
        ]),
        damaged('"DemoImage": it is not called opaque'),
      ),
      (
        'an opaque flag over clear grey pixels',
        at(0, 292, le32(3)),
        damaged('"Mist": it is called opaque'),
      ),

      // A colour. Its TLVs start at 184 and 200, and its payload at 212.
      (
        'a colour with flags',
        at(1, 8, le32(16)),
        unsupported('16 at offset 8'),
      ),
      for (final offset in [12, 16, 20, 24, 28])
        (
          'a number in the header of a colour at $offset',
          at(1, offset, le32(1)),
          unsupported('"LaunchBackground": 1 at offset $offset'),
        ),
      (
        'a bitmap for a colour',
        at(1, 36, le32(12)),
        unsupported('"LaunchBackground": the layout 12'),
      ),
      (
        'another name in a colour',
        at(1, 40, [65]),
        damaged('"LaunchBackground": the name "AaunchBackground"'),
      ),
      for (final offset in [192, 196, 208])
        (
          'another number in the TLVs of a colour at $offset',
          at(1, offset, le32(2)),
          unsupported('the TLVs of "LaunchBackground": 2 at'),
        ),
      ('another colour', at(1, 212, [0]), damaged('no RLOC')),
      for (final offset in [216, 220, 224])
        (
          'another number in a colour at $offset',
          at(1, offset, le32(3)),
          unsupported('the payload of "LaunchBackground": 3 at'),
        ),
      // Section 10: a whole number is divided by 255, and not multiplied by 1 / 255, which gives another number for 33.
      for (final component in [
        ...[0.3, 33 * (1 / 255), 33.5 / 255, 256 / 255, -1 / 255],
        ...[double.nan, double.infinity],
      ])
        (
          'the component $component',
          at(1, 228, f64(component)),
          damaged('the payload of "LaunchBackground": $component'),
        ),
      (
        'an alpha that is a whole number divided by 255',
        at(1, 252, f64(33 / 255)),
        damaged('the payload of "LaunchBackground": ${33 / 255}'),
      ),

      // A size list has the TLVs of a colour, and its payload at 212 too.
      ('another size list', sizes(212, [0]), damaged('no SISM')),
      for (final (offset, number) in [
        (216, 2), (220, 2), (224, 60), (228, 60), (232, 2), //
      ])
        (
          'another number in a size list at $offset',
          sizes(offset, le32(number)),
          unsupported('the payload of "AppIcon": $number at'),
        ),
      (
        'another name in a size list',
        sizes(40, [66]),
        damaged('"AppIcon": the name "BppIcon"'),
      ),
      (
        'an icon of another size than its size list has',
        (CarContent.app(mlec([]))
              ..renditions[2] = (
                CarContent.app(mlec([])).renditions[2].$1,
                bitmap('i.png', width: 1024, height: 512, payload: mlec([])),
              ))
            .build(),
        damaged('"AppIcon": 1024 x 512 pixels'),
      ),
    ]) {
      test(what, () => expect(() => readAssetsCar(bytes), error));
    }

    test('of other colours than those from 0 to 1 is reported as it is', () {
      final car = readAssetsCar(at(1, 228, [...f64(-0.5), ...f64(1.25)]));
      final colour = car.assets[1].renditions.single as CarColour;
      expect((colour.red, colour.green), (-0.5, 1.25));
    });

    // Section 10, "As a whole number": the quotient, which is not rounded to float32.
    test('of a colour that is a whole number ÷ 255 is reported as it is', () {
      for (var number = 0; number <= 255; number++) {
        final car = readAssetsCar(at(1, 228, f64(number / 255)));
        final colour = car.assets[1].renditions.single as CarColour;
        expect(colour.red, number / 255);
      }
    });

    test('is read from one stream without chunks', () {
      for (final (alpha, flags) in [(4, 0), (255, 2)]) {
        final stream = uncompressedStream(padded([1, 2, 3, alpha]));
        final car = readAssetsCar(pixelOf(mlecWhole(stream, flags: flags)));
        final read = car.assets.first.renditions.single as CarBitmap;
        expect(read.opaque, alpha == 255);
        expect(read.pixels, [1, 2, 3, alpha]);
      }
    });

    // The one image that was observed so: grey with transparency, 29 x 29.
    test('is read without compression', () {
      final rows = [
        for (var y = 0; y < 29; y++)
          padded([
            for (var x = 0; x < 29; x++) ...[y, 100 + x],
          ]),
      ];
      expect(rows.first, hasLength(64));
      final car = readAssetsCar(
        greyOf(
          29,
          29,
          mlecWhole(rows.expand((r) => r).toList(), compression: 0),
        ),
      );
      final read = car.assets.first.renditions.single as CarBitmap;
      expect((read.grey, read.opaque), (true, false));
      expect(read.pixels, [
        for (var y = 0; y < 29; y++)
          for (var x = 0; x < 29; x++) ...[y, 100 + x],
      ]);
    });

    test('of opaque grey has 2 bytes a pixel, in chunks or not', () {
      final row = padded([0, 255, 128, 255, 255, 255]);
      for (final payload in [
        mlecWhole(uncompressedStream([...row, ...row]), flags: 2),
        mlec([uncompressedChunk(1, row), uncompressedChunk(1, row)], flags: 3),
      ]) {
        final car = readAssetsCar(greyOf(3, 2, payload));
        final read = car.assets.first.renditions.single as CarBitmap;
        expect((read.grey, read.opaque), (true, true));
        expect(read.pixels, [
          ...[0, 255, 128, 255, 255, 255], ...[0, 255, 128, 255, 255, 255], //
        ]);
      }
    });

    // Section 10, header offset 40: the field holds the first 127 bytes, and the facet's key all of them (section 7).
    test('of a long name has its first 127 bytes', () {
      final name = 'n' * 130;
      expect(readAssetsCar(colours([name]).build()).assets.single.name, name);
      final other = colours([name]);
      other.renditions[0] = (
        other.renditions[0].$1,
        colour('n' * 126, [0, 0, 0, 1]),
      );
      expect(
        () => readAssetsCar(other.build()),
        damaged('the name "${'n' * 126}"'),
      );
    });

    test('may be cut into chunks in any way', () {
      final rows = [
        for (var y = 0; y < 64; y++) padded([y, y, y, 255]),
      ];
      for (final cut in [
        [64],
        [32, 32],
        [1, 60, 3],
      ]) {
        final chunks = <List<int>>[];
        var y = 0;
        for (final count in cut) {
          chunks.add(
            uncompressedChunk(
              count,
              rows.skip(y).take(count).expand((r) => r).toList(),
            ),
          );
          y += count;
        }
        final car = readAssetsCar(demoOf(1, 64, chunks, flags: 3));
        final read = car.assets.first.renditions.single as CarBitmap;
        expect(read.opaque, isTrue);
        expect(read.pixels, [
          for (var y = 0; y < 64; y++) ...[y, y, y, 255],
        ]);
      }
    });
  });
}

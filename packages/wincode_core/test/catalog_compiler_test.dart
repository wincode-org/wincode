// The catalog compiler (ADR-0018, work order step 5) at its one entry point, on folders made in a temporary folder. What is
// in scope, and what comes out, is docs/formats/assets-car.md, sections 1, 2 and 13: the numbers here are written down
// from it. An Assets.car is read with readAssetsCar, which has its own tests against the spec.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import 'car_builder.dart' as car;
import 'png_builder.dart';

/// The `info` of the closed list, with what is beside it in a `Contents.json`.
Map<String, Object?> contents([Map<String, Object?> more = const {}]) => {
  ...more,
  'info': {'author': 'xcode', 'version': 1},
};

/// The `Contents.json` of a colour set, whose components are as given.
Map<String, Object?> colourSet(
  String red,
  String green,
  String blue, [
  String alpha = '1.000',
]) => contents({
  'colors': [
    {
      'idiom': 'universal',
      'color': {
        'color-space': 'srgb',
        'components': {
          'red': red,
          'green': green,
          'blue': blue,
          'alpha': alpha,
        },
      },
    },
  ],
});

/// The `Contents.json` of an image set, with the file name of each scale, or null for an empty slot.
Map<String, Object?> imageSet(Map<String, String?> slots) => contents({
  'images': [
    for (final MapEntry(key: scale, value: file) in slots.entries)
      {'filename': ?file, 'idiom': 'universal', 'scale': scale},
  ],
});

/// The `Contents.json` of a single-size app icon set.
Map<String, Object?> iconSet(String? file) => contents({
  'images': [
    {
      'filename': ?file,
      'idiom': 'universal',
      'platform': 'ios',
      'size': '1024x1024',
    },
  ],
});

/// The entries of a per-size app icon set, from the tables of section 1: idiom, size, scale, the pixels of a side, and the
/// index.
typedef IconEntries = List<(String, String, String, int, int)>;

/// The 19 that Flutter 3.47.5 writes.
const IconEntries flutterIcons = [
  ('iphone', '20x20', '2x', 40, 1),
  ('iphone', '20x20', '3x', 60, 1),
  ('iphone', '29x29', '1x', 29, 2),
  ('iphone', '29x29', '2x', 58, 2),
  ('iphone', '29x29', '3x', 87, 2),
  ('iphone', '40x40', '2x', 80, 3),
  ('iphone', '40x40', '3x', 120, 3),
  ('iphone', '60x60', '2x', 120, 4),
  ('iphone', '60x60', '3x', 180, 4),
  ('ipad', '20x20', '1x', 20, 1),
  ('ipad', '20x20', '2x', 40, 1),
  ('ipad', '29x29', '1x', 29, 2),
  ('ipad', '29x29', '2x', 58, 2),
  ('ipad', '40x40', '1x', 40, 3),
  ('ipad', '40x40', '2x', 80, 3),
  ('ipad', '76x76', '1x', 76, 5),
  ('ipad', '76x76', '2x', 152, 5),
  ('ipad', '83.5x83.5', '2x', 167, 6),
  ('ios-marketing', '1024x1024', '1x', 1024, 8),
];

/// The 25 that flutter_launcher_icons 0.14.4 writes.
const IconEntries launcherIcons = [
  ('iphone', '20x20', '2x', 40, 1),
  ('iphone', '20x20', '3x', 60, 1),
  ('iphone', '29x29', '1x', 29, 2),
  ('iphone', '29x29', '2x', 58, 2),
  ('iphone', '29x29', '3x', 87, 2),
  ('iphone', '40x40', '2x', 80, 3),
  ('iphone', '40x40', '3x', 120, 3),
  ('iphone', '57x57', '1x', 57, 5),
  ('iphone', '57x57', '2x', 114, 5),
  ('iphone', '60x60', '2x', 120, 6),
  ('iphone', '60x60', '3x', 180, 6),
  ('ipad', '20x20', '1x', 20, 1),
  ('ipad', '20x20', '2x', 40, 1),
  ('ipad', '29x29', '1x', 29, 2),
  ('ipad', '29x29', '2x', 58, 2),
  ('ipad', '40x40', '1x', 40, 3),
  ('ipad', '40x40', '2x', 80, 3),
  ('ipad', '50x50', '1x', 50, 4),
  ('ipad', '50x50', '2x', 100, 4),
  ('ipad', '72x72', '1x', 72, 7),
  ('ipad', '72x72', '2x', 144, 7),
  ('ipad', '76x76', '1x', 76, 8),
  ('ipad', '76x76', '2x', 152, 8),
  ('ipad', '83.5x83.5', '2x', 167, 9),
  ('ios-marketing', '1024x1024', '1x', 1024, 11),
];

/// What the first pixel of the file for [size] and [scale] has as its red, green and blue, so that no two files have the
/// same: a number of its own, the size in whole points and the scale.
List<int> mark(String size, String scale) => [
  200,
  double.parse(size.split('x').first).toInt() & 255,
  int.parse(scale[0]),
];

/// The per-size app icon set folder [name] with [icons], and a file for each size and scale that is named, by the name that
/// Flutter's template gives it. [change] changes its images first.
Map<String, Object> perSizeSet(
  String name, [
  void Function(List<Map<String, Object?>> images)? change,
  IconEntries icons = flutterIcons,
]) {
  final images = [
    for (final (idiom, size, scale, _, _) in icons)
      <String, Object?>{
        'size': size,
        'idiom': idiom,
        'filename': 'Icon-App-$size@$scale.png',
        'scale': scale,
      },
  ];
  change?.call(images);
  final named = {for (final image in images) image['filename']};
  return {
    '$name.appiconset/Contents.json': contents({'images': images}),
    for (final (_, size, scale, side, _) in icons)
      if (named.contains('Icon-App-$size@$scale.png'))
        '$name.appiconset/Icon-App-$size@$scale.png': pngFile([
          ihdr(side, side, 2),
          idat(Uint8List(side * (1 + 3 * side))..setAll(1, mark(size, scale))),
          chunk('IEND'),
        ]),
  };
}

/// A PNG of one RGBA pixel.
List<int> dot(int red, int green, int blue, [int alpha = 255]) =>
    buildPng(1, 1, 6, [red, green, blue, alpha]);

/// The four quarters of [icon]: top left, top right, bottom left and bottom right.
const quarters = [
  [200, 40, 90, 255],
  [70, 0, 0, 0],
  [10, 20, 30, 128],
  [255, 255, 255, 255],
];

/// The icon of 1,024 pixels, in RGBA, whose [quarters] have one colour each.
final icon = buildPng(1024, 1024, 6, [
  for (var y = 0; y < 1024; y++)
    for (var x = 0; x < 1024; x++) ...quarters[y ~/ 512 * 2 + x ~/ 512],
]);

/// Makes the catalog `Media.xcassets` with [files]: a path in it, and what the file holds: bytes, a text, or an object
/// that is written as JSON.
Directory catalogOf(Map<String, Object> files) {
  final parent = Directory.systemTemp.createTempSync('wincode_catalog_');
  addTearDown(() => parent.deleteSync(recursive: true));
  final catalog = Directory('${parent.path}/Media.xcassets')..createSync();
  files.forEach((path, content) {
    File('${catalog.path}/$path')
      ..createSync(recursive: true)
      ..writeAsBytesSync(switch (content) {
        List<int>() => content,
        String() => utf8.encode(content),
        _ => utf8.encode(jsonEncode(content)),
      });
  });
  return catalog;
}

/// Compiles [catalog] as a package's, or with [appIcon] as the app's.
CatalogResult compile(
  Directory catalog, {
  String? appIcon,
  String deploymentTarget = '15.0',
  Set<String> devices = const {'iphone', 'ipad'},
}) => compileCatalog(
  catalog,
  deploymentTarget: deploymentTarget,
  devices: devices,
  appIcon: appIcon,
  version: '1.2.3',
);

/// That the catalog is out of scope, for a reason that has the texts [reason] in their order, and that the probable
/// mistakes are those that have the texts of [mistakes], one list each.
Matcher outOfScope(
  List<String> reason, {
  List<List<String>> mistakes = const [],
  Object warnings = isEmpty,
}) => isA<CatalogOutOfScope>()
    .having((r) => r.reason, 'reason', stringContainsInOrder(reason))
    .having((r) => r.probableMistakes, 'probableMistakes', [
      for (final texts in mistakes) stringContainsInOrder(texts),
    ])
    .having((r) => r.warnings, 'warnings', warnings);

/// That the build has to stop, for a problem that has the texts [problem] in their order.
Matcher stops(List<String> problem, {List<String> fix = const []}) =>
    isA<CatalogMistake>()
        .having((r) => r.problem, 'problem', stringContainsInOrder(problem))
        .having((r) => r.fix, 'fix', stringContainsInOrder(fix));

/// A black RGB image with one pixel in colour.
List<int> blank(int width, int height) => pngFile([
  ihdr(width, height, 2),
  idat(Uint8List(height * (1 + 3 * width))..[1] = 200),
  chunk('IEND'),
]);

List<int> square(int side) => blank(side, side);

/// The warning that the app will have no icon.
final noIcon = [
  stringContainsInOrder(['AppIcon.appiconset', 'no icon']),
];

void main() {
  group('a package catalog', () {
    test('of a colour set gives an Assets.car and nothing else', () {
      final result = compile(
        catalogOf({
          'Contents.json': contents(),
          'Sky.colorset/Contents.json': colourSet('0.250', '0.500', '1.000'),
        }),
      );
      expect(result.warnings, isEmpty);
      final CompiledCatalog(:assetsCar, :iconPngs, :partialInfoPlist) =
          result as CompiledCatalog;
      final car = readAssetsCar(assetsCar!);
      expect(car.authoringTool, 'winCode 1.2.3');
      expect(car.platformVersion, '15.0');
      final CarAsset(:name, :kind, :renditions) = car.assets.single;
      expect((name, kind), ('Sky', CarKind.colour));
      final colour = renditions.single as CarColour;
      expect(
        (colour.red, colour.green, colour.blue, colour.alpha),
        (0.25, 0.5, 1.0, 1.0),
      );
      expect(iconPngs, isEmpty);
      expect(parsePlistBytes(partialInfoPlist), isEmpty);
    });

    test('of an image set stores the image of each slot that has one', () {
      final result = compile(
        catalogOf({
          'Contents.json': contents(),
          'Logo.imageset/Contents.json': imageSet({
            '3x': 'large.png',
            '1x': 'small.png',
            '2x': null,
          }),
          'Logo.imageset/small.png': dot(1, 2, 3),
          'Logo.imageset/large.png': dot(4, 5, 6),
        }),
      ) as CompiledCatalog;
      final CarAsset(:name, :kind, :renditions) = readAssetsCar(
        result.assetsCar!,
      ).assets.single;
      expect((name, kind), ('Logo', CarKind.image));
      expect(
        [
          for (final r in renditions.cast<CarBitmap>())
            (r.scale, r.fileName, r.pixels.join(' ')),
        ],
        [(1, 'small.png', '3 2 1 255'), (3, 'large.png', '6 5 4 255')],
      );
      expect(result.iconPngs, isEmpty);
      expect(parsePlistBytes(result.partialInfoPlist), isEmpty);
    });
  });

  group('the app catalog with a single-size icon', () {
    late Directory catalog;
    setUp(() {
      catalog = catalogOf({
        'Contents.json': contents(),
        'AppIcon.appiconset/Contents.json': iconSet('icon.png'),
        'AppIcon.appiconset/icon.png': icon,
        'Launch.colorset/Contents.json': colourSet('0.200', '0.400', '0.600'),
      });
    });

    test('has the icon in its Assets.car for each device', () {
      final result = compile(catalog, appIcon: 'AppIcon') as CompiledCatalog;
      expect(result.warnings, isEmpty);
      final [appIcon, launch] = readAssetsCar(result.assetsCar!).assets;
      expect((appIcon.name, appIcon.kind), ('AppIcon', CarKind.appIcon));
      expect((launch.name, launch.kind), ('Launch', CarKind.colour));
      for (final r in appIcon.renditions.cast<CarBitmap>()) {
        expect((r.fileName, r.width, r.height), ('icon.png', 1024, 1024));
      }
      expect(
        [for (final r in appIcon.renditions) r.idiom],
        [CarIdiom.phone, CarIdiom.pad],
      );
    });

    test('gives the two loose PNGs, shrunk from the icon', () {
      final result = compile(catalog, appIcon: 'AppIcon') as CompiledCatalog;
      expect(result.iconPngs.keys, [
        'AppIcon60x60@2x.png',
        'AppIcon76x76@2x~ipad.png',
      ]);
      for (final (name, side) in [
        ('AppIcon60x60@2x.png', 120),
        ('AppIcon76x76@2x~ipad.png', 152),
      ]) {
        final file = result.iconPngs[name]!;
        expect(
          [for (final (type, _) in readChunks(file)) type],
          ['IHDR', 'sRGB', 'IDAT', 'IEND'], // section 13: a plain PNG
        );
        final image = decodePng(file);
        expect((image.width, image.height), (side, side));
        // Half of either side is a whole number of pixels, so no new pixel is a mixture of two quarters.
        expect(image.rgba, [
          for (var y = 0; y < side; y++)
            for (var x = 0; x < side; x++)
              ...switch (quarters[y * 2 ~/ side * 2 + x * 2 ~/ side]) {
                [_, _, _, 0] => const [0, 0, 0, 0],
                final colour => colour,
              },
        ]);
      }
    });

    test('writes 0, 0, 0, 0 in a loose PNG where the alpha rounds to 0', () {
      // Section 13: one pixel of alpha 1 in a block of clear ones is an alpha above 0 that rounds to 0.
      final faint = buildPng(1024, 1024, 6, [
        for (var i = 0; i < 1024 * 1024; i++)
          ...(i == 0 ? const [200, 40, 90, 1] : const [70, 0, 0, 0]),
      ]);
      File('${catalog.path}/AppIcon.appiconset/icon.png')
          .writeAsBytesSync(faint);
      final result = compile(catalog, appIcon: 'AppIcon') as CompiledCatalog;
      expect(result.iconPngs, hasLength(2));
      for (final file in result.iconPngs.values) {
        expect(decodePng(file).rgba, everyElement(0));
      }
    });

    test('gives the partial Info.plist of section 2, of 713 bytes', () {
      final result = compile(catalog, appIcon: 'AppIcon') as CompiledCatalog;
      expect(result.partialInfoPlist, hasLength(713));
      expect(parsePlistBytes(result.partialInfoPlist), {
        'CFBundleIcons': {
          'CFBundlePrimaryIcon': {
            'CFBundleIconFiles': ['AppIcon60x60'],
            'CFBundleIconName': 'AppIcon',
          },
        },
        'CFBundleIcons~ipad': {
          'CFBundlePrimaryIcon': {
            'CFBundleIconFiles': ['AppIcon60x60', 'AppIcon76x76'],
            'CFBundleIconName': 'AppIcon',
          },
        },
      });
    });

    test('for the iPhone alone keeps both PNGs and loses one key', () {
      final both = compile(catalog, appIcon: 'AppIcon') as CompiledCatalog;
      final result = compile(
        catalog,
        appIcon: 'AppIcon',
        devices: {'iphone'},
      ) as CompiledCatalog;
      expect(
        [
          for (final r in readAssetsCar(
            result.assetsCar!,
          ).assets.first.renditions)
            r.idiom,
        ],
        [CarIdiom.phone],
      );
      expect(result.iconPngs, both.iconPngs);
      expect(parsePlistBytes(result.partialInfoPlist), {
        'CFBundleIcons': {
          'CFBundlePrimaryIcon': {
            'CFBundleIconFiles': ['AppIcon60x60'],
            'CFBundleIconName': 'AppIcon',
          },
        },
        'CFBundleIcons~ipad': {
          'CFBundlePrimaryIcon': {
            'CFBundleIconFiles': ['AppIcon60x60', 'AppIcon76x76'],
          },
        },
      });
    });
  });

  // Section 2, "With --target-device ipad alone": the mirror image of the iPhone alone.
  test('the app catalog for the iPad alone keeps both PNGs and loses the other key', () {
    final catalog = catalogOf({
      'AppIcon.appiconset/Contents.json': iconSet('icon.png'),
      'AppIcon.appiconset/icon.png': icon,
    });
    final both = compile(catalog, appIcon: 'AppIcon') as CompiledCatalog;
    final result = compile(
      catalog,
      appIcon: 'AppIcon',
      devices: {'ipad'},
    ) as CompiledCatalog;
    expect(
      [
        for (final r in readAssetsCar(
          result.assetsCar!,
        ).assets.single.renditions)
          r.idiom,
      ],
      [CarIdiom.pad],
    );
    expect(result.iconPngs, both.iconPngs);
    expect(parsePlistBytes(result.partialInfoPlist), {
      'CFBundleIcons': {
        'CFBundlePrimaryIcon': {
          'CFBundleIconFiles': ['AppIcon60x60'],
        },
      },
      'CFBundleIcons~ipad': {
        'CFBundlePrimaryIcon': {
          'CFBundleIconFiles': ['AppIcon60x60', 'AppIcon76x76'],
          'CFBundleIconName': 'AppIcon',
        },
      },
    });
  });

  // Section 2, "With another app icon name".
  test('another app icon name takes the place of AppIcon everywhere', () {
    final results = [
      for (final name in ['AppIcon', 'Brand Icon-2'])
        compile(
          catalogOf({
            '$name.appiconset/Contents.json': iconSet('icon.png'),
            '$name.appiconset/icon.png': icon,
          }),
          appIcon: name,
        ) as CompiledCatalog,
    ];
    final [usual, brand] = results;
    expect(readAssetsCar(brand.assetsCar!).assets.single.name, 'Brand Icon-2');
    expect(brand.iconPngs, {
      'Brand Icon-260x60@2x.png': usual.iconPngs['AppIcon60x60@2x.png'],
      'Brand Icon-276x76@2x~ipad.png':
          usual.iconPngs['AppIcon76x76@2x~ipad.png'],
    });
    expect(parsePlistBytes(brand.partialInfoPlist), {
      'CFBundleIcons': {
        'CFBundlePrimaryIcon': {
          'CFBundleIconFiles': ['Brand Icon-260x60'],
          'CFBundleIconName': 'Brand Icon-2',
        },
      },
      'CFBundleIcons~ipad': {
        'CFBundlePrimaryIcon': {
          'CFBundleIconFiles': ['Brand Icon-260x60', 'Brand Icon-276x76'],
          'CFBundleIconName': 'Brand Icon-2',
        },
      },
    });
  });

  group('a catalog with nothing to store gives no Assets.car, no PNG and an '
      'empty partial Info.plist:', () {
    final slots = imageSet({'1x': null, '2x': null, '3x': null});
    for (final (what, files, appIcon, warnings) in [
      ('an empty folder', <String, Object>{}, null, isEmpty),
      (
        'an image set that names no file',
        {'Contents.json': contents(), 'Logo.imageset/Contents.json': slots},
        null,
        isEmpty,
      ),
      (
        'an app icon set and an image set that name no file',
        {
          'Contents.json': contents(),
          'AppIcon.appiconset/Contents.json': iconSet(null),
          'Logo.imageset/Contents.json': slots,
        },
        'AppIcon',
        noIcon,
      ),
    ]) {
      test(what, () {
        final result =
            compile(catalogOf(files), appIcon: appIcon) as CompiledCatalog;
        expect(result.assetsCar, isNull);
        expect(result.iconPngs, isEmpty);
        expect(parsePlistBytes(result.partialInfoPlist), isEmpty);
        expect(result.warnings, warnings);
      });
    }
  });

  // Section 2: every file is the one that the other sets alone give.
  group('a set that names no file adds nothing beside', () {
    final sky = {
      'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
    };
    final logo = {
      'Logo.imageset/Contents.json': imageSet({'1x': 'logo.png'}),
      'Logo.imageset/logo.png': dot(1, 2, 3),
    };
    final app = {
      'AppIcon.appiconset/Contents.json': iconSet('icon.png'),
      'AppIcon.appiconset/icon.png': icon,
    };
    final noImage = {
      'Empty.imageset/Contents.json': imageSet({
        '1x': null,
        '2x': null,
        '3x': null,
      }),
    };
    final noAppIcon = {'AppIcon.appiconset/Contents.json': iconSet(null)};
    for (final (what, empty, others, appIcon, warnings)
        in <
          (String, Map<String, Object>, Map<String, Object>, String?, Object)
        >[
          ('a colour set: an app icon set', noAppIcon, sky, 'AppIcon', noIcon),
          ('an image set: an app icon set', noAppIcon, logo, 'AppIcon', noIcon),
          (
            'both: an app icon set',
            noAppIcon,
            {...sky, ...logo},
            'AppIcon',
            noIcon,
          ),
          ('a colour set: an image set', noImage, sky, null, isEmpty),
          (
            'an app icon, a colour and an image: an image set',
            noImage,
            {...app, ...sky, ...logo},
            'AppIcon',
            isEmpty,
          ),
        ]) {
      test(what, () {
        final alone = compile(
          catalogOf(others),
          appIcon: others.keys.any(app.containsKey) ? 'AppIcon' : null,
        ) as CompiledCatalog;
        final result = compile(
          catalogOf({...others, ...empty}),
          appIcon: appIcon,
        ) as CompiledCatalog;
        expect(result.assetsCar, alone.assetsCar);
        expect(result.iconPngs, alone.iconPngs);
        expect(result.partialInfoPlist, alone.partialInfoPlist);
        expect(result.warnings, warnings);
      });
    }
  });

  test('an app catalog without the app icon set is a mistake', () {
    for (final files in [
      <String, Object>{},
      {
        'Contents.json': contents(),
        'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
      },
    ]) {
      expect(
        compile(catalogOf(files), appIcon: 'AppIcon'),
        stops(['no app icon set', '"AppIcon"'], fix: ['AppIcon.appiconset']),
      );
    }
  });

  group('the app catalog with an icon for each size', () {
    // The numbers that sections 8 and 9 have for each list.
    for (final (what, icons, copyIndex, sizes, dimension2) in [
      (
        'Flutter\'s 19 entries',
        flutterIcons,
        7,
        const [
          (1, 0, [(20, 20, 1), (29, 29, 2), (40, 40, 3), (60, 60, 4)]),
          (1, 1792, [(90, 90, 7)]),
          (
            2,
            0,
            [(20, 20, 1), (29, 29, 2), (40, 40, 3), (76, 76, 5), (83, 83, 6)],
          ),
          (6, 0, [(1024, 1024, 8)]),
        ],
        511,
      ),
      (
        'the 25 entries of flutter_launcher_icons',
        launcherIcons,
        10,
        const [
          (
            1,
            0,
            [(20, 20, 1), (29, 29, 2), (40, 40, 3), (57, 57, 5), (60, 60, 6)],
          ),
          (1, 1792, [(90, 90, 10)]),
          (
            2,
            0,
            [
              ...[(20, 20, 1), (29, 29, 2), (40, 40, 3), (50, 50, 4)],
              ...[(72, 72, 7), (76, 76, 8), (83, 83, 9)],
            ],
          ),
          (6, 0, [(1024, 1024, 11)]),
        ],
        4095,
      ),
    ]) {
      test('stores $what as sections 8 and 9 have them', () {
        final result = compile(
          catalogOf(perSizeSet('AppIcon', null, icons)),
          appIcon: 'AppIcon',
        ) as CompiledCatalog;
        expect(result.warnings, isEmpty);
        expect(result.notes, isEmpty);
        final parts = car.CarParts(result.assetsCar!);
        expect(parts.named('KEYFORMAT'), [
          ...'tmfk'.codeUnits,
          ...car.le32s([0, 9, 7, 13, 12, 15, 16, 9, 17, 1, 2]),
        ]);
        expect(parts.entries('FACETKEYS'), [
          ['AppIcon'.codeUnits, car.facet(220, 1)],
        ]);
        expect(parts.numbered('BITMAPKEYS'), [
          [
            1,
            car.masks([-1, 1, 14, 70, 65537, dimension2, -1, -1, -1]),
          ],
        ]);

        const idioms = {'iphone': 1, 'ipad': 2, 'ios-marketing': 6};
        String key(int scale, int idiom, int subtype, int index, int part) =>
            car
                .le16s([0, 0, scale, idiom, subtype, index, 1, 85, part])
                .join(' ');
        final stored = {
          for (final [key, value] in parts.entries('RENDITIONS'))
            key.join(' '): value,
        };
        expect(stored, hasLength(icons.length + 5));
        expect(
          parts.named('CARHEADER').sublist(16, 20),
          car.le32(icons.length + 5),
        );
        for (final (idiom, subtype, list) in sizes) {
          expect(
            stored[key(1, idiom, subtype, 0, 218)],
            car.sizeList('AppIcon', list),
            reason: 'the size list of $idiom, $subtype',
          );
        }
        for (final (idiom, size, scale, side, index, subtype, keyScale) in [
          for (final (idiom, size, scale, side, index) in icons)
            (idiom, size, scale, side, index, 0, int.parse(scale[0])),
          ('iphone', '60x60', '3x', 180, copyIndex, 1792, 2),
        ]) {
          final reason = '$idiom $size $scale, $subtype';
          final bytes =
              stored[key(keyScale, idioms[idiom]!, subtype, index, 220)];
          final icon = car.BitmapParts(bytes ?? fail('no $reason'));
          expect(icon.header, (
            0,
            side,
            side,
            100 * keyScale,
            'BGRA',
            1,
          ), reason: reason);
          expect(
            icon.bytes.sublist(40, 168),
            car.field('Icon-App-$size@$scale.png', 128),
          );
          final [red, green, blue] = mark(size, scale);
          expect(icon.rows.take(4), [blue, green, red, 255], reason: reason);
          expect(icon.rows, hasLength(side * icon.rowLength), reason: reason);
        }
      });
    }
  });

  // Sections 1 and 2, for both lists.
  for (final (list, icons) in [
    ('Flutter\'s list', flutterIcons),
    ('the list of flutter_launcher_icons', launcherIcons),
  ]) {
    group('the app catalog with an icon for each size, $list', () {
      late final files = perSizeSet('AppIcon', null, icons);
      CompiledCatalog compiled(
        Map<String, Object> files, {
        String deploymentTarget = '15.0',
        Set<String> devices = const {'iphone', 'ipad'},
      }) => compile(
        catalogOf(files),
        appIcon: 'AppIcon',
        deploymentTarget: deploymentTarget,
        devices: devices,
      ) as CompiledCatalog;
      late final whole = compiled(files);
      void expectWhole(CompiledCatalog result) {
        expect(result.assetsCar, whole.assetsCar);
        expect(result.iconPngs, whole.iconPngs);
        expect(result.partialInfoPlist, whole.partialInfoPlist);
        expect(result.warnings, isEmpty);
        expect(result.notes, isEmpty);
      }

      test('is the same file in any order of the entries', () {
        for (final change in <void Function(List<Map<String, Object?>>)>[
          (images) => images.setAll(0, images.reversed.toList()),
          (images) => images.shuffle(Random(1)),
          (images) => images.shuffle(Random(2)),
        ]) {
          expectWhole(compiled(perSizeSet('AppIcon', change, icons)));
        }
      });

      test('is the same file for one device alone', () {
        for (final device in ['iphone', 'ipad']) {
          expectWhole(compiled(files, devices: {device}));
        }
      });

      test('is read back from every deployment target', () {
        for (final target in ['13.0', '13', '18.4.1', '26.5']) {
          final set = readAssetsCar(
            compiled(files, deploymentTarget: target).assetsCar!,
          );
          expect(set.platformVersion, target);
          expect(set.assets.single.renditions, hasLength(icons.length + 1));
        }
      });

      test('has both loose PNGs from its own two files, as they are', () {
        final [icon60, icon76] = [
          for (final (side, blue) in [(120, 60), (152, 76)])
            (
              side,
              buildPng(side, side, 6, [
                for (var i = 0; i < side * side; i++)
                // Half clear pixels keep their colour: they are not premultiplied.
                ...[i & 255, i >> 8, blue, i.isEven ? 255 : i % 3 * 64],
              ]),
            ),
        ];
        final result = compiled({
          ...files,
          'AppIcon.appiconset/Icon-App-60x60@2x.png': icon60.$2,
          'AppIcon.appiconset/Icon-App-76x76@2x.png': icon76.$2,
        });
        expect(result.iconPngs.keys, [
          'AppIcon60x60@2x.png',
          'AppIcon76x76@2x~ipad.png',
        ]);
        for (final (name, (side, source)) in [
          ('AppIcon60x60@2x.png', icon60),
          ('AppIcon76x76@2x~ipad.png', icon76),
        ]) {
          final file = result.iconPngs[name]!;
          expect(
            [for (final (type, _) in readChunks(file)) type],
            ['IHDR', 'sRGB', 'IDAT', 'IEND'], // section 13: a plain PNG
          );
          final image = decodePng(file);
          expect((image.width, image.height), (side, side));
          expect(image.rgba, decodePng(Uint8List.fromList(source)).rgba);
        }
      });

      test('has the partial Info.plist of 713 bytes', () {
        expect(whole.partialInfoPlist, hasLength(713));
      });

      test('takes one file for several entries, when its pixels fit', () {
        // The phone's 40 at 3x and 60 at 2x both have 120 pixels (89).
        final result = compiled(
          perSizeSet('AppIcon', (images) {
            for (final image in images) {
              if (image['size'] == '40x40' && image['scale'] == '3x') {
                image['filename'] = 'Icon-App-60x60@2x.png';
              }
            }
          }, icons),
        );
        final set = readAssetsCar(result.assetsCar!).assets.single;
        expect(
          [
            for (final r in set.renditions.cast<CarBitmap>())
              if (r.width == 120) (r.scale, r.fileName, r.pixels[1]),
          ],
          [(2, 'Icon-App-60x60@2x.png', 60), (3, 'Icon-App-60x60@2x.png', 60)],
        );
      });

      test('stores each icon by its own pixels, whatever its file is', () {
        List<int> grey(int side, {required bool clear}) => buildPng(
          side,
          side,
          4,
          [
            for (var i = 0; i < side * side; i++) ...[9, clear ? i & 255 : 255],
          ],
        );
        final result = compiled({
          ...files,
          'AppIcon.appiconset/Icon-App-29x29@1x.png': grey(29, clear: false),
          'AppIcon.appiconset/Icon-App-29x29@3x.png': grey(87, clear: true),
          'AppIcon.appiconset/Icon-App-76x76@1x.png': buildPng(76, 76, 6, [
            for (var i = 0; i < 76 * 76; i++) ...[200, 1, 2, i & 255],
          ]),
        });
        final kinds = {
          for (final r in readAssetsCar(
            result.assetsCar!,
          ).assets.single.renditions.cast<CarBitmap>())
            r.fileName: (r.grey, r.opaque),
        };
        expect(kinds['Icon-App-29x29@1x.png'], (true, true));
        expect(kinds['Icon-App-29x29@3x.png'], (true, false));
        expect(kinds['Icon-App-76x76@1x.png'], (false, false));
        expect(kinds['Icon-App-60x60@3x.png'], (false, true));
      });

      test('takes files of any ASCII name but one that ends in .PNG', () {
        Map<String, Object> named(String file) => {
          ...perSizeSet(
            'AppIcon',
            (images) => images.last['filename'] = file,
            icons,
          ),
          'AppIcon.appiconset/$file': square(1024),
        };
        expect(compiled(named('store icon #1.png')).warnings, isEmpty);
        expect(
          compile(catalogOf(named('store.PNG')), appIcon: 'AppIcon'),
          outOfScope([
            '"AppIcon.appiconset/Contents.json", image ${icons.length}',
            '"store.PNG"',
            '.png',
          ]),
        );
      });

      test('is one catalog with other sets, and has another name', () {
        final result = compile(
          catalogOf({
            ...perSizeSet('BrandIcon', null, icons),
            'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
          }),
          appIcon: 'BrandIcon',
        ) as CompiledCatalog;
        final [brand, sky] = readAssetsCar(result.assetsCar!).assets;
        expect((brand.name, sky.name), ('BrandIcon', 'Sky'));
        expect(brand.renditions, hasLength(icons.length + 1));
        expect(result.iconPngs.keys, [
          'BrandIcon60x60@2x.png',
          'BrandIcon76x76@2x~ipad.png',
        ]);
      });
    });
  }

  // Section 1, "Out of scope, and a probable mistake", for both lists.
  for (final (list, icons) in [
    ('Flutter\'s list', flutterIcons),
    ('the list of flutter_launcher_icons', launcherIcons),
  ]) {
    group('a fault in an icon set with $list', () {
      /// How a message names the entry of [idiom], [size] and [scale].
      String named(String idiom, String size, String scale) {
        final place = icons.indexWhere(
          (e) => (e.$1, e.$2, e.$3) == (idiom, size, scale),
        );
        return '"AppIcon.appiconset/Contents.json", image ${place + 1} '
            '("$idiom" "$size" "$scale")';
      }

      /// The set, with another file for some entries, or none.
      CatalogResult compiled(
        Map<(String, String, String), String?> files, [
        Map<String, Object> more = const {},
      ]) => compile(
        catalogOf({
          ...perSizeSet('AppIcon', (images) {
            for (final image in images) {
              final entry = (image['idiom'], image['size'], image['scale']);
              if (!files.containsKey(entry)) continue;
              files[entry] == null
                  ? image.remove('filename')
                  : image['filename'] = files[entry];
            }
          }, icons),
          ...more,
        }),
        appIcon: 'AppIcon',
      );

      test('is a file of other pixels, and each entry is named', () {
        final wrong = [
          [
            named('iphone', '60x60', '2x'),
            ...['"small.png"', '119 x 119', '120 x 120'],
          ],
          [
            named('ipad', '76x76', '1x'),
            ...['"narrow.png"', '75 x 76', '76 x 76'],
          ],
          [
            named('ipad', '83.5x83.5', '2x'),
            ...['"wide.png"', '167 x 166', '167 x 167'],
          ],
        ];
        final result = compiled(
          {
            ('iphone', '60x60', '2x'): 'small.png',
            ('ipad', '76x76', '1x'): 'narrow.png',
            ('ipad', '83.5x83.5', '2x'): 'wide.png',
          },
          {
            'AppIcon.appiconset/small.png': square(119),
            'AppIcon.appiconset/narrow.png': blank(75, 76),
            'AppIcon.appiconset/wide.png': blank(167, 166),
          },
        );
        expect(result, outOfScope(wrong.first, mistakes: wrong));
      });

      test('is a file whose pixels fit only one of its two entries', () {
        final wrong = [
          named('iphone', '40x40', '3x'),
          ...['"Icon-App-60x60@3x.png"', '180 x 180', '120 x 120'],
        ];
        expect(
          compiled({('iphone', '40x40', '3x'): 'Icon-App-60x60@3x.png'}),
          outOfScope(wrong, mistakes: [wrong]),
        );
      });

      test('is an entry without a file, and each is named', () {
        final wrong = [
          [named('iphone', '20x20', '3x'), 'names no file', '60 x 60'],
          [
            named('ios-marketing', '1024x1024', '1x'),
            ...['names no file', '1024 x 1024'],
          ],
        ];
        expect(
          compiled({
            ('iphone', '20x20', '3x'): null,
            ('ios-marketing', '1024x1024', '1x'): null,
          }),
          outOfScope(wrong.first, mistakes: wrong),
        );
      });

      test('is a missing file, and each entry that names it is named', () {
        final wrong = [
          for (final idiom in ['iphone', 'ipad'])
            [named(idiom, '20x20', '2x'), '"gone.png"', 'not in'],
        ];
        expect(
          compiled({
            ('iphone', '20x20', '2x'): 'gone.png',
            ('ipad', '20x20', '2x'): 'gone.png',
          }),
          outOfScope(wrong.first, mistakes: wrong),
        );
      });
    });
  }

  // Section 1, "When the package's `ios` setting is a name".
  group('what flutter_launcher_icons leaves with ios: "LauncherIcon"', () {
    const name = 'LauncherIcon';
    // The package's own file names, and the 25 entries of its list in one set, with their pictures in the other.
    final whole = {
      for (final MapEntry(:key, :value) in perSizeSet(
        name,
        (_) {},
        launcherIcons,
      ).entries)
        key.replaceFirst('Icon-App', name): value,
    };
    final list = contents({
      'images': [
        for (final (idiom, size, scale, _, _) in launcherIcons)
          {
            'size': size,
            'idiom': idiom,
            'filename': '$name-$size@$scale.png',
            'scale': scale,
          },
      ],
    });
    whole['$name.appiconset/Contents.json'] = list;
    final pictures = [
      for (final path in whole.keys)
        if (path.endsWith('.png')) path.split('/').last,
    ];
    Map<String, Object> left([String group = '']) => {
      for (final MapEntry(:key, :value) in perSizeSet('AppIcon').entries)
        '$group$key': value,
      '$group$name.appiconset/Contents.json': list,
      for (final file in pictures)
        '${group}AppIcon.appiconset/$file': whole['$name.appiconset/$file']!,
    };
    List<String> said([String group = '']) => [
      '"$group$name.appiconset": ',
      'flutter_launcher_icons',
      'ios: "$name"',
      'put the pictures into "${group}AppIcon.appiconset"',
      'only their list into "$group$name.appiconset"',
      '"$name" has no pictures',
      'move',
      '21 files from "${group}AppIcon.appiconset"',
      'into "$group$name.appiconset"',
    ];

    test('is said in one message, with every file to move', () {
      expect(pictures, hasLength(21));
      // The project asks for the name that the package wrote into it, or still for AppIcon.
      for (final asked in [name, 'AppIcon']) {
        final result = compile(catalogOf(left()), appIcon: asked);
        expect(result, outOfScope(said(), mistakes: [said()]), reason: asked);
        final CatalogOutOfScope(:reason, :probableMistakes) =
            result as CatalogOutOfScope;
        expect(probableMistakes, [reason]);
        for (final file in pictures) {
          expect(reason, contains('"$file"'));
        }
        expect(reason, isNot(contains('Icon-App-')));
      }
    });

    test('is said in a group folder too', () {
      expect(
        compile(catalogOf(left('Brand/')), appIcon: name),
        outOfScope(said('Brand/'), mistakes: [said('Brand/')]),
      );
    });

    test('is said with a dark icon in the list, beside what that is', () {
      final files = left();
      files['$name.appiconset/Contents.json'] = contents({
        'images': [
          {
            'filename': '$name-1024x1024@1x.png',
            'idiom': 'universal',
            'platform': 'ios',
            'size': '1024x1024',
          },
          {
            'appearances': [
              {'appearance': 'luminosity', 'value': 'dark'},
            ],
            'filename': '$name-20x20@2x.png',
            'idiom': 'universal',
            'platform': 'ios',
            'size': '1024x1024',
          },
        ],
      });
      for (final file in pictures) {
        if (file != '$name-1024x1024@1x.png' && file != '$name-20x20@2x.png') {
          files.remove('AppIcon.appiconset/$file');
        }
      }
      expect(
        compile(catalogOf(files), appIcon: name),
        outOfScope(
          ['"$name.appiconset/Contents.json"', '"platform"'],
          mistakes: [
            [
              '"$name.appiconset": ',
              'flutter_launcher_icons',
              '2 files',
              '"$name-1024x1024@1x.png"',
              '"$name-20x20@2x.png"',
            ],
          ],
        ),
      );
    });

    test('is in scope once the files are moved, and AppIcon as before', () {
      final result = compile(
        catalogOf({...perSizeSet('AppIcon'), ...whole}),
        appIcon: name,
      ) as CompiledCatalog;
      final set = readAssetsCar(result.assetsCar!).assets.single;
      expect((set.name, set.renditions.length), (name, 26));
      expect(result.warnings, isEmpty);
      expect(result.notes, [contains('"AppIcon.appiconset"')]);
    });

    // The sign is that no file is in the set's own folder, and that all are in the other one.
    test('is not what a set is that has some of its files', () {
      final some = left();
      some['$name.appiconset/${pictures.first}'] = some.remove(
        'AppIcon.appiconset/${pictures.first}',
      )!;
      final result =
          compile(catalogOf(some), appIcon: name) as CatalogOutOfScope;
      expect(result.probableMistakes.length, greaterThan(20));
      expect(
        result.probableMistakes,
        everyElement(isNot(contains('flutter_launcher_icons'))),
      );
    });

    test('is not what a set is that has its files, named as AppIcon\'s', () {
      final result = compile(
        catalogOf({...perSizeSet('AppIcon'), ...perSizeSet(name)}),
        appIcon: name,
      );
      expect(result, isA<CompiledCatalog>());
    });

    test('is not what a set is whose files are not all in AppIcon', () {
      final lost = left()..remove('AppIcon.appiconset/${pictures.last}');
      final result =
          compile(catalogOf(lost), appIcon: name) as CatalogOutOfScope;
      expect(result.probableMistakes, hasLength(25));
      expect(
        result.probableMistakes,
        everyElement(isNot(contains('flutter_launcher_icons'))),
      );
    });

    test('is no mistake with ios: "AppIcon"', () {
      final files = {
        for (final MapEntry(:key, :value) in whole.entries)
          key.replaceAll(name, 'AppIcon'): value,
        'AppIcon.appiconset/Contents.json': contents({
          'images': [
            for (final (idiom, size, scale, _, _) in launcherIcons)
              {
                'size': size,
                'idiom': idiom,
                'filename': 'AppIcon-$size@$scale.png',
                'scale': scale,
              },
          ],
        }),
      };
      expect(
        compile(catalogOf(files), appIcon: 'AppIcon'),
        isA<CompiledCatalog>(),
      );
    });
  });

  // Section 1, "Out of scope: every other per-size list".
  group('an icon for each size of another list', () {
    const flutter = 'Flutter\'s template';
    const launcher = 'flutter_launcher_icons';
    Map<String, Object?> entry(String idiom, String size, String scale) => {
      'size': size,
      'idiom': idiom,
      'filename': 'x.png',
      'scale': scale,
    };
    bool isEntry(Map<String, Object?> image, String entry) =>
        '${image['idiom']} ${image['size']} ${image['scale']}' == entry;
    const old = ['"57x57" "1x"', '"57x57" "2x"', '"50x50" "1x"'];
    for (final (what, icons, change, reason)
        in <
          (
            String,
            IconEntries,
            void Function(List<Map<String, Object?>>),
            List<String>,
          )
        >[
          (
            'two entries less than Flutter\'s',
            flutterIcons,
            (images) => images.removeWhere(
              (image) =>
                  isEntry(image, 'iphone 60x60 2x') ||
                  isEntry(image, 'ipad 83.5x83.5 2x'),
            ),
            [
              flutter,
              'missing: "iphone" "60x60" "2x", "ipad" "83.5x83.5" "2x"',
            ],
          ),
          (
            'an entry more than Flutter\'s',
            flutterIcons,
            (images) => images.add(entry('iphone', '57x57', '1x')),
            [flutter, 'extra: "iphone" "57x57" "1x"'],
          ),
          (
            'an entry that stands twice',
            flutterIcons,
            (images) => images.add({...images.first}),
            [flutter, 'extra: "iphone" "20x20" "2x"'],
          ),
          (
            'one entry in the place of another',
            flutterIcons,
            (images) => images[0] = entry('car', '60x60', '2x'),
            [
              flutter,
              'missing: "iphone" "20x20" "2x"',
              'extra: "car" "60x60" "2x"',
            ],
          ),
          (
            'an entry whose scale is a number',
            flutterIcons,
            (images) => images[2]['scale'] = 1,
            [
              flutter,
              'missing: "iphone" "29x29" "1x"',
              'extra: "iphone" "29x29" 1',
            ],
          ),
          (
            'an entry less than the 25',
            launcherIcons,
            (images) => images.removeLast(),
            [launcher, 'missing: "ios-marketing" "1024x1024" "1x"'],
          ),
          (
            'an entry more than the 25',
            launcherIcons,
            (images) => images.add(entry('ipad', '29x29', '3x')),
            [launcher, 'extra: "ipad" "29x29" "3x"'],
          ),
          // As far from the one list as from the other: Flutter's then. One entry more is nearer to the 25.
          (
            'half of the six that only the 25 have',
            launcherIcons,
            (images) => images.removeWhere(
              (image) =>
                  image['size'] == '72x72' || isEntry(image, 'ipad 50x50 2x'),
            ),
            [
              flutter,
              'extra: ${old.map((e) => e.startsWith('"57') ? '"iphone" $e' : '"ipad" $e').join(', ')}',
            ],
          ),
          (
            'four of the six that only the 25 have',
            launcherIcons,
            (images) => images.removeWhere((image) => image['size'] == '72x72'),
            [launcher, 'missing: "ipad" "72x72" "1x", "ipad" "72x72" "2x"'],
          ),
        ]) {
      test('is out of scope with $what, and the reason names them', () {
        for (final name in ['AppIcon', 'BrandIcon']) {
          final result = compile(
            catalogOf({
              if (name != 'AppIcon') ...perSizeSet('AppIcon'),
              ...perSizeSet(name, change, icons),
              '$name.appiconset/x.png': square(1),
            }),
            appIcon: 'AppIcon',
          );
          final place = '"$name.appiconset/Contents.json"';
          expect(result, isA<CatalogOutOfScope>());
          final reason0 = (result as CatalogOutOfScope).reason;
          expect(reason0, stringContainsInOrder([place, ...reason]));
          // It names no entry but those.
          expect(
            reason0.contains('missing: '),
            reason.any((text) => text.startsWith('missing')),
          );
          expect(
            reason0.contains('extra: '),
            reason.any((text) => text.startsWith('extra')),
          );
          expect(reason0, endsWith(reason.last));
          expect(result.probableMistakes, isEmpty);
        }
      });
    }

    test('is judged by its keys first, as with a dark icon', () {
      // What flutter_launcher_icons writes then: the idiom universal, a platform and appearances (section 1).
      final result = compile(
        catalogOf(
          perSizeSet('AppIcon', (images) {
            images[1]
              ..['idiom'] = 'universal'
              ..['appearances'] = [
                {'appearance': 'luminosity', 'value': 'dark'},
              ];
          }),
        ),
        appIcon: 'AppIcon',
      );
      expect(
        result,
        outOfScope([
          '"AppIcon.appiconset/Contents.json", image 2',
          '"appearances"',
        ]),
      );
    });
  });

  // Section 1, "When the compiler stops the user".
  group('a single-size icon of another size than 1024 x 1024 pixels', () {
    Map<String, Object> sized(int width, int height) => {
      'AppIcon.appiconset/Contents.json': iconSet('icon.png'),
      'AppIcon.appiconset/icon.png': blank(width, height),
    };
    final small = sized(512, 512);
    final said = ['"AppIcon.appiconset/icon.png"', '512 x 512', '1024 x 1024'];

    // The squares of 512, 1,023 and 2,048 and the 1,024 x 512 were observed, and the others are the maintainer's decision.
    for (final (width, height) in [
      ...[(1, 1), (180, 180), (512, 512), (1023, 1023), (1025, 1025)],
      ...[(2048, 2048), (1024, 512), (512, 1024), (1024, 1023), (60, 40)],
    ]) {
      final found = '$width x $height';
      test('is a mistake: $found', () {
        expect(
          compile(catalogOf(sized(width, height)), appIcon: 'AppIcon'),
          stops(
            ['"AppIcon.appiconset/icon.png"', found, '1024 x 1024'],
            fix: ['1024 x 1024'],
          ),
        );
      });
    }

    test('is a probable one when anything else is out of scope', () {
      expect(
        compile(
          catalogOf({...small, 'Font.dataset/Contents.json': contents()}),
          appIcon: 'AppIcon',
        ),
        outOfScope(['"Font.dataset"'], mistakes: [said]),
      );
      expect(
        compile(catalogOf(small), appIcon: 'AppIcon', deploymentTarget: '12.0'),
        outOfScope(['"12.0"'], mistakes: [said]),
      );
      expect(
        compile(
          catalogOf({
            ...sized(1024, 512),
            'Font.dataset/Contents.json': contents(),
          }),
          appIcon: 'AppIcon',
        ),
        outOfScope(
          ['"Font.dataset"'],
          mistakes: [
            ['"AppIcon.appiconset/icon.png"', '1024 x 512'],
          ],
        ),
      );
    });

    // The limits that take the icon set itself into account: it counts as one that has an image.
    for (final (what, more, reason) in [
      (
        'another set of its name',
        {
          'AppIcon.imageset/Contents.json': imageSet({'1x': 'logo.png'}),
          'AppIcon.imageset/logo.png': dot(1, 2, 3),
        },
        ['AppIcon', 'another set has this name'],
      ),
      (
        '126 other names',
        {
          for (var i = 0; i < 126; i++)
            'Sky$i.colorset/Contents.json': colourSet('0.1', '0.2', '0.3'),
        },
        ['127 names'],
      ),
    ]) {
      test('is a probable one beside $what', () {
        expect(
          compile(catalogOf({...small, ...more}), appIcon: 'AppIcon'),
          outOfScope(reason, mistakes: [said]),
        );
      });
    }
  });

  group('a Contents.json of a set that is cut off', () {
    final logo = jsonEncode(imageSet({'1x': 'logo.png'}));

    test('is a mistake, wherever it ends', () {
      for (var end = 1; end < logo.length; end++) {
        expect(
          compile(
            catalogOf({
              'Logo.imageset/Contents.json': logo.substring(0, end),
              'Logo.imageset/logo.png': dot(1, 2, 3),
            }),
          ),
          stops(
            ['"Logo.imageset/Contents.json"', 'ends before'],
            fix: ['Contents.json'],
          ),
          reason: logo.substring(0, end),
        );
      }
    });

    test('is one beside any mistake, which is a warning then', () {
      final result = compile(
        catalogOf({
          'Logo.imageset/Contents.json': '{',
          'Mark.imageset/Contents.json': imageSet({'1x': 'gone.png'}),
        }),
        appIcon: 'AppIcon',
      );
      expect(result, stops(['"Logo.imageset/Contents.json"']));
      expect(result.warnings, [
        stringContainsInOrder(['"Mark.imageset/Contents.json"', '"gone.png"']),
        stringContainsInOrder(['no app icon set', '"AppIcon"']),
      ]);
    });

    test('is one in a set of any type, and in a group folder', () {
      for (final path in [
        'AppIcon.appiconset',
        'BrandIcon.appiconset',
        'Sky.colorset',
        'Brand/Logo.imageset',
      ]) {
        expect(
          compile(
            catalogOf({'$path/Contents.json': '{\n  "info" : {\n'}),
            appIcon: 'AppIcon',
          ),
          stops(['"$path/Contents.json"', 'ends before']),
          reason: path,
        );
      }
    });

    test('stops the build whatever else is found, and each is named', () {
      expect(
        compile(
          catalogOf({
            'A.imageset/Contents.json': '{',
            'B.colorset/Contents.json': '{"colors": [',
            'C.imageset/Contents.json': imageSet({'1x': 'gone.png'}),
            'Font.dataset/Contents.json': contents(),
            'D.colorset/Contents.json': '\uFEFF{',
            'README.md': '',
          }),
          appIcon: 'AppIcon',
          deploymentTarget: '12.0',
        ),
        stops([
          '"A.imageset/Contents.json"',
          '"B.colorset/Contents.json"',
          '"D.colorset/Contents.json"',
        ]),
      );
    });
  });

  // Section 1, "When the compiler stops the user": 0 bytes, and nothing else that is called empty.
  group('a Contents.json of a set that has 0 bytes', () {
    test('is a mistake, in a set of any type and in a group folder', () {
      for (final path in [
        'AppIcon.appiconset',
        'BrandIcon.appiconset',
        'Logo.imageset',
        'Sky.colorset',
        'Brand/Logo.imageset',
      ]) {
        expect(
          compile(catalogOf({'$path/Contents.json': ''}), appIcon: 'AppIcon'),
          stops(
            ['"$path/Contents.json"', 'is empty'],
            fix: ['restore', 'Contents.json', 'write it in full'],
          ),
          reason: path,
        );
      }
    });

    test('stops the build whatever else is found, and each is named', () {
      final result = compile(
        catalogOf({
          'A.imageset/Contents.json': '',
          'B.colorset/Contents.json': '{',
          'C.imageset/Contents.json': imageSet({'1x': 'gone.png'}),
          'Font.dataset/Contents.json': contents(),
        }),
        deploymentTarget: '12.0',
      );
      expect(
        result,
        stops([
          '"A.imageset/Contents.json"',
          'is empty',
          '"B.colorset/Contents.json"',
          'ends before',
        ]),
      );
      expect(result.warnings, [contains('"gone.png"')]);
    });
  });

  group('an app icon set that was not asked for', () {
    Map<String, Object> iconNamed(String name) => {
      '$name.appiconset/Contents.json': iconSet('icon.png'),
      '$name.appiconset/icon.png': icon,
    };

    // Section 2, "A second app icon set".
    test('changes no file beside the one that was, and the log names it', () {
      final alone = compile(
        catalogOf(iconNamed('AppIcon')),
        appIcon: 'AppIcon',
      ) as CompiledCatalog;
      expect(alone.notes, isEmpty);
      final result = compile(
        catalogOf({...iconNamed('AppIcon'), ...iconNamed('BrandIcon')}),
        appIcon: 'AppIcon',
      ) as CompiledCatalog;
      expect(result.assetsCar, alone.assetsCar);
      expect(result.iconPngs, alone.iconPngs);
      expect(result.partialInfoPlist, alone.partialInfoPlist);
      expect(result.warnings, isEmpty);
      expect(result.notes, [
        stringContainsInOrder(['"BrandIcon.appiconset"', '"AppIcon"']),
      ]);
    });

    // Section 2, R7's catalog 33.
    test('gives nothing when it is alone in a package\'s catalog', () {
      final result = compile(
        catalogOf({'Contents.json': contents(), ...iconNamed('AppIcon')}),
      ) as CompiledCatalog;
      expect(result.assetsCar, isNull);
      expect(result.iconPngs, isEmpty);
      expect(parsePlistBytes(result.partialInfoPlist), isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.notes, [contains('"AppIcon.appiconset"')]);
    });

    for (final (what, files, appIcon, reason)
        in <(String, Map<String, Object>, String?, List<String>)>[
          (
            'beside another set in a package\'s catalog',
            {
              ...iconNamed('AppIcon'),
              'Sky.colorset/Contents.json': colourSet(
                '0.100',
                '0.200',
                '0.300',
              ),
            },
            null,
            ['"AppIcon.appiconset"', 'alone'],
          ),
          (
            'beside another one in a package\'s catalog',
            {...iconNamed('AppIcon'), ...iconNamed('BrandIcon')},
            null,
            ['"AppIcon.appiconset"', 'alone'],
          ),
          (
            'that has the name of a colour set',
            {
              ...iconNamed('AppIcon'),
              ...iconNamed('Sky'),
              'Sky.colorset/Contents.json': colourSet(
                '0.100',
                '0.200',
                '0.300',
              ),
            },
            'AppIcon',
            ['"Sky.appiconset"', 'colour set', 'name'],
          ),
          (
            'whose name is not ASCII',
            {...iconNamed('AppIcon'), ...iconNamed('Ic\u00F4ne')},
            'AppIcon',
            ['Ic\u00F4ne', 'ASCII'],
          ),
        ]) {
      test('is out of scope $what', () {
        expect(compile(catalogOf(files), appIcon: appIcon), outOfScope(reason));
      });
    }

    // Section 2, "An app icon set that is not the one asked for": each kind in scope changes no file.
    final asked = iconNamed('AppIcon');
    final image = {
      'Photo.imageset/Contents.json': imageSet({'1x': 'dot.png'}),
      'Photo.imageset/dot.png': dot(1, 2, 3),
    };
    for (final (what, more, names, warnings)
        in <(String, Map<String, Object>, List<String>, Object)>[
          (
            'when there are three of them, one of each kind',
            {
              ...iconNamed('BrandIcon'),
              ...perSizeSet('OldIcon'),
              'ZIcon.appiconset/Contents.json': iconSet(null),
            },
            ['BrandIcon', 'OldIcon', 'ZIcon'],
            isEmpty,
          ),
          (
            'that has Flutter\'s 19 entries in another order',
            perSizeSet(
              'BrandIcon',
              (images) => images.setAll(0, images.reversed.toList()),
            ),
            ['BrandIcon'],
            isEmpty,
          ),
          // The maintainer's decision, beyond the spec: an app with flavors has one for each.
          (
            'that has the 25 entries of flutter_launcher_icons, in any order',
            {
              ...perSizeSet('AppIcon-dev', null, launcherIcons),
              ...perSizeSet(
                'AppIcon-prod',
                (images) => images.setAll(0, images.reversed.toList()),
                launcherIcons,
              ),
            },
            ['AppIcon-dev', 'AppIcon-prod'],
            isEmpty,
          ),
          (
            'that has an icon for each size, in files of any name',
            {
              ...perSizeSet(
                'BrandIcon',
                (images) => images.last['filename'] = 'store icon.png',
              ),
              'BrandIcon.appiconset/store icon.png': square(1024),
            },
            ['BrandIcon'],
            isEmpty,
          ),
          (
            'that names no file',
            {'BrandIcon.appiconset/Contents.json': iconSet(null)},
            ['BrandIcon'],
            isEmpty,
          ),
          (
            'whose icon has 512 x 512 pixels, with a warning',
            {
              ...iconNamed('BrandIcon'),
              'BrandIcon.appiconset/icon.png': square(512),
            },
            ['BrandIcon'],
            [
              stringContainsInOrder([
                '"BrandIcon.appiconset/icon.png"',
                '512 x 512',
                '1024 x 1024',
              ]),
            ],
          ),
          (
            'whose icon is named .PNG, with a warning',
            {
              'BrandIcon.appiconset/Contents.json': iconSet('icon.PNG'),
              'BrandIcon.appiconset/icon.PNG': icon,
            },
            ['BrandIcon'],
            [
              stringContainsInOrder([
                '"BrandIcon.appiconset/icon.PNG"',
                '.PNG',
              ]),
            ],
          ),
          (
            'that has the name of an image set',
            iconNamed('Photo'),
            ['Photo'],
            isEmpty,
          ),
        ]) {
      test('changes nothing $what', () {
        final alone = compile(
          catalogOf({...asked, ...image}),
          appIcon: 'AppIcon',
        ) as CompiledCatalog;
        final result = compile(
          catalogOf({...asked, ...image, ...more}),
          appIcon: 'AppIcon',
        ) as CompiledCatalog;
        expect(result.assetsCar, alone.assetsCar);
        expect(result.iconPngs, alone.iconPngs);
        expect(result.partialInfoPlist, alone.partialInfoPlist);
        expect(result.warnings, warnings);
        expect(result.notes, [
          for (final name in names) contains('"$name.appiconset"'),
        ]);
      });
    }

    const brand = '"BrandIcon.appiconset/Contents.json"';
    for (final (what, change, reason, mistakes)
        in <
          (
            String,
            void Function(List<Map<String, Object?>>),
            List<String>,
            List<List<String>>,
          )
        >[
          (
            'an entry less',
            (images) => images.removeLast(),
            [brand, 'missing', '"ios-marketing" "1024x1024" "1x"'],
            [],
          ),
          (
            'an entry more',
            (images) => images.add({...images.first}),
            [brand, 'extra', '"iphone" "20x20" "2x"'],
            [],
          ),
          (
            'another size',
            (images) => images[2]['size'] = '30x30',
            [brand, 'missing', '"29x29" "1x"', 'extra', '"30x30" "1x"'],
            [],
          ),
          (
            'another scale',
            (images) => images[2]['scale'] = '3x',
            [brand, 'missing', '"29x29" "1x"', 'extra', '"29x29" "3x"'],
            [],
          ),
          (
            'another idiom',
            (images) => images[18]['idiom'] = 'universal',
            [brand, 'missing', '"ios-marketing"', 'extra', '"universal"'],
            [],
          ),
          (
            'another key',
            (images) => images[0]['platform'] = 'ios',
            [brand, 'image 1', '"platform"'],
            [],
          ),
          (
            'an entry without a file',
            (images) => images[4].remove('filename'),
            [brand, 'image 5', '"29x29" "3x"', 'names no file'],
            [],
          ),
          (
            'a file of another size',
            (images) => images[4]['filename'] = 'Icon-App-40x40@2x.png',
            [brand, 'image 5', '40x40@2x.png"', '80 x 80', '87 x 87'],
            [],
          ),
          (
            'a missing file',
            (images) => images[4]['filename'] = 'gone.png',
            [brand, 'image 5', '"gone.png"', 'not in'],
            [
              [brand, 'image 5', '"gone.png"', 'not in'],
            ],
          ),
        ]) {
      test('is out of scope that has an icon for each size, but $what', () {
        final result = compile(
          catalogOf({...asked, ...perSizeSet('BrandIcon', change)}),
          appIcon: 'AppIcon',
        );
        expect(result, outOfScope(reason, mistakes: mistakes));
      });
    }

    test(
      'is out of scope that has an icon for each size, one of them named .PNG',
      () {
        final files = perSizeSet(
          'BrandIcon',
          (images) => images[4]['filename'] = 'x.PNG',
        );
        expect(
          compile(
            catalogOf({
              ...asked,
              ...files,
              'BrandIcon.appiconset/x.PNG': square(87),
            }),
            appIcon: 'AppIcon',
          ),
          outOfScope([brand, 'image 5', '"x.PNG"', '.png']),
        );
      },
    );

    test('is out of scope with an icon of another wrong size', () {
      for (final (width, height) in [(1023, 1023), (180, 180), (1024, 512)]) {
        final said = ['"BrandIcon.appiconset/icon.png"', '$width x $height'];
        expect(
          compile(
            catalogOf({
              ...asked,
              ...iconNamed('BrandIcon'),
              'BrandIcon.appiconset/icon.png': blank(width, height),
            }),
            appIcon: 'AppIcon',
          ),
          outOfScope(said, mistakes: [said]),
        );
      }
    });

    test('is out of scope when its file is missing', () {
      final said = ['"BrandIcon.appiconset/Contents.json"', '"gone.png"'];
      expect(
        compile(
          catalogOf({
            ...asked,
            'BrandIcon.appiconset/Contents.json': iconSet('gone.png'),
          }),
          appIcon: 'AppIcon',
        ),
        outOfScope(said, mistakes: [said]),
      );
    });

    test('does not stand in for the one that was', () {
      for (final files in [
        iconNamed('appicon'),
        {'appicon.appiconset/Contents.json': iconSet(null)},
      ]) {
        expect(
          compile(catalogOf(files), appIcon: 'AppIcon'),
          stops(['no app icon set', '"AppIcon"']),
        );
      }
    });

    test('does not stand for the one that was', () {
      expect(
        compile(catalogOf(iconNamed('BrandIcon')), appIcon: 'AppIcon'),
        stops(['no app icon set', '"AppIcon"']),
      );
    });
  });

  // Section 1, "A group folder": R9's catalog 74, and the maintainer's decision 3 after it for the rest.
  group('an app icon set in a group folder', () {
    final sky = {
      'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
    };
    Map<String, Object> iconIn(String path) => {
      '$path.appiconset/Contents.json': iconSet('icon.png'),
      '$path.appiconset/icon.png': icon,
    };

    test('is the one that is asked for, at any depth', () {
      final top = compile(
        catalogOf({...sky, ...iconIn('AppIcon')}),
        appIcon: 'AppIcon',
      ) as CompiledCatalog;
      for (final group in ['Brand', 'Brand/Old/Older']) {
        final result = compile(
          catalogOf({...sky, ...iconIn('$group/AppIcon')}),
          appIcon: 'AppIcon',
        ) as CompiledCatalog;
        expect(result.assetsCar, top.assetsCar, reason: group);
        expect(result.iconPngs, top.iconPngs);
        expect(result.partialInfoPlist, top.partialInfoPlist);
        expect(result.warnings, isEmpty);
        expect(result.notes, isEmpty);
      }
    });

    test('is left out when it is not asked for, and the log has its path', () {
      final alone = compile(
        catalogOf(iconIn('AppIcon')),
        appIcon: 'AppIcon',
      ) as CompiledCatalog;
      final result = compile(
        catalogOf({...iconIn('AppIcon'), ...iconIn('Old/Older/BrandIcon')}),
        appIcon: 'AppIcon',
      ) as CompiledCatalog;
      expect(result.assetsCar, alone.assetsCar);
      expect(result.notes, [
        stringContainsInOrder([
          '"Old/Older/BrandIcon.appiconset"',
          '"AppIcon"',
        ]),
      ]);
    });

    test('is out of scope beside another one of its name', () {
      for (final (name, reason) in [
        ('AppIcon', ['"AppIcon"', 'another set has this name']),
        ('BrandIcon', ['BrandIcon.appiconset"', 'app icon set', 'this name']),
      ]) {
        expect(
          compile(
            catalogOf({
              ...iconIn('AppIcon'),
              ...iconIn(name),
              ...iconIn('Old/$name'),
            }),
            appIcon: 'AppIcon',
          ),
          outOfScope(reason),
        );
      }
    });
  });

  // Section 1, `info`.
  test('an info that is missing, or has another author, changes nothing', () {
    CompiledCatalog withInfo(Map<String, Object?> info) {
      Map<String, Object?> changed(Map<String, Object?> json) =>
          {...json, ...info}..removeWhere((_, value) => value == null);
      return compile(
        catalogOf({
          'Contents.json': changed(contents()),
          'AppIcon.appiconset/Contents.json': changed(iconSet('icon.png')),
          'AppIcon.appiconset/icon.png': icon,
          'Logo.imageset/Contents.json': changed(imageSet({'1x': 'logo.png'})),
          'Logo.imageset/logo.png': dot(1, 2, 3),
          'Sky.colorset/Contents.json': changed(
            colourSet('0.100', '0.200', '0.300'),
          ),
        }),
        appIcon: 'AppIcon',
      ) as CompiledCatalog;
    }

    final usual = withInfo({});
    for (final info in [
      {'info': null},
      for (final author in ['someone', '', 'caf\u00E9'])
        {
          'info': {'author': author, 'version': 1},
        },
    ]) {
      final result = withInfo(info);
      expect(result.assetsCar, usual.assetsCar);
      expect(result.iconPngs, usual.iconPngs);
      expect(result.partialInfoPlist, usual.partialInfoPlist);
      expect(result.warnings, isEmpty);
    }
  });

  // Section 10, "The colour payload". The float32 values are written out by hand from IEEE 754, in hexadecimal.
  test('the number that a colour stores for each text', () {
    double float32(int bits) => (ByteData(4)..setUint32(0, bits)).getFloat32(0);
    double float64(int bits) => (ByteData(8)..setInt64(0, bits)).getFloat64(0);
    for (final (text, number) in [
      ('0.200', float32(0x3E4CCCCD)),
      ('0.2', float32(0x3E4CCCCD)),
      ('0.20', float32(0x3E4CCCCD)),
      ('0.000', 0.0),
      ('0.0', 0.0),
      ('1.000', 1.0),
      ('1.200', float32(0x3F99999A)),
      ('-0.100', float32(0xBDCCCCCD)),
      ('-0.1', float32(0xBDCCCCCD)),
      ('0.001', float32(0x3A83126F)),
      ('9.999', float32(0x411FFBE7)),
      ('-9.999', float32(0xC11FFBE7)),
      // Section 10: the float64 quotient, whose bits are written out by hand. For 33 and 196 a multiplication by 1 / 255 gives
      // another last bit, and a float32 is another number for all but 0 and 255.
      ('0', 0.0),
      ('1', float64(0x3F70101010101010)),
      ('33', float64(0x3FC0909090909091)),
      ('128', float64(0x3FE0101010101010)),
      ('196', float64(0x3FE8989898989899)),
      ('255', 1.0),
      ('0x00', 0.0),
      ('0x21', float64(0x3FC0909090909091)),
      ('0xC4', float64(0x3FE8989898989899)),
      ('0xFF', 1.0),
    ]) {
      for (final at in [0, 1, 2]) {
        final texts = List.filled(3, '0.500')..[at] = text;
        final result = compile(
          catalogOf({
            'Sky.colorset/Contents.json': colourSet(
              texts[0],
              texts[1],
              texts[2],
            ),
          }),
        ) as CompiledCatalog;
        final colour =
            readAssetsCar(result.assetsCar!).assets.single.renditions.single
                as CarColour;
        expect(
          [colour.red, colour.green, colour.blue, colour.alpha],
          [...List.filled(3, 0.5)..[at] = number, 1.0],
          reason: text,
        );
      }
    }
  });

  // Section 10: the numbers of R8's 46 and 47, and the ends of the range.
  test('an alpha is stored as the nearest float32', () {
    for (final (text, number) in [
      ('0.000', 0.0),
      ('0.0', 0.0),
      ('0.300', 0.30000001192092896),
      ('0.3', 0.30000001192092896),
      ('0.25', 0.25),
      ('0.500', 0.5),
      ('0.700', 0.699999988079071),
      ('1.000', 1.0),
      ('1.00', 1.0),
      ('1.0', 1.0),
    ]) {
      final result = compile(
        catalogOf({
          'Sky.colorset/Contents.json': colourSet('1', '0.250', '0xC4', text),
        }),
      ) as CompiledCatalog;
      final colour =
          readAssetsCar(result.assetsCar!).assets.single.renditions.single
              as CarColour;
      expect(
        (colour.red, colour.green, colour.blue, colour.alpha),
        (1 / 255, 0.25, 196 / 255, number),
        reason: text,
      );
    }
  });

  test('a colour with the alpha 0.500 is not multiplied by it', () {
    final result = compile(
      catalogOf({
        'Sky.colorset/Contents.json': colourSet(
          '1.000',
          '0.250',
          '0.000',
          '0.500',
        ),
      }),
    ) as CompiledCatalog;
    final colour =
        readAssetsCar(result.assetsCar!).assets.single.renditions.single
            as CarColour;
    expect(
      (colour.red, colour.green, colour.blue, colour.alpha),
      (1.0, 0.25, 0.0, 0.5),
    );
  });

  group('a key or a value that is not on the closed list is out of scope:', () {
    const logo = 'Logo.imageset/Contents.json';
    const sky = 'Sky.colorset/Contents.json';
    const appIcon = 'AppIcon.appiconset/Contents.json';
    Map<String, Object?> images(List<Object?> entries) =>
        contents({'images': entries});
    const slot = {
      'filename': 'logo.png',
      'idiom': 'universal',
      'scale': '1x', //
    };
    const iconSlot = {
      'filename': 'icon.png',
      'idiom': 'universal',
      'platform': 'ios',
      'size': '1024x1024',
    };
    Map<String, Object?> colours(Map<String, Object?> change) => contents({
      'colors': [
        {
          'idiom': 'universal',
          'color': {
            'color-space': 'srgb',
            'components': {
              'red': '0.100',
              'green': '0.200',
              'blue': '0.300',
              'alpha': '1.000',
            },
          },
          ...change,
        },
      ],
    });
    // The path of the Contents.json, what it holds, and what the reason must say beside that path.
    for (final (what, path, json, reason)
        in <(String, String, Object, List<String>)>[
          (
            'an author that is no text',
            'Contents.json',
            {
              'info': {'author': 1, 'version': 1},
            },
            ['"author"', '1'],
          ),
          (
            'an author that is null',
            'Contents.json',
            {
              'info': {'author': null, 'version': 1},
            },
            ['"author"', 'null'],
          ),
          (
            'an info without its author',
            logo,
            {
              'images': [slot],
              'info': {'version': 1},
            },
            ['"author"', 'missing'],
          ),
          (
            'another version',
            'Contents.json',
            {
              ...contents(),
              'info': {'author': 'xcode', 'version': 2},
            },
            ['"version"', '2'],
          ),
          (
            'a version of 1.0',
            'Contents.json',
            '{"info": {"author": "xcode", "version": 1.0}}',
            ['"version"', '1.0'],
          ),
          (
            'a version in a text',
            'Contents.json',
            {
              ...contents(),
              'info': {'author': 'xcode', 'version': '1'},
            },
            ['"version"', '"1"'],
          ),
          (
            'an info with one more key',
            'Contents.json',
            {
              ...contents(),
              'info': {'author': 'xcode', 'version': 1, 'x': 1},
            },
            ['"x"'],
          ),
          (
            'an info without its version',
            'Contents.json',
            {
              'info': {'author': 'xcode'},
            },
            ['"version"', 'missing'],
          ),
          (
            'an info that is no object',
            'Contents.json',
            {'info': 'xcode'},
            ['"info"'],
          ),
          (
            'one more key for the catalog',
            'Contents.json',
            contents({
              'properties': {'provides-namespace': true},
            }),
            ['"properties"'],
          ),
          ('a Contents.json that holds null', logo, 'null', ['null']),
          ('a Contents.json that holds a list', logo, '[]', ['a list']),
          (
            'one more key for an image set',
            logo,
            contents({
              'images': [slot],
              'properties': {},
            }),
            ['"properties"'],
          ),
          (
            'an image set without images',
            logo,
            contents(),
            ['"images"', 'missing'],
          ),
          (
            'images that are no list',
            logo,
            contents({
              'images': {'1x': slot},
            }),
            ['"images"'],
          ),
          ('a list of no images', logo, images([]), ['"images"']),
          (
            'an image that is no object',
            logo,
            images(['logo.png']),
            ['image 1', '"logo.png"'],
          ),
          (
            'a dark image',
            logo,
            images([
              slot,
              {...slot, 'scale': '2x', 'appearances': []},
            ]),
            ['image 2', '"appearances"'],
          ),
          (
            'another idiom',
            logo,
            images([
              {...slot, 'idiom': 'iphone'},
            ]),
            ['image 1', '"idiom"', '"iphone"'],
          ),
          (
            'an image without an idiom',
            logo,
            images([
              {'filename': 'logo.png', 'scale': '1x'},
            ]),
            ['"idiom"', 'missing'],
          ),
          (
            'another scale',
            logo,
            images([
              {...slot, 'scale': '4x'},
            ]),
            ['"scale"', '"4x"'],
          ),
          (
            'a scale that is a number',
            logo,
            images([
              {...slot, 'scale': 1},
            ]),
            ['image 1', '"scale"', '1'],
          ),
          (
            'an image without a scale',
            logo,
            images([
              {'filename': 'logo.png', 'idiom': 'universal'},
            ]),
            ['"scale"', 'missing'],
          ),
          (
            'an empty slot with another key',
            logo,
            images([
              {'idiom': 'universal', 'scale': '1x', 'unassigned': true},
            ]),
            ['"unassigned"'],
          ),
          (
            'a file name that is no text',
            logo,
            images([
              {...slot, 'filename': null},
            ]),
            ['"filename"', 'null'],
          ),
          (
            'two empty slots at one scale',
            logo,
            images([
              {'idiom': 'universal', 'scale': '2x'},
              {'idiom': 'universal', 'scale': '2x'},
            ]),
            ['image 2', '2x'],
          ),
          (
            'an icon set of two images',
            appIcon,
            images([iconSlot, iconSlot]),
            ['image 1', '"platform"'],
          ),
          (
            'an icon for another platform',
            appIcon,
            images([
              {...iconSlot, 'platform': 'watchos'},
            ]),
            ['"platform"', '"watchos"'],
          ),
          (
            'an icon of another size',
            appIcon,
            images([
              {...iconSlot, 'size': '60x60'},
            ]),
            ['"size"', '"60x60"'],
          ),
          (
            'an icon with a scale',
            appIcon,
            images([
              {...iconSlot, 'scale': '1x'},
            ]),
            ['"scale"'],
          ),
          (
            'an icon without a size',
            appIcon,
            images([
              {'filename': 'icon.png', 'idiom': 'universal', 'platform': 'ios'},
            ]),
            ['"size"', 'missing'],
          ),
          (
            'an image set\'s images in a colour set',
            sky,
            images([slot]),
            ['"images"'],
          ),
          (
            'colours that are no list',
            sky,
            contents({'colors': 1}),
            ['"colors"'],
          ),
          (
            'a list of no colours',
            sky,
            contents({'colors': <Object>[]}),
            ['"colors"'],
          ),
          (
            'two colours',
            sky,
            contents({
              'colors': [
                (colours({})['colors'] as List)[0],
                (colours({})['colors'] as List)[0],
              ],
            }),
            ['"colors"'],
          ),
          (
            'another idiom of a colour',
            sky,
            colours({'idiom': 'ipad'}),
            ['"idiom"', '"ipad"'],
          ),
          (
            'a colour with an appearance',
            sky,
            colours({'appearances': <Object>[]}),
            ['"appearances"'],
          ),
          (
            'a colour that is no object',
            sky,
            colours({'color': 'red'}),
            ['"color"'],
          ),
          (
            'another colour space',
            sky,
            colours({
              'color': {
                'color-space': 'display-p3',
                'components': <String, Object>{},
              },
            }),
            ['"color-space"', '"display-p3"'],
          ),
          (
            'a colour with a platform',
            sky,
            colours({
              'color': {'platform': 'ios', 'reference': 'systemRed'},
            }),
            ['"platform"'],
          ),
          (
            'a colour without components',
            sky,
            colours({
              'color': {'color-space': 'srgb'},
            }),
            ['"components"', 'missing'],
          ),
          (
            'one more component',
            sky,
            colours({
              'color': {
                'color-space': 'srgb',
                'components': {
                  'red': '0.100',
                  'green': '0.200',
                  'blue': '0.300',
                  'alpha': '1.000',
                  'white': '1.000',
                },
              },
            }),
            ['"white"'],
          ),
          (
            'a component that is missing',
            sky,
            colours({
              'color': {
                'color-space': 'srgb',
                'components': {
                  'red': '0.100',
                  'green': '0.200',
                  'alpha': '1.000',
                },
              },
            }),
            ['"blue"', 'missing'],
          ),
          for (final value in [
            ...['256', '-1', '01', '00', '1255', '+1', '1 ', '1\n'],
            ...['0xff', '0xfF', '0XFF', 'FF', '0xFFF', '0xF', '0x', '0xG0'],
            ...['-0.0', '-0.00', '-0.000', '+0.2', '10.0', '--0.1'],
            ...['0.2000', '0.', '.200', '0,200', '0.2 ', ' 0.200', '0.200\n'],
            ...['1e0', '0.1e1', '\u0661.0', ''],
          ])
            (
              'the component ${jsonEncode(value)}',
              sky,
              colourSet('0.100', value, '0.300'),
              [
                '"green"',
                jsonEncode(value),
                ...['"0.200"', '"0" to "255"', '"0x00" to "0xFF"'],
              ],
            ),
          for (final value in [
            ...['1', '0', '255', '0xFF', '-1.000', '-0.000', '-0.100', '-0.0'],
            ...['1.0000', '0.3000', '1.001', '1.01', '1.1', '1.200', '2.000'],
            ...['00.3', '1.', '0.', '.300', '.3', '0.300 ', '0.300\n', ''],
          ])
            (
              'the alpha ${jsonEncode(value)}',
              sky,
              colourSet('0.100', '0.200', '0.300', value),
              ['"alpha"', jsonEncode(value), '"0.0" to "1.000"', 'three'],
            ),
          (
            'a component that is a number',
            sky,
            '{"colors": [{"idiom": "universal", "color": {"color-space": "srgb", "components": {"red": 0.2, "green": "0.200", "blue": "0.200", "alpha": "1.000"}}}], "info": {"author": "xcode", "version": 1}}',
            ['"red"', '0.2', '"0.200"'],
          ),
          (
            'a key that is there twice',
            logo,
            '{"images": [{"filename": "gone.png", "filename": "logo.png", "idiom": "universal", "scale": "1x"}], "info": {"author": "xcode", "version": 1}}',
            ['twice'],
          ),
          (
            'a byte order mark',
            logo,
            '\uFEFF${jsonEncode(images([slot]))}',
            ['byte order mark'],
          ),
          (
            'a byte order mark of UTF-16',
            logo,
            [0xFF, 0xFE, 0x7B, 0, 0x7D, 0],
            ['byte order mark'],
          ),
        ]) {
      test(what, () {
        final result = compile(
          catalogOf({
            if (path == appIcon) 'AppIcon.appiconset/icon.png': icon,
            'Logo.imageset/Contents.json': imageSet({'1x': 'logo.png'}),
            'Logo.imageset/logo.png': dot(1, 2, 3),
            'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
            path: json,
          }),
          appIcon: path == appIcon ? 'AppIcon' : null,
        );
        // The image that no slot of a changed set names is warned about.
        expect(result, outOfScope(['"$path"', ...reason], warnings: anything));
      });
    }
  });

  group(
    'a file or a folder that is not on the closed list is out of scope:',
    () {
      final logo = {
        'Contents.json': contents(),
        'Logo.imageset/Contents.json': imageSet({'1x': 'logo.png'}),
        'Logo.imageset/logo.png': dot(1, 2, 3),
      };
      final sky = colourSet('0.100', '0.200', '0.300');
      for (final (what, more, reason)
          in <(String, Map<String, Object>, List<String>)>[
            (
              'a group folder whose Contents.json has another key',
              {
                'Brand/Contents.json': contents({
                  'properties': {'provides-namespace': true},
                }),
              },
              ['"Brand/Contents.json"', '"properties"'],
            ),
            (
              'a group folder whose Contents.json has another info',
              {
                'Brand/Old/Contents.json': {
                  'info': {'author': 'xcode', 'version': 2},
                },
              },
              ['"Brand/Old/Contents.json"', '"version" is 2'],
            ),
            for (final file in ['', '{', '{,}'])
              (
                'a group folder whose Contents.json is broken: "$file"',
                {'Brand/Contents.json': file},
                ['"Brand/Contents.json"', 'not JSON'],
              ),
            (
              'a set of another type in a group folder',
              {'Brand/Font.dataset/Contents.json': contents()},
              ['"Brand/Font.dataset"'],
            ),
            for (final file in [
              ...['README.md', '.DS_Store', 'logo.png', 'logo.PNG'],
              ...['notes.TXT', 'txt', 'notes.md', 'notes.txt/x'],
            ])
              (
                'a $file in a group folder',
                {
                  'Brand/Badge.imageset/Contents.json': imageSet({
                    '1x': 'b.png',
                  }),
                  'Brand/Badge.imageset/b.png': dot(1, 2, 3),
                  'Brand/$file': '',
                },
                ['"Brand/${file.split('/').first}"'],
              ),
            (
              'a group folder whose name has a point',
              {
                'Brand.v2/Badge.imageset/Contents.json': imageSet({'1x': null}),
              },
              ['"Brand.v2"'],
            ),
            (
              'a group folder in another, whose name has a point',
              {'Brand/Old.txt/Sky.colorset/Contents.json': sky},
              ['"Brand/Old.txt"'],
            ),
            (
              'two sets with one name, in two group folders',
              {
                'Brand/Sky.colorset/Contents.json': sky,
                'Brand/Old/Sky.colorset/Contents.json': sky,
              },
              ['"Sky"', 'name'],
            ),
            (
              'two sets with one name, one of them in a group folder',
              {
                'Brand/Logo.imageset/Contents.json': imageSet({'1x': 'b.png'}),
                'Brand/Logo.imageset/b.png': dot(1, 2, 3),
              },
              ['"Logo"', 'name'],
            ),
            (
              'a set of another type',
              {'Font.dataset/Contents.json': contents()},
              ['"Font.dataset"'],
            ),
            (
              'a set type in another case',
              {'Sky.ColorSet/Contents.json': sky},
              ['"Sky.ColorSet"'],
            ),
            (
              'a set folder without Contents.json',
              {'Sky.colorset/README.md': ''},
              ['"Sky.colorset"', 'Contents.json'],
            ),
            (
              'a contents.json in another case',
              {'Sky.colorset/contents.json': sky},
              ['"Sky.colorset"', 'Contents.json'],
            ),
            (
              'a README.md outside a set folder',
              {'README.md': ''},
              ['"README.md"'],
            ),
            (
              'a text file in the catalog folder',
              {'notes.txt': ''},
              ['"notes.txt"', 'no Contents.json names'],
            ),
            (
              'a .DS_Store in a colour set',
              {'Sky.colorset/Contents.json': sky, 'Sky.colorset/.DS_Store': ''},
              ['"Sky.colorset/.DS_Store"'],
            ),
            (
              'a folder named .DS_Store',
              {'Logo.imageset/.DS_Store/x': ''},
              ['"Logo.imageset/.DS_Store"'],
            ),
            ('a .ds_store in another case', {'.ds_store': ''}, ['".ds_store"']),
            (
              'a readme.md in another case',
              {'Logo.imageset/readme.md': ''},
              ['"Logo.imageset/readme.md"'],
            ),
            for (final file in ['old.Png', 'old.jpg', 'PNG', 'notes.txt'])
              (
                'a $file that no slot names',
                {'Logo.imageset/$file': dot(1, 2, 3)},
                ['"Logo.imageset/$file"', 'no Contents.json names'],
              ),
            for (final file in ['old.png', 'old.PNG'])
              (
                'a folder named like an image: $file',
                {'Logo.imageset/$file/x': ''},
                ['"Logo.imageset/$file"'],
              ),
            (
              'an image in a colour set',
              {
                'Sky.colorset/Contents.json': sky,
                'Sky.colorset/sky.png': dot(1, 2, 3),
              },
              ['"Sky.colorset/sky.png"'],
            ),
            (
              'an image named .PNG in a colour set',
              {
                'Sky.colorset/Contents.json': sky,
                'Sky.colorset/sky.PNG': dot(1, 2, 3),
              },
              ['"Sky.colorset/sky.PNG"'],
            ),
            (
              'a folder in a set folder',
              {
                'Logo.imageset/Inner.imageset/Contents.json': imageSet({
                  '1x': null,
                }),
              },
              ['"Logo.imageset/Inner.imageset"'],
            ),
            (
              'a folder named README.md',
              {'Logo.imageset/README.md/x': ''},
              ['"Logo.imageset/README.md"'],
            ),
            (
              'two sets with one name',
              {'Logo.colorset/Contents.json': sky},
              ['"Logo"', 'name'],
            ),
          ]) {
        test(what, () {
          expect(compile(catalogOf({...logo, ...more})), outOfScope(reason));
        });
      }

      test('a file that an app icon set does not name', () {
        for (final file in ['old.png', 'old.PNG', '.DS_Store']) {
          expect(
            compile(
              catalogOf({
                'AppIcon.appiconset/Contents.json': iconSet('icon.png'),
                'AppIcon.appiconset/icon.png': icon,
                'AppIcon.appiconset/$file': dot(1, 2, 3),
              }),
              appIcon: 'AppIcon',
            ),
            outOfScope(['"AppIcon.appiconset/$file"', 'no Contents.json']),
          );
        }
      });

      test('a catalog folder that is not named .xcassets', () {
        final catalog = catalogOf(logo);
        final renamed = catalog.renameSync('${catalog.parent.path}/Media');
        expect(compile(renamed), outOfScope(['"Media"', '.xcassets']));
      });

      test('a symbolic link, to a file, to a folder or to nothing', () {
        for (final (link, target) in [
          ('Logo.imageset/logo.png', 'outside.png'),
          ('Sky.colorset', 'outside.colorset'),
          ('Logo.imageset/README.md', 'nothing'),
          ('Logo.imageset/Contents.json', 'outside.colorset/Contents.json'),
        ]) {
          final catalog = catalogOf(logo);
          File('${catalog.parent.path}/outside.png')
              .writeAsBytesSync(dot(1, 2, 3));
          File('${catalog.parent.path}/outside.colorset/Contents.json')
            ..createSync(recursive: true)
            ..writeAsStringSync(jsonEncode(sky));
          final file = File('${catalog.path}/$link');
          if (file.existsSync()) file.deleteSync();
          try {
            Link(file.path).createSync('${catalog.parent.path}/$target');
          } on FileSystemException catch (e) {
            markTestSkipped('this Windows account cannot make links: $e');
            return;
          }
          expect(
            compile(catalog),
            outOfScope(['"$link"', 'link']),
            reason: link,
          );
        }
      });

      test(
        'a file name that points outside its set folder, which is not read',
        () {
          for (final name in [
            '../other.png',
            '../Logo.imageset/logo.png',
            './logo.png',
            'inner/logo.png',
            r'..\other.png',
            r'inner\logo.png',
            '/logo.png',
            'C:/logo.png',
            r'C:\logo.png',
            'C:logo.png',
            'logo.png:other.png',
          ]) {
            final catalog = catalogOf({
              'Logo.imageset/Contents.json': imageSet({'1x': name}),
            });
            // A PNG where the name would lead, that nothing says a word about.
            File('${catalog.path}/other.png').writeAsBytesSync([1]);
            final result = compile(catalog) as CatalogOutOfScope;
            expect(
              result.reason,
              stringContainsInOrder([
                'Logo.imageset/Contents.json',
                jsonEncode(name),
                'outside',
              ]),
            );
            expect(result.probableMistakes, isEmpty, reason: name);
          }
        },
      );

      test('a file that is not named .png', () {
        for (final name in [
          'logo.jpg',
          'logo.pdf',
          'logo.Png',
          'logo',
          '.',
          '..',
        ]) {
          expect(
            compile(
              catalogOf({
                'Logo.imageset/Contents.json': imageSet({'1x': name}),
                if (name.contains('logo')) 'Logo.imageset/$name': dot(1, 2, 3),
              }),
            ),
            outOfScope(['Logo.imageset', jsonEncode(name)]),
            reason: name,
          );
        }
      });

      test('a file name outside ASCII, however the disk writes it', () {
        for (final onDisk in ['caf\u00E9.png', 'cafe\u0301.png']) {
          expect(
            compile(
              catalogOf({
                'Logo.imageset/Contents.json': imageSet({
                  '1x': 'caf\u00E9.png',
                }),
                'Logo.imageset/$onDisk': dot(1, 2, 3),
              }),
            ),
            outOfScope([
              'Logo.imageset',
              'caf\u00E9.png',
              'ASCII',
            ], warnings: anything),
          );
        }
      });

      test('a sound PNG that is not on the closed list', () {
        final profile = buildPng(
          1,
          1,
          2,
          [1, 2, 3],
          before: [
            chunk('iCCP', [0]),
          ],
        );
        expect(
          compile(catalogOf({...logo, 'Logo.imageset/logo.png': profile})),
          outOfScope(['"Logo.imageset/logo.png"', 'iCCP']),
        );
        // Grey in 16 bits, which actool stores in a second form as well.
        expect(
          compile(
            catalogOf({
              ...logo,
              'Logo.imageset/logo.png': pngFile([
                ihdr(1, 1, 2, bitDepth: 16),
                idat(const [0, 9, 9, 9, 9, 9, 9]),
                chunk('IEND'),
              ]),
            }),
          ),
          outOfScope(['"Logo"', '"logo.png"', 'only grey']),
        );
        // A tRNS that clears the only colour.
        expect(
          compile(
            catalogOf({
              ...logo,
              'Logo.imageset/logo.png': buildPng(
                2,
                1,
                2,
                [7, 8, 7, 7, 7, 7],
                before: [
                  chunk('tRNS', [0, 7, 0, 8, 0, 7]),
                ],
              ),
            }),
          ),
          outOfScope(['"Logo"', '"logo.png"', 'fully clear']),
        );
        // A JPEG by another name is no mistake that is known of.
        expect(
          compile(
            catalogOf({
              ...logo,
              'Logo.imageset/logo.png': [
                ...[0xFF, 0xD8, 0xFF, 0xE0, 0, 16], ...'JFIF'.codeUnits, //
              ],
            }),
          ),
          outOfScope(['"Logo.imageset/logo.png"', 'JPEG']),
        );
      });
    },
  );

  // Section 2, "With an icon file whose name ends in .PNG": R8's 56.
  test('an icon named .PNG is stored under its name, with a warning', () {
    CompiledCatalog named(String file) => compile(
      catalogOf({
        'AppIcon.appiconset/Contents.json': iconSet(file),
        'AppIcon.appiconset/$file': icon,
      }),
      appIcon: 'AppIcon',
    ) as CompiledCatalog;
    final lower = named('icon.png');
    final upper = named('icon.PNG');
    expect(upper.iconPngs, lower.iconPngs);
    expect(upper.partialInfoPlist, lower.partialInfoPlist);
    expect(
      latin1.decode(upper.assetsCar!).replaceAll('icon.PNG', 'icon.png'),
      latin1.decode(lower.assetsCar!),
    );
    expect(
      [
        for (final r in readAssetsCar(
          upper.assetsCar!,
        ).assets.single.renditions.whereType<CarBitmap>())
          r.fileName,
      ],
      ['icon.PNG', 'icon.PNG'],
    );
    expect(upper.warnings, [
      stringContainsInOrder(['"AppIcon.appiconset/icon.PNG"', '.PNG']),
    ]);
  });

  // Section 1: each of these gives the files of the same catalog without it.
  group('adds nothing:', () {
    final logo = {
      'Logo.imageset/Contents.json': imageSet({'1x': 'logo.png'}),
      'Logo.imageset/logo.png': dot(1, 2, 3),
    };
    for (final (what, files, warnings)
        in <(String, Map<String, Object>, Object)>[
          (
            'a .DS_Store in the catalog folder and in an image set',
            {...logo, '.DS_Store': 'x', 'Logo.imageset/.DS_Store': 'x'},
            isEmpty,
          ),
          (
            'an image that no slot names, which is not opened',
            {...logo, 'Logo.imageset/old.png': 'no PNG at all'},
            [contains('"Logo.imageset/old.png"')],
          ),
          (
            'an image named .PNG that no slot names, which is not opened',
            {...logo, 'Logo.imageset/old.PNG': 'no PNG at all'},
            isEmpty,
          ),
          for (final group in [
            ...['Brand 2', 'Gr\u00F6\u00DFe', '\u6807\u5FD7', 'imageset'],
            ...['One/Two', 'One/Two/Three/Four'],
          ])
            (
              'a group folder around the set: $group',
              {for (final path in logo.keys) '$group/$path': logo[path]!},
              isEmpty,
            ),
          (
            'a group folder without a set',
            {
              ...logo,
              'Brand/Contents.json': contents(),
              'Brand/Old/Contents.json': {
                'info': {'author': 'someone', 'version': 1},
              },
              'Brand/Old/notes.txt': 'x',
              'Brand/.txt': 'x',
              'Brand/New/Contents.json': <String, Object>{},
            },
            isEmpty,
          ),
          (
            'a group folder whose set has files that change nothing',
            {
              for (final path in logo.keys) 'Brand/$path': logo[path]!,
              'Brand/Logo.imageset/Contents.json': imageSet({
                '1x': 'logo.png',
                '2x': 'gone.png',
              }),
              'Brand/Logo.imageset/.DS_Store': 'x',
              'Brand/Logo.imageset/README.md': 'x',
              'Brand/Logo.imageset/old.png': 'no PNG at all',
            },
            unorderedEquals([
              contains('"Brand/Logo.imageset/old.png"'),
              stringContainsInOrder([
                '"Brand/Logo.imageset/Contents.json"',
                '"gone.png"',
              ]),
            ]),
          ),
          (
            'an entry whose file is not there, when another\'s is',
            {
              ...logo,
              'Logo.imageset/Contents.json': imageSet({
                '1x': 'logo.png',
                '2x': 'gone.png',
                '3x': 'gone.png',
              }),
            },
            [
              stringContainsInOrder([
                '"Logo.imageset/Contents.json"',
                '"gone.png"',
              ]),
            ],
          ),
          (
            'an entry whose file has a name in another case, when another\'s is '
                'there',
            {
              ...logo,
              'Logo.imageset/Contents.json': imageSet({
                '1x': 'logo.png',
                '2x': 'Large.png',
              }),
              'Logo.imageset/large.png': dot(4, 5, 6),
            },
            [
              stringContainsInOrder(['"Large.png"', '"large.png"', 'case']),
            ],
          ),
          (
            'an entry that differs only in case from another\'s file',
            {
              ...logo,
              'Logo.imageset/Contents.json': imageSet({
                '1x': 'logo.png',
                '2x': 'Logo.png',
              }),
            },
            [
              stringContainsInOrder(['"Logo.png"', '"logo.png"', 'case']),
            ],
          ),
        ]) {
      test(what, () {
        final alone = compile(catalogOf(logo)) as CompiledCatalog;
        final result = compile(catalogOf(files)) as CompiledCatalog;
        expect(result.assetsCar, alone.assetsCar);
        expect(result.iconPngs, isEmpty);
        expect(result.partialInfoPlist, alone.partialInfoPlist);
        expect(result.warnings, warnings);
        expect(result.notes, isEmpty);
      });
    }
  });

  test('an empty group folder adds nothing, alone or beside a set', () {
    final sky = {
      'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
    };
    for (final files in [sky, <String, Object>{}]) {
      final catalog = catalogOf(files);
      final alone = compile(catalog) as CompiledCatalog;
      Directory('${catalog.path}/Brand/Old').createSync(recursive: true);
      final result = compile(catalog) as CompiledCatalog;
      expect(result.assetsCar, alone.assetsCar);
      expect(result.warnings, isEmpty);
      expect(result.notes, isEmpty);
    }
  });

  test('group folders with sets of both types and a set beside them are one catalog', () {
    Map<String, Object> set(String path, int blue) => {
      '$path/Contents.json': imageSet({'1x': 'dot.png'}),
      '$path/dot.png': dot(0, 0, blue),
    };
    final result = compile(
      catalogOf({
        ...set('B.imageset', 2),
        ...set('One/C.imageset', 3),
        ...set('One/A.imageset', 1),
        ...set('Two/Three/D.imageset', 4),
        'Two/E.colorset/Contents.json': colourSet('0.5', '0.200', '0.300'),
      }),
    ) as CompiledCatalog;
    expect(
      [
        for (final asset in readAssetsCar(result.assetsCar!).assets)
          (
            asset.name,
            switch (asset.renditions.single) {
              CarBitmap(:final pixels) => pixels.first,
              CarColour(:final red) => red,
            },
          ),
      ],
      [('A', 1), ('B', 2), ('C', 3), ('D', 4), ('E', 0.5)],
    );
  });

  test('one file at two scales gives a rendition for each', () {
    final result = compile(
      catalogOf({
        'Logo.imageset/Contents.json': imageSet({
          '1x': 'logo.png',
          '3x': 'logo.png',
        }),
        'Logo.imageset/logo.png': dot(1, 2, 3),
      }),
    ) as CompiledCatalog;
    expect(result.warnings, isEmpty);
    expect(
      [
        for (final r in readAssetsCar(
          result.assetsCar!,
        ).assets.single.renditions.cast<CarBitmap>())
          (r.scale, r.fileName, r.pixels.join(' ')),
      ],
      [(1, 'logo.png', '3 2 1 255'), (3, 'logo.png', '3 2 1 255')],
    );
  });

  test('an image named .PNG is stored under its name, with a warning', () {
    final result = compile(
      catalogOf({
        'Logo.imageset/Contents.json': imageSet({
          '1x': 'logo.PNG',
          '2x': 'logo.PNG',
        }),
        'Logo.imageset/logo.PNG': dot(1, 2, 3),
      }),
    ) as CompiledCatalog;
    expect(
      [
        for (final r in readAssetsCar(
          result.assetsCar!,
        ).assets.single.renditions.cast<CarBitmap>())
          (r.scale, r.fileName),
      ],
      [(1, 'logo.PNG'), (2, 'logo.PNG')],
    );
    expect(result.warnings, [
      stringContainsInOrder(['"Logo.imageset/logo.PNG"', '.PNG']),
    ]);
  });

  test('a README.md in a set folder of any type is ignored', () {
    final result = compile(
      catalogOf({
        'AppIcon.appiconset/Contents.json': iconSet('icon.png'),
        'AppIcon.appiconset/icon.png': icon,
        'AppIcon.appiconset/README.md': 'The icon.',
        'Logo.imageset/Contents.json': imageSet({'1x': 'logo.png'}),
        'Logo.imageset/logo.png': dot(1, 2, 3),
        'Logo.imageset/README.md': 'The logo.',
        'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
        'Sky.colorset/README.md': 'The sky.',
      }),
      appIcon: 'AppIcon',
    ) as CompiledCatalog;
    expect(
      [for (final asset in readAssetsCar(result.assetsCar!).assets) asset.name],
      ['AppIcon', 'Logo', 'Sky'],
    );
  });

  group('a probable mistake puts the catalog out of scope, and is listed:', () {
    const logo = 'Logo.imageset';
    final slot = imageSet({'1x': 'logo.png'});
    final png = dot(1, 2, 3);

    test('a named file that is missing', () {
      final missing = [
        '"$logo/Contents.json", image 1',
        '"logo.png"',
        'not in',
      ];
      expect(
        compile(catalogOf({'$logo/Contents.json': slot})),
        outOfScope(missing, mistakes: [missing]),
      );
    });

    test('a named file whose name on disk has another case, on any system', () {
      for (final (named, onDisk) in [
        ('logo.png', 'Logo.png'),
        ('Logo.png', 'logo.png'),
        ('LOGO.png', 'logo.PNG'),
        ('logo.PNG', 'logo.png'),
      ]) {
        final wrong = [
          '"$logo/Contents.json"',
          '"$named"',
          '"$onDisk"',
          'case',
        ];
        expect(
          compile(
            catalogOf({
              '$logo/Contents.json': imageSet({'1x': named}),
              '$logo/$onDisk': png,
            }),
          ),
          outOfScope(wrong, mistakes: [wrong]),
        );
      }
    });

    test('a missing file once, in a set where no other file is there', () {
      final missing = [
        ['"gone.png"'],
        ['"lost.png"'],
      ];
      expect(
        compile(
          catalogOf({
            '$logo/Contents.json': imageSet({
              '1x': 'gone.png',
              '2x': 'gone.png',
              '3x': 'lost.png',
            }),
          }),
        ),
        outOfScope(missing.first, mistakes: missing),
      );
    });

    test('a missing icon', () {
      final missing = ['AppIcon.appiconset', '"icon.png"', 'not in'];
      expect(
        compile(
          catalogOf({'AppIcon.appiconset/Contents.json': iconSet('icon.png')}),
          appIcon: 'AppIcon',
        ),
        outOfScope(missing, mistakes: [missing]),
      );
    });

    test('but not the sizes of a set that has an icon for each size', () {
      Map<String, Object> icon(String file, String size) => {
        'size': size, 'idiom': 'iphone', 'filename': file, 'scale': '2x', //
      };
      for (final (images, reason) in [
        ([icon('a.png', '20x20'), icon('b.png', '40x40')], 'missing'),
        ([icon('a.png', '20x20')], '"20x20"'),
      ]) {
        expect(
          compile(
            catalogOf({
              'AppIcon.appiconset/Contents.json': contents({'images': images}),
              'AppIcon.appiconset/a.png': square(40),
              if (images.length > 1) 'AppIcon.appiconset/b.png': square(80),
            }),
            appIcon: 'AppIcon',
          ),
          outOfScope(['AppIcon.appiconset', reason]),
        );
      }
    });

    test('two images at one scale, whatever their files are', () {
      for (final second in ['other.png', 'logo.png']) {
        final twice = ['$logo/Contents.json', 'image 2', '"$second"', '1x'];
        expect(
          compile(
            catalogOf({
              '$logo/Contents.json': contents({
                'images': [
                  for (final file in ['logo.png', second])
                    {'filename': file, 'idiom': 'universal', 'scale': '1x'},
                ],
              }),
              '$logo/logo.png': png,
              '$logo/other.png': png,
            }),
          ),
          outOfScope(
            twice,
            mistakes: [twice],
            warnings: second == 'other.png'
                ? isEmpty
                : [contains('"$logo/other.png"')],
          ),
        );
      }
    });

    // R8's 65, and the other order by the maintainer's decision.
    test('two images at one scale of which only one names a file', () {
      const slot = {'idiom': 'universal', 'scale': '2x'};
      const named = {...slot, 'filename': 'logo.png'};
      const other = {
        'idiom': 'universal',
        'scale': '1x',
        'filename': 'other.png',
      };
      for (final (images, at) in [
        ([slot, named], 'image 2'),
        ([named, slot], 'image 2'),
        ([slot, other, named], 'image 3'),
      ]) {
        final twice = ['$logo/Contents.json', at, '2x', '"logo.png"'];
        expect(
          compile(
            catalogOf({
              '$logo/Contents.json': contents({'images': images}),
              '$logo/logo.png': png,
              if (images.contains(other)) '$logo/other.png': png,
            }),
          ),
          outOfScope(twice, mistakes: [twice]),
        );
      }
    });

    test('a missing file also when its name does not end in .png', () {
      expect(
        compile(
          catalogOf({
            '$logo/Contents.json': imageSet({'1x': 'logo.jpg'}),
          }),
        ),
        outOfScope(
          ['"logo.jpg"', 'does not end in .png'],
          mistakes: [
            ['"logo.jpg"', 'not in'],
          ],
        ),
      );
    });

    test('and the limits of the other sets are still checked', () {
      expect(
        compile(
          catalogOf({
            '$logo/Contents.json': imageSet({'1x': 'gone.png'}),
            'Sky.colorset/Contents.json': colourSet(
              '0.100',
              '0.200',
              '0.300',
              '1.4',
            ),
          }),
        ),
        outOfScope(
          ['"Sky.colorset/Contents.json"', '"1.4"'],
          mistakes: [
            ['gone.png'],
          ],
        ),
      );
      // Whether this set has an image is not known, so that is no reason.
      expect(
        compile(
          catalogOf({
            '$logo/Contents.json': imageSet({'1x': 'gone.png'}),
            'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
          }),
        ),
        outOfScope(
          ['gone.png'],
          mistakes: [
            ['gone.png'],
          ],
        ),
      );
    });

    test('a JSON file that is broken, with the line where it is', () {
      for (final (text, line) in [
        ('{\n  "images": [\n    {"scale": "1x",}\n  ]\n}', 'line 3'),
        ('{"images": []}}', 'line 1'),
        ("{\n'images': []}", 'line 2'),
        // A file of spaces and line breaks was not observed: only one of 0 bytes, and a text that starts and does not end.
        (' ', 'line 1'),
        ('\n \n', 'line 3'),
      ]) {
        final broken = ['"$logo/Contents.json"', 'not JSON', line];
        expect(
          compile(
            catalogOf({'$logo/Contents.json': text, '$logo/logo.png': png}),
          ),
          outOfScope(broken, mistakes: [broken]),
          reason: text,
        );
      }
    });

    test('a damaged PNG, and a .png that is none', () {
      final cut = png.sublist(0, png.length - 1);
      for (final bytes in [cut, 'GIF89a'.codeUnits, <int>[]]) {
        final damaged = ['"$logo/logo.png"', 'PNG'];
        expect(
          compile(
            catalogOf({'$logo/Contents.json': slot, '$logo/logo.png': bytes}),
          ),
          outOfScope(damaged, mistakes: [damaged]),
        );
      }
    });

    test('every one that is found, in the order of the sets', () {
      expect(
        compile(
          catalogOf({
            'A.imageset/Contents.json': imageSet({
              '1x': 'a.png',
              '2x': 'b.png',
            }),
            'B.colorset/Contents.json': '{,}',
            'C.imageset/Contents.json': imageSet({
              '1x': 'c.png',
              '2x': 'gone.png',
              '3x': 'd.png',
            }),
            'C.imageset/c.png': png,
            'C.imageset/d.png': 'x',
          }),
        ),
        outOfScope(
          warnings: [contains('"gone.png"')],
          ['A.imageset', 'a.png'],
          mistakes: [
            ['A.imageset', 'a.png'],
            ['A.imageset', 'b.png'],
            ['B.colorset', 'JSON'],
            ['C.imageset/d.png'],
          ],
        ),
      );
    });

    test(
      'also in a set that is out of scope anyway, whose reason comes first',
      () {
        // The first three entries of a per-size icon set (section 1), of which two have one file.
        Map<String, Object> icon(
          String idiom,
          String size,
          String scale,
          String file,
        ) => {'size': size, 'idiom': idiom, 'filename': file, 'scale': scale};
        expect(
          compile(
            catalogOf({
              'A.imageset/Contents.json': imageSet({'1x': 'a.png'}),
              'AppIcon.appiconset/Contents.json': contents({
                'images': [
                  icon('iphone', '20x20', '2x', 'Icon-40.png'),
                  icon('iphone', '20x20', '3x', 'Icon-60.png'),
                  icon('ipad', '20x20', '2x', 'Icon-40.png'),
                ],
              }),
              'AppIcon.appiconset/Icon-60.png': png,
            }),
            appIcon: 'AppIcon',
          ),
          outOfScope(
            ['AppIcon.appiconset', 'missing'],
            mistakes: [
              ['A.imageset', 'a.png'],
              ['AppIcon.appiconset', '"iphone" "20x20" "2x"', 'Icon-40.png'],
              ['AppIcon.appiconset', '"ipad" "20x20" "2x"', 'Icon-40.png'],
            ],
          ),
        );
      },
    );
  });

  test(
    'out of scope wins over a missing app icon set, which is then listed',
    () {
      final noSet = ['app icon set', '"AppIcon"'];
      final sky = colourSet('0.100', '0.200', '0.300');
      for (final (files, reason) in <(Map<String, Object>, List<String>)>[
        // A folder that actool may take for the icon.
        ({'AppIcon.icon/icon.json': contents()}, ['"AppIcon.icon"']),
        (
          {
            'Sky.colorset/Contents.json': colourSet(
              '0.100',
              '0.200',
              '0.300',
              '1.4',
            ),
          },
          ['"Sky.colorset/Contents.json"', '"1.4"'],
        ),
      ]) {
        expect(
          compile(catalogOf(files), appIcon: 'AppIcon'),
          outOfScope(reason, mistakes: [noSet]),
        );
      }
      final gone = ['Logo.imageset', 'logo.png'];
      expect(
        compile(
          catalogOf({
            'Logo.imageset/Contents.json': imageSet({'1x': 'logo.png'}),
            'Sky.colorset/Contents.json': sky,
          }),
          appIcon: 'AppIcon',
        ),
        outOfScope(gone, mistakes: [gone, noSet]),
      );
      // A set whose own Contents.json is broken is there.
      final broken = ['AppIcon.appiconset', 'JSON'];
      expect(
        compile(
          catalogOf({'AppIcon.appiconset/Contents.json': '{,}'}),
          appIcon: 'AppIcon',
        ),
        outOfScope(broken, mistakes: [broken]),
      );
    },
  );

  test('a broken Contents.json that is not a set\'s is no known mistake', () {
    for (final (path, bytes, reason) in [
      ('Contents.json', utf8.encode('{'), ['not JSON', 'line 1']),
      ('Contents.json', <int>[], ['not JSON', 'line 1']),
      ('Contents.json', utf8.encode('{\n"info",}'), ['not JSON', 'line 2']),
      // A file that is not UTF-8, a set's too.
      ('Contents.json', [0x7B, 0x22, 0xE9, 0x22, 0x7D], ['not UTF-8']),
      ('Sky.colorset/Contents.json', [0x7B, 0x22, 0xE9], ['not UTF-8']),
    ]) {
      expect(
        compile(catalogOf({path: bytes})),
        outOfScope(['"$path"', ...reason]),
      );
    }
  });

  group('a setting past a limit is out of scope, with its value:', () {
    final sky = {
      'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
    };

    test(
      'a deployment target below 13.0 or above 26.5, for an empty catalog too',
      () {
        for (final target in ['12.0', '26.6', '26.5.1', '015']) {
          for (final files in [sky, <String, Object>{}]) {
            expect(
              compile(catalogOf(files), deploymentTarget: target),
              outOfScope(['"$target"', '13.0', '26.5']),
            );
          }
        }
        expect(
          compile(
            catalogOf({
              'Logo.imageset/Contents.json': imageSet({'1x': 'logo.png'}),
            }),
            deploymentTarget: '9.0',
          ),
          outOfScope(
            ['"9.0"'],
            mistakes: [
              ['logo.png'],
            ],
          ),
        );
      },
    );

    test('other devices than iphone and ipad, or none', () {
      for (final (devices, shown) in [
        (<String>{}, 'none'),
        ({'mac', 'iphone'}, '"iphone", "mac"'),
        ({'tv'}, '"tv"'),
      ]) {
        for (final files in [sky, <String, Object>{}]) {
          expect(
            compile(catalogOf(files), devices: devices),
            outOfScope(['devices', shown]),
          );
        }
      }
    });

    test('more than 126 names', () {
      Map<String, Object> skies(int count) => {
        for (var i = 0; i < count; i++)
          'Sky$i.colorset/Contents.json': sky.values.single,
      };
      expect(compile(catalogOf(skies(126))), isA<CompiledCatalog>());
      expect(compile(catalogOf(skies(127))), outOfScope(['127 names', '126']));
      // The app icon set is one of them.
      final app = {
        'AppIcon.appiconset/Contents.json': iconSet('icon.png'),
        'AppIcon.appiconset/icon.png': icon,
      };
      expect(
        compile(catalogOf({...app, ...skies(125)}), appIcon: 'AppIcon'),
        isA<CompiledCatalog>(),
      );
      expect(
        compile(catalogOf({...app, ...skies(126)}), appIcon: 'AppIcon'),
        outOfScope(['127 names', '126']),
      );
    });

    test('an app icon name that is not ASCII', () {
      const name = 'Ic\u00F4ne';
      expect(
        compile(
          catalogOf({
            '$name.appiconset/Contents.json': iconSet('icon.png'),
            '$name.appiconset/icon.png': icon,
          }),
          appIcon: name,
        ),
        outOfScope([name, 'ASCII']),
      );
    });
  });

  test(
    'Flutter\'s launch image, with its README.md and no Contents.json in the '
    'catalog folder',
    () {
      // Section 14: three PNGs of one clear pixel in grey with alpha.
      final launchImage = {
        'LaunchImage.imageset/Contents.json': imageSet({
          '1x': 'LaunchImage.png',
          '2x': 'LaunchImage@2x.png',
          '3x': 'LaunchImage@3x.png',
        }),
        for (final scale in ['', '@2x', '@3x'])
          'LaunchImage.imageset/LaunchImage$scale.png': buildPng(1, 1, 4, [
            0,
            0,
          ]),
        'LaunchImage.imageset/README.md': '# Launch Screen Assets\n',
      };
      for (final (more, appIcon) in [
        (<String, Object>{}, null),
        (
          {
            'AppIcon.appiconset/Contents.json': iconSet('icon.png'),
            'AppIcon.appiconset/icon.png': icon,
          },
          'AppIcon',
        ),
      ]) {
        final result = compile(
          catalogOf({...launchImage, ...more}),
          appIcon: appIcon,
        ) as CompiledCatalog;
        final asset = readAssetsCar(result.assetsCar!).assets.last;
        expect((asset.name, asset.kind), ('LaunchImage', CarKind.image));
        expect(
          [
            for (final r in asset.renditions.cast<CarBitmap>())
              (
                r.scale,
                r.fileName,
                r.width,
                r.height,
                r.grey,
                r.opaque,
                r.pixels.join(' '),
              ),
          ],
          [
            (1, 'LaunchImage.png', 1, 1, true, false, '0 0'),
            (2, 'LaunchImage@2x.png', 1, 1, true, false, '0 0'),
            (3, 'LaunchImage@3x.png', 1, 1, true, false, '0 0'),
          ],
        );
        expect(result.iconPngs, hasLength(appIcon == null ? 0 : 2));
      }
    },
  );

  group('the public sample', () {
    const sample = '../../samples/plugins_demo';

    test('has an app catalog that compiles', () {
      final catalog = Directory('$sample/ios/Runner/Assets.xcassets');
      final result = compile(catalog, appIcon: 'AppIcon') as CompiledCatalog;
      expect(result.warnings, isEmpty);
      final [appIcon, colour] = readAssetsCar(result.assetsCar!).assets;
      expect((appIcon.name, appIcon.kind), ('AppIcon', CarKind.appIcon));
      final source = decodePng(
        File('${catalog.path}/AppIcon.appiconset/icon-1024.png')
            .readAsBytesSync(),
      ).rgba;
      for (final r in appIcon.renditions.cast<CarBitmap>()) {
        expect((r.fileName, r.width, r.opaque), ('icon-1024.png', 1024, true));
        for (var i = 0; i < source.length; i += 4) {
          // Opaque, so premultiplied by 1: blue, green, red, alpha.
          if (r.pixels[i] != source[i + 2] ||
              r.pixels[i + 1] != source[i + 1] ||
              r.pixels[i + 2] != source[i] ||
              r.pixels[i + 3] != 255) {
            fail('${r.idiom}: pixel ${i ~/ 4}');
          }
        }
      }
      final CarColour(:red, :green, :blue) =
          colour.renditions.single as CarColour;
      expect(colour.name, 'LaunchBackground');
      expect(
        (red, green, blue), // section 10
        (0.20000000298023224, 0.4000000059604645, 0.6000000238418579),
      );
      expect(
        [
          for (final MapEntry(key: name, value: file)
              in result.iconPngs.entries)
            (name, decodePng(file).width, decodePng(file).height),
        ],
        [
          ('AppIcon60x60@2x.png', 120, 120),
          ('AppIcon76x76@2x~ipad.png', 152, 152),
        ],
      );
      expect(result.partialInfoPlist, hasLength(713));
    });

    test('has a plugin catalog with a dark image, which is out of scope', () {
      final catalog = Directory(
        '$sample/packages/demo_assets/ios/demo_assets/Sources/demo_assets/Assets.xcassets',
      );
      expect(
        compile(catalog),
        outOfScope(['DemoImage.imageset', 'image 2', '"appearances"']),
      );
    });
  });

  test('a folder named Contents.json is not passed over', () {
    expect(
      compile(catalogOf({'Contents.json/README.md': ''})),
      outOfScope(['"Contents.json"', 'folder']),
    );
    expect(
      compile(catalogOf({'Sky.colorset/Contents.json/README.md': ''})),
      outOfScope(['"Sky.colorset/Contents.json"', 'folder']),
    );
  });

  test('the path of the folder is read in any form', () {
    final catalog = catalogOf({
      'AppIcon.appiconset/Contents.json': iconSet(null),
      'Contents.json': contents(),
      'Logo.imageset/Contents.json': imageSet({'1x': null}),
    });
    final colours = catalogOf({
      'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
    });
    for (final end in [
      '',
      '/',
      Platform.pathSeparator,
      '/.',
      '/../Media.xcassets/',
    ]) {
      expect(
        compile(Directory('${catalog.path}$end'), appIcon: 'AppIcon'),
        isA<CompiledCatalog>().having((r) => r.warnings, 'warnings', noIcon),
        reason: end,
      );
      final result =
          compile(Directory('${colours.path}$end')) as CompiledCatalog;
      expect(
        readAssetsCar(result.assetsCar!).assets.single.name,
        'Sky',
        reason: end,
      );
    }
  });

  test('an app icon set with an empty list warns that there is no icon', () {
    expect(
      compile(
        catalogOf({
          'AppIcon.appiconset/Contents.json': contents({'images': <Object>[]}),
        }),
        appIcon: 'AppIcon',
      ),
      outOfScope(['AppIcon.appiconset', '"images"'], warnings: noIcon),
    );
  });

  test(
    'where two names can differ only by case, each is a file of its own',
    () {
      final files = {
        'Logo.imageset/Contents.json': imageSet({'1x': 'Logo.png'}),
        'Logo.imageset/Logo.png': dot(1, 2, 3),
        'Logo.imageset/logo.png': dot(4, 5, 6),
      };
      expect(
        compile(catalogOf(files)),
        isA<CompiledCatalog>().having((r) => r.warnings, 'warnings', [
          contains('"Logo.imageset/logo.png"'),
        ]),
      );
      files['Logo.imageset/Contents.json'] = imageSet({
        '1x': 'Logo.png',
        '2x': 'logo.png',
      });
      final result = compile(catalogOf(files)) as CompiledCatalog;
      expect(
        [
          for (final r in readAssetsCar(
            result.assetsCar!,
          ).assets.single.renditions.cast<CarBitmap>())
            (r.scale, r.pixels.first),
        ],
        [(1, 3), (2, 6)], // blue first
      );
    },
    skip: Platform.isLinux ? false : 'this system\'s file names have no case',
  );
}

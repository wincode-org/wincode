// The catalog compiler (ADR-0018, work order step 5) at its one entry point, on folders made in a temporary folder. What is
// in scope, and what comes out, is docs/formats/assets-car.md, sections 1, 2 and 13: the numbers here are written down
// from it. An Assets.car is read with readAssetsCar, which has its own tests against the spec.
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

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
  String? developmentRegion = 'en',
}) => compileCatalog(
  catalog,
  deploymentTarget: deploymentTarget,
  devices: devices,
  developmentRegion: developmentRegion,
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

    test('is the same for the development region en and for none', () {
      final en = compile(catalog, appIcon: 'AppIcon') as CompiledCatalog;
      final none = compile(
        catalog,
        appIcon: 'AppIcon',
        developmentRegion: null,
      ) as CompiledCatalog;
      expect(none.assetsCar, en.assetsCar);
      expect(none.iconPngs, en.iconPngs);
      expect(none.partialInfoPlist, en.partialInfoPlist);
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

  group('a set that names no file beside one with something to store', () {
    test('puts the catalog out of scope, an image set', () {
      expect(
        compile(
          catalogOf({
            'Logo.imageset/Contents.json': imageSet({'1x': null}),
            'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
          }),
        ),
        outOfScope(['Logo', 'no image']),
      );
    });

    test('and an app icon set, with the warning that there is no icon', () {
      expect(
        compile(
          catalogOf({
            'AppIcon.appiconset/Contents.json': iconSet(null),
            'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
          }),
          appIcon: 'AppIcon',
        ),
        outOfScope(['AppIcon', 'no image'], warnings: noIcon),
      );
    });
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
        isA<CatalogMistake>().having(
          (r) => r.problem,
          'problem',
          contains('"AppIcon"'),
        ),
      );
    }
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
            'another author',
            'Contents.json',
            {
              ...contents(),
              'info': {'author': 'someone', 'version': 1},
            },
            ['"author"', '"someone"'],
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
            'a set without info',
            logo,
            {
              'images': [slot],
            },
            ['"info"', 'missing'],
          ),
          (
            'a catalog folder without info',
            'Contents.json',
            <String, Object>{},
            ['"info"', 'missing'],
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
            'two images at one scale',
            logo,
            images([
              slot,
              {...slot, 'filename': 'other.png'},
            ]),
            ['image 2', '1x'],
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
            'one file in two slots',
            logo,
            images([
              slot,
              {...slot, 'scale': '2x'},
            ]),
            ['image 2', '"logo.png"'],
          ),
          (
            'an icon set of two images',
            appIcon,
            images([iconSlot, iconSlot]),
            ['2 images', 'one'],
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
          (
            'an alpha below 1',
            sky,
            colourSet('0.100', '0.200', '0.300', '0.500'),
            [],
          ),
          (
            'a component above 1',
            sky,
            colourSet('1.200', '0.200', '0.300'),
            [],
          ),
          for (final value in [
            '0xFF',
            '255',
            '0.2',
            '1',
            '0.2000',
            '.200',
            '-0.100',
            '0,200',
            ' 0.200',
            '0.200\n',
            '1e0',
            '',
          ])
            (
              'the component ${jsonEncode(value)}',
              sky,
              colourSet('0.100', value, '0.300'),
              ['"green"', jsonEncode(value), '"0.200"'],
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
            if (jsonEncode(json).contains('other.png'))
              'Logo.imageset/other.png': dot(4, 5, 6),
            'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
            path: json,
          }),
          appIcon: path == appIcon ? 'AppIcon' : null,
        );
        // The reasons of the writer's own limits name the set, and those of the reader the file.
        final place = reason.isEmpty ? '"Sky"' : '"$path"';
        expect(result, outOfScope([place, ...reason]));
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
              'a group folder',
              {
                'Brand/Contents.json': contents(),
                'Brand/Sky.colorset/Contents.json': sky,
              },
              ['"Brand"'],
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
              'a .DS_Store in the catalog folder',
              {'.DS_Store': ''},
              ['".DS_Store"'],
            ),
            (
              'a .DS_Store in a set folder',
              {'Logo.imageset/.DS_Store': ''},
              ['"Logo.imageset/.DS_Store"'],
            ),
            (
              'a readme.md in another case',
              {'Logo.imageset/readme.md': ''},
              ['"Logo.imageset/readme.md"'],
            ),
            (
              'an image that no slot names',
              {'Logo.imageset/old.png': dot(1, 2, 3)},
              ['"Logo.imageset/old.png"'],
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
            (
              'an app icon set in a package catalog',
              {'AppIcon.appiconset/Contents.json': iconSet(null)},
              ['"AppIcon.appiconset"'],
            ),
          ]) {
        test(what, () {
          expect(compile(catalogOf({...logo, ...more})), outOfScope(reason));
        });
      }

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
          'logo.PNG',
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
            outOfScope(['Logo.imageset', 'caf\u00E9.png', 'ASCII']),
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
        expect(
          compile(
            catalogOf({
              ...logo,
              'Logo.imageset/logo.png': buildPng(1, 1, 0, [5]),
            }),
          ),
          outOfScope(['"Logo"', '"logo.png"', 'grey']),
        );
      });
    },
  );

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

    test('that file also when another slot names it as it is on disk', () {
      final wrong = ['"Logo.png"', '"logo.png"', 'case'];
      expect(
        compile(
          catalogOf({
            '$logo/Contents.json': imageSet({
              '1x': 'Logo.png',
              '2x': 'logo.png',
            }),
            '$logo/logo.png': png,
          }),
        ),
        outOfScope(wrong, mistakes: [wrong]),
      );
    });

    test('either of these also for a name that does not end in .png', () {
      for (final (named, onDisk, mistake) in [
        ('logo.PNG', 'logo.png', ['"logo.PNG"', '"logo.png"', 'case']),
        ('logo.jpg', null, ['"logo.jpg"', 'not in']),
      ]) {
        expect(
          compile(
            catalogOf({
              '$logo/Contents.json': imageSet({'1x': named}),
              if (onDisk != null) '$logo/$onDisk': png,
            }),
          ),
          outOfScope(['"$named"', 'does not end in .png'], mistakes: [mistake]),
        );
      }
    });

    test('and the limits of the other sets are still checked', () {
      expect(
        compile(
          catalogOf({
            '$logo/Contents.json': imageSet({
              '1x': 'gone.png',
              '2x': 'logo.png',
            }),
            '$logo/logo.png': png,
            'Sky.colorset/Contents.json': colourSet(
              '0.100',
              '0.200',
              '0.300',
              '0.500',
            ),
          }),
        ),
        outOfScope(
          ['"Sky"', '0.5'],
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
        ('', 'line 1'),
        ('{"images": []', 'line 1'),
        ('\uFEFF{', null), // which has a byte order mark too
      ]) {
        final broken = ['"$logo/Contents.json"', 'not JSON', ?line];
        expect(
          compile(
            catalogOf({'$logo/Contents.json': text, '$logo/logo.png': png}),
          ),
          outOfScope(
            line == null ? ['byte order mark'] : broken,
            mistakes: [broken],
          ),
          reason: text,
        );
      }
      final notUtf8 = ['"Contents.json"', 'not JSON'];
      expect(
        compile(
          catalogOf({
            'Contents.json': [0x7B, 0x22, 0xE9, 0x22, 0x7D],
          }),
        ),
        outOfScope(notUtf8, mistakes: [notUtf8]),
      );
    });

    test('a damaged PNG, and a .png that is none', () {
      final cut = png.sublist(0, png.length - 1);
      final jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0, 16, ...'JFIF'.codeUnits];
      for (final bytes in [cut, jpeg, <int>[]]) {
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
            'B.colorset/Contents.json': '{',
            'C.imageset/Contents.json': imageSet({
              '1x': 'c.png',
              '3x': 'd.png',
            }),
            'C.imageset/c.png': png,
            'C.imageset/d.png': 'x',
          }),
        ),
        outOfScope(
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
            ['AppIcon.appiconset', '3 images'],
            mistakes: [
              ['A.imageset', 'a.png'],
              ['AppIcon.appiconset', 'Icon-40.png'],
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
          {'appicon.appiconset/Contents.json': iconSet(null)},
          ['"appicon"', 'AppIcon'],
        ),
        (
          {
            'Sky.colorset/Contents.json': colourSet(
              '0.100',
              '0.200',
              '0.300',
              '0.500',
            ),
          },
          ['"Sky"', '0.5'],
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
          catalogOf({'AppIcon.appiconset/Contents.json': '{'}),
          appIcon: 'AppIcon',
        ),
        outOfScope(broken, mistakes: [broken]),
      );
    },
  );

  group('a setting past a limit is out of scope, with its value:', () {
    final sky = {
      'Sky.colorset/Contents.json': colourSet('0.100', '0.200', '0.300'),
    };

    test('another deployment target, for an empty catalog too', () {
      for (final files in [sky, <String, Object>{}]) {
        expect(
          compile(catalogOf(files), deploymentTarget: '13.0'),
          outOfScope(['"13.0"', '15.0']),
        );
      }
      expect(
        compile(
          catalogOf({
            'Logo.imageset/Contents.json': imageSet({'1x': 'logo.png'}),
          }),
          deploymentTarget: '16.0',
        ),
        outOfScope(
          ['"16.0"'],
          mistakes: [
            ['logo.png'],
          ],
        ),
      );
    });

    test('other devices than iphone and ipad, or iphone alone', () {
      for (final (devices, shown) in [
        ({'ipad'}, '"ipad"'),
        (<String>{}, 'none'),
        ({'mac', 'iphone'}, '"iphone", "mac"'),
      ]) {
        for (final files in [sky, <String, Object>{}]) {
          expect(
            compile(catalogOf(files), devices: devices),
            outOfScope(['devices', shown]),
          );
        }
      }
    });

    test('a development region other than en', () {
      for (final region in ['fr', 'en-GB', 'EN', '']) {
        for (final files in [sky, <String, Object>{}]) {
          expect(
            compile(catalogOf(files), developmentRegion: region),
            outOfScope(['development region', '"$region"', '"en"']),
          );
        }
      }
    });

    test('another app icon name, whether or not its set is there', () {
      expect(
        compile(
          catalogOf({'BrandIcon.appiconset/Contents.json': iconSet(null)}),
          appIcon: 'BrandIcon',
        ),
        outOfScope(
          ['"BrandIcon"', '"AppIcon"'],
          warnings: [contains('BrandIcon.appiconset')],
        ),
      );
      expect(
        compile(catalogOf(sky), appIcon: 'BrandIcon'),
        outOfScope(
          ['"BrandIcon"', '"AppIcon"'],
          mistakes: [
            ['"BrandIcon"'],
          ],
        ),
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
        outOfScope(['"Logo.imageset/logo.png"', 'no Contents.json']),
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

// Generated catalogs with their source images (ADR-0018, step 4): tool/write_sample_catalogs.dart writes them to a
// folder, and tool/cross_platform_hash.dart hashes their Assets.car. Every pixel comes from a formula, and none is art.
import 'dart:typed_data';

import 'package:wincode_core/wincode_core.dart';

import '../test/png_builder.dart';

class SampleCatalog {
  SampleCatalog(
    this.name,
    this.sets, {
    required this.about,
    required this.holds,
    this.ipad = true,
  });

  /// The name of its folder.
  final String name;
  final List<SampleSet> sets;
  final bool ipad;

  /// What it is, and what its `Assets.car` should hold. Both are written by hand, for whoever checks the file.
  final String about;
  final String holds;

  Uint8List assetsCar() => writeAssetsCar(
    [for (final sample in sets) sample.set],
    deploymentTarget: '15.0',
    ipad: ipad,
    version: 'sample',
  );
}

/// A set, and its source: the name of its folder, its `Contents.json` without `info`, and its images by file name.
typedef SampleSet = ({
  CatalogSet set,
  String folder,
  Map<String, Object> contents,
  Map<String, Uint8List> images,
});

SampleSet _appIcon(Uint8List png) => (
  set: AppIconSet('AppIcon', (
    fileName: 'icon-1024.png',
    image: decodePng(png),
  )),
  folder: 'AppIcon.appiconset',
  contents: {
    'images': [
      {
        'filename': 'icon-1024.png',
        'idiom': 'universal',
        'platform': 'ios',
        'size': '1024x1024',
      },
    ],
  },
  images: {'icon-1024.png': png},
);

/// The image set [name], whose PNG at each scale is `name.png`, `name@2x.png` or `name@3x.png`.
SampleSet _images(String name, Map<int, Uint8List> pngs) {
  String fileName(int scale) => '$name${scale == 1 ? '' : '@${scale}x'}.png';
  return (
    set: ImageSet(name, {
      for (final MapEntry(key: scale, value: png) in pngs.entries)
        scale: (fileName: fileName(scale), image: decodePng(png)),
    }),
    folder: '$name.imageset',
    contents: {
      'images': [
        for (final scale in pngs.keys)
          {
            'filename': fileName(scale),
            'idiom': 'universal',
            'scale': '${scale}x',
          },
      ],
    },
    images: {
      for (final MapEntry(key: scale, value: png) in pngs.entries)
        fileName(scale): png,
    },
  );
}

/// The colour set [name], whose components are as its `Contents.json` has them.
SampleSet _colour(String name, String red, String green, String blue) => (
  set: ColourSet(
    name,
    red: double.parse(red),
    green: double.parse(green),
    blue: double.parse(blue),
    alpha: 1,
  ),
  folder: '$name.colorset',
  contents: {
    'colors': [
      {
        'idiom': 'universal',
        'color': {
          'color-space': 'srgb',
          'components': {
            'red': red,
            'green': green,
            'blue': blue,
            'alpha': '1.000',
          },
        },
      },
    ],
  },
  images: const {},
);

const _rgb = 2;
const _greyAlpha = 4;
const _rgba = 6;

/// A PNG of the colour type [type]. A turn, a flip or two channels in each other's place would show in it: red goes up
/// from left to right and green from top to bottom, and blue or grey in stripes across both. The alpha goes from clear at
/// the left to solid at the right, and the clear pixels have colours too.
Uint8List _png(int width, int height, int type) =>
    buildPng(width, height, type, [
      for (var y = 0; y < height; y++)
        for (var x = 0; x < width; x++) ...[
          if (type == _greyAlpha)
            (3 * x + 5 * y) % 256
          else ...[
            x * 255 ~/ width,
            y * 255 ~/ height,
            (7 * x + 13 * y) % 256,
          ],
          if (type != _rgb) (x * 340 ~/ width - 40).clamp(0, 255),
        ],
    ]);

/// The same at 1x, 2x and 3x.
Map<int, Uint8List> _scales(int width, int height, int type) => {
  for (final scale in [1, 2, 3])
    scale: _png(scale * width, scale * height, type),
};

final _opaqueIcon = _appIcon(_png(1024, 1024, _rgb));
final _photo = _images('Photo', _scales(100, 70, _rgb));
final _leaf = _images('Leaf', _scales(61, 41, _rgba));
final _mist = _images('Mist', _scales(50, 40, _greyAlpha));
final _launchImage = _images('LaunchImage', {
  // Section 14 of the spec: one pixel of grey with alpha, fully clear.
  for (final scale in [1, 2, 3])
    scale: buildPng(1, 1, _greyAlpha, const [0, 0]),
});
final _accent = _colour('Accent', '0.900', '0.100', '0.300');
final _launchBackground = _colour(
  'LaunchBackground',
  '0.200',
  '0.400',
  '0.600', //
);

const _sizeLists =
    'Beside each icon there is a size list for its device, with one size: '
    '1024 x 1024, index 1.';

final sampleCatalogs = [
  SampleCatalog(
    'icon-opaque',
    [_opaqueIcon],
    about:
        'An app icon of a single size, from an RGB image without alpha.\n'
        '4 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
''',
  ),
  SampleCatalog(
    'icon-transparent',
    [_appIcon(_png(1024, 1024, _rgba))],
    about:
        'An app icon of a single size, from an RGBA image with clear, partly clear and solid pixels.\n'
        '4 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, colour, with transparency
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, colour, with transparency
''',
  ),
  SampleCatalog(
    'icon-iphone-only',
    [_opaqueIcon],
    ipad: false,
    about:
        'The icon of icon-opaque, for the iPhone alone.\n'
        '2 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
''',
  ),
  SampleCatalog(
    'images-opaque',
    [_photo],
    about: 'An image set at three scales, from RGB images.\n3 renditions.',
    holds: '''
Photo: image set, identifier 1
  universal, 1x: Photo.png, 100 x 70 pixels, colour, opaque
  universal, 2x: Photo@2x.png, 200 x 140 pixels, colour, opaque
  universal, 3x: Photo@3x.png, 300 x 210 pixels, colour, opaque
''',
  ),
  SampleCatalog(
    'images-transparent',
    [_leaf],
    about:
        'An image set at three scales, from RGBA images with clear, partly clear and solid pixels.\n'
        '3 renditions.',
    holds: '''
Leaf: image set, identifier 1
  universal, 1x: Leaf.png, 61 x 41 pixels, colour, with transparency
  universal, 2x: Leaf@2x.png, 122 x 82 pixels, colour, with transparency
  universal, 3x: Leaf@3x.png, 183 x 123 pixels, colour, with transparency
''',
  ),
  SampleCatalog(
    'grey-with-alpha',
    [_mist],
    about:
        'An image set at three scales, from images in grey with alpha. They are stored as "GA8 ", 2 bytes a pixel.\n'
        '3 renditions.',
    holds: '''
Mist: image set, identifier 1
  universal, 1x: Mist.png, 50 x 40 pixels, grey, with transparency
  universal, 2x: Mist@2x.png, 100 x 80 pixels, grey, with transparency
  universal, 3x: Mist@3x.png, 150 x 120 pixels, grey, with transparency
''',
  ),
  SampleCatalog(
    'flutter-launch-image',
    [_launchImage],
    about:
        'The launch image of Flutter\'s template, as section 14 of the spec describes it: one clear pixel of grey with '
        'alpha.\n3 renditions. Each stores one row of 32 zero bytes.',
    holds: '''
LaunchImage: image set, identifier 1
  universal, 1x: LaunchImage.png, 1 x 1 pixels, grey, with transparency
  universal, 2x: LaunchImage@2x.png, 1 x 1 pixels, grey, with transparency
  universal, 3x: LaunchImage@3x.png, 1 x 1 pixels, grey, with transparency
''',
  ),
  SampleCatalog(
    'two-colours',
    [_launchBackground, _accent],
    about:
        'Two colour sets. Each number is stored as the nearest float32, written as a float64.\n'
        '2 renditions.',
    holds: '''
Accent: colour set, identifier 1
  universal, 1x: red 0.900, green 0.100, blue 0.300, alpha 1.000
LaunchBackground: colour set, identifier 2
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
''',
  ),
  SampleCatalog(
    'one-name-starts-another',
    [
      _images('BadgeLarge', {1: _png(80, 80, _rgba)}),
      _images('Badge', {1: _png(40, 40, _rgb)}),
    ],
    about:
        'Two image sets, where the name of one starts that of the other. The spec does not say which comes first in '
        'FACETKEYS: here it is the shorter one.\n2 renditions.',
    holds: '''
Badge: image set, identifier 1
  universal, 1x: Badge.png, 40 x 40 pixels, colour, opaque
BadgeLarge: image set, identifier 2
  universal, 1x: BadgeLarge.png, 80 x 80 pixels, colour, with transparency
''',
  ),
  SampleCatalog(
    'all-together',
    [
      _photo, _leaf, _mist, _launchImage, _accent, _launchBackground, //
      _opaqueIcon,
    ],
    about:
        'An app icon, images and colours in one catalog.\n'
        '18 renditions. $_sizeLists',
    holds: '''
Accent: colour set, identifier 1
  universal, 1x: red 0.900, green 0.100, blue 0.300, alpha 1.000
AppIcon: app icon, identifier 2
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
LaunchBackground: colour set, identifier 3
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
LaunchImage: image set, identifier 4
  universal, 1x: LaunchImage.png, 1 x 1 pixels, grey, with transparency
  universal, 2x: LaunchImage@2x.png, 1 x 1 pixels, grey, with transparency
  universal, 3x: LaunchImage@3x.png, 1 x 1 pixels, grey, with transparency
Leaf: image set, identifier 5
  universal, 1x: Leaf.png, 61 x 41 pixels, colour, with transparency
  universal, 2x: Leaf@2x.png, 122 x 82 pixels, colour, with transparency
  universal, 3x: Leaf@3x.png, 183 x 123 pixels, colour, with transparency
Mist: image set, identifier 6
  universal, 1x: Mist.png, 50 x 40 pixels, grey, with transparency
  universal, 2x: Mist@2x.png, 100 x 80 pixels, grey, with transparency
  universal, 3x: Mist@3x.png, 150 x 120 pixels, grey, with transparency
Photo: image set, identifier 7
  universal, 1x: Photo.png, 100 x 70 pixels, colour, opaque
  universal, 2x: Photo@2x.png, 200 x 140 pixels, colour, opaque
  universal, 3x: Photo@3x.png, 300 x 210 pixels, colour, opaque
''',
  ),
];

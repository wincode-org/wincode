// Sample catalogs with their source images (ADR-0018, step 5): tool/write_sample_catalogs.dart writes them to a folder with
// what compileCatalog makes of them, and tool/cross_platform_hash.dart hashes those files. Every pixel comes from a formula,
// and none is art, but for the catalog of the public sample, which is read from the repository.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:wincode_core/wincode_core.dart';

import '../test/png_builder.dart';

class SampleCatalog {
  SampleCatalog(
    this.name,
    List<SampleSet> sets, {
    required this.about,
    required this.holds,
    this.ipad = true,
    bool hasContents = true,
  }) : inputs = {
         if (hasContents) 'Contents.json': _json(const {}),
         for (final set in sets) ...set,
       };

  /// The catalog in the folder [path] of this repository, from this package's folder.
  SampleCatalog.at(
    this.name,
    String path, {
    required this.about,
    required this.holds,
  }) : ipad = true,
       inputs = {
         for (final entry in Directory(path).listSync(recursive: true))
           if (entry is File)
             entry.path
                 .substring(path.length + 1)
                 .replaceAll(Platform.pathSeparator, '/'): entry
                 .readAsBytesSync(),
       };

  /// The name of its folder.
  final String name;

  /// The files of its `Assets.xcassets`, by their path in it.
  final Map<String, Uint8List> inputs;
  final bool ipad;

  /// What it is, and what its `Assets.car` should hold. Both are written by hand, for whoever checks the file.
  final String about;
  final String holds;

  /// Whether it is compiled as the app's catalog, or else as a package's.
  late final bool isApp = inputs.keys.any(
    (path) => path.contains('.appiconset/'),
  );

  /// Writes its inputs to `Assets.xcassets` in [folder], compiles that, and returns the files it gives by name.
  Map<String, Uint8List> compileIn(Directory folder) {
    final catalog = Directory('${folder.path}/Assets.xcassets');
    inputs.forEach(
      (path, bytes) => File('${catalog.path}/$path')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes),
    );
    final result = compileCatalog(
      catalog,
      deploymentTarget: '15.0',
      devices: {'iphone', if (ipad) 'ipad'},
      developmentRegion: 'en',
      appIcon: isApp ? 'AppIcon' : null,
      version: 'sample',
    );
    return switch (result) {
      CompiledCatalog(
        :final assetsCar,
        :final iconPngs,
        :final partialInfoPlist,
      ) =>
        {
          'Assets.car': ?assetsCar,
          ...iconPngs,
          'partial-Info.plist': partialInfoPlist,
        },
      CatalogOutOfScope(:final reason) => throw StateError('$name: $reason'),
      CatalogMistake(:final problem) => throw StateError('$name: $problem'),
    };
  }
}

/// The files of a set, by their path in the catalog.
typedef SampleSet = Map<String, Uint8List>;

/// A `Contents.json` that holds [contents] and the `info` of the closed list.
Uint8List _json(Map<String, Object> contents) => utf8.encode(
  '${const JsonEncoder.withIndent('  ').convert({
    ...contents,
    'info': {'author': 'xcode', 'version': 1},
  })}\n',
);

/// The app icon set, or one that names no file.
SampleSet _appIcon(Uint8List? png) => {
  'AppIcon.appiconset/Contents.json': _json({
    'images': [
      {
        if (png != null) 'filename': 'icon-1024.png',
        'idiom': 'universal',
        'platform': 'ios',
        'size': '1024x1024',
      },
    ],
  }),
  'AppIcon.appiconset/icon-1024.png': ?png,
};

/// The image set [name], whose PNG at each scale is `name.png`, `name@2x.png` or `name@3x.png`, or null in an empty slot.
SampleSet _images(String name, Map<int, Uint8List?> pngs) {
  String fileName(int scale) => '$name${scale == 1 ? '' : '@${scale}x'}.png';
  return {
    '$name.imageset/Contents.json': _json({
      'images': [
        for (final MapEntry(key: scale, value: png) in pngs.entries)
          {
            if (png != null) 'filename': fileName(scale),
            'idiom': 'universal',
            'scale': '${scale}x',
          },
      ],
    }),
    for (final MapEntry(key: scale, value: png) in pngs.entries)
      '$name.imageset/${fileName(scale)}': ?png,
  };
}

/// The colour set [name], whose components are as its `Contents.json` has them.
SampleSet _colour(String name, String red, String green, String blue) => {
  '$name.colorset/Contents.json': _json({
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
  }),
};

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
    'icon-grey',
    [_appIcon(_png(1024, 1024, _greyAlpha))],
    about:
        'An app icon of a single size, from an image in grey with alpha.\n'
        '4 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, grey, with transparency
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, grey, with transparency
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
    [
      _launchImage,
      {
        'LaunchImage.imageset/README.md': utf8.encode(
          '# Launch image\n\nReplace the images here with your own.\n',
        ),
      },
    ],
    hasContents: false,
    about:
        'The launch image of Flutter\'s template, as section 14 of the spec describes it: one clear pixel of grey with '
        'alpha, a README.md beside it, and no Contents.json in the catalog folder.\n'
        '3 renditions. Each stores one row of 32 zero bytes.',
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
        'Two image sets, where the name of one starts that of the other. Which one comes first in FACETKEYS was not '
        'observed: here it is the shorter one.\n2 renditions.',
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
  SampleCatalog(
    'no-image-files',
    [
      _appIcon(null),
      _images('Photo', {1: null, 2: null, 3: null}),
    ],
    about:
        'An app icon set and an image set that name no file, as in NOIMG-APP (section 2 of the spec). winCode warns that '
        'the app will have no icon.\nThe partial Info.plist is an empty dictionary.',
    holds: 'Nothing: there is no Assets.car.\n',
  ),
  SampleCatalog.at(
    'public-sample',
    '../../samples/plugins_demo/ios/Runner/Assets.xcassets',
    about:
        'The app catalog of samples/plugins_demo, unchanged (S1 in the spec).\n'
        '5 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
LaunchBackground: colour set, identifier 2
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
''',
  ),
];

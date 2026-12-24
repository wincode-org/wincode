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
    this.devices = const {'iphone', 'ipad'},
    this.deploymentTarget = '15.0',
    this.iconName = 'AppIcon',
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
  }) : devices = const {'iphone', 'ipad'},
       deploymentTarget = '15.0',
       iconName = 'AppIcon',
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

  /// What it is compiled for.
  final Set<String> devices;
  final String deploymentTarget;

  /// The app icon set that is asked for, or null to compile a catalog with one as a package's.
  final String? iconName;

  /// What it is, and what its `Assets.car` should hold. Both are written by hand, for whoever checks the file.
  final String about;
  final String holds;

  /// Whether it is compiled as the app's catalog, or else as a package's.
  late final bool isApp = inputs.keys.any(
    (path) => '/$path'.contains('/$iconName.appiconset/'),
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
      deploymentTarget: deploymentTarget,
      devices: devices,
      appIcon: isApp ? iconName : null,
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

/// The app icon set [name], or one that names no file.
SampleSet _appIcon(Uint8List? png, {String name = 'AppIcon'}) => {
  '$name.appiconset/Contents.json': _json({
    'images': [
      {
        if (png != null) 'filename': 'icon-1024.png',
        'idiom': 'universal',
        'platform': 'ios',
        'size': '1024x1024',
      },
    ],
  }),
  '$name.appiconset/icon-1024.png': ?png,
};

/// The entries of the per-size app icon set that Flutter 3.47.5 writes (section 1 of the spec): the idiom, the size and the
/// scale of each, and the side in pixels that they make.
const _iconSizes = [
  ('iphone', '20x20', '2x', 40),
  ('iphone', '20x20', '3x', 60),
  ('iphone', '29x29', '1x', 29),
  ('iphone', '29x29', '2x', 58),
  ('iphone', '29x29', '3x', 87),
  ('iphone', '40x40', '2x', 80),
  ('iphone', '40x40', '3x', 120),
  ('iphone', '60x60', '2x', 120),
  ('iphone', '60x60', '3x', 180),
  ('ipad', '20x20', '1x', 20),
  ('ipad', '20x20', '2x', 40),
  ('ipad', '29x29', '1x', 29),
  ('ipad', '29x29', '2x', 58),
  ('ipad', '40x40', '1x', 40),
  ('ipad', '40x40', '2x', 80),
  ('ipad', '76x76', '1x', 76),
  ('ipad', '76x76', '2x', 152),
  ('ipad', '83.5x83.5', '2x', 167),
  ('ios-marketing', '1024x1024', '1x', 1024),
];

/// The entries of the set that flutter_launcher_icons 0.14.4 writes, in its order (section 1).
final _launcherSizes = [
  ..._iconSizes.take(7),
  ('iphone', '57x57', '1x', 57),
  ('iphone', '57x57', '2x', 114),
  ..._iconSizes.skip(7).take(8),
  ('ipad', '50x50', '1x', 50),
  ('ipad', '50x50', '2x', 100),
  ('ipad', '72x72', '1x', 72),
  ('ipad', '72x72', '2x', 144),
  ..._iconSizes.skip(15),
];

/// The app icon set [name] with a file for each size, `Icon-<size>@<scale>.png`, which two entries of one size and scale
/// share.
SampleSet _iconForEachSize(String name) => _iconSet(name, _iconSizes, 'Icon');

/// The app icon set [name] with the entries [sizes], and a file for each size and scale, `<prefix>-<size>@<scale>.png`, of
/// the colour type [type]. With [shifted], no two files have the same picture.
SampleSet _iconSet(
  String name,
  Iterable<(String, String, String, int)> sizes,
  String prefix, {
  int type = _rgb,
  bool shifted = false,
}) => {
  '$name.appiconset/Contents.json': _json({
    'images': [
      for (final (idiom, size, scale, _) in sizes)
        {
          'filename': '$prefix-$size@$scale.png',
          'idiom': idiom,
          'scale': scale,
          'size': size,
        },
    ],
  }),
  for (final (i, (_, size, scale, side)) in sizes.indexed)
    '$name.appiconset/$prefix-$size@$scale.png': _png(
      side,
      side,
      type,
      shift: shifted ? 9 * i : 0,
    ),
};

/// The set [name] as flutter_launcher_icons writes it: the prefix [prefix], and a `Contents.json` on one line, without a
/// line break at its end.
SampleSet _launcherIcon(String name, String prefix) => {
  ..._iconSet(name, _launcherSizes, prefix, shifted: true),
  '$name.appiconset/Contents.json': utf8.encode(
    jsonEncode({
      'images': [
        for (final (idiom, size, scale, _) in _launcherSizes)
          {
            'size': size,
            'idiom': idiom,
            'filename': '$prefix-$size@$scale.png',
            'scale': scale,
          },
      ],
      'info': {'version': 1, 'author': 'xcode'},
    }),
  ),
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
SampleSet _colour(
  String name,
  String red,
  String green,
  String blue, [
  String alpha = '1.000',
]) => {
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
            'alpha': alpha,
          },
        },
      },
    ],
  }),
};

/// An image set whose slots name the files as given: the scale and the name of each.
Uint8List _slots(List<(int, String)> slots) => _json({
  'images': [
    for (final (scale, file) in slots)
      {'filename': file, 'idiom': 'universal', 'scale': '${scale}x'},
  ],
});

const _grey = 0;
const _rgb = 2;
const _palette = 3;
const _greyAlpha = 4;
const _rgba = 6;

/// A PNG of the colour type [type]. A turn, a flip or two channels in each other's place would show in it: red goes up
/// from left to right and green from top to bottom, and blue or grey in stripes across both. The alpha goes from clear at
/// the left to solid at the right, and the clear pixels have colours too. Blue and grey begin at [shift].
Uint8List _png(int width, int height, int type, {int shift = 0}) =>
    buildPng(width, height, type, [
      for (var y = 0; y < height; y++)
        for (var x = 0; x < width; x++) ...[
          if (type == _grey || type == _greyAlpha)
            (3 * x + 5 * y + shift) % 256
          else ...[
            x * 255 ~/ width,
            y * 255 ~/ height,
            (7 * x + 13 * y + shift) % 256,
          ],
          if (type == _greyAlpha || type == _rgba)
            (x * 340 ~/ width - 40).clamp(0, 255),
        ],
    ]);

/// A PNG of the colour type [type] whose every byte is noise, from a 64-bit linear congruential generator.
Uint8List _noise(int width, int height, int type) {
  var x = 1;
  return buildPng(width, height, type, [
    for (var i = 0; i < width * height * (type == _rgba ? 4 : 2); i++)
      (x = x * 6364136223846793005 + 1442695040888963407) >>> 56,
  ]);
}

/// The picture that [_png] gives in grey, as a file in colour: RGB, or RGBA with transparency.
Uint8List _greyAsColour(int width, int height, {required bool alpha}) =>
    buildPng(width, height, alpha ? _rgba : _rgb, [
      for (var y = 0; y < height; y++)
        for (var x = 0; x < width; x++) ...[
          for (var i = 0; i < 3; i++) (3 * x + 5 * y) % 256,
          if (alpha) (x * 340 ~/ width - 40).clamp(0, 255),
        ],
    ]);

/// The picture of [_greyAsColour] without transparency, in the forms of a colour file that version 3 reads, by set name.
final _moreGreyAsColour = {
  // A palette of the 256 greys, whose index is the level.
  'Palette': buildPng(
    50,
    40,
    _palette,
    [
      for (var y = 0; y < 40; y++)
        for (var x = 0; x < 50; x++) (3 * x + 5 * y) % 256,
    ],
    before: [
      chunk('PLTE', [
        for (var i = 0; i < 256; i++) ...[i, i, i],
      ]),
    ],
  ),
  'Solid': _greyRgba((x, y) => null),
  // The pixels of the level 100 are clear.
  'Keyed': _greyRgb([
    chunk('tRNS', const [0, 100, 0, 100, 0, 100]),
  ]),
  'Tagged': _greyRgb([
    chunk('sRGB', const [0]),
    chunk('gAMA', u32(45455)),
  ]),
  // The left column is fully clear, and in colour.
  'Clear': _greyRgba((x, y) => x == 0 ? [200, y, 40, 0] : null),
};

Uint8List _greyRgb(List<List<int>> before) => buildPng(50, 40, _rgb, [
  for (var y = 0; y < 40; y++)
    for (var x = 0; x < 50; x++)
      for (var i = 0; i < 3; i++) (3 * x + 5 * y) % 256,
], before: before);

/// The same in RGBA, all solid but for the pixels that [other] gives.
Uint8List _greyRgba(List<int>? Function(int x, int y) other) =>
    buildPng(50, 40, _rgba, [
      for (var y = 0; y < 40; y++)
        for (var x = 0; x < 50; x++)
          ...other(x, y) ??
              [for (var i = 0; i < 3; i++) (3 * x + 5 * y) % 256, 255],
    ]);

/// A grey PNG of [bits] bits a pixel, 16 pixels to each of its levels, in rows that start one level later each time.
Uint8List _greyLevels(int bits) {
  final levels = 1 << bits;
  return buildPng(16 * levels, 24, _grey, bitDepth: bits, [
    for (var y = 0; y < 24; y++)
      for (var x = 0; x < 16 * levels; x++) (x ~/ 16 + y) % levels,
  ]);
}

/// Images on both sides of the chunk cut (section 10), each in a set of its own: the width, the height, the colour type,
/// and how many rows each chunk has by the rule there. One number is one stream without chunks.
const smallImages = [
  (1, 1, _greyAlpha, [1]),
  (2048, 1, _rgb, [1]),
  (2048, 2, _rgb, [1, 1]),
  (2047, 2, _rgb, [2]),
  (1024, 3, _rgba, [2, 1]),
  (100, 21, _rgb, [21]),
  (100, 22, _rgb, [21, 1]),
  (29, 29, _greyAlpha, [29]),
  (40, 40, _rgba, [40]),
  (45, 45, _rgb, [45]),
  (46, 46, _rgb, [45, 1]),
  (60, 60, _rgba, [35, 25]),
  (64, 64, _rgb, [32, 32]),
  (64, 64, _greyAlpha, [32, 32]),
  (87, 87, _rgb, [29, 29, 29]),
  (88, 88, _grey, [29, 29, 29, 1]),
  (2, 1024, _rgb, [1024]),
  (3, 700, _rgba, [683, 17]),
];

/// The set's name for an image of [smallImages].
String smallImageName(int width, int height, int type) =>
    'S${width}x$height${const {_grey: 'Grey', _rgb: 'Colour', _greyAlpha: 'GreyAlpha', _rgba: 'ColourAlpha'}[type]}';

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

/// What the texts say of the icons that a per-size set stores, whose files have the prefix [prefix] and are [kind].
String _flutterIcons({
  String prefix = 'Icon-App',
  String kind = 'colour, opaque',
}) =>
    '''
  phone, 1x: $prefix-29x29@1x.png, 29 x 29 pixels, $kind
  pad, 1x: $prefix-20x20@1x.png, 20 x 20 pixels, $kind
  pad, 1x: $prefix-29x29@1x.png, 29 x 29 pixels, $kind
  pad, 1x: $prefix-40x40@1x.png, 40 x 40 pixels, $kind
  pad, 1x: $prefix-76x76@1x.png, 76 x 76 pixels, $kind
  marketing, 1x: $prefix-1024x1024@1x.png, 1024 x 1024 pixels, $kind
  phone, 2x: $prefix-20x20@2x.png, 40 x 40 pixels, $kind
  phone, 2x: $prefix-29x29@2x.png, 58 x 58 pixels, $kind
  phone, 2x: $prefix-40x40@2x.png, 80 x 80 pixels, $kind
  phone, 2x: $prefix-60x60@2x.png, 120 x 120 pixels, $kind
  phone, 2x: $prefix-60x60@3x.png, 180 x 180 pixels, $kind
  pad, 2x: $prefix-20x20@2x.png, 40 x 40 pixels, $kind
  pad, 2x: $prefix-29x29@2x.png, 58 x 58 pixels, $kind
  pad, 2x: $prefix-40x40@2x.png, 80 x 80 pixels, $kind
  pad, 2x: $prefix-76x76@2x.png, 152 x 152 pixels, $kind
  pad, 2x: $prefix-83.5x83.5@2x.png, 167 x 167 pixels, $kind
  phone, 3x: $prefix-20x20@3x.png, 60 x 60 pixels, $kind
  phone, 3x: $prefix-29x29@3x.png, 87 x 87 pixels, $kind
  phone, 3x: $prefix-40x40@3x.png, 120 x 120 pixels, $kind
  phone, 3x: $prefix-60x60@3x.png, 180 x 180 pixels, $kind
''';
String _launcherIcons({String prefix = 'Icon-App'}) =>
    '''
  phone, 1x: $prefix-29x29@1x.png, 29 x 29 pixels, colour, opaque
  phone, 1x: $prefix-57x57@1x.png, 57 x 57 pixels, colour, opaque
  pad, 1x: $prefix-20x20@1x.png, 20 x 20 pixels, colour, opaque
  pad, 1x: $prefix-29x29@1x.png, 29 x 29 pixels, colour, opaque
  pad, 1x: $prefix-40x40@1x.png, 40 x 40 pixels, colour, opaque
  pad, 1x: $prefix-50x50@1x.png, 50 x 50 pixels, colour, opaque
  pad, 1x: $prefix-72x72@1x.png, 72 x 72 pixels, colour, opaque
  pad, 1x: $prefix-76x76@1x.png, 76 x 76 pixels, colour, opaque
  marketing, 1x: $prefix-1024x1024@1x.png, 1024 x 1024 pixels, colour, opaque
  phone, 2x: $prefix-20x20@2x.png, 40 x 40 pixels, colour, opaque
  phone, 2x: $prefix-29x29@2x.png, 58 x 58 pixels, colour, opaque
  phone, 2x: $prefix-40x40@2x.png, 80 x 80 pixels, colour, opaque
  phone, 2x: $prefix-57x57@2x.png, 114 x 114 pixels, colour, opaque
  phone, 2x: $prefix-60x60@2x.png, 120 x 120 pixels, colour, opaque
  phone, 2x: $prefix-60x60@3x.png, 180 x 180 pixels, colour, opaque
  pad, 2x: $prefix-20x20@2x.png, 40 x 40 pixels, colour, opaque
  pad, 2x: $prefix-29x29@2x.png, 58 x 58 pixels, colour, opaque
  pad, 2x: $prefix-40x40@2x.png, 80 x 80 pixels, colour, opaque
  pad, 2x: $prefix-50x50@2x.png, 100 x 100 pixels, colour, opaque
  pad, 2x: $prefix-72x72@2x.png, 144 x 144 pixels, colour, opaque
  pad, 2x: $prefix-76x76@2x.png, 152 x 152 pixels, colour, opaque
  pad, 2x: $prefix-83.5x83.5@2x.png, 167 x 167 pixels, colour, opaque
  phone, 3x: $prefix-20x20@3x.png, 60 x 60 pixels, colour, opaque
  phone, 3x: $prefix-29x29@3x.png, 87 x 87 pixels, colour, opaque
  phone, 3x: $prefix-40x40@3x.png, 120 x 120 pixels, colour, opaque
  phone, 3x: $prefix-60x60@3x.png, 180 x 180 pixels, colour, opaque
''';

/// What the texts say of the parts of a per-size set that the reader checks and does not list.
const _flutterLists =
    'Four size lists, as points and index. Phone: 20 1, 29 2, 40 3, 60 4. Phone, subtype 1792: 90 7. Pad: 20 1, 29 2, '
    '40 3, 76 5, 83 6. Marketing: 1024 8. Each icon has the index of its size, and the 83.5 point one has 6. The phone\'s '
    '180 pixel icon at 2x is the copy: subtype 1792, index 7. The masks of the icon: -1, 1, 14, 70, 65537, 511, -1, -1, '
    '-1. The loose PNGs are the pixels of the phone\'s 60x60@2x and the pad\'s 76x76@2x file.';
const _launcherLists =
    'Four size lists, as points and index. Phone: 20 1, 29 2, 40 3, 57 5, 60 6. Phone, subtype 1792: 90 10. Pad: 20 1, '
    '29 2, 40 3, 50 4, 72 7, 76 8, 83 9. Marketing: 1024 11. Each icon has the index of its size, and the 83.5 point one '
    'has 9. The phone\'s 180 pixel icon at 2x is the copy: subtype 1792, index 10. The masks of the icon: -1, 1, 14, 70, '
    '65537, 4095, -1, -1, -1. The loose PNGs are the pixels of the phone\'s 60x60@2x and the pad\'s 76x76@2x file.';

/// What more than one sample holds.
const _allTogether = '''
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
''';
const _photoAndColour = '''
LaunchBackground: colour set, identifier 1
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
Photo: image set, identifier 2
  universal, 1x: Photo.png, 100 x 70 pixels, colour, opaque
  universal, 2x: Photo@2x.png, 200 x 140 pixels, colour, opaque
  universal, 3x: Photo@3x.png, 300 x 210 pixels, colour, opaque
''';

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
    devices: const {'iphone'},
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
        'Two image sets, where the name of one starts that of the other. The shorter one comes first in FACETKEYS.\n'
        '2 renditions.',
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
    holds: _allTogether,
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

  // What the first compare-mode run (R7) brought into scope: section 14 of the spec, "What the B side changes after R7".
  SampleCatalog(
    'small-images',
    [
      for (final (width, height, type, _) in smallImages)
        _images(smallImageName(width, height, type), {
          1: _png(width, height, type),
        }),
    ],
    about:
        'Images on both sides of the chunk cut (section 10 of the spec), one to a set. The rows of each chunk, where one '
        'number is one stream without KCBC:\n'
        '${[for (final (width, height, type, rows) in smallImages) '  ${smallImageName(width, height, type)}: ${rows.join(', ')}'].join('\n')}\n'
        '18 renditions.',
    holds: '''
S100x21Colour: image set, identifier 1
  universal, 1x: S100x21Colour.png, 100 x 21 pixels, colour, opaque
S100x22Colour: image set, identifier 2
  universal, 1x: S100x22Colour.png, 100 x 22 pixels, colour, opaque
S1024x3ColourAlpha: image set, identifier 3
  universal, 1x: S1024x3ColourAlpha.png, 1024 x 3 pixels, colour, with transparency
S1x1GreyAlpha: image set, identifier 4
  universal, 1x: S1x1GreyAlpha.png, 1 x 1 pixels, grey, with transparency
S2047x2Colour: image set, identifier 5
  universal, 1x: S2047x2Colour.png, 2047 x 2 pixels, colour, opaque
S2048x1Colour: image set, identifier 6
  universal, 1x: S2048x1Colour.png, 2048 x 1 pixels, colour, opaque
S2048x2Colour: image set, identifier 7
  universal, 1x: S2048x2Colour.png, 2048 x 2 pixels, colour, opaque
S29x29GreyAlpha: image set, identifier 8
  universal, 1x: S29x29GreyAlpha.png, 29 x 29 pixels, grey, with transparency
S2x1024Colour: image set, identifier 9
  universal, 1x: S2x1024Colour.png, 2 x 1024 pixels, colour, opaque
S3x700ColourAlpha: image set, identifier 10
  universal, 1x: S3x700ColourAlpha.png, 3 x 700 pixels, colour, with transparency
S40x40ColourAlpha: image set, identifier 11
  universal, 1x: S40x40ColourAlpha.png, 40 x 40 pixels, colour, with transparency
S45x45Colour: image set, identifier 12
  universal, 1x: S45x45Colour.png, 45 x 45 pixels, colour, opaque
S46x46Colour: image set, identifier 13
  universal, 1x: S46x46Colour.png, 46 x 46 pixels, colour, opaque
S60x60ColourAlpha: image set, identifier 14
  universal, 1x: S60x60ColourAlpha.png, 60 x 60 pixels, colour, with transparency
S64x64Colour: image set, identifier 15
  universal, 1x: S64x64Colour.png, 64 x 64 pixels, colour, opaque
S64x64GreyAlpha: image set, identifier 16
  universal, 1x: S64x64GreyAlpha.png, 64 x 64 pixels, grey, with transparency
S87x87Colour: image set, identifier 17
  universal, 1x: S87x87Colour.png, 87 x 87 pixels, colour, opaque
S88x88Grey: image set, identifier 18
  universal, 1x: S88x88Grey.png, 88 x 88 pixels, grey, opaque
''',
  ),
  SampleCatalog(
    'icon-opaque-grey',
    [_appIcon(_png(1024, 1024, _grey))],
    about:
        'An app icon of a single size, from an image in grey without transparency. It is stored as "GA8 " and opaque: 2 '
        'bytes a pixel, grey and then 255.\n'
        '4 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, grey, opaque
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, grey, opaque
''',
  ),
  SampleCatalog(
    'icon-ipad-only',
    [_opaqueIcon],
    devices: const {'ipad'},
    about:
        'The icon of icon-opaque, for the iPad alone. In the partial Info.plist, CFBundleIcons has no CFBundleIconName.\n'
        '2 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
''',
  ),
  SampleCatalog(
    'icon-other-name',
    [_appIcon(_png(1024, 1024, _rgb), name: 'BrandIcon'), _launchBackground],
    iconName: 'BrandIcon',
    about:
        'The icon of icon-opaque in a set named BrandIcon, which is the app icon asked for. The name takes the place of '
        'AppIcon everywhere.\n'
        '5 renditions. $_sizeLists',
    holds: '''
BrandIcon: app icon, identifier 1
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
LaunchBackground: colour set, identifier 2
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
''',
  ),
  SampleCatalog(
    'icon-second-set',
    [_opaqueIcon, _appIcon(_png(1024, 1024, _rgba), name: 'BrandIcon')],
    about:
        'The icon of icon-opaque, and a second app icon set that is not asked for. Every file is the one of icon-opaque.\n'
        '4 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
''',
  ),
  SampleCatalog(
    'icon-in-a-package',
    [_opaqueIcon],
    iconName: null,
    about:
        'An app icon set alone in a catalog that is compiled as a package\'s, so that no app icon is asked for. Nothing '
        'is stored for it.',
    holds: 'Nothing: there is no Assets.car.\n',
  ),
  SampleCatalog(
    'icon-without-file',
    [_appIcon(null), _launchBackground],
    about:
        'An app icon set that names no file, beside a colour set. Every file is the one that the colour set alone gives. '
        'winCode warns that the app will have no icon.\n1 renditions.',
    holds: '''
LaunchBackground: colour set, identifier 1
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
''',
  ),
  SampleCatalog(
    'grey-opaque',
    [
      _images('Scan', _scales(50, 40, _grey)),
      _images('Levels', {
        1: _greyLevels(1),
        2: _greyLevels(2),
        3: _greyLevels(4),
      }),
    ],
    about:
        'Two image sets in grey without transparency. The files of Levels have 1, 2 and 4 bits a pixel and every level '
        'that those can hold.\n6 renditions.',
    holds: '''
Levels: image set, identifier 1
  universal, 1x: Levels.png, 32 x 24 pixels, grey, opaque
  universal, 2x: Levels@2x.png, 64 x 24 pixels, grey, opaque
  universal, 3x: Levels@3x.png, 256 x 24 pixels, grey, opaque
Scan: image set, identifier 2
  universal, 1x: Scan.png, 50 x 40 pixels, grey, opaque
  universal, 2x: Scan@2x.png, 100 x 80 pixels, grey, opaque
  universal, 3x: Scan@3x.png, 150 x 120 pixels, grey, opaque
''',
  ),
  SampleCatalog(
    'grey-as-colour',
    [
      _images('Scan', {1: _greyAsColour(50, 40, alpha: false)}),
      _images('Mist', {1: _greyAsColour(50, 40, alpha: true)}),
    ],
    about:
        'An RGB image and an RGBA image with transparency, whose pixels are all grey. Each is stored as the grey image '
        'with the same pixels: "GA8 ", 2 bytes a pixel.\n2 renditions.',
    holds: '''
Mist: image set, identifier 1
  universal, 1x: Mist.png, 50 x 40 pixels, grey, with transparency
Scan: image set, identifier 2
  universal, 1x: Scan.png, 50 x 40 pixels, grey, opaque
''',
  ),
  SampleCatalog(
    'colour-forms',
    [
      _colour('Decimals', '0.2', '-0.100', '1.200'),
      _colour('Half', '1.000', '0.250', '0.000', '0.500'),
      _colour('Whole', '1', '255', '0xFF'),
    ],
    about:
        'Colours in each form that is read: "0.2", "-0.100" and "1.200"; the alpha "0.500", by which nothing is '
        'multiplied; and "1", "255" and "0xFF", which are 1 / 255 as a float64, 1 and 1.\n3 renditions.',
    holds: '''
Decimals: colour set, identifier 1
  universal, 1x: red 0.200, green -0.100, blue 1.200, alpha 1.000
Half: colour set, identifier 2
  universal, 1x: red 1.000, green 0.250, blue 0.000, alpha 0.500
Whole: colour set, identifier 3
  universal, 1x: red 0.004, green 1.000, blue 1.000, alpha 1.000
''',
  ),
  SampleCatalog(
    'most-names',
    [
      for (var i = 101; i <= 226; i++)
        _colour('Shade$i', '0.${i - 100}', '0.500', '1.000'),
    ],
    about:
        'As many names as one file holds: 126 colour sets, in 643 blocks, whose block table has 648 pairs.\n'
        '126 renditions.',
    holds: [
      for (var i = 101; i <= 226; i++)
        'Shade$i: colour set, identifier ${i - 100}\n'
            '  universal, 1x: red ${'0.${i - 100}'.padRight(5, '0')}, green 0.500, blue 1.000, alpha 1.000\n',
    ].join(),
  ),
  SampleCatalog(
    'long-names',
    [
      {
        'Logo${'o' * 126}.imageset/Contents.json': _slots([(1, 'logo.png')]),
        'Logo${'o' * 126}.imageset/logo.png': _png(20, 10, _rgb),
        'Photo.imageset/Contents.json': _slots([(1, 'photo${'o' * 121}.png')]),
        'Photo.imageset/photo${'o' * 121}.png': _png(10, 20, _rgb),
      },
      _colour('Tint${'t' * 123}', '0.100', '0.200', '0.300'),
      _colour('Tint${'t' * 124}', '0.400', '0.500', '0.600'),
    ],
    about:
        'A set name and a file name of 130 bytes, and colour sets with names of 127 and 128. Each name is whole in '
        'FACETKEYS. The header of a rendition has its first 127 bytes, so the file name below is cut.\n4 renditions.',
    holds:
        '''
Logo${'o' * 126}: image set, identifier 1
  universal, 1x: logo.png, 20 x 10 pixels, colour, opaque
Photo: image set, identifier 2
  universal, 1x: photo${'o' * 121}., 10 x 20 pixels, colour, opaque
Tint${'t' * 123}: colour set, identifier 3
  universal, 1x: red 0.100, green 0.200, blue 0.300, alpha 1.000
Tint${'t' * 124}: colour set, identifier 4
  universal, 1x: red 0.400, green 0.500, blue 0.600, alpha 1.000
''',
  ),
  for (final target in ['13.0', '26.5'])
    SampleCatalog(
      'target-${target.replaceAll('.', '-')}',
      [_launchBackground, _launchImage],
      deploymentTarget: target,
      about:
          'A colour and an image for iOS $target. Only the version text in EXTENDED_METADATA depends on it.\n'
          '4 renditions.',
      holds: '''
LaunchBackground: colour set, identifier 1
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
LaunchImage: image set, identifier 2
  universal, 1x: LaunchImage.png, 1 x 1 pixels, grey, with transparency
  universal, 2x: LaunchImage@2x.png, 1 x 1 pixels, grey, with transparency
  universal, 3x: LaunchImage@3x.png, 1 x 1 pixels, grey, with transparency
''',
    ),
  SampleCatalog(
    'other-info',
    [
      {
        'Contents.json': utf8.encode('{}\n'),
        for (final (name, info) in [
          ('None', null),
          ('Other', {'author': 'someone', 'version': 1}),
        ])
          '$name.colorset/Contents.json': utf8.encode(
            '${jsonEncode({...jsonDecode(utf8.decode(_colour(name, '0.100', '0.200', '0.300').values.single)) as Map<String, Object?>, 'info': info}..removeWhere((_, value) => value == null))}\n',
          ),
      },
    ],
    about:
        'Two colour sets: the Contents.json of None has no info, and neither has that of the catalog folder. The author '
        'of Other is "someone".\n2 renditions.',
    holds: '''
None: colour set, identifier 1
  universal, 1x: red 0.100, green 0.200, blue 0.300, alpha 1.000
Other: colour set, identifier 2
  universal, 1x: red 0.100, green 0.200, blue 0.300, alpha 1.000
''',
  ),
  SampleCatalog(
    'group-folder',
    [
      _photo.map((path, bytes) => MapEntry('Pictures/$path', bytes)),
      _launchBackground,
    ],
    about:
        'An image set in a folder without a Contents.json, and a colour set beside that folder. The image is stored as '
        'if its set lay in the catalog folder.\n4 renditions.',
    holds: _photoAndColour,
  ),
  SampleCatalog(
    'files-left-out',
    [
      _photo,
      {
        '.DS_Store': Uint8List(4),
        'Photo.imageset/.DS_Store': Uint8List(4),
        'Photo.imageset/Old.png': _png(30, 30, _rgb),
      },
    ],
    about:
        'The image set of images-opaque, with a .DS_Store in the catalog folder and in the set, and with a PNG that no '
        'Contents.json names, which winCode warns about. Every file is the one of images-opaque.\n3 renditions.',
    holds: '''
Photo: image set, identifier 1
  universal, 1x: Photo.png, 100 x 70 pixels, colour, opaque
  universal, 2x: Photo@2x.png, 200 x 140 pixels, colour, opaque
  universal, 3x: Photo@3x.png, 300 x 210 pixels, colour, opaque
''',
  ),
  SampleCatalog(
    'image-slots',
    [
      {
        'Missing.imageset/Contents.json': _slots([
          (1, 'here.png'),
          (2, 'gone.png'),
        ]),
        'Missing.imageset/here.png': _png(30, 20, _rgb),
        'Twice.imageset/Contents.json': _slots([
          (1, 'both.png'),
          (2, 'both.png'),
        ]),
        'Twice.imageset/both.png': _png(20, 30, _rgb),
        'Upper.imageset/Contents.json': _slots([(1, 'UPPER.PNG')]),
        'Upper.imageset/UPPER.PNG': _png(20, 20, _rgba),
      },
    ],
    about:
        'Three image sets: one names a file at 2x that is not there, which winCode warns about and leaves out; one has '
        'the same file at two scales; and one has a file that ends in .PNG, which winCode warns about too.\n'
        '4 renditions.',
    holds: '''
Missing: image set, identifier 1
  universal, 1x: here.png, 30 x 20 pixels, colour, opaque
Twice: image set, identifier 2
  universal, 1x: both.png, 20 x 30 pixels, colour, opaque
  universal, 2x: both.png, 20 x 30 pixels, colour, opaque
Upper: image set, identifier 3
  universal, 1x: UPPER.PNG, 20 x 20 pixels, colour, with transparency
''',
  ),

  // What the second compare-mode run (R8) brought into scope: section 14 of the spec, "What the B side changes after R8".
  SampleCatalog(
    'colour-numbers',
    [
      _colour('Hex', '0x00', '0x21', '0xC4', '0.300'),
      _colour('Whole', '0', '33', '196', '0.700'),
      _colour('Clear', '128', '0x80', '254', '0.000'),
    ],
    about:
        'Colours whose components are whole numbers, or two hexadecimal digits: each is the number / 255 as a float64, in '
        'one division, not rounded to float32. 33 / 255 is 3FC0909090909091 and 196 / 255 is 3FE8989898989899. The alphas '
        'have three digits after the point, and are rounded to float32.\n3 renditions.',
    holds: '''
Clear: colour set, identifier 1
  universal, 1x: red 0.502, green 0.502, blue 0.996, alpha 0.000
Hex: colour set, identifier 2
  universal, 1x: red 0.000, green 0.129, blue 0.769, alpha 0.300
Whole: colour set, identifier 3
  universal, 1x: red 0.000, green 0.129, blue 0.769, alpha 0.700
''',
  ),
  SampleCatalog(
    'grey-as-colour-forms',
    [
      for (final MapEntry(key: name, value: png) in _moreGreyAsColour.entries)
        _images(name, {1: png}),
    ],
    about:
        'One grey picture in five more forms of a colour PNG, each stored as "GA8 ", 2 bytes a pixel. Palette has 8 bits '
        'and only grey colours. Solid is RGBA without a clear pixel. Keyed is RGB with a grey tRNS, 100, that some pixels '
        'have. Tagged is RGB with an sRGB chunk (intent 0) and a gAMA (45455), case (c). Clear is RGBA, and its fully clear '
        'pixels, the left column, have colours.\n5 renditions.',
    holds: '''
Clear: image set, identifier 1
  universal, 1x: Clear.png, 50 x 40 pixels, grey, with transparency
Keyed: image set, identifier 2
  universal, 1x: Keyed.png, 50 x 40 pixels, grey, with transparency
Palette: image set, identifier 3
  universal, 1x: Palette.png, 50 x 40 pixels, grey, opaque
Solid: image set, identifier 4
  universal, 1x: Solid.png, 50 x 40 pixels, grey, opaque
Tagged: image set, identifier 5
  universal, 1x: Tagged.png, 50 x 40 pixels, grey, opaque
''',
  ),
  for (final target in ['15', '15.0.1'])
    SampleCatalog(
      'target-${target.replaceAll('.', '-')}',
      [_launchBackground],
      deploymentTarget: target,
      about:
          'A colour for iOS $target, whose text is in EXTENDED_METADATA as it was given.\n1 renditions.',
      holds: '''
LaunchBackground: colour set, identifier 1
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
''',
    ),
  SampleCatalog(
    'group-folders',
    [
      {
        for (final MapEntry(key: path, value: bytes) in _photo.entries)
          'One/Two/Gr\u00F6\u00DFe/$path': bytes,
        for (final MapEntry(key: path, value: bytes)
            in _launchBackground.entries)
          'Colours/$path': bytes,
        'One/Contents.json': _json(const {}),
        'One/notes.txt': utf8.encode('A text.\n'),
        'One/Two/Gr\u00F6\u00DFe/Photo.imageset/Old.PNG': _png(30, 30, _rgb),
        'Empty/Contents.json': _json(const {}),
      },
    ],
    about:
        'The sets of group-folder: the image set three folders down, and the colour set in a folder of its own. One of the '
        'folders has a Contents.json with only an info and a text file, one has a name that is not ASCII, and one has no '
        'set. The image set has a PNG named Old.PNG that no Contents.json names, of which nothing is said. Every file is '
        'the one of group-folder.\n4 renditions.',
    holds: _photoAndColour,
  ),
  SampleCatalog(
    'sets-without-file',
    [
      _appIcon(null),
      _images('Empty', {1: null, 2: null, 3: null}),
      _photo,
      _launchBackground,
    ],
    about:
        'The sets of group-folder, an app icon set that names no file and an image set that names none. winCode warns that '
        'the app will have no icon. Every file is the one of group-folder.\n4 renditions.',
    holds: _photoAndColour,
  ),
  SampleCatalog(
    'icon-upper-case',
    [
      _opaqueIcon.map(
        (path, bytes) => path.endsWith('.png')
            ? MapEntry(path.replaceFirst('.png', '.PNG'), bytes)
            : MapEntry(
                path,
                utf8.encode(
                  utf8.decode(bytes).replaceFirst('1024.png', '1024.PNG'),
                ),
              ),
      ),
    ],
    about:
        'The icon of icon-opaque in a file named icon-1024.PNG, which winCode warns about. Only that name differs, in the '
        'headers of the two icons.\n4 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  phone, 1x: icon-1024.PNG, 1024 x 1024 pixels, colour, opaque
  pad, 1x: icon-1024.PNG, 1024 x 1024 pixels, colour, opaque
''',
  ),
  SampleCatalog(
    'icon-more-sets',
    [
      _photo, _leaf, _mist, _launchImage, _accent, _launchBackground, //
      _opaqueIcon,
      _iconForEachSize('OldIcon'),
      _appIcon(null, name: 'EmptyIcon'),
      _appIcon(_png(512, 512, _rgb), name: 'SmallIcon'),
      _appIcon(_png(1024, 1024, _rgba), name: 'Photo'),
    ],
    about:
        'The catalog of all-together, and four app icon sets that are not asked for: one with an icon for each size, one '
        'that names no file, one of 512 x 512 pixels, which winCode warns about, and one with the name of an image set. '
        'Every file is the one of all-together.\n18 renditions. $_sizeLists',
    holds: _allTogether,
  ),

  // What the third observation run (R9) brought into scope: section 14 of the spec, "What the B side changes after R9".
  for (final (name, devices, about) in [
    (
      'icon-each-size',
      const {'iphone', 'ipad'},
      'An app icon set with the 19 entries of Flutter\'s template, from RGB images, and a colour set.',
    ),
    (
      'icon-each-size-iphone-only',
      const {'iphone'},
      'The catalog of icon-each-size, for the iPhone alone. Every file is the one of icon-each-size.',
    ),
  ])
    SampleCatalog(
      name,
      [
        _iconSet('AppIcon', _iconSizes, 'Icon-App', shifted: true),
        _launchBackground,
      ],
      devices: devices,
      about: '$about\n25 renditions. $_flutterLists',
      holds:
          '''
AppIcon: app icon, identifier 1
${_flutterIcons()}LaunchBackground: colour set, identifier 2
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
''',
    ),
  for (final (name, devices, about) in [
    (
      'icon-launcher-icons',
      const {'iphone', 'ipad'},
      'An app icon set with the 25 entries of flutter_launcher_icons 0.14.4, in its order and with its file names. The '
          'Contents.json is one line without a line break at its end.',
    ),
    (
      'icon-launcher-icons-ipad-only',
      const {'ipad'},
      'The catalog of icon-launcher-icons, for the iPad alone. Every file is the one of icon-launcher-icons.',
    ),
  ])
    SampleCatalog(
      name,
      [_launcherIcon('AppIcon', 'Icon-App')],
      devices: devices,
      about: '$about\n30 renditions. $_launcherLists',
      holds: 'AppIcon: app icon, identifier 1\n${_launcherIcons()}',
    ),
  for (final (name, type, about, kind) in [
    (
      'icon-each-size-transparent',
      _rgba,
      'from RGBA images with clear, partly clear and solid pixels',
      'colour, with transparency',
    ),
    (
      'icon-each-size-grey',
      _greyAlpha,
      'from images in grey with alpha',
      'grey, with transparency',
    ),
  ])
    SampleCatalog(
      name,
      [_iconSet('AppIcon', _iconSizes, 'Icon-App', type: type, shifted: true)],
      about:
          'An app icon set with the 19 entries of Flutter\'s template, $about. The loose PNGs are not premultiplied.\n'
          '24 renditions. $_flutterLists',
      holds: 'AppIcon: app icon, identifier 1\n${_flutterIcons(kind: kind)}',
    ),
  SampleCatalog(
    'icon-each-size-mixed',
    [
      {
        ..._iconSet('AppIcon', _iconSizes.reversed, 'Icon-App', shifted: true)
          ..remove('AppIcon.appiconset/Icon-App-40x40@3x.png'),
        'AppIcon.appiconset/Contents.json': _json({
          'images': [
            for (final (idiom, size, scale, side) in _iconSizes.reversed)
              {
                // One file for both of the phone's icons of 120 pixels.
                'filename':
                    'Icon-App-${side == 120 ? '60x60@2x' : '$size@$scale'}.png',
                'idiom': idiom,
                'scale': scale,
                'size': size,
              },
          ],
        }),
        'AppIcon.appiconset/Icon-App-29x29@1x.png': _png(29, 29, _grey),
        'AppIcon.appiconset/Icon-App-76x76@1x.png': _png(76, 76, _greyAlpha),
        'AppIcon.appiconset/Icon-App-60x60@3x.png': _png(180, 180, _rgba),
      },
    ],
    about:
        'The 19 entries of Flutter\'s template in the reverse order. The phone\'s 40x40 3x and 60x60 2x entries name one '
        'file of 120 pixels. The files are of four kinds: 29x29@1x is grey, 76x76@1x is grey with alpha, 60x60@3x is RGBA '
        'with transparency, and the others are RGB. Each icon is stored by its own pixels.\n24 renditions. $_flutterLists',
    holds:
        'AppIcon: app icon, identifier 1\n'
        '${_flutterIcons().split('\n').map((line) => line.contains('29x29@1x')
            ? line.replaceFirst('colour', 'grey')
            : line.contains('76x76@1x')
            ? line.replaceFirst('colour, opaque', 'grey, with transparency')
            : line.contains('60x60@3x')
            ? line.replaceFirst('opaque', 'with transparency')
            : line.replaceFirst('40x40@3x', '60x60@2x')).join('\n')}',
  ),
  SampleCatalog(
    'icon-flavors',
    [
      _launcherIcon('AppIcon-dev', 'AppIcon-dev'),
      _launcherIcon('AppIcon-prod', 'AppIcon-prod'),
      _iconSet('AppIcon', _iconSizes.reversed, 'Icon-App'),
      _launchBackground,
    ],
    iconName: 'AppIcon-dev',
    deploymentTarget: '13.0',
    about:
        'An app with two flavors, for iOS 13.0: AppIcon-dev, which is the icon asked for, and AppIcon-prod, each with the '
        '25 entries of flutter_launcher_icons, and AppIcon with the 19 of Flutter\'s template, in the reverse order. The '
        'two that are not asked for are left out, and the log says so. Leaving out a set with the 25 entries is the '
        'maintainer\'s decision, and goes beyond the spec.\n31 renditions. $_launcherLists',
    holds:
        '''
AppIcon-dev: app icon, identifier 1
${_launcherIcons(prefix: 'AppIcon-dev')}LaunchBackground: colour set, identifier 2
  universal, 1x: red 0.200, green 0.400, blue 0.600, alpha 1.000
''',
  ),
  SampleCatalog(
    'icon-in-a-group-folder',
    [
      _opaqueIcon.map((path, bytes) => MapEntry('Brand/Icons/$path', bytes)),
      {'Brand/Contents.json': utf8.encode('{}\n')},
    ],
    about:
        'The icon set of icon-opaque, two group folders down. The Contents.json of the first folder is {}. Every file is '
        'the one of icon-opaque.\n4 renditions. $_sizeLists',
    holds: '''
AppIcon: app icon, identifier 1
  phone, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
  pad, 1x: icon-1024.png, 1024 x 1024 pixels, colour, opaque
''',
  ),
  SampleCatalog(
    'alpha-forms',
    [
      for (final (name, alpha) in [
        ('Clear', '0.0'),
        ('Quarter', '0.25'),
        ('Solid', '1.0'),
        ('Third', '0.3'),
      ])
        _colour(name, '0.100', '0.200', '0.300', alpha),
    ],
    about:
        'Colours whose alphas have one or two digits after the point: "0.0", "0.25", "1.0" and "0.3", each the number '
        'rounded to float32.\n4 renditions.',
    holds: '''
Clear: colour set, identifier 1
  universal, 1x: red 0.100, green 0.200, blue 0.300, alpha 0.000
Quarter: colour set, identifier 2
  universal, 1x: red 0.100, green 0.200, blue 0.300, alpha 0.250
Solid: colour set, identifier 3
  universal, 1x: red 0.100, green 0.200, blue 0.300, alpha 1.000
Third: colour set, identifier 4
  universal, 1x: red 0.100, green 0.200, blue 0.300, alpha 0.300
''',
  ),
  // For step B, the lzfse encoder (section 12 of the spec).
  SampleCatalog(
    'noise',
    [
      _images('Noise', {1: _noise(32, 30, _rgba)}),
      _images('NoiseGrey', {1: _noise(32, 30, _greyAlpha)}),
    ],
    about:
        'Two images of noise with transparency, in colour and in grey, whose rows need no padding. lzfse does not make '
        'them smaller, so each is one uncompressed block (bvx-). The other samples have such blocks in opaque images '
        'only.\n2 renditions.',
    holds: '''
Noise: image set, identifier 1
  universal, 1x: Noise.png, 32 x 30 pixels, colour, with transparency
NoiseGrey: image set, identifier 2
  universal, 1x: NoiseGrey.png, 32 x 30 pixels, grey, with transparency
''',
  ),
];

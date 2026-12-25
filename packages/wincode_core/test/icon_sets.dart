// Per-size app icon sets for the tests, with the entries written down from docs/formats/assets-car.md, section 1.
import 'dart:typed_data';

import 'png_builder.dart';

/// The `info` of the closed list, with what is beside it in a `Contents.json`.
Map<String, Object?> contents([Map<String, Object?> more = const {}]) => {
  ...more,
  'info': {'author': 'xcode', 'version': 1},
};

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

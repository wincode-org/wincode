// What writeAssetsCar writes, readAssetsCar reads back (ADR-0018). The two are checked against
// docs/formats/assets-car.md apart from each other, in their own tests: here they have to agree on whole catalogs.
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

/// Pixels of every value, from a linear congruential generator: in a grey image the three colours are one, and in an
/// opaque one every alpha is 255. Otherwise a third of the pixels are clear and a third are solid.
PngImage noise(
  int width,
  int height,
  int seed, {
  bool grey = false,
  bool opaque = false,
}) {
  final rgba = Uint8List(width * height * 4);
  var x = seed;
  int next() => (x = (x * 1103515245 + 12345) & 0x7FFFFFFF) >> 16 & 255;
  for (var i = 0; i < rgba.length; i += 4) {
    final red = next();
    rgba[i] = red;
    rgba[i + 1] = grey ? red : next();
    rgba[i + 2] = grey ? red : next();
    rgba[i + 3] = opaque ? 255 : [0, 255, next()][next() % 3];
  }
  return PngImage(width, height, rgba, grey: grey, hasAlpha: !opaque);
}

/// What [image] is stored as: blue, green, red and alpha, or grey and alpha, the colours multiplied by alpha.
List<int> stored(PngImage image) => [
  for (var i = 0; i < image.rgba.length; i += 4)
    for (final channel in image.grey ? const [0, 3] : const [2, 1, 0, 3])
      channel == 3
          ? image.rgba[i + 3]
          : (image.rgba[i + channel] * image.rgba[i + 3] / 255).round(),
];

void expectBitmap(CarRendition rendition, CatalogImage file, String reason) {
  final bitmap = rendition as CarBitmap;
  final image = file.image;
  expect(bitmap.fileName, file.fileName, reason: reason);
  expect((bitmap.width, bitmap.height), (image.width, image.height));
  expect(bitmap.grey, image.grey, reason: reason);
  expect(bitmap.opaque, image.opaque, reason: reason);
  final expected = stored(image);
  expect(bitmap.pixels, hasLength(expected.length), reason: reason);
  for (var i = 0; i < expected.length; i++) {
    if (bitmap.pixels[i] != expected[i]) fail('$reason: byte $i');
  }
}

void main() {
  test('an icon, images and colours in one catalog', () {
    final images = {
      'Badge': {
        1: noise(1, 1, 1, opaque: true),
        3: noise(3, 3, 2, opaque: true),
      },
      'BadgeLarge': {
        1: noise(33, 31, 3),
        2: noise(66, 62, 4),
        3: noise(99, 93, 5),
      },
      'Mist': {
        1: noise(17, 100, 6, grey: true),
        2: noise(34, 200, 7, grey: true),
      },
      'Photo': {2: noise(180, 184, 8, opaque: true)},
      'Scan': {1: noise(300, 40, 10, grey: true, opaque: true)},
    };
    final sets = {
      for (final MapEntry(key: name, value: scales) in images.entries)
        name: {
          for (final MapEntry(key: scale, value: image) in scales.entries)
            scale: (fileName: '$name@${scale}x.png', image: image),
        },
    };
    final icon = (fileName: 'icon.png', image: noise(1024, 1024, 9));
    for (final devices in [
      {CarIdiom.phone, CarIdiom.pad},
      {CarIdiom.phone},
      {CarIdiom.pad},
    ]) {
      final car = readAssetsCar(
        writeAssetsCar(
          [
            for (final MapEntry(key: name, value: files) in sets.entries)
              ImageSet(name, files),
            ColourSet('Sky', red: 1 / 255, green: 0.75, blue: 1, alpha: 0.5),
            AppIconSet('AppIcon', icon),
            ColourSet('Accent', red: 1, green: 0, blue: -0.375, alpha: 1),
          ],
          deploymentTarget: '15.0',
          devices: devices,
          version: '9.8.7',
        ),
      );
      expect(
        {car.mainVersion, car.assetStorageVersion, car.authoringTool},
        {'winCode 9.8.7'},
      );
      expect(car.platformVersion, '15.0');
      expect(
        [for (final a in car.assets) (a.name, a.kind, a.identifier)],
        [
          ('Accent', CarKind.colour, 1),
          ('AppIcon', CarKind.appIcon, 2),
          ('Badge', CarKind.image, 3),
          ('BadgeLarge', CarKind.image, 4),
          ('Mist', CarKind.image, 5),
          ('Photo', CarKind.image, 6),
          ('Scan', CarKind.image, 7),
          ('Sky', CarKind.colour, 8),
        ],
      );
      for (final CarAsset(:name, :renditions) in car.assets) {
        if (sets[name] case final files?) {
          expect([for (final r in renditions) r.scale], files.keys.toList());
          for (final rendition in renditions) {
            expect(rendition.idiom, CarIdiom.universal);
            final scale = rendition.scale;
            expectBitmap(rendition, files[scale]!, '$name at ${scale}x');
          }
        }
      }
      final icons = car.assets[1].renditions;
      expect(
        [for (final r in icons) (r.idiom, r.scale)],
        [for (final device in devices) (device, 1)],
      );
      for (final rendition in icons) {
        expectBitmap(rendition, icon, 'the icon of ${rendition.idiom.name}');
      }
      for (final (i, values) in [
        (0, (1.0, 0.0, -0.375, 1.0)),
        (7, (1 / 255, 0.75, 1.0, 0.5)),
      ]) {
        final colour = car.assets[i].renditions.single as CarColour;
        expect((colour.red, colour.green, colour.blue, colour.alpha), values);
      }
    }
  });

  test('as many names as one file holds', () {
    final names = [for (var i = 0; i < 126; i++) 'c${i + 100}'];
    final car = readAssetsCar(
      writeAssetsCar(
        [
          for (final (i, name) in names.indexed)
            ColourSet(
              name,
              red: i / 128,
              green: 0,
              blue: 1 - i / 128,
              alpha: 1,
            ),
        ].reversed.toList(),
        deploymentTarget: '15.0',
        devices: const {CarIdiom.phone},
        version: '1.0.0',
      ),
    );
    expect(
      [
        for (final CarAsset(:name, :identifier, :renditions) in car.assets)
          if (renditions.single case CarColour(:final red, :final blue))
            (name, identifier, red, blue),
      ],
      [
        for (final (i, name) in names.indexed)
          (name, i + 1, i / 128, 1 - i / 128), // exact as a float32
      ],
    );
  });
}

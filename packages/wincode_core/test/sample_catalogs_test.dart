// The sample catalogs of ADR-0018's step 5 (tool/write_sample_catalogs.dart), written to a temporary folder. The text
// beside each one is written by hand in the tool: here it has to be what the reader finds in the Assets.car.
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import '../tool/write_sample_catalogs.dart' as tool;
import 'car_builder.dart';

/// What the reader reports of [car], in the words of the samples' texts.
List<String> reported(AssetsCar car) => [
  for (final CarAsset(:name, :kind, :identifier, :renditions)
      in car.assets) ...[
    '$name: ${switch (kind) {
      CarKind.appIcon => 'app icon',
      CarKind.image => 'image set',
      CarKind.colour => 'colour set',
    }}, identifier $identifier',
    for (final rendition in renditions)
      '  ${rendition.idiom.name}, ${rendition.scale}x: ${switch (rendition) {
        CarBitmap(:final fileName, :final width, :final height, :final grey, :final opaque) => '$fileName, $width x $height pixels, ${grey ? 'grey' : 'colour'}, ${opaque ? 'opaque' : 'with transparency'}',
        CarColour(:final red, :final green, :final blue, :final alpha) => [
          for (final (name, value) in [('red', red), ('green', green), ('blue', blue), ('alpha', alpha)]) '$name ${value.toStringAsFixed(3)}',
        ].join(', '),
      }}',
  ],
];

/// The path of [entry] from [folder], with a slash after each folder.
String below(Directory folder, FileSystemEntity entry) =>
    Uri.decodeFull(entry.uri.path.substring(folder.uri.path.length));

void main() {
  late Directory folder;
  setUpAll(() {
    folder = Directory.systemTemp.createTempSync('wincode_samples_');
    tool.main([folder.path]);
  });
  tearDownAll(() => folder.deleteSync(recursive: true));

  const samples = {
    'icon-opaque',
    'icon-transparent',
    'icon-iphone-only',
    'icon-grey',
    'images-opaque',
    'images-transparent',
    'grey-with-alpha',
    'flutter-launch-image',
    'two-colours',
    'one-name-starts-another',
    'all-together',
    'no-image-files',
    'public-sample',
  };

  test('are thirteen folders', () {
    expect(
      {for (final entry in folder.listSync()) below(folder, entry)},
      {for (final sample in samples) '$sample/'},
    );
  });

  for (final sample in samples) {
    test('$sample holds what its text says, from the sources beside it', () {
      File file(String path) => File('${folder.path}/$sample/$path');
      final text = file('what-it-should-hold.txt').readAsLinesSync();
      final hasIcon =
          sample.contains('icon') ||
          sample == 'all-together' ||
          sample == 'public-sample';
      expect(
        {
          for (final entry in file('.').parent.listSync())
            below(Directory('${folder.path}/$sample'), entry),
        },
        {
          'Assets.xcassets/',
          'what-it-should-hold.txt',
          'partial-Info.plist',
          if (sample != 'no-image-files') 'Assets.car',
          if (hasIcon) ...['AppIcon60x60@2x.png', 'AppIcon76x76@2x~ipad.png'],
        },
      );
      final partial = parsePlistBytes(
        file('partial-Info.plist').readAsBytesSync(),
      ) as PlistMap;
      expect(
        partial.keys,
        hasIcon ? ['CFBundleIcons', 'CFBundleIcons~ipad'] : isEmpty,
      );
      for (final (name, side) in [
        if (hasIcon) ...[
          ('AppIcon60x60@2x.png', 120),
          ('AppIcon76x76@2x~ipad.png', 152),
        ],
      ]) {
        final image = decodePng(file(name).readAsBytesSync());
        expect((image.width, image.height), (side, side));
        expect(text.join(' '), contains('$name, $side x $side pixels'));
      }
      if (sample == 'no-image-files') {
        expect(text.last, 'Nothing: there is no Assets.car.');
        expect(text.join(' '), isNot(contains('in Assets.car')));
        return;
      }
      final bytes = file('Assets.car').readAsBytesSync();
      final car = readAssetsCar(bytes);
      final from = text.indexWhere((line) => line.contains(', identifier '));
      expect(text.sublist(from), reported(car));
      expect(car.authoringTool, 'winCode sample');
      expect(text.join(' '), contains('"winCode sample"'));
      final count = CarParts(bytes).entries('RENDITIONS').length;
      expect(text.join(' '), contains(' $count renditions.'));

      // The sources: the catalog and each set have a Contents.json, and no other file is there but the images it names.
      // Flutter's launch image has a README.md, and no Contents.json in the catalog folder (section 14 of the spec).
      final flutters = sample == 'flutter-launch-image';
      final catalog = Directory('${folder.path}/$sample/Assets.xcassets');
      final files = {
        for (final entry in catalog.listSync(recursive: true))
          if (entry is File) below(catalog, entry),
      };
      final expected = {
        if (flutters) 'LaunchImage.imageset/README.md' else 'Contents.json',
      };
      for (final CarAsset(:name, :kind, :renditions) in car.assets) {
        final set =
            '$name.${switch (kind) {
              CarKind.appIcon => 'appiconset',
              CarKind.image => 'imageset',
              CarKind.colour => 'colorset',
            }}';
        expected.add('$set/Contents.json');
        final contents = jsonDecode(
          File('${catalog.path}/$set/Contents.json').readAsStringSync(),
        ) as Map<String, Object?>;
        expect(contents['info'], {'author': 'xcode', 'version': 1});
        for (final rendition in renditions) {
          switch (rendition) {
            case CarBitmap(:final fileName, :final scale):
              expected.add('$set/$fileName');
              // The keys of the closed list (section 1), and none beside them.
              expect(
                contents['images'],
                contains(
                  equals({
                    'filename': fileName,
                    'idiom': 'universal',
                    if (kind == CarKind.appIcon) ...{
                      'platform': 'ios',
                      'size': '1024x1024',
                    } else
                      'scale': '${scale}x',
                  }),
                ),
              );
              final source = decodePng(
                File('${catalog.path}/$set/$fileName').readAsBytesSync(),
              );
              expect(source.grey, rendition.grey);
              expect(
                (source.width, source.height),
                (rendition.width, rendition.height),
              );
              final channels = source.grey ? const [0, 3] : const [2, 1, 0, 3];
              var at = 0;
              for (var i = 0; i < source.rgba.length; i += 4) {
                final alpha = source.rgba[i + 3];
                for (final channel in channels) {
                  final value = source.rgba[i + channel];
                  final stored = channel == 3
                      ? alpha
                      : (value * alpha / 255).round();
                  if (rendition.pixels[at++] != stored) {
                    fail('$fileName: pixel ${i ~/ 4}');
                  }
                }
              }
            case CarColour(:final red, :final green, :final blue):
              expect(contents['colors'], [
                {
                  'idiom': 'universal',
                  'color': {
                    'color-space': 'srgb',
                    'components': {
                      'red': red.toStringAsFixed(3),
                      'green': green.toStringAsFixed(3),
                      'blue': blue.toStringAsFixed(3),
                      'alpha': '1.000',
                    },
                  },
                },
              ]);
          }
        }
      }
      expect(files, expected);
    });
  }
}

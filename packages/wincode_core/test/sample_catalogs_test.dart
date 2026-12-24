// The sample catalogs of ADR-0018's step 5 (tool/write_sample_catalogs.dart), written to a temporary folder. The text
// beside each one is written by hand in the tool: here it has to be what the reader finds in the Assets.car.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import '../tool/sample_catalogs.dart';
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

/// That [rendition] holds the pixels of [source]: blue, green, red and alpha, or grey and alpha, multiplied by the alpha.
void expectPixels(CarBitmap rendition, PngImage source, String path) {
  expect((source.width, source.height), (rendition.width, rendition.height));
  final channels = rendition.grey ? const [0, 3] : const [2, 1, 0, 3];
  var at = 0;
  for (var i = 0; i < source.rgba.length; i += 4) {
    final alpha = source.rgba[i + 3];
    for (final channel in channels) {
      final value = source.rgba[i + channel];
      final stored = channel == 3 ? alpha : (value * alpha / 255).round();
      if (rendition.pixels[at++] != stored) fail('$path: pixel ${i ~/ 4}');
    }
  }
}

void main() {
  late Directory folder;
  setUpAll(() {
    folder = Directory.systemTemp.createTempSync('wincode_samples_');
    tool.main([folder.path]);
  });
  tearDownAll(() => folder.deleteSync(recursive: true));

  /// The samples whose inputs have only what the closed list had from the start. The others each have one more form.
  const plain = {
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
    'small-images',
    'icon-opaque-grey',
    'icon-ipad-only',
    'grey-opaque',
    'target-13-0',
    'target-26-5',
  };
  const samples = {
    ...plain,
    'icon-other-name',
    'icon-second-set',
    'icon-in-a-package',
    'icon-without-file',
    'grey-as-colour',
    'colour-forms',
    'most-names',
    'long-names',
    'other-info',
    'group-folder',
    'files-left-out',
    'image-slots',
    'colour-numbers',
    'grey-as-colour-forms',
    'target-15',
    'target-15-0-1',
    'group-folders',
    'sets-without-file',
    'icon-upper-case',
    'icon-more-sets',
    'icon-each-size',
    'icon-each-size-iphone-only',
    'icon-launcher-icons',
    'icon-launcher-icons-ipad-only',
    'icon-each-size-transparent',
    'icon-each-size-grey',
    'icon-each-size-mixed',
    'icon-flavors',
    'icon-in-a-group-folder',
    'alpha-forms',
    'noise',
  };
  const withoutCar = {'no-image-files', 'icon-in-a-package'};

  test('are ${samples.length} folders', () {
    expect(
      {for (final entry in folder.listSync()) below(folder, entry)},
      {for (final sample in samples) '$sample/'},
    );
  });

  for (final sample in samples) {
    test('$sample holds what its text says, from the sources beside it', () {
      File file(String path) => File('${folder.path}/$sample/$path');
      final text = file('what-it-should-hold.txt').readAsLinesSync();
      final hasIcon = switch (sample) {
        'icon-in-a-package' || 'icon-without-file' => false,
        'all-together' || 'public-sample' => true,
        _ => sample.startsWith('icon-'),
      };
      final icon = switch (sample) {
        'icon-other-name' => 'BrandIcon',
        'icon-flavors' => 'AppIcon-dev',
        _ => 'AppIcon',
      };
      final phoneIcon = '${icon}60x60@2x.png';
      final padIcon = '${icon}76x76@2x~ipad.png';
      expect(
        {
          for (final entry in file('.').parent.listSync())
            below(Directory('${folder.path}/$sample'), entry),
        },
        {
          'Assets.xcassets/',
          'what-it-should-hold.txt',
          'partial-Info.plist',
          if (!withoutCar.contains(sample)) 'Assets.car',
          if (hasIcon) ...[phoneIcon, padIcon],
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
        if (hasIcon) ...[(phoneIcon, 120), (padIcon, 152)],
      ]) {
        final image = decodePng(file(name).readAsBytesSync());
        expect((image.width, image.height), (side, side));
        expect(text.join(' '), contains('$name, $side x $side pixels'));
      }
      if (withoutCar.contains(sample)) {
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
      expect(text.join(' '), matches(RegExp('\\b$count renditions\\.')));
      expect(car.platformVersion, switch (sample) {
        'target-13-0' || 'icon-flavors' => '13.0',
        'target-26-5' => '26.5',
        'target-15' => '15',
        'target-15-0-1' => '15.0.1',
        _ => '15.0',
      });

      // The sources: the pixels of each image are those of its file, wherever its set lies.
      final catalog = Directory('${folder.path}/$sample/Assets.xcassets');
      final files = {
        for (final entry in catalog.listSync(recursive: true))
          if (entry is File) below(catalog, entry),
      };
      for (final CarAsset(:name, :kind, :renditions) in car.assets) {
        final set =
            '$name.${kind == CarKind.appIcon ? 'appiconset' : 'imageset'}/';
        for (final rendition in renditions.whereType<CarBitmap>()) {
          final path = files.singleWhere(
            (f) => '/$f'.contains('/$set${rendition.fileName}'),
          );
          expectPixels(
            rendition,
            decodePng(File('${catalog.path}/$path').readAsBytesSync()),
            path,
          );
        }
      }
      if (!plain.contains(sample)) return;

      // The catalog and each set have a Contents.json, and no other file is there but the images it names. Flutter's
      // launch image has a README.md, and no Contents.json in the catalog folder (section 14 of the spec).
      final expected = {
        if (sample == 'flutter-launch-image')
          'LaunchImage.imageset/README.md'
        else
          'Contents.json',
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

  // Section 10, "What the compiler writes": the rows of each chunk were worked out by hand in the tool.
  test('small-images are cut into chunks as their text says', () {
    final car = CarParts(
      File('${folder.path}/small-images/Assets.car').readAsBytesSync(),
    );
    final cuts = <String, List<int>>{};
    for (final [_, value] in car.entries('RENDITIONS')) {
      final parts = BitmapParts(value);
      final (_, width, height, _, _, _) = parts.header;
      final name = String.fromCharCodes(
        value.sublist(40, 168).takeWhile((byte) => byte != 0),
      );
      expect(name, startsWith('S${width}x$height'));
      cuts[name] = parts.chunks.isEmpty
          ? [height]
          : [for (final (rows, _) in parts.chunks) rows];
    }
    expect(cuts, {
      for (final (width, height, type, rows) in smallImages)
        '${smallImageName(width, height, type)}.png': rows,
    });
  });

  // What the texts of these say: every file is that of another sample.
  test('what is left out changes no file', () {
    for (final (sample, other) in [
      ('icon-second-set', 'icon-opaque'),
      ('files-left-out', 'images-opaque'),
      ('group-folders', 'group-folder'),
      ('sets-without-file', 'group-folder'),
      ('icon-more-sets', 'all-together'),
      ('icon-each-size-iphone-only', 'icon-each-size'),
      ('icon-launcher-icons-ipad-only', 'icon-launcher-icons'),
      ('icon-in-a-group-folder', 'icon-opaque'),
    ]) {
      final files = Directory('${folder.path}/$other').listSync();
      for (final file in files.whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (name == 'what-it-should-hold.txt') continue;
        expect(
          sha256.convert(
            File('${folder.path}/$sample/$name').readAsBytesSync(),
          ),
          sha256.convert(file.readAsBytesSync()),
          reason: '$sample: $name',
        );
      }
    }
  });
}

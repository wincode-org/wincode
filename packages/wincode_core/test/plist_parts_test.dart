import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

/// Flutter's `AppFrameworkInfo.plist` as the template writes it (two spaces, no `MinimumOSVersion`).
const template = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>App</string>
  <key>CFBundleIdentifier</key>
  <string>io.flutter.flutter.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>App</string>
  <key>CFBundlePackageType</key>
  <string>FMWK</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleSignature</key>
  <string>????</string>
  <key>CFBundleVersion</key>
  <string>1.0</string>
</dict>
</plist>
''';

/// What `plutil -replace MinimumOSVersion -string 15.0` leaves of it: build 18's `App.framework/Info.plist`, 754 bytes
/// with this SHA-256 in an Xcode-built app and in one made by winCode.
const framework150Sha256 =
    '448bf45fc4afbdf5a384e44425f995ab5318901915a4f766809b44bed1b1930d';

Map<String, Object?> icons(String name) => {
  'CFBundlePrimaryIcon': {
    'CFBundleIconFiles': [name],
    'CFBundleIconName': 'AppIcon',
  },
};

void main() {
  group('appFrameworkInfoPlist', () {
    test(
      'is the template with MinimumOSVersion, as XML with tabs (golden)',
      () {
        final text = appFrameworkInfoPlist(template, minimumOsVersion: '15.0');
        expect(utf8.encode(text), hasLength(754));
        expect(
          sha256.convert(utf8.encode(text)).toString(),
          framework150Sha256,
        );
        expect(
          text,
          startsWith('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist'),
        );
        expect(
          text,
          contains(
            '\t<key>MinimumOSVersion</key>\n\t<string>15.0</string>\n</dict>\n</plist>\n',
          ),
        );
        expect(text, isNot(contains('  <key>')));
      },
    );

    test('does not depend on the line endings of the template', () {
      expect(
        appFrameworkInfoPlist(
          template.replaceAll('\n', '\r\n'),
          minimumOsVersion: '15.0',
        ),
        appFrameworkInfoPlist(template, minimumOsVersion: '15.0'),
      );
    });

    test('replaces a MinimumOSVersion that the template has', () {
      final text = appFrameworkInfoPlist(
        template.replaceFirst(
          '</dict>',
          '<key>MinimumOSVersion</key><string>12.0</string></dict>',
        ),
        minimumOsVersion: '16.4',
      );
      expect('MinimumOSVersion'.allMatches(text), hasLength(1));
      expect(text, contains('<string>16.4</string>'));
    });

    test('refuses a version that is not numbers joined by dots', () {
      for (final bad in ['', 'x', '15.0.0.1', '15.', '1 5']) {
        expect(
          () => appFrameworkInfoPlist(template, minimumOsVersion: bad),
          throwsFormatException,
          reason: bad,
        );
      }
      expect(
        appFrameworkInfoPlist(template, minimumOsVersion: '15'),
        contains('<string>15</string>'),
      );
    });

    test('refuses a property list that is not a dictionary', () {
      expect(
        () => appFrameworkInfoPlist(
          '<?xml version="1.0"?><plist version="1.0"><array/></plist>',
          minimumOsVersion: '15.0',
        ),
        throwsFormatException,
      );
    });
  });

  group('applyIdentity', () {
    final info = <String, Object?>{
      'CFBundleIdentifier': r'$(PRODUCT_BUNDLE_IDENTIFIER)',
      'CFBundleDisplayName': 'Flavor Name',
      'CFBundleVersion': '4',
    };

    test('sets the bundle ID and the display name, and nothing else', () {
      final out = applyIdentity(
        info,
        bundleId: 'org.example.test',
        displayName: 'Test Name',
      );
      expect(out, {
        'CFBundleIdentifier': 'org.example.test',
        'CFBundleDisplayName': 'Test Name',
        'CFBundleVersion': '4',
      });
    });

    test('a value that is null leaves its key as it is', () {
      expect(
        applyIdentity(
          info,
          bundleId: 'org.example.test',
        )['CFBundleDisplayName'],
        'Flavor Name',
      );
      expect(
        applyIdentity(info, displayName: 'Test Name')['CFBundleIdentifier'],
        r'$(PRODUCT_BUNDLE_IDENTIFIER)',
      );
      expect(applyIdentity(info), info);
    });

    test('adds a display name that the app has none of', () {
      expect(applyIdentity({'a': 1}, displayName: 'Name'), {
        'a': 1,
        'CFBundleDisplayName': 'Name',
      });
    });

    test('does not change what it is given', () {
      applyIdentity(
        info,
        bundleId: 'org.example.test',
        displayName: 'Test Name',
      );
      expect(info['CFBundleIdentifier'], r'$(PRODUCT_BUNDLE_IDENTIFIER)');
    });
  });

  group('mergeAssetPartialPlist', () {
    final partial = <String, Object?>{
      'CFBundleIcons': icons('AppIcon60x60'),
      'CFBundleIcons~ipad': icons('AppIcon76x76'),
    };

    test('adds the keys that the app lacks, and keeps its own', () {
      final merged = mergeAssetPartialPlist({'CFBundleName': 'App'}, partial);
      expect(
        merged.keys,
        containsAll(['CFBundleName', 'CFBundleIcons', 'CFBundleIcons~ipad']),
      );
      expect(merged['CFBundleIcons'], partial['CFBundleIcons']);
    });

    test('a key that the app has with the same value stays, whatever the key order', () {
      final same = {
        'CFBundleIcons': {
          'CFBundlePrimaryIcon': {
            'CFBundleIconName': 'AppIcon',
            'CFBundleIconFiles': ['AppIcon60x60'],
          },
        },
      };
      expect(
        mergeAssetPartialPlist(same, partial)['CFBundleIcons~ipad'],
        partial['CFBundleIcons~ipad'],
      );
    });

    test('a key with another value is a conflict, named, and the values are not printed', () {
      expect(
        () =>
            mergeAssetPartialPlist({'CFBundleIcons': icons('Other')}, partial),
        throwsA(
          isA<AssetInputsException>().having(
            (e) => e.message,
            'message',
            allOf(
              startsWith('CFBundleIcons is in the Info.plist'),
              isNot(contains('Other')),
              isNot(contains('AppIcon60x60')),
            ),
          ),
        ),
      );
    });

    test('does not change what it is given', () {
      final info = {'CFBundleName': 'App'};
      mergeAssetPartialPlist(info, partial);
      expect(info, {'CFBundleName': 'App'});
      expect(partial, hasLength(2));
    });
  });

  group('assetPartialInfoPlist', () {
    late Directory resources;
    setUp(
      () => resources = Directory.systemTemp.createTempSync('partial_plist_'),
    );
    tearDown(() => resources.deleteSync(recursive: true));

    /// A job output with the files in [files] (path to bytes), and a manifest that names each.
    Future<void> write(
      Map<String, List<int>> files, {
      Map<String, List<int>> lies = const {},
    }) async {
      final entries = <Map<String, Object?>>[];
      for (final e in files.entries) {
        final file = File('${resources.path}/${e.key}');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(lies[e.key] ?? e.value);
        entries.add({
          'path': e.key,
          'size': e.value.length,
          'sha256': sha256.convert(e.value).toString(),
          'install': null,
          'row': null,
        });
      }
      await File('${resources.path}/manifest.json').writeAsString(
        jsonEncode({
          'format': 1,
          'inputs_sha256': 'a' * 64,
          'recipe_sha256': 'b' * 64,
          'files': entries,
          'warnings': <String>[],
        }),
      );
    }

    Uint8List plist(Object? v) =>
        Uint8List.fromList(utf8.encode(writePlist(v)));

    test('is the plist of the app catalog', () async {
      await write({
        'app/Assets.car': [1, 2, 3],
        'app/partial-Info.plist': plist({
          'CFBundleIcons': icons('AppIcon60x60'),
        }),
      });
      final partial = await assetPartialInfoPlist(resources);
      expect(partial!['CFBundleIcons'], icons('AppIcon60x60'));
    });

    test('is null when the job made none', () async {
      await write({
        'app/Assets.car': [1, 2, 3],
      });
      expect(await assetPartialInfoPlist(resources), isNull);
    });

    test(
      'is refused when it is not the file that the manifest records',
      () async {
        await write(
          {
            'app/partial-Info.plist': plist({'a': 1}),
          },
          lies: {
            'app/partial-Info.plist': plist({'a': 2}),
          },
        );
        await expectLater(
          assetPartialInfoPlist(resources),
          throwsA(isA<AssetInputsException>()),
        );
      },
    );

    test('is refused when there are two, since the merge could not tell which is the app\'s', () async {
      await write({
        'app/partial-Info.plist': plist({'a': 1}),
        'pkg/partial-Info.plist': plist({'a': 1}),
      });
      await expectLater(
        assetPartialInfoPlist(resources),
        throwsA(
          isA<AssetInputsException>().having(
            (e) => e.message,
            'message',
            contains('2 partial'),
          ),
        ),
      );
    });

    test(
      'is refused when it is not a dictionary or not a property list',
      () async {
        await write({
          'app/partial-Info.plist': plist([1, 2]),
        });
        await expectLater(
          assetPartialInfoPlist(resources),
          throwsA(isA<AssetInputsException>()),
        );
        await write({'app/partial-Info.plist': utf8.encode('not a plist')});
        await expectLater(assetPartialInfoPlist(resources), throwsA(anything));
      },
    );
  });
}

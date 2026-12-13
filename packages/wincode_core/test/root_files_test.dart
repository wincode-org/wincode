import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

/// Flutter's `AppFrameworkInfo.plist`, as the template writes it.
const frameworkInfo = '''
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

/// What Xcode wrote for it in five apps (Flutter's template, a hooks sample, and a real app): 347 bytes, one SHA-256.
const xcodeSha256 =
    '275c1f7273e185d2d65f8b447af25841e2be7fbdb3df89feb6324634f33ce317';

String sha(List<int> bytes) => sha256.convert(bytes).toString();

PlistMap info([String type = 'APPL', String signature = '????']) => {
  'CFBundlePackageType': type,
  'CFBundleSignature': signature,
};

ResourceEntry entry(String path, ResourceKind kind) =>
    ResourceEntry(name: path.split('/').last, path: path, kind: kind);

void main() {
  group('PkgInfo', () {
    test('is the package type and the signature, as Xcode writes them', () {
      final bytes = pkgInfo(info());
      expect(bytes, 'APPL????'.codeUnits);
      expect(
        sha(bytes),
        '82502191c9484b04d685374f9879a0066069c49b8acae7a04b01d38d07e8eca0',
      );
    });

    for (final (type, signature) in [
      ('BNDL', '????'),
      ('APPL', 'abcd'),
      ('', ''),
    ]) {
      test('has no measured form for "$type" and "$signature"', () {
        expect(() => pkgInfo(info(type, signature)), throwsFormatException);
      });
    }

    test('says so when the Info.plist has neither key', () {
      expect(
        () => pkgInfo({}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('no package type and no signature'),
          ),
        ),
      );
    });
  });

  group('AppFrameworkInfo.plist', () {
    test("is Xcode's binary property list, byte for byte (golden)", () {
      final bytes = appFrameworkInfoBinary(frameworkInfo);
      expect(bytes, hasLength(347));
      expect(sha(bytes), xcodeSha256);
      expect(ascii.decode(bytes.sublist(0, 8)), 'bplist00');
    });

    test('does not depend on line endings or on the order of the keys', () {
      final crlf = frameworkInfo.replaceAll('\n', '\r\n');
      expect(sha(appFrameworkInfoBinary(crlf)), xcodeSha256);
      final reordered = frameworkInfo
          .replaceFirst(
            '  <key>CFBundleVersion</key>\n  <string>1.0</string>\n',
            '',
          )
          .replaceFirst(
            '<dict>\n',
            '<dict>\n  <key>CFBundleVersion</key>\n  <string>1.0</string>\n',
          );
      expect(reordered, isNot(frameworkInfo));
      expect(sha(appFrameworkInfoBinary(reordered)), xcodeSha256);
    });

    test('reads back as the values of the project file', () {
      expect(
        parsePlistBytes(appFrameworkInfoBinary(frameworkInfo)),
        parsePlist(frameworkInfo),
      );
    });

    test('is refused when the file is not a dictionary', () {
      expect(
        () => appFrameworkInfoBinary(
          '<?xml version="1.0"?><plist version="1.0"><array/></plist>',
        ),
        throwsFormatException,
      );
    });
  });

  group('rootResourceFiles', () {
    // Bytes that a careless copy would change: CRLF, a byte-order mark, a NUL and a byte above 0x7F.
    final privacy = Uint8List.fromList([
      0xEF, 0xBB, 0xBF, ...utf8.encode('<plist>\r\n'), 0x00, 0xFF, 0x0A, //
    ]);

    Uint8List? read(String path) => switch (path) {
      'Flutter/AppFrameworkInfo.plist' => Uint8List.fromList(
        utf8.encode(frameworkInfo),
      ),
      'Runner/PrivacyInfo.xcprivacy' => privacy,
      _ => null,
    };

    final listed = [
      entry('Runner/Assets.xcassets', ResourceKind.catalog),
      entry('Flutter/AppFrameworkInfo.plist', ResourceKind.appFrameworkInfo),
      entry('Runner/PrivacyInfo.xcprivacy', ResourceKind.privacyManifest),
    ];

    test('are the three small files, under their names in the app', () {
      final files = rootResourceFiles(
        resources: listed,
        infoPlist: info(),
        read: read,
      );
      expect(files.keys, [
        'PkgInfo',
        'AppFrameworkInfo.plist',
        'PrivacyInfo.xcprivacy',
      ]);
      expect(files['PkgInfo'], 'APPL????'.codeUnits);
      expect(sha(files['AppFrameworkInfo.plist']!), xcodeSha256);
    });

    test('the privacy manifest is copied without a change', () {
      final files = rootResourceFiles(
        resources: listed,
        infoPlist: info(),
        read: read,
      );
      expect(files['PrivacyInfo.xcprivacy'], privacy);
    });

    test('an app that lists neither gets only PkgInfo', () {
      final files = rootResourceFiles(
        resources: [entry('Runner/Assets.xcassets', ResourceKind.catalog)],
        infoPlist: info(),
        read: read,
      );
      expect(files.keys, ['PkgInfo']);
    });

    test('no other kind of entry makes a file', () {
      final files = rootResourceFiles(
        resources: [
          entry('Runner/Main.storyboard', ResourceKind.storyboard),
          entry('Runner/a.json', ResourceKind.unsupported),
        ],
        infoPlist: info(),
        read: (_) => null,
      );
      expect(files.keys, ['PkgInfo']);
    });

    test(
      'a file listed twice is refused, and so is a file that is missing',
      () {
        expect(
          () => rootResourceFiles(
            resources: [
              ...listed,
              entry(
                'Other/PrivacyInfo.xcprivacy',
                ResourceKind.privacyManifest,
              ),
            ],
            infoPlist: info(),
            read: read,
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('PrivacyInfo.xcprivacy 2 times'),
                contains('Other/'),
              ),
            ),
          ),
        );
        expect(
          () => rootResourceFiles(
            resources: listed,
            infoPlist: info(),
            read: (_) => null,
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(
                'Flutter/AppFrameworkInfo.plist, which the Resources phase lists, does not exist',
              ),
            ),
          ),
        );
      },
    );

    test('works from what readResourcesPhase read', () {
      const project = '''
{ archiveVersion = 1; objectVersion = 54; rootObject = R0;
  objects = {
    B1 = {isa = PBXBuildFile; fileRef = F1; };
    F1 = {isa = PBXFileReference; path = PrivacyInfo.xcprivacy; sourceTree = "<group>"; };
    G0 = {isa = PBXGroup; children = (F1); path = Runner; sourceTree = "<group>"; };
    P2 = {isa = PBXResourcesBuildPhase; files = (B1); };
    T1 = {isa = PBXNativeTarget; buildPhases = (P2); name = Runner; };
    R0 = {isa = PBXProject; mainGroup = G0; targets = (T1); };
  };
}
''';
      final files = rootResourceFiles(
        resources: readResourcesPhase(project, BuildSettings({})),
        infoPlist: info(),
        read: read,
      );
      expect(files.keys, ['PkgInfo', 'PrivacyInfo.xcprivacy']);
    });
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

const sdk = SdkKeys(
  sdkName: 'iphoneos99.0',
  sdkBuild: '99A1',
  platformName: 'iphoneos',
  platformVersion: '99.0',
  platformBuild: '99A1',
);

/// The output of `swift package dump-package` for a package called [name] with [targets], and [platforms] as it lists them.
String dump(
  String name,
  List<String> targets, {
  List<(String, String)> platforms = const [('ios', '13.0')],
}) => jsonEncode({
  'name': name,
  'targets': [
    for (final t in targets) {'name': t, 'type': 'regular'},
  ],
  'platforms': [
    for (final (p, v) in platforms)
      {'platformName': p, 'version': v, 'options': <Object?>[]},
  ],
});

void main() {
  group('findResourceBundles', () {
    late Directory products;
    setUp(() => products = Directory.systemTemp.createTempSync('products_'));
    tearDown(() => products.deleteSync(recursive: true));

    test('selects the folders that end in .bundle, by name, and nothing else of a products folder', () {
      for (final dir in [
        'Zeta_Zeta.bundle',
        'Alpha_Alpha.bundle',
        'Alpha_Alpha-Core.bundle',
        'Alpha.swiftmodule',
        'PackageFrameworks',
        'Runner.dSYM',
        'bundle',
      ]) {
        Directory('${products.path}/$dir').createSync();
      }
      for (final file in [
        'Runner',
        'Alpha.o',
        'Fake_Fake.bundle',
        'notes.txt',
      ]) {
        File('${products.path}/$file').writeAsStringSync('x');
      }
      expect(
        findResourceBundles(products)
            .map((d) => d.path.split(RegExp(r'[\\/]')).last),
        ['Alpha_Alpha-Core.bundle', 'Alpha_Alpha.bundle', 'Zeta_Zeta.bundle'],
      );
    });

    test('finds none in an empty folder', () {
      expect(findResourceBundles(products), isEmpty);
    });
  });

  group('dumpSwiftPackage', () {
    test('runs dump-package on the package, with a scratch folder, and returns its output', () async {
      String? exe;
      List<String>? args;
      final out = await dumpSwiftPackage(
        packagePath: '/build/pub/demo/ios/demo',
        swift: '/toolchain/swift',
        scratchPath: '/tmp/scratch',
        run: (executable, arguments, {workingDirectory}) async {
          exe = executable;
          args = arguments;
          return ProcessResult(0, 0, '{"name":"demo"}', '');
        },
      );
      expect(out, '{"name":"demo"}');
      expect(exe, '/toolchain/swift');
      expect(args, [
        'package',
        '--package-path',
        '/build/pub/demo/ios/demo',
        '--scratch-path',
        '/tmp/scratch',
        'dump-package',
      ]);
    });

    test('leaves out the scratch folder when none is given', () async {
      List<String>? args;
      await dumpSwiftPackage(
        packagePath: '/p',
        swift: 'swift',
        run: (e, a, {workingDirectory}) async {
          args = a;
          return ProcessResult(0, 0, '{}', '');
        },
      );
      expect(args, ['package', '--package-path', '/p', 'dump-package']);
    });

    test('a failure is a ProcessException with what swift said', () async {
      await expectLater(
        dumpSwiftPackage(
          packagePath: '/p',
          swift: 'swift',
          run: (e, a, {workingDirectory}) async =>
              ProcessResult(0, 1, '', 'error: no manifest'),
        ),
        throwsA(
          isA<ProcessException>()
              .having((e) => e.errorCode, 'code', 1)
              .having((e) => e.message, 'message', contains('no manifest')),
        ),
      );
    });
  });

  group('resourceBundleInputs', () {
    test(
      'matches each bundle to the package and target that it is named for',
      () {
        final inputs = resourceBundleInputs(
          bundles: ['Demo_DemoCore.bundle', 'demo_plugin_demo_plugin.bundle'],
          packages: [
            SwiftPackage(
              directoryName: 'demo_plugin-1.2.3',
              dump: dump('demo_plugin', ['demo_plugin']),
            ),
            SwiftPackage.checkout(
              folder: 'Demo-iOS',
              dump: dump(
                'Demo',
                ['Demo', 'DemoCore'],
                platforms: [('ios', '15.0'), ('macos', '10.15')],
              ),
            ),
          ],
        );
        expect(inputs.map((i) => i.bundle), [
          'Demo_DemoCore.bundle',
          'demo_plugin_demo_plugin.bundle',
        ]);
        expect(inputs[0].packageDirectory, 'demo-ios');
        expect(inputs[0].target, 'DemoCore');
        expect(inputs[0].minimumOsVersion, '15.0');
        expect(inputs[1].packageDirectory, 'demo_plugin-1.2.3');
        expect(inputs[1].target, 'demo_plugin');
        expect(inputs[1].minimumOsVersion, '13.0');
      },
    );

    test('a checkout has its identity: the folder name in lower case, with no version', () {
      expect(
        SwiftPackage.checkout(
          folder: 'GoogleSignIn-iOS',
          dump: '{}',
        ).directoryName,
        'googlesignin-ios',
      );
    });

    test(
      'an iOS version below the lowest that Xcode builds for is raised to it',
      () {
        final inputs = resourceBundleInputs(
          bundles: ['Old_Old.bundle'],
          packages: [
            SwiftPackage.checkout(
              folder: 'old',
              dump: dump('Old', ['Old'], platforms: [('ios', '9.0')]),
            ),
          ],
        );
        expect(inputs.single.minimumOsVersion, '12.0');
      },
    );

    test(
      'names with underscores are matched by the packages, not read apart',
      () {
        final inputs = resourceBundleInputs(
          bundles: ['a_b_c.bundle'],
          packages: [
            SwiftPackage(directoryName: 'a_b-1.0.0', dump: dump('a_b', ['c'])),
            SwiftPackage(
              directoryName: 'other-1.0.0',
              dump: dump('other', ['a_b_c']),
            ),
          ],
        );
        expect(inputs.single.packageDirectory, 'a_b-1.0.0');
        expect(inputs.single.target, 'c');
      },
    );

    test(
      'two packages that could have made a bundle are refused, and named',
      () {
        expect(
          () => resourceBundleInputs(
            bundles: ['a_b_c.bundle'],
            packages: [
              SwiftPackage(directoryName: 'first', dump: dump('a', ['b_c'])),
              SwiftPackage(directoryName: 'second', dump: dump('a_b', ['c'])),
            ],
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(
                startsWith('a_b_c.bundle: 2 packages'),
                contains('first'),
                contains('second'),
              ),
            ),
          ),
        );
      },
    );

    test('a bundle that no package explains is refused, and named', () {
      expect(
        () => resourceBundleInputs(
          bundles: ['Lost_Lost.bundle'],
          packages: [
            SwiftPackage(directoryName: 'p', dump: dump('P', ['P'])),
          ],
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('Lost_Lost.bundle: none of the 1 packages'),
          ),
        ),
      );
    });

    test('a package with no iOS platform is refused: what Xcode does is not measured', () {
      expect(
        () => resourceBundleInputs(
          bundles: ['Mac_Mac.bundle'],
          packages: [
            SwiftPackage(
              directoryName: 'mac-1.0',
              dump: dump('Mac', ['Mac'], platforms: [('macos', '10.15')]),
            ),
          ],
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              startsWith('Mac_Mac.bundle: mac-1.0 declares no iOS platform'),
              contains('not measured'),
            ),
          ),
        ),
      );
    });

    test(
      'a dump that is not JSON, or has no name, is refused with the package',
      () {
        for (final bad in ['not json', '{}', '{"name":"a"}', '[]']) {
          expect(
            () => resourceBundleInputs(
              bundles: ['a_a.bundle'],
              packages: [SwiftPackage(directoryName: 'broken-1.0', dump: bad)],
            ),
            throwsA(
              isA<FormatException>().having(
                (e) => e.message,
                'message',
                startsWith('broken-1.0: '),
              ),
            ),
            reason: bad,
          );
        }
      },
    );

    test('no bundle needs no package', () {
      expect(resourceBundleInputs(bundles: [], packages: []), isEmpty);
    });
  });

  group('ResourceBundleInput.infoPlist', () {
    /// What Swift Build writes for a bundle on Linux: placeholders for Xcode's keys, an empty platform build, no device family.
    final built = Uint8List.fromList(
      utf8.encode(
        writePlist({
          'CFBundleDevelopmentRegion': 'en',
          'CFBundleIdentifier': 'wrong.identifier',
          'CFBundleInfoDictionaryVersion': '6.0',
          'CFBundlePackageType': 'BNDL',
          'CFBundleSupportedPlatforms': ['iPhoneOS'],
          'DTCompiler': 'placeholder',
          'DTXcode': '0000',
          'DTXcodeBuild': '0',
          'DTPlatformBuild': '',
          'MinimumOSVersion': '15.0',
        }),
      ),
    );
    const input = ResourceBundleInput(
      bundle: 'Demo_Demo.bundle',
      packageDirectory: 'demo-1.2.3',
      target: 'Demo',
      minimumOsVersion: '13.0',
    );

    test('is a binary property list with the identity, the version, the family and the SDK keys, and no Xcode keys', () {
      final bytes = input.infoPlist(
        built: built,
        deviceFamily: [1, 2],
        sdk: sdk,
      );
      expect(ascii.decode(bytes.sublist(0, 8)), 'bplist00');
      final plist = parsePlistBytes(bytes)! as PlistMap;
      expect(plist['CFBundleIdentifier'], 'demo-1.2.3.Demo.resources');
      expect(plist['MinimumOSVersion'], '13.0');
      expect(plist['UIDeviceFamily'], [1, 2]);
      expect(plist['DTSDKName'], 'iphoneos99.0');
      expect(plist['DTPlatformBuild'], '99A1');
      for (final key in [
        'DTCompiler',
        'DTXcode',
        'DTXcodeBuild',
        'BuildMachineOSBuild',
      ]) {
        expect(plist.containsKey(key), isFalse, reason: key);
      }
      expect(plist['CFBundlePackageType'], 'BNDL');
    });

    test('is the same bytes each time', () {
      expect(
        input.infoPlist(built: built, deviceFamily: [1, 2], sdk: sdk),
        input.infoPlist(built: built, deviceFamily: [1, 2], sdk: sdk),
      );
    });
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/testing.dart' show executable;
import 'package:wincode_core/wincode_core.dart';

import '../tool/sample_catalogs.dart';
import 'macho_builder.dart';

const allOrientations = [
  'UIInterfaceOrientationPortrait',
  'UIInterfaceOrientationPortraitUpsideDown',
  'UIInterfaceOrientationLandscapeLeft',
  'UIInterfaceOrientationLandscapeRight',
];

Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

/// A fat file of [slices], each a CPU type and a thin file.
Uint8List fat(List<(int, Uint8List)> slices) {
  final out = BytesBuilder();
  void u32(int v) =>
      out.add((ByteData(4)..setUint32(0, v)).buffer.asUint8List());
  u32(0xCAFEBABE);
  u32(slices.length);
  var offset = 8 + 20 * slices.length;
  for (final (cpu, data) in slices) {
    offset = (offset + 15) & ~15;
    for (final v in [cpu, 0, offset, data.length, 4]) {
      u32(v);
    }
    offset += data.length;
  }
  var at = 8 + 20 * slices.length;
  for (final (_, data) in slices) {
    final aligned = (at + 15) & ~15;
    out.add(Uint8List(aligned - at));
    out.add(data);
    at = aligned + data.length;
  }
  return out.toBytes();
}

/// The same Mach-O file, built for another platform (2 is iOS, 7 the Simulator).
Uint8List onPlatform(Uint8List macho, int platform) {
  final copy = Uint8List.fromList(macho);
  ByteData.sublistView(copy).setUint32(40, platform, Endian.little);
  return copy;
}

Uint8List plistBytes(Object? value) => bytes(writePlist(value));

const arm64 = 0x0100000C;

/// A store-ready app that the tests change one thing of. It has the files of an app with the engine, one asset catalog
/// from the cloud job, and a privacy manifest.
class Fixture {
  Fixture() {
    info = {
      'CFBundleExecutable': 'Runner',
      'CFBundleIdentifier': 'org.example.demo',
      'CFBundleShortVersionString': '1.0.0',
      'CFBundleVersion': '7',
      'CFBundlePackageType': 'APPL',
      'MinimumOSVersion': '15.0',
      'DTSDKName': 'iphoneos27.0',
      'DTPlatformName': 'iphoneos',
      'DTPlatformVersion': '27.0',
      'DTSDKBuild': '27A1',
      'UIDeviceFamily': [1, 2],
      'CFBundleIcons': {
        'CFBundlePrimaryIcon': {
          'CFBundleIconFiles': ['AppIcon60x60'],
          'CFBundleIconName': 'AppIcon',
        },
      },
      'CFBundleIcons~ipad': {
        'CFBundlePrimaryIcon': {
          'CFBundleIconFiles': ['AppIcon76x76'],
          'CFBundleIconName': 'AppIcon',
        },
      },
      'UILaunchScreen': {'UIColorName': 'Launch'},
      'UISupportedInterfaceOrientations~ipad': allOrientations,
      'ITSAppUsesNonExemptEncryption': false,
      'NSCameraUsageDescription': 'To scan a code.',
    };
    privacy = {
      'NSPrivacyAccessedAPITypes': [
        {
          'NSPrivacyAccessedAPIType':
              'NSPrivacyAccessedAPICategoryUserDefaults',
          'NSPrivacyAccessedAPITypeReasons': ['CA92.1'],
        },
      ],
      'NSPrivacyCollectedDataTypes': <Object?>[],
      'NSPrivacyTracking': false,
      'NSPrivacyTrackingDomains': <Object?>[],
    };
  }

  late PlistMap info;
  late PlistMap privacy;
  Uint8List? privacyBytes;
  List<String> symbols = [];
  List<String> rpaths = ['/usr/lib/swift', '@executable_path/Frameworks'];
  List<(String, int)> libraries = [
    ('/usr/lib/libSystem.B.dylib', 0xC),
    ('@rpath/Flutter.framework/Flutter', 0xC),
  ];
  String sdk = '27.0';
  String minOS = '15.0';
  final extra = <AppPart>[];
  final removed = <String>{};
  final replaced = <String, Uint8List>{};

  Uint8List get runner => withLibraries(
    libraries,
    bindOrdinals: [for (final _ in symbols) 1],
    symbols: symbols,
    minOS: minOS,
    sdk: sdk,
    rpaths: rpaths,
  );

  Uint8List get engine => withLibraries(
    [
      ('@rpath/Flutter.framework/Flutter', 0xD),
      ('/usr/lib/libSystem.B.dylib', 0xC),
    ],
    minOS: '15.0',
    sdk: '26.2',
  );

  /// The app's catalog as the catalog compiler makes it from the sample catalog [name], in place of the cloud job's, with
  /// its manifest in the job's shape (ADR-0018, section 2).
  void useCompiler(String name) {
    removed.addAll([
      'Assets.car',
      'AppIcon60x60@2x.png',
      'AppIcon76x76@2x~ipad.png',
    ]);
    final files = {
      ..._compiledSamples[name] ??= sampleCatalogs
          .singleWhere((s) => s.name == name)
          .compileIn(Directory('${temp.path}/$name')),
    };
    partialInfoPlist = files.remove('partial-Info.plist')!;
    catalogManifest = bytes(
      jsonEncode({
        'format': 1,
        'inputs_sha256': 'c' * 64,
        'catalog_compiler': catalogCompilerVersion,
        'files': [
          for (final MapEntry(key: name, value: data) in files.entries)
            {
              'path': 'app/$name',
              'size': data.length,
              'sha256': '${sha256.convert(data)}',
              'install': name,
              'row': name == 'Assets.car' ? 8 : 9,
            },
        ],
      }),
    );
    files.forEach(
      (name, data) => extra.add(
        AppPart.bytes(
          name,
          data,
          producer: Producer.catalogCompiler,
          from:
              'the catalog compiler $catalogCompilerVersion, manifest ${sha256.convert(catalogManifest!)}',
        ),
      ),
    );
    info['UILaunchScreen'] = {'UIColorName': 'LaunchBackground'};
  }

  /// What each sample gives, made once: the icons take most of this file's time.
  static final _compiledSamples = <String, Map<String, Uint8List>>{};

  /// The partial `Info.plist` of the compiler, after [useCompiler].
  late Uint8List partialInfoPlist;

  /// `catalog-manifest.json`, when there is one.
  Uint8List? catalogManifest;

  List<AppPart> parts() {
    Uint8List pick(String path, Uint8List normal) => replaced[path] ?? normal;
    AppPart file(String path, Uint8List data, Producer producer) =>
        AppPart.bytes(path, data, producer: producer, from: 'test');
    final all = <String, (Uint8List, Producer)>{
      'Runner': (pick('Runner', runner), Producer.runner),
      'Info.plist': (pick('Info.plist', plistBytes(info)), Producer.infoPlist),
      'PrivacyInfo.xcprivacy': (
        pick('PrivacyInfo.xcprivacy', privacyBytes ?? plistBytes(privacy)),
        Producer.rootFile,
      ),
      'Assets.car': (bytes('catalog'), Producer.assetCatalogJob),
      'AppIcon60x60@2x.png': (bytes('png'), Producer.assetCatalogJob),
      'AppIcon76x76@2x~ipad.png': (bytes('png'), Producer.assetCatalogJob),
      'Frameworks/Flutter.framework/Flutter': (
        pick('Frameworks/Flutter.framework/Flutter', engine),
        Producer.engine,
      ),
      'Frameworks/Flutter.framework/Info.plist': (
        plistBytes({
          'CFBundleExecutable': 'Flutter',
          'CFBundleIdentifier': 'io.flutter.flutter',
          'MinimumOSVersion': '15.0',
        }),
        Producer.engine,
      ),
      'Demo_Demo.bundle/Info.plist': (
        plistBytes({'CFBundleIdentifier': 'demo'}),
        Producer.resourceBundle,
      ),
      'Frameworks/App.framework/App': (
        fat([
          (
            arm64,
            withLibraries(
              [
                ('@rpath/App.framework/App', 0xD),
                ('/usr/lib/libSystem.B.dylib', 0xC),
              ],
              minOS: '15.0',
              sdk: '26.2',
            ),
          ),
        ]),
        Producer.appSnapshot,
      ),
      'Frameworks/App.framework/Info.plist': (
        plistBytes({
          'CFBundleExecutable': 'App',
          'CFBundleIdentifier': 'io.flutter.flutter.app',
          'MinimumOSVersion': '15.0',
        }),
        Producer.flutterAssets,
      ),
      'Frameworks/App.framework/flutter_assets/AssetManifest.bin': (
        bytes('x'),
        Producer.flutterAssets,
      ),
    };
    return [
      for (final e in all.entries)
        if (!removed.contains(e.key)) file(e.key, e.value.$1, e.value.$2),
      ...extra,
    ];
  }

  late final temp = Directory.systemTemp.createTempSync('store_rules_');
  ZipArchive? _open;
  BuildManifest? manifest;
  var _count = 0;

  ZipArchive ipa() {
    _open?.close();
    final file = File('${temp.path}/unsigned${_count++}.ipa');
    manifest = assembleApp(parts: parts(), ipa: file);
    return _open = ZipArchive.open(file);
  }

  List<StoreFinding> check({
    StoreProject? project,
    List<LeakWord> words = const [],
    bool withManifest = false,
    int required = 26,
    int next = 27,
  }) {
    final zip = ipa();
    return checkStore(
      zip,
      manifest: withManifest ? manifest : null,
      catalogManifest: catalogManifest,
      project: project,
      leakWords: words,
      requiredSdkMajor: required,
      nextSdkMajor: next,
    );
  }

  void dispose() {
    _open?.close();
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  }
}

StoreStatus verdict(List<StoreFinding> all, String rule) =>
    verdictOf(all.where((f) => f.rule == rule));

List<String> messages(
  List<StoreFinding> all,
  String rule,
  StoreStatus status,
) => [
  for (final f in all)
    if (f.rule == rule && f.status == status) f.message,
];

void main() {
  late Fixture fx;
  setUp(() => fx = Fixture());
  tearDown(() => fx.dispose());

  test('a cloud-job catalog is checked, and reported, word for word', () {
    // Written down before there was a second producer of catalogs: with the compiler off, nothing here may change
    // (ADR-0018, section 3).
    List<String> found({required bool withManifest}) => [
      for (final f in fx.check(withManifest: withManifest))
        if (const {
          'app-icon',
          'launch-screen',
          'build-manifest',
        }.contains(f.rule))
          '$f',
    ];
    const iconAndLaunch = [
      'PASS app-icon: CFBundleIconName AppIcon, its icon files and Assets.car are in the bundle',
      "SKIP app-icon: the 1,024 pixel icon is checked in the cloud job's assetutil dump (ADR-0016), which is not in the "
          'IPA',
      'PASS launch-screen: UILaunchScreen, no storyboard key, and the iPad orientations are complete',
      'SKIP launch-screen: that the colour and image UILaunchScreen names are in the catalog is checked in the cloud '
          "job's dump, not in the IPA",
    ];
    expect(found(withManifest: true), [
      ...iconAndLaunch,
      'PASS build-manifest: each of the 12 files has a producer in the manifest (8 producers), and none changed',
    ]);
    expect(found(withManifest: false), [
      ...iconAndLaunch,
      'SKIP build-manifest: no build-manifest.json: a build made by wincode build --lane pc has one beside its IPA',
    ]);
  });

  group('a catalog of the catalog compiler', () {
    /// What the rules that know the producer of the catalog say.
    List<String> found() => [
      for (final f in fx.check(withManifest: true))
        if (const {
          'app-icon',
          'launch-screen',
          'build-manifest',
        }.contains(f.rule))
          '$f',
    ];

    test(
      'is read with winCode\'s reader, and nothing is left to the cloud job',
      () {
        fx.useCompiler('public-sample');
        expect(found(), [
          'PASS app-icon: CFBundleIconName AppIcon, its icon files and Assets.car are in the bundle',
          "PASS app-icon: the catalog compiler's Assets.car has the 1,024 pixel icon AppIcon for each device, and it is "
              'opaque',
          'PASS launch-screen: UILaunchScreen, no storyboard key, and the iPad orientations are complete',
          "PASS launch-screen: the catalog compiler's Assets.car has the colour LaunchBackground that UILaunchScreen names",
          startsWith(
            'PASS build-manifest: each of the 12 files has a producer',
          ),
        ]);
      },
    );

    /// What the icon rule says of the sample [name] in an app for the device [families], whose Info.plist has the keys that
    /// the compiler gives for it.
    List<String> icon(String name, List<int> families) {
      fx.useCompiler(name);
      fx.info['UIDeviceFamily'] = families;
      fx.info.addAll(parsePlistBytes(fx.partialInfoPlist) as PlistMap);
      return [
        for (final f in fx.check(withManifest: true))
          if (f.rule == 'app-icon') '$f',
      ];
    }

    // The Info.plist of an app for the iPad alone has its icon's name in CFBundleIcons~ipad only (section 2 of the spec).
    for (final (sample, families, name) in [
      ('icon-opaque', [1, 2], 'AppIcon'),
      ('icon-iphone-only', [1], 'AppIcon'),
      ('icon-ipad-only', [2], 'AppIcon'),
      ('icon-other-name', [1, 2], 'BrandIcon'),
      ('icon-opaque-grey', [1, 2], 'AppIcon'),
      // With an icon for each size, the one of 1,024 pixels is the marketing icon alone, for every device.
      ('icon-each-size', [1, 2], 'AppIcon'),
      ('icon-each-size-iphone-only', [1], 'AppIcon'),
      ('icon-launcher-icons', [1, 2], 'AppIcon'),
      ('icon-launcher-icons-ipad-only', [2], 'AppIcon'),
      ('icon-flavors', [1, 2], 'AppIcon-dev'),
    ]) {
      test('passes the icon rule as $sample, for the families $families', () {
        expect(icon(sample, families), [
          'PASS app-icon: CFBundleIconName $name, its icon files and Assets.car are in the bundle',
          "PASS app-icon: the catalog compiler's Assets.car has the 1,024 pixel icon $name for each device, and it is "
              'opaque',
        ]);
      });
    }

    for (final (what, sample, change, reasons) in [
      (
        'has no icon of the name that the Info.plist gives',
        'two-colours',
        (Fixture fx) => fx.extra.addAll([
          for (final name in [
            'AppIcon60x60@2x.png',
            'AppIcon76x76@2x~ipad.png',
          ])
            AppPart.bytes(
              name,
              bytes('png'),
              producer: Producer.assetCatalogJob,
              from: 'test',
            ),
        ]),
        [
          'has no app icon named AppIcon, which CFBundleIcons names',
          'has no app icon named AppIcon, which CFBundleIcons~ipad names',
        ],
      ),
      (
        'has an icon that is not opaque',
        'icon-transparent',
        (Fixture fx) {},
        ['the 1,024 pixel icon AppIcon is not opaque'],
      ),
      (
        'has a marketing icon that is not opaque',
        'icon-each-size-transparent',
        (Fixture fx) {},
        ['the 1,024 pixel icon AppIcon is not opaque'],
      ),
      (
        'has no icon for a device that the app is for',
        'icon-iphone-only',
        (Fixture fx) {},
        ['has no 1,024 pixel icon AppIcon for the iPad'],
      ),
      (
        'is not the one that the iPad\'s icon key names',
        'icon-opaque',
        (Fixture fx) =>
            ((fx.info['CFBundleIcons~ipad']! as Map)['CFBundlePrimaryIcon']
                    as Map)['CFBundleIconName'] =
                'OtherIcon',
        ['has no app icon named OtherIcon, which CFBundleIcons~ipad names'],
      ),
    ]) {
      test('fails the icon rule when it $what', () {
        fx.useCompiler(sample);
        change(fx);
        expect(
          messages(fx.check(withManifest: true), 'app-icon', StoreStatus.fail),
          [for (final reason in reasons) contains(reason)],
        );
      });
    }

    test(
      'fails the icon rule when the iPad\'s icon key names no icon of it',
      () {
        fx.useCompiler('icon-opaque');
        ((fx.info['CFBundleIcons~ipad']! as Map)['CFBundlePrimaryIcon'] as Map)
            .remove('CFBundleIconName');
        final findings = fx.check(withManifest: true);
        expect(messages(findings, 'app-icon', StoreStatus.fail), [
          'CFBundleIcons~ipad has no CFBundleIconName, so the iPad has no icon from the Assets.car',
        ]);
        expect(
          messages(findings, 'app-icon', StoreStatus.pass),
          isNot(contains(contains('for each device'))),
        );
      },
    );

    test('fails the icon rule when the reader cannot read it', () {
      fx.useCompiler('two-colours');
      fx.extra.removeWhere((p) => p.files.single.path == 'Assets.car');
      fx.extra.add(
        AppPart.bytes(
          'Assets.car',
          bytes('not a catalog'),
          producer: Producer.catalogCompiler,
          from: 'test',
        ),
      );
      expect(
        messages(fx.check(withManifest: true), 'app-icon', StoreStatus.fail),
        contains(contains("winCode's reader cannot read")),
      );
    });

    test(
      'warns, and does not fail, when a launch colour or image is not in it',
      () {
        fx.useCompiler('all-together');
        fx.info['UILaunchScreen'] = {
          'UIColorName': 'Gone',
          'UIImageName': 'LaunchImage',
          'UITabBar': {'UIImageName': 'Accent'},
        };
        final findings = fx.check(withManifest: true);
        expect(verdict(findings, 'launch-screen'), StoreStatus.warn);
        expect(messages(findings, 'launch-screen', StoreStatus.warn), [
          "UILaunchScreen names the colour Gone, and the catalog compiler's Assets.car has none of that name",
          "UILaunchScreen names the image Accent, and the catalog compiler's Assets.car has none of that name",
        ]);
      },
    );

    test('is compared with the compiler\'s own manifest', () {
      fx.useCompiler('two-colours');
      List<String> manifestRule(StoreStatus status) =>
          messages(fx.check(withManifest: true), 'build-manifest', status);
      final right = fx.catalogManifest!;
      expect(manifestRule(StoreStatus.pass), hasLength(1));
      expect(manifestRule(StoreStatus.skip), isEmpty);

      fx.catalogManifest = null;
      expect(manifestRule(StoreStatus.pass), hasLength(1));
      expect(
        manifestRule(StoreStatus.skip).single,
        contains('there is no catalog-manifest.json'),
      );

      fx.catalogManifest = bytes('${utf8.decode(right)}\n');
      expect(
        manifestRule(StoreStatus.fail).single,
        'catalog-manifest.json is not the record of the catalog compiler\'s run that made Assets.car',
      );

      fx.catalogManifest = bytes('not json');
      expect(
        manifestRule(StoreStatus.fail).single,
        contains('catalog-manifest.json cannot be read'),
      );
    });

    test(
      'is read in a signed IPA too, unless the manifest is of another build',
      () {
        fx
          ..useCompiler('icon-transparent')
          ..extra.add(
            AppPart.bytes(
              'embedded.mobileprovision',
              bytes('p'),
              producer: Producer.rootFile,
              from: 'test',
            ),
          );
        final zip = fx.ipa();
        expect(
          messages(
            checkStore(zip, manifest: fx.manifest),
            'app-icon',
            StoreStatus.fail,
          ).single,
          contains('is not opaque'),
        );
        final other = BuildManifest(
          files: [
            for (final f in fx.manifest!.files)
              ManifestFile(
                path: f.path,
                size: f.size,
                sha256: 'd' * 64,
                producer: f.producer,
                from: f.from,
              ),
          ],
        );
        final findings = checkStore(zip, manifest: other);
        expect(messages(findings, 'app-icon', StoreStatus.fail), isEmpty);
        expect(
          messages(findings, 'app-icon', StoreStatus.skip).single,
          contains('not the one that build-manifest.json records'),
        );
      },
    );

    test(
      'is refused in a bundle, and a loose icon from another producer is too',
      () {
        fx.useCompiler('public-sample');
        final zip = fx.ipa();
        ManifestFile by(ManifestFile f, String path, Producer producer) =>
            ManifestFile(
              path: path,
              size: f.size,
              sha256: f.sha256,
              producer: producer,
              from: f.from,
            );
        final manifest = BuildManifest(
          files: [
            for (final f in fx.manifest!.files)
              switch (f.path) {
                'AppIcon60x60@2x.png' => by(f, f.path, Producer.rootFile),
                'Demo_Demo.bundle/Info.plist' => by(
                  f,
                  'Demo_Demo.bundle/Assets.car',
                  Producer.catalogCompiler,
                ),
                _ => f,
              },
          ],
        );
        expect(
          messages(
            checkStore(
              zip,
              manifest: manifest,
              catalogManifest: fx.catalogManifest,
            ),
            'build-manifest',
            StoreStatus.fail,
          ),
          containsAll([
            'Demo_Demo.bundle/Assets.car is a compiled catalog that the cloud job did not make',
            'AppIcon60x60@2x.png is a loose icon that neither the cloud job nor the catalog compiler made',
          ]),
        );
      },
    );
  });

  test('a store-ready app has no failure and no warning', () {
    final findings = fx.check(withManifest: true);
    expect(
      findings.where(
        (f) => f.status == StoreStatus.fail || f.status == StoreStatus.warn,
      ),
      isEmpty,
    );
    expect(
      {for (final f in findings) f.rule},
      {
        'sdk',
        'minimum-os',
        'app-icon',
        'privacy-manifests',
        'required-reason-apis',
        'purpose-strings',
        'device-only',
        'signatures',
        'declarations',
        'launch-screen',
        'build-number',
        'encryption',
        'layout',
        'build-manifest',
        'path-leak',
      },
    );
  });

  test('every skip says why', () {
    for (final f in fx.check().where((f) => f.status == StoreStatus.skip)) {
      expect(f.message, isNotEmpty);
    }
  });

  group('the IPA', () {
    test('has no app', () {
      final file = File(
        '${Directory.systemTemp.path}/store_none_${DateTime.now().microsecondsSinceEpoch}.zip',
      );
      ZipWriter(file)
        ..addFile('Other/file', bytes('x'))
        ..close();
      addTearDown(() => file.deleteSync());
      final zip = ZipArchive.open(file);
      addTearDown(zip.close);
      final findings = checkStore(zip);
      expect(findings.single.rule, 'layout');
      expect(findings.single.status, StoreStatus.fail);
    });

    test('has two apps', () {
      final file = File(
        '${Directory.systemTemp.path}/store_two_${DateTime.now().microsecondsSinceEpoch}.zip',
      );
      ZipWriter(file)
        ..addFile('Payload/A.app/Info.plist', plistBytes({'a': 1}))
        ..addFile('Payload/B.app/Info.plist', plistBytes({'a': 1}))
        ..close();
      addTearDown(() => file.deleteSync());
      final zip = ZipArchive.open(file);
      addTearDown(zip.close);
      expect(checkStore(zip).single.message, contains('2 apps'));
    });

    test('has an Info.plist that is not a dictionary', () {
      final file = File(
        '${Directory.systemTemp.path}/store_bad_${DateTime.now().microsecondsSinceEpoch}.zip',
      );
      ZipWriter(file)
        ..addFile('Payload/A.app/Info.plist', bytes('not a plist'))
        ..close();
      addTearDown(() => file.deleteSync());
      final zip = ZipArchive.open(file);
      addTearDown(zip.close);
      expect(checkStore(zip).single.status, StoreStatus.fail);
    });
  });

  group('sdk', () {
    test('an iOS 26 SDK passes with a warning about April 2027', () {
      fx
        ..sdk = '26.5'
        ..info['DTSDKName'] = 'iphoneos26.5'
        ..info['DTPlatformVersion'] = '26.5';
      final findings = fx.check();
      expect(verdict(findings, 'sdk'), StoreStatus.warn);
      expect(
        messages(findings, 'sdk', StoreStatus.warn).single,
        allOf(contains('April 2027'), contains('90725')),
      );
    });

    test('an iOS 25 SDK fails', () {
      fx
        ..sdk = '25.4'
        ..info['DTSDKName'] = 'iphoneos25.4'
        ..info['DTPlatformVersion'] = '25.4';
      expect(verdict(fx.check(), 'sdk'), StoreStatus.fail);
    });

    test('the SDK that is required and the next one are parameters', () {
      expect(
        verdict(fx.check(required: 28, next: 29), 'sdk'),
        StoreStatus.fail,
      );
    });

    test('keys that do not name the SDK of the executable fail', () {
      fx.info['DTSDKName'] = 'iphoneos26.5';
      final findings = fx.check();
      expect(verdict(findings, 'sdk'), StoreStatus.fail);
      expect(
        messages(findings, 'sdk', StoreStatus.fail).single,
        contains('do not name the SDK'),
      );
    });

    test('a missing key fails, and says which', () {
      fx.info.remove('DTSDKBuild');
      expect(
        messages(fx.check(), 'sdk', StoreStatus.fail).single,
        contains('DTSDKBuild'),
      );
    });

    test('an executable with no build version fails', () {
      fx.replaced['Runner'] = withLibraries([
        ('/usr/lib/libSystem.B.dylib', 0xC),
      ]);
      expect(verdict(fx.check(), 'sdk'), StoreStatus.fail);
    });

    test('an executable built for the Simulator fails', () {
      fx.replaced['Runner'] = onPlatform(fx.runner, 7);
      expect(
        messages(fx.check(), 'sdk', StoreStatus.fail).single,
        contains('not iOS'),
      );
    });
  });

  group('minimum-os', () {
    test('below iOS 13 fails', () {
      fx
        ..minOS = '12.0'
        ..info['MinimumOSVersion'] = '12.0';
      expect(
        messages(fx.check(), 'minimum-os', StoreStatus.fail),
        contains(contains('below iOS 13')),
      );
    });

    test('a key that differs from the executable fails', () {
      fx.info['MinimumOSVersion'] = '16.0';
      expect(
        messages(fx.check(), 'minimum-os', StoreStatus.fail).single,
        contains('the executable says 15.0'),
      );
    });

    test(
      'a binary that needs a newer iOS than the app fails, and is named',
      () {
        fx.replaced['Frameworks/Flutter.framework/Flutter'] = withLibraries([
          ('@rpath/Flutter.framework/Flutter', 0xD),
        ], minOS: '17.0');
        expect(
          messages(fx.check(), 'minimum-os', StoreStatus.fail).single,
          contains('Flutter.framework/Flutter needs iOS 17.0'),
        );
      },
    );

    test('a missing key fails', () {
      fx.info.remove('MinimumOSVersion');
      expect(verdict(fx.check(), 'minimum-os'), StoreStatus.fail);
    });

    test('says that the bindings are another check', () {
      expect(
        messages(fx.check(), 'minimum-os', StoreStatus.skip).single,
        contains('--binary --sdk'),
      );
    });
  });

  group('app-icon', () {
    test('needs the icon name', () {
      fx.info['CFBundleIcons'] = {
        'CFBundlePrimaryIcon': {
          'CFBundleIconFiles': ['AppIcon60x60'],
        },
      };
      expect(
        messages(fx.check(), 'app-icon', StoreStatus.fail).single,
        contains('CFBundleIconName'),
      );
    });

    /// Takes the icon's name out of [key], which keeps its files.
    void unname(String key) =>
        ((fx.info[key]! as Map)['CFBundlePrimaryIcon'] as Map).remove(
          'CFBundleIconName',
        );

    test('finds the icon name of an app for the iPad alone in its own key', () {
      fx.info['UIDeviceFamily'] = [2];
      unname('CFBundleIcons');
      expect(
        messages(fx.check(), 'app-icon', StoreStatus.pass).single,
        contains('CFBundleIconName AppIcon'),
      );
      unname('CFBundleIcons~ipad');
      expect(
        messages(fx.check(), 'app-icon', StoreStatus.fail).single,
        contains('no CFBundleIconName'),
      );
    });

    // What it said before it knew of the iPad alone.
    test('still needs CFBundleIcons to have it in an app for the iPhone', () {
      for (final families in [
        [1],
        [1, 2],
      ]) {
        fx = Fixture()..info['UIDeviceFamily'] = families;
        expect(
          messages(fx.check(), 'app-icon', StoreStatus.pass).single,
          'CFBundleIconName AppIcon, its icon files and Assets.car are in the bundle',
        );
        unname('CFBundleIcons');
        expect(messages(fx.check(), 'app-icon', StoreStatus.fail), [
          'no CFBundleIconName: the app icon comes from the asset catalog, by its name',
        ]);
      }
      // The iPad's key without the name is no failure of this rule.
      fx = Fixture();
      unname('CFBundleIcons~ipad');
      expect(verdict(fx.check(), 'app-icon'), StoreStatus.pass);
    });

    test('needs each icon file that the plist names', () {
      fx.removed.add('AppIcon60x60@2x.png');
      expect(
        messages(fx.check(), 'app-icon', StoreStatus.fail).single,
        contains('AppIcon60x60'),
      );
    });

    test('needs the catalog', () {
      fx.removed.add('Assets.car');
      expect(
        messages(fx.check(), 'app-icon', StoreStatus.fail).single,
        contains('Assets.car'),
      );
    });

    test('asks for the iPad icons only when the app is for iPad', () {
      fx
        ..info['UIDeviceFamily'] = [1]
        ..info.remove('CFBundleIcons~ipad')
        ..removed.add('AppIcon76x76@2x~ipad.png');
      expect(verdict(fx.check(), 'app-icon'), StoreStatus.pass);
      fx.info['UIDeviceFamily'] = [1, 2];
      expect(verdict(fx.check(), 'app-icon'), StoreStatus.fail);
    });

    test('says that the 1,024 pixel icon is checked elsewhere', () {
      expect(
        messages(fx.check(), 'app-icon', StoreStatus.skip).single,
        contains('1,024'),
      );
    });
  });

  group('privacy-manifests', () {
    test('a file that is not a property list fails, with its path', () {
      fx.extra.add(
        AppPart.bytes(
          'Demo_Demo.bundle/PrivacyInfo.xcprivacy',
          bytes('junk'),
          producer: Producer.resourceBundle,
          from: 'test',
        ),
      );
      expect(
        messages(fx.check(), 'privacy-manifests', StoreStatus.fail).single,
        startsWith(
          'Demo_Demo.bundle/PrivacyInfo.xcprivacy is not a property list',
        ),
      );
    });

    test('an API type with no reasons fails', () {
      (fx.privacy['NSPrivacyAccessedAPITypes']! as List<Object?>).add({
        'NSPrivacyAccessedAPIType': 'NSPrivacyAccessedAPICategoryFileTimestamp',
        'NSPrivacyAccessedAPITypeReasons': <Object?>[],
      });
      expect(verdict(fx.check(), 'privacy-manifests'), StoreStatus.fail);
    });

    test('a key that Apple does not define warns, and a manifest with some keys only passes', () {
      fx.privacy
        ..remove('NSPrivacyTracking')
        ..remove('NSPrivacyTrackingDomains')
        ..['Surprise'] = 1;
      final findings = fx.check();
      expect(verdict(findings, 'privacy-manifests'), StoreStatus.warn);
      fx.privacy.remove('Surprise');
      expect(verdict(fx.check(), 'privacy-manifests'), StoreStatus.pass);
    });

    test(
      "the app's own manifest is compared with the project's, byte for byte",
      () {
        final same = plistBytes(fx.privacy);
        expect(
          verdict(
            fx.check(project: StoreProject(privacyManifest: same)),
            'privacy-manifests',
          ),
          StoreStatus.pass,
        );
        expect(
          messages(
            fx.check(project: StoreProject(privacyManifest: bytes('other'))),
            'privacy-manifests',
            StoreStatus.fail,
          ).single,
          contains("is not the project's file"),
        );
      },
    );

    test('a manifest that the project lists and the app lacks fails', () {
      fx.removed.add('PrivacyInfo.xcprivacy');
      expect(
        verdict(
          fx.check(project: StoreProject(privacyManifest: bytes('x'))),
          'privacy-manifests',
        ),
        StoreStatus.fail,
      );
    });

    test('a manifest that the project does not list warns', () {
      expect(
        verdict(fx.check(project: const StoreProject()), 'privacy-manifests'),
        StoreStatus.warn,
      );
    });

    test('without the project it skips the comparison', () {
      expect(
        messages(fx.check(), 'privacy-manifests', StoreStatus.skip).single,
        contains("project's"),
      );
    });
  });

  group('required-reason-apis', () {
    /// A manifest in a framework that declares [category].
    AppPart declaring(String category) => AppPart.bytes(
      'Frameworks/Flutter.framework/PrivacyInfo.xcprivacy',
      plistBytes({
        'NSPrivacyAccessedAPITypes': [
          {
            'NSPrivacyAccessedAPIType': category,
            'NSPrivacyAccessedAPITypeReasons': ['C617.1'],
          },
        ],
      }),
      producer: Producer.engine,
      from: 'test',
    );

    test('an import of a category that no manifest declares fails', () {
      fx.symbols = ['_stat'];
      final findings = fx.check();
      expect(verdict(findings, 'required-reason-apis'), StoreStatus.fail);
      expect(
        messages(findings, 'required-reason-apis', StoreStatus.fail).single,
        allOf(
          contains('Runner'),
          contains('NSPrivacyAccessedAPICategoryFileTimestamp'),
          contains('2024-05-01'),
        ),
      );
    });

    test('a declared category passes', () {
      fx.symbols = [r'_OBJC_CLASS_$_NSUserDefaults'];
      expect(verdict(fx.check(), 'required-reason-apis'), StoreStatus.pass);
    });

    test('a manifest in a framework declares it for the app', () {
      fx
        ..symbols = ['_mach_absolute_time']
        ..extra.add(declaring('NSPrivacyAccessedAPICategorySystemBootTime'));
      expect(verdict(fx.check(), 'required-reason-apis'), StoreStatus.pass);
    });

    test('a declaration of another category does not do', () {
      fx
        ..symbols = ['_statfs']
        ..extra.add(declaring('NSPrivacyAccessedAPICategoryFileTimestamp'));
      expect(
        messages(fx.check(), 'required-reason-apis', StoreStatus.fail).single,
        contains('NSPrivacyAccessedAPICategoryDiskSpace'),
      );
    });

    test('getattrlist is in two categories, and either one will do', () {
      fx.symbols = ['_getattrlist'];
      final undeclared = fx.check();
      expect(
        messages(undeclared, 'required-reason-apis', StoreStatus.fail).single,
        allOf(
          contains('NSPrivacyAccessedAPICategoryFileTimestamp or '),
          contains('NSPrivacyAccessedAPICategoryDiskSpace'),
          contains('declares either'),
        ),
      );
      for (final category in [
        'NSPrivacyAccessedAPICategoryFileTimestamp',
        'NSPrivacyAccessedAPICategoryDiskSpace',
      ]) {
        final again = Fixture()
          ..symbols = ['_getattrlist']
          ..extra.add(declaring(category));
        addTearDown(again.dispose);
        expect(
          verdict(again.check(), 'required-reason-apis'),
          StoreStatus.pass,
          reason: category,
        );
      }
    });

    test('each binary and each undeclared category is one finding', () {
      fx.symbols = ['_stat', '_fstat', '_lstat', '_statfs'];
      expect(
        messages(fx.check(), 'required-reason-apis', StoreStatus.fail),
        hasLength(2),
      );
    });

    test('says which APIs it cannot see', () {
      expect(
        messages(fx.check(), 'required-reason-apis', StoreStatus.skip).single,
        allOf(contains('selectors'), contains('store_lists.dart')),
      );
    });
  });

  group('purpose-strings', () {
    test('a class that reaches the camera needs its key', () {
      fx
        ..symbols = [r'_OBJC_CLASS_$_AVCaptureDevice']
        ..info.remove('NSCameraUsageDescription');
      final findings = fx.check();
      expect(verdict(findings, 'purpose-strings'), StoreStatus.warn);
      expect(
        messages(findings, 'purpose-strings', StoreStatus.warn).single,
        allOf(
          contains('Runner refers to AVCaptureDevice'),
          contains('NSCameraUsageDescription'),
          contains('ITMS-90683'),
        ),
      );
    });

    test('with its key it passes', () {
      fx.symbols = [r'_OBJC_CLASS_$_AVCaptureDevice'];
      expect(verdict(fx.check(), 'purpose-strings'), StoreStatus.pass);
    });

    test('any one of the keys of a resource will do', () {
      fx
        ..symbols = [r'_OBJC_CLASS_$_CLLocationManager']
        ..info['NSLocationAlwaysAndWhenInUseUsageDescription'] = 'Why.';
      expect(verdict(fx.check(), 'purpose-strings'), StoreStatus.pass);
    });

    test('a key with no text fails, without printing it', () {
      fx.info['NSCameraUsageDescription'] = '   ';
      final findings = fx.check();
      expect(verdict(findings, 'purpose-strings'), StoreStatus.fail);
      expect(
        messages(findings, 'purpose-strings', StoreStatus.fail).single,
        'NSCameraUsageDescription is empty',
      );
    });

    test(
      "the project's text must reach the build unchanged, and is never printed",
      () {
        final project = StoreProject(
          infoPlist: {'NSCameraUsageDescription': 'The project says this.'},
        );
        final findings = fx.check(project: project);
        expect(
          messages(findings, 'purpose-strings', StoreStatus.fail).single,
          contains("is not the project's text"),
        );
        expect(findings.join('\n'), isNot(contains('The project says this.')));
        expect(findings.join('\n'), isNot(contains('To scan a code.')));
      },
    );

    test('a project string with a variable is not compared', () {
      final project = StoreProject(
        infoPlist: {'NSCameraUsageDescription': r'$(DESCRIPTION)'},
      );
      expect(
        verdict(fx.check(project: project), 'purpose-strings'),
        StoreStatus.pass,
      );
    });
  });

  group('device-only', () {
    test('a fat file with one arm64 slice passes', () {
      fx.replaced['Frameworks/Flutter.framework/Flutter'] = fat([
        (arm64, fx.engine),
      ]);
      expect(verdict(fx.check(), 'device-only'), StoreStatus.pass);
    });

    test('an x86_64 slice fails (ITMS-90087)', () {
      fx.replaced['Frameworks/Flutter.framework/Flutter'] = fat([
        (arm64, fx.engine),
        (0x01000007, fx.engine),
      ]);
      expect(
        messages(fx.check(), 'device-only', StoreStatus.fail).single,
        allOf(contains('not arm64'), contains('ITMS-90087')),
      );
    });

    test('a Simulator slice fails', () {
      fx.replaced['Frameworks/Flutter.framework/Flutter'] = onPlatform(
        fx.engine,
        7,
      );
      expect(
        messages(fx.check(), 'device-only', StoreStatus.fail).single,
        contains('platform 7'),
      );
    });

    test('a static library fails', () {
      fx.extra.add(
        AppPart.bytes(
          'Frameworks/libx.a',
          bytes('!<arch>'),
          producer: Producer.engine,
          from: 'test',
        ),
      );
      expect(
        messages(fx.check(), 'device-only', StoreStatus.fail).single,
        contains('static library'),
      );
    });

    test('a Mach-O file that cannot be read fails, and says so', () {
      fx.extra.add(
        AppPart.bytes(
          'Frameworks/Odd',
          Uint8List.fromList([0xCE, 0xFA, 0xED, 0xFE, ...List.filled(60, 0)]),
          producer: Producer.engine,
          from: 'test',
        ),
      );
      expect(verdict(fx.check(), 'device-only'), StoreStatus.fail);
    });
  });

  group('signatures', () {
    test('an unsigned IPA is a skip that names the command', () {
      final f = fx.check().firstWhere((f) => f.rule == 'signatures');
      expect(f.status, StoreStatus.skip);
      expect(f.message, contains('not signed'));
    });

    test('an IPA with the profile in it is a skip that names the command', () {
      fx.extra.add(
        AppPart.bytes(
          'embedded.mobileprovision',
          bytes('p'),
          producer: Producer.rootFile,
          from: 'test',
        ),
      );
      expect(
        fx.check().firstWhere((f) => f.rule == 'signatures').message,
        contains('is signed'),
      );
    });

    test(
      'the engine\'s own _CodeSignature folder does not make an IPA signed',
      () {
        fx.extra.add(
          AppPart.bytes(
            'Frameworks/Flutter.framework/_CodeSignature/CodeResources',
            bytes('r'),
            producer: Producer.engine,
            from: 'test',
          ),
        );
        expect(
          fx.check().firstWhere((f) => f.rule == 'signatures').message,
          contains('not signed'),
        );
      },
    );
  });

  group('declarations', () {
    const urlTypes = [
      {
        'CFBundleURLSchemes': ['demo-scheme'],
      },
    ];
    const entitlements = {
      'com.apple.developer.applesignin': ['Default'],
      'com.apple.developer.associated-domains': ['applinks:example.test'],
    };
    const profileKeys = {
      'application-identifier': 'TEAM000000.org.example.demo',
      'com.apple.developer.team-identifier': 'TEAM000000',
      'get-task-allow': false,
      'keychain-access-groups': ['TEAM000000.org.example.demo'],
    };
    StoreProject project({
      List<Object?> types = urlTypes,
      List<Object?> queried = const ['other-app'],
      PlistMap wanted = entitlements,
    }) => StoreProject(
      declarations: ProjectDeclarations(
        urlTypes: types,
        queriedSchemes: queried,
        entitlements: wanted,
      ),
    );
    setUp(() {
      fx.info['CFBundleURLTypes'] = urlTypes;
      fx.info['LSApplicationQueriesSchemes'] = ['other-app'];
    });

    /// Signs the fixture's executable with [claimed] and puts a profile in the app, as `wincode sign` does.
    void signWith(PlistMap claimed) {
      fx.replaced['Runner'] = executable(entitlements: claimed);
      fx.extra.add(
        AppPart.bytes(
          'embedded.mobileprovision',
          bytes('p'),
          producer: Producer.rootFile,
          from: 'test',
        ),
      );
    }

    List<StoreFinding> of(List<StoreFinding> all) => [
      for (final f in all)
        if (f.rule == 'declarations') f,
    ];

    test('without the project it is a skip that says why', () {
      final f = of(fx.check()).single;
      expect(f.status, StoreStatus.skip);
      expect(f.message, contains("compared with the project's"));
    });

    test('an unsigned IPA has its URL types and queried schemes compared, and its entitlements after signing', () {
      final found = of(fx.check(project: project()));
      expect(found.map((f) => f.status), [
        StoreStatus.pass,
        StoreStatus.pass,
        StoreStatus.skip,
      ]);
      expect(found.map((f) => f.message), [
        "CFBundleURLTypes is the project's (1 declared)",
        "LSApplicationQueriesSchemes is the project's (1 declared)",
        contains('not signed: its entitlements and universal-link hosts'),
      ]);
    });

    test('another URL type fails, and no scheme is printed', () {
      fx.info['CFBundleURLTypes'] = [
        {
          'CFBundleURLSchemes': ['changed-scheme'],
        },
      ];
      final found = fx.check(project: project());
      expect(verdict(found, 'declarations'), StoreStatus.fail);
      expect(messages(found, 'declarations', StoreStatus.fail), [
        "CFBundleURLTypes is not the project's: 1 in the build, 1 in the project",
      ]);
      expect(found.join('\n'), isNot(contains('scheme')));
    });

    test('a URL type that the project has and the build lacks fails', () {
      fx.info.remove('CFBundleURLTypes');
      expect(
        messages(
          fx.check(project: project()),
          'declarations',
          StoreStatus.fail,
        ),
        [
          "CFBundleURLTypes is not the project's: 0 in the build, 1 in the project",
        ],
      );
    });

    test('another queried scheme fails', () {
      fx.info['LSApplicationQueriesSchemes'] = ['other-app', 'more'];
      expect(
        messages(
          fx.check(project: project()),
          'declarations',
          StoreStatus.fail,
        ),
        [
          "LSApplicationQueriesSchemes is not the project's: 2 in the build, 1 in the project",
        ],
      );
    });

    test("a signed IPA that carries the project's entitlements and the profile's passes", () {
      signWith({...entitlements, ...profileKeys});
      final found = of(fx.check(project: project()));
      expect(found.map((f) => f.status), everyElement(StoreStatus.pass));
      expect(found.map((f) => f.message), [
        contains('CFBundleURLTypes'),
        contains('LSApplicationQueriesSchemes'),
        "the executable carries the project's 2 entitlements, unchanged, and adds only those that signing takes "
            'from the profile',
        "the universal-link hosts are the project's (1 declared)",
      ]);
    });

    test('an entitlement of the project that the executable lacks fails', () {
      signWith({
        'com.apple.developer.associated-domains': ['applinks:example.test'],
        ...profileKeys,
      });
      expect(
        messages(
          fx.check(project: project()),
          'declarations',
          StoreStatus.fail,
        ),
        [
          'the executable lacks the entitlements com.apple.developer.applesignin of the project',
        ],
      );
    });

    test(
      'an entitlement with another value fails, and the value is not printed',
      () {
        signWith({
          ...entitlements,
          'com.apple.developer.applesignin': ['Other'],
          ...profileKeys,
        });
        final found = fx.check(project: project());
        expect(messages(found, 'declarations', StoreStatus.fail), [
          'it carries com.apple.developer.applesignin with another value than the project',
        ]);
        expect(found.join('\n'), isNot(contains('Other')));
      },
    );

    test(
      'an entitlement that neither the project nor the profile gives fails',
      () {
        signWith({
          ...entitlements,
          'com.apple.developer.in-app-payments': ['merchant.example'],
          ...profileKeys,
        });
        expect(
          messages(
            fx.check(project: project()),
            'declarations',
            StoreStatus.fail,
          ),
          [
            'it adds com.apple.developer.in-app-payments, which neither the project nor the profile gives',
          ],
        );
      },
    );

    test('another universal-link host fails, and no host is printed', () {
      signWith({
        'com.apple.developer.applesignin': ['Default'],
        'com.apple.developer.associated-domains': [
          'applinks:other.test',
          'webcredentials:example.test',
        ],
        ...profileKeys,
      });
      final found = fx.check(project: project());
      expect(messages(found, 'declarations', StoreStatus.fail), [
        'it carries com.apple.developer.associated-domains with another value than the project',
        "the universal-link hosts are not the project's: 1 in the build, 1 in the project",
      ]);
      expect(found.join('\n'), isNot(contains('.test')));
    });

    test('a profile with an executable that is not signed fails', () {
      signWith(const {});
      fx.replaced['Runner'] = executable(signed: false);
      expect(
        messages(
          fx.check(project: project()),
          'declarations',
          StoreStatus.fail,
        ),
        [contains('its executable has no code signature')],
      );
    });

    group('projectDeclarations', () {
      final settings = BuildSettings({
        'PRODUCT_BUNDLE_IDENTIFIER': 'org.example.demo',
        'URL_SCHEME': 'demo-alpha',
      });

      test(
        "puts the build settings in, and \$(AppIdentifierPrefix) is the team's",
        () {
          final d = projectDeclarations(
            infoPlist: {
              'CFBundleURLTypes': [
                {
                  'CFBundleURLSchemes': [r'$(URL_SCHEME)'],
                },
              ],
              'LSApplicationQueriesSchemes': ['plain'],
            },
            entitlements: {
              'keychain-access-groups': [
                r'$(AppIdentifierPrefix)$(CFBundleIdentifier).shared',
              ],
            },
            settings: settings,
            teamId: 'TEAM000000',
          );
          expect(d.urlTypes, [
            {
              'CFBundleURLSchemes': ['demo-alpha'],
            },
          ]);
          expect(d.queriedSchemes, ['plain']);
          expect(d.entitlements, {
            'keychain-access-groups': ['TEAM000000.org.example.demo.shared'],
          });
        },
      );

      test('a plist without the keys declares nothing', () {
        final d = projectDeclarations(
          infoPlist: const {},
          settings: settings,
          teamId: 'TEAM000000',
        );
        expect(d.urlTypes, isEmpty);
        expect(d.queriedSchemes, isEmpty);
        expect(d.entitlements, isEmpty);
      });

      test('a variable that no build setting defines is refused', () {
        expect(
          () => projectDeclarations(
            infoPlist: {
              'LSApplicationQueriesSchemes': [r'$(UNKNOWN)'],
            },
            settings: settings,
            teamId: 'TEAM000000',
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(r'$(UNKNOWN)'),
            ),
          ),
        );
      });

      test('a key that is not an array is refused', () {
        expect(
          () => projectDeclarations(
            infoPlist: {'CFBundleURLTypes': 'x'},
            settings: settings,
            teamId: 'TEAM000000',
          ),
          throwsFormatException,
        );
      });
    });
  });

  group('launch-screen', () {
    test('needs UILaunchScreen', () {
      fx.info.remove('UILaunchScreen');
      expect(verdict(fx.check(), 'launch-screen'), StoreStatus.fail);
    });

    test('a storyboard key fails, wherever it is', () {
      fx.info['UIMainStoryboardFile'] = 'Main';
      expect(
        messages(fx.check(), 'launch-screen', StoreStatus.fail).single,
        contains('UIMainStoryboardFile'),
      );
      fx.info
        ..remove('UIMainStoryboardFile')
        ..['UIApplicationSceneManifest'] = {
          'UISceneConfigurations': {
            'UIWindowSceneSessionRoleApplication': [
              {'UISceneStoryboardFile': 'Main'},
            ],
          },
        };
      expect(
        messages(fx.check(), 'launch-screen', StoreStatus.fail).single,
        contains('UISceneStoryboardFile'),
      );
    });

    test('an iPad app supports four orientations or needs full screen', () {
      fx.info['UISupportedInterfaceOrientations~ipad'] = allOrientations
          .take(3)
          .toList();
      expect(
        messages(fx.check(), 'launch-screen', StoreStatus.fail).single,
        contains('ITMS-90474'),
      );
      fx.info['UIRequiresFullScreen'] = true;
      expect(verdict(fx.check(), 'launch-screen'), StoreStatus.pass);
    });

    test('an iPhone-only app need not', () {
      fx.info
        ..['UIDeviceFamily'] = [1]
        ..remove('UISupportedInterfaceOrientations~ipad');
      expect(verdict(fx.check(), 'launch-screen'), StoreStatus.pass);
    });
  });

  group('encryption', () {
    test('an undeclared answer warns', () {
      fx.info.remove('ITSAppUsesNonExemptEncryption');
      expect(verdict(fx.check(), 'encryption'), StoreStatus.warn);
    });

    test('a true answer passes too: it is declared', () {
      fx.info['ITSAppUsesNonExemptEncryption'] = true;
      expect(verdict(fx.check(), 'encryption'), StoreStatus.pass);
    });
  });

  group('layout', () {
    test('the executable must be a Mach-O file at the root', () {
      fx.info['CFBundleExecutable'] = 'Missing';
      expect(
        messages(fx.check(), 'layout', StoreStatus.fail).first,
        contains('CFBundleExecutable'),
      );
    });

    test('the identity keys must be well formed', () {
      fx.info
        ..['CFBundleIdentifier'] = 'nodots'
        ..['CFBundleVersion'] = '1.0.0.0'
        ..['CFBundleShortVersionString'] = 'one'
        ..['CFBundlePackageType'] = 'BNDL';
      expect(messages(fx.check(), 'layout', StoreStatus.fail), hasLength(4));
    });

    test('a framework names its library, and the library its install name', () {
      fx.replaced['Frameworks/Flutter.framework/Flutter'] = withLibraries([
        ('@rpath/Other.framework/Other', 0xD),
      ], minOS: '15.0');
      expect(
        messages(fx.check(), 'layout', StoreStatus.fail).single,
        contains('install name other than @rpath/Flutter.framework/Flutter'),
      );
    });

    test('a library loaded through @rpath must be in Frameworks/', () {
      fx.libraries = [
        ...fx.libraries,
        ('@rpath/Missing.framework/Missing', 0xC),
      ];
      expect(
        messages(fx.check(), 'layout', StoreStatus.fail).single,
        contains('through @rpath that Frameworks/ does not hold'),
      );
    });

    test('a library from anywhere but the system or @rpath fails, without its path', () {
      fx.libraries = [...fx.libraries, ('/opt/private/place/libx.dylib', 0xC)];
      final text = messages(fx.check(), 'layout', StoreStatus.fail).single;
      expect(text, contains('1 library'));
      expect(text, isNot(contains('/opt/private')));
    });

    test('SwiftUICore must not be loaded', () {
      fx.libraries = [
        ...fx.libraries,
        (
          '/System/Library/PrivateFrameworks/SwiftUICore.framework/SwiftUICore',
          0xC,
        ),
      ];
      expect(
        messages(fx.check(), 'layout', StoreStatus.fail).single,
        contains('SwiftUICore'),
      );
    });

    test('the executable has exactly the two rpaths, and the others are not printed', () {
      fx.rpaths = [
        '/usr/lib/swift',
        '@executable_path/Frameworks',
        '/${'home'}/private/toolchain',
      ];
      final text = messages(fx.check(), 'layout', StoreStatus.fail).single;
      expect(text, contains('rpaths are not exactly'));
      expect(text, isNot(contains('/${'home'}/private')));
      fx.rpaths = ['/usr/lib/swift'];
      expect(verdict(fx.check(), 'layout'), StoreStatus.fail);
    });

    test('a resource bundle needs an Info.plist', () {
      fx.extra.add(
        AppPart.bytes(
          'Other_Other.bundle/file.txt',
          bytes('x'),
          producer: Producer.resourceBundle,
          from: 'test',
        ),
      );
      expect(
        messages(fx.check(), 'layout', StoreStatus.fail).single,
        contains('Other_Other.bundle has no Info.plist'),
      );
    });

    test(
      'files that never belong are listed, except in the app\'s own data',
      () {
        fx.extra
          ..add(
            AppPart.bytes(
              'Demo_Demo.bundle/Stray.o',
              bytes('o'),
              producer: Producer.resourceBundle,
              from: 'test',
            ),
          )
          ..add(
            AppPart.bytes(
              'Demo_Demo.bundle/.DS_Store',
              bytes('d'),
              producer: Producer.resourceBundle,
              from: 'test',
            ),
          )
          ..add(
            AppPart.bytes(
              'Frameworks/App.framework/flutter_assets/Page.m',
              bytes('m'),
              producer: Producer.flutterAssets,
              from: 'test',
            ),
          )
          ..add(
            AppPart.bytes(
              'Frameworks/Flutter.framework/Headers/Flutter.h',
              bytes('h'),
              producer: Producer.engine,
              from: 'test',
            ),
          );
        final text = messages(fx.check(), 'layout', StoreStatus.fail).single;
        expect(text, startsWith('2 file(s) never belong'));
        expect(text, contains('Stray.o'));
        expect(text, isNot(contains('Page.m')));
        expect(text, isNot(contains('Flutter.h')));
      },
    );

    test('a compiled storyboard or an uncompiled catalog never belongs', () {
      fx.extra
        ..add(
          AppPart.bytes(
            'Base.lproj/Main.storyboardc/Info.plist',
            bytes('x'),
            producer: Producer.rootFile,
            from: 'test',
          ),
        )
        ..add(
          AppPart.bytes(
            'Assets.xcassets/Contents.json',
            bytes('{}'),
            producer: Producer.rootFile,
            from: 'test',
          ),
        );
      expect(
        messages(fx.check(), 'layout', StoreStatus.fail).single,
        startsWith('2 file(s)'),
      );
    });

    test('a build variable left in a property list fails', () {
      fx.info['CFBundleDisplayName'] = r'$(PRODUCT_NAME)';
      expect(
        messages(fx.check(), 'layout', StoreStatus.fail).single,
        allOf(contains('Info.plist'), contains('build variable')),
      );
    });
  });

  group('build-manifest', () {
    test('is a skip when there is none', () {
      expect(
        messages(fx.check(), 'build-manifest', StoreStatus.skip).single,
        contains('build-manifest.json'),
      );
    });

    test('lists every file with its producer', () {
      final findings = fx.check(withManifest: true);
      expect(
        messages(findings, 'build-manifest', StoreStatus.pass).single,
        contains('has a producer in the manifest'),
      );
    });

    test('a file the manifest does not list fails', () {
      final zip = fx.ipa();
      final manifest = BuildManifest(
        files: [
          for (final f in fx.manifest!.files)
            if (f.path != 'Info.plist') f,
        ],
      );
      final findings = checkStore(zip, manifest: manifest);
      expect(
        messages(findings, 'build-manifest', StoreStatus.fail).single,
        allOf(contains('Info.plist has no producer'), contains('difference')),
      );
    });

    test('a catalog that the cloud job did not make fails', () {
      final zip = fx.ipa();
      final manifest = BuildManifest(
        files: [
          for (final f in fx.manifest!.files)
            f.path == 'Assets.car'
                ? ManifestFile(
                    path: f.path,
                    size: f.size,
                    sha256: f.sha256,
                    producer: Producer.resourceBundle,
                    from: 'x',
                  )
                : f,
        ],
      );
      expect(
        messages(
          checkStore(zip, manifest: manifest),
          'build-manifest',
          StoreStatus.fail,
        ).single,
        contains(
          'Assets.car is a compiled catalog that the cloud job did not make',
        ),
      );
    });

    test(
      'is a skip for a signed IPA, which the manifest does not describe',
      () {
        fx.extra.add(
          AppPart.bytes(
            'embedded.mobileprovision',
            bytes('p'),
            producer: Producer.rootFile,
            from: 'test',
          ),
        );
        final zip = fx.ipa();
        expect(
          messages(
            checkStore(zip, manifest: fx.manifest),
            'build-manifest',
            StoreStatus.skip,
          ).single,
          contains('signed'),
        );
      },
    );
  });

  group('path-leak', () {
    test('a home folder path in any file fails, by file and kind', () {
      fx.extra.add(
        AppPart.bytes(
          'Frameworks/Flutter.framework/Notes.txt',
          bytes('/${'home'}/someone/work/'),
          producer: Producer.engine,
          from: 'test',
        ),
      );
      expect(
        messages(fx.check(), 'path-leak', StoreStatus.fail).single,
        'Frameworks/Flutter.framework/Notes.txt: a home folder path',
      );
    });

    test('a word names its kind and nothing else', () {
      fx.extra.add(
        AppPart.bytes(
          'Notes.txt',
          bytes('written by zebrafish-42'),
          producer: Producer.rootFile,
          from: 'test',
        ),
      );
      final findings = fx.check(
        words: [LeakWord(LeakKind.userName, 'zebrafish-42')],
      );
      expect(
        messages(findings, 'path-leak', StoreStatus.fail).single,
        'Notes.txt: a user name',
      );
      expect(findings.join('\n').toLowerCase(), isNot(contains('zebrafish')));
    });

    test('paths under the neutral build folder pass and are counted', () {
      fx.extra.add(
        AppPart.bytes(
          'Frameworks/App.framework/App.txt',
          bytes('file:///C:/build/app/x/y.dart'),
          producer: Producer.appSnapshot,
          from: 'test',
        ),
      );
      expect(
        messages(fx.check(), 'path-leak', StoreStatus.pass).single,
        contains('1 path(s) under the neutral build folder'),
      );
    });
  });

  group('verdictOf', () {
    StoreFinding f(StoreStatus s) => StoreFinding('r', s, 'm');

    test('is the worst, and a skip only when nothing else ran', () {
      expect(
        verdictOf([
          f(StoreStatus.pass),
          f(StoreStatus.fail),
          f(StoreStatus.warn),
        ]),
        StoreStatus.fail,
      );
      expect(
        verdictOf([
          f(StoreStatus.skip),
          f(StoreStatus.warn),
          f(StoreStatus.pass),
        ]),
        StoreStatus.warn,
      );
      expect(
        verdictOf([f(StoreStatus.skip), f(StoreStatus.pass)]),
        StoreStatus.pass,
      );
      expect(verdictOf([f(StoreStatus.skip)]), StoreStatus.skip);
      expect(verdictOf(const []), StoreStatus.skip);
    });
  });
}

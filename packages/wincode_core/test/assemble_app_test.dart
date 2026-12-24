import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import 'zip_support.dart';

Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

String sha(List<int> b) => sha256.convert(b).toString();

/// The start of a thin arm64 Mach-O file.
Uint8List macho(String tail) =>
    Uint8List.fromList([0xCF, 0xFA, 0xED, 0xFE, ...utf8.encode(tail)]);

/// The folder of the job's output that the asset tests use: the same files, made by stand-ins for Apple's tools.
final job = Directory('test/fixtures/assets_resources');
final jobInputs = 'a' * 64;

AppPart one(String path, String content, [Producer p = Producer.rootFile]) =>
    AppPart.bytes(path, bytes(content), producer: p, from: 'test');

/// Compiles the public sample's own catalog, with the sample's own settings, into [into] (ADR-0018).
void compileSample(Directory into) {
  final ios = Directory('../../samples/plugins_demo/ios');
  final result = compileAppCatalog(
    ios: ios,
    catalogs: ['Runner/Assets.xcassets'],
    settings: resolveBuildSettings(
      iosDir: ios,
      configuration: 'Release',
      generated: flutterGeneratedSettings(buildName: '1.0.0', buildNumber: '1'),
    ),
    deploymentTarget: '15.0',
    deviceFamily: [1, 2],
    into: into,
  );
  expect(result, isA<CompiledCatalog>());
}

void main() {
  late Directory temp;
  late File ipa;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('assemble_app_');
    ipa = File('${temp.path}/unsigned.ipa');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  List<AppPart> sample() => [
    AppPart.bytes(
      'Runner',
      macho('the executable'),
      producer: Producer.runner,
      from: 'swift build, commit abc',
    ),
    AppPart.bytes(
      'Frameworks/App.framework/App',
      macho('the snapshot'),
      producer: Producer.appSnapshot,
      from: 'gen_snapshot for engine e1',
    ),
    AppPart.bytes(
      'Info.plist',
      bytes('<plist/>'),
      producer: Producer.infoPlist,
      from: 'ios/Runner/Info.plist, Release-demo',
    ),
    AppPart.bytes(
      'PkgInfo',
      bytes('APPL????'),
      producer: Producer.rootFile,
      from: 'the Info.plist',
    ),
  ];

  group('assembleApp', () {
    test('writes Payload/<app>/ with its folders, in sorted order', () {
      assembleApp(parts: sample(), ipa: ipa);
      final zip = ZipArchive.open(ipa);
      addTearDown(zip.close);
      expect(zip.names, [
        'Payload/',
        'Payload/Runner.app/',
        'Payload/Runner.app/Frameworks/',
        'Payload/Runner.app/Frameworks/App.framework/',
        'Payload/Runner.app/Frameworks/App.framework/App',
        'Payload/Runner.app/Info.plist',
        'Payload/Runner.app/PkgInfo',
        'Payload/Runner.app/Runner',
      ]);
      expect(zip.read('Payload/Runner.app/PkgInfo'), bytes('APPL????'));
    });

    test('a Mach-O file is executable and nothing else is', () {
      assembleApp(parts: sample(), ipa: ipa);
      final entries = centralDirectory(ipa);
      expect(entries['Payload/Runner.app/Runner']!.mode, 0x81ED);
      expect(
        entries['Payload/Runner.app/Frameworks/App.framework/App']!.mode,
        0x81ED,
      );
      expect(entries['Payload/Runner.app/Info.plist']!.mode, 0x81A4);
      expect(entries['Payload/Runner.app/PkgInfo']!.mode, 0x81A4);
      expect(entries['Payload/Runner.app/']!.mode, 0x41ED);
    });

    test(
      'the manifest names a producer, an origin and a hash for every file',
      () {
        final manifest = assembleApp(parts: sample(), ipa: ipa);
        expect(manifest.files.map((f) => f.path), [
          'Frameworks/App.framework/App',
          'Info.plist',
          'PkgInfo',
          'Runner',
        ]);
        final runner = manifest.files.firstWhere((f) => f.path == 'Runner');
        expect(runner.producer, Producer.runner);
        expect(runner.row, 1);
        expect(runner.from, 'swift build, commit abc');
        expect(runner.size, macho('the executable').length);
        expect(runner.sha256, sha(macho('the executable')));
        expect(manifest.files.map((f) => f.row), [
          2,
          11,
          12,
          1,
        ], reason: 'the rows of the producer matrix');
      },
    );

    test('the same files give the same IPA and the same manifest', () {
      final other = File('${temp.path}/other.ipa');
      final a = assembleApp(
        parts: sample(),
        ipa: ipa,
        info: {'b': '2', 'a': '1'},
      );
      final b = assembleApp(
        parts: sample().reversed.toList(),
        ipa: other,
        info: {'a': '1', 'b': '2'},
      );
      expect(other.readAsBytesSync(), ipa.readAsBytesSync());
      expect(b.toJson(), a.toJson());
    });

    test('files come from memory, from disk and from a folder', () {
      final folder = Directory('${temp.path}/bundle')..createSync();
      File('${folder.path}/Info.plist').writeAsBytesSync(bytes('i'));
      Directory('${folder.path}/sub/deeper').createSync(recursive: true);
      File('${folder.path}/sub/deeper/x.txt').writeAsBytesSync(bytes('x'));
      Directory('${folder.path}/empty').createSync();
      final single = File('${temp.path}/PrivacyInfo.xcprivacy')
        ..writeAsBytesSync(bytes('p'));
      final manifest = assembleApp(
        parts: [
          AppPart.directory(
            'Demo_Demo.bundle',
            folder,
            producer: Producer.resourceBundle,
            from: 'demo 1.0.0',
          ),
          AppPart.file(
            'PrivacyInfo.xcprivacy',
            single,
            producer: Producer.rootFile,
            from: 'ios/Runner/PrivacyInfo.xcprivacy',
          ),
        ],
        ipa: ipa,
      );
      expect(manifest.files.map((f) => f.path), [
        'Demo_Demo.bundle/Info.plist',
        'Demo_Demo.bundle/sub/deeper/x.txt',
        'PrivacyInfo.xcprivacy',
      ]);
      final zip = ZipArchive.open(ipa);
      addTearDown(zip.close);
      expect(
        zip.names,
        [
          'Payload/',
          'Payload/Runner.app/',
          'Payload/Runner.app/Demo_Demo.bundle/',
          'Payload/Runner.app/Demo_Demo.bundle/Info.plist',
          'Payload/Runner.app/Demo_Demo.bundle/sub/',
          'Payload/Runner.app/Demo_Demo.bundle/sub/deeper/',
          'Payload/Runner.app/Demo_Demo.bundle/sub/deeper/x.txt',
          'Payload/Runner.app/PrivacyInfo.xcprivacy',
        ],
        reason: 'an empty folder is not an entry: nothing in it has a producer',
      );
    });

    test('a folder part may sit at the root of the app', () {
      final folder = Directory('${temp.path}/f')..createSync();
      File('${folder.path}/a.txt').writeAsBytesSync(bytes('a'));
      final manifest = assembleApp(
        parts: [
          AppPart.directory(
            '',
            folder,
            producer: Producer.rootFile,
            from: 'test',
          ),
        ],
        ipa: ipa,
      );
      expect(manifest.files.single.path, 'a.txt');
    });

    test('another app name changes the folder', () {
      assembleApp(parts: sample(), ipa: ipa, app: 'Other.app');
      final zip = ZipArchive.open(ipa);
      addTearDown(zip.close);
      expect(zip.names, contains('Payload/Other.app/Runner'));
    });

    group('stops, and leaves no IPA, when', () {
      test('a path is in two parts, naming both producers', () {
        expect(
          () => assembleApp(
            parts: [
              one('Info.plist', 'a', Producer.infoPlist),
              one('Info.plist', 'b'),
            ],
            ipa: ipa,
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              'Info.plist is in two parts: infoPlist and rootFile',
            ),
          ),
        );
        expect(ipa.existsSync(), isFalse);
      });

      test('a compiled catalog comes from anyone but the cloud job', () {
        for (final producer in Producer.values) {
          if (producer == Producer.assetCatalogJob) continue;
          expect(
            () => assembleApp(
              parts: [
                one('Stripe_Stripe.bundle/Assets.car', 'stand-in', producer),
              ],
              ipa: ipa,
            ),
            throwsA(
              isA<FormatException>().having(
                (e) => e.message,
                'message',
                allOf(
                  contains('only the cloud job makes'),
                  contains(producer.name),
                ),
              ),
            ),
            reason: producer.name,
          );
        }
        expect(ipa.existsSync(), isFalse);
      });

      test('what a stand-in leaves in a bundle folder is a catalog from the wrong place', () {
        final bundle = Directory(
          '${temp.path}/swift-build/Stripe_Stripe.bundle',
        )..createSync(recursive: true);
        File('${bundle.path}/Info.plist').writeAsBytesSync(bytes('i'));
        File('${bundle.path}/Assets.car').writeAsBytesSync(bytes('stand-in'));
        expect(
          () => assembleApp(
            parts: [
              AppPart.directory(
                'Stripe_Stripe.bundle',
                bundle,
                producer: Producer.resourceBundle,
                from: 'swift build',
              ),
            ],
            ipa: ipa,
          ),
          throwsA(isA<FormatException>()),
        );
      });

      test('there is no file', () {
        expect(
          () => assembleApp(parts: [], ipa: ipa),
          throwsA(isA<FormatException>()),
        );
        expect(ipa.existsSync(), isFalse);
      });

      test('a file part names a file that is not there', () {
        expect(
          () => assembleApp(
            parts: [
              ...sample(),
              AppPart.file(
                'Missing',
                File('${temp.path}/missing'),
                producer: Producer.rootFile,
                from: 'test',
              ),
            ],
            ipa: ipa,
          ),
          throwsA(isA<FileSystemException>()),
        );
        expect(
          ipa.existsSync(),
          isFalse,
          reason: 'a half-written IPA is removed',
        );
      });
    });

    group('refuses a part that', () {
      test('says nothing of where it came from', () {
        for (final from in ['', '   ']) {
          expect(
            () => AppPart.bytes(
              'a',
              bytes('a'),
              producer: Producer.rootFile,
              from: from,
            ),
            throwsArgumentError,
          );
        }
      });

      for (final path in ['', '/a', 'a/../b', 'a//b', r'a\b', './a', 'a/']) {
        test('has the path "$path"', () {
          expect(
            () => AppPart.bytes(
              path,
              bytes('a'),
              producer: Producer.rootFile,
              from: 'test',
            ),
            throwsArgumentError,
          );
        });
      }

      test('holds a link', () {
        final folder = Directory('${temp.path}/withlink')..createSync();
        File('${folder.path}/real.txt').writeAsBytesSync(bytes('x'));
        try {
          Link('${folder.path}/link').createSync('${folder.path}/real.txt');
        } on FileSystemException {
          markTestSkipped('this account cannot make links');
          return;
        }
        expect(
          () => AppPart.directory(
            '',
            folder,
            producer: Producer.resourceBundle,
            from: 'test',
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('not a regular file'),
            ),
          ),
        );
      });
    });

    test(
      'the cloud job output is placed by its own manifest, with its rows',
      () async {
        final part = await AppPart.assetCatalogs(
          resources: job,
          expectedInputsSha256: jobInputs,
        );
        expect(part.producer, Producer.assetCatalogJob);
        expect(part.from, 'the cloud job, inputs $jobInputs');
        final manifest = assembleApp(parts: [...sample(), part], ipa: ipa);
        final catalogs = manifest.files.where(
          (f) => f.producer == Producer.assetCatalogJob,
        );
        expect(catalogs, isNotEmpty);
        expect(catalogs.map((f) => f.path), contains('Assets.car'));
        expect(catalogs.every((f) => f.row != null), isTrue);
        expect(catalogs.every((f) => f.from.contains(jobInputs)), isTrue);
      },
    );

    test('the manifest of the cloud job output is this text', () async {
      // Written down before there was a second producer of catalogs: with the compiler off, nothing here may change
      // (ADR-0018, section 3).
      final part = await AppPart.assetCatalogs(
        resources: job,
        expectedInputsSha256: jobInputs,
      );
      final manifest = assembleApp(
        parts: [part],
        ipa: ipa,
        info: {'inputs_sha256': jobInputs},
      );
      const png =
          '7de04c75b18992c87f37621deaa266fe7e5625864e337d0de1c20ae3a3ebc4e4';
      final from = 'the cloud job, inputs $jobInputs';
      expect(manifest.toJson(), '''
{
  "format": 1,
  "app": "Runner.app",
  "info": {
    "inputs_sha256": "$jobInputs"
  },
  "files": [
    {
      "path": "AppIcon60x60@2x.png",
      "size": 17,
      "sha256": "$png",
      "producer": "assetCatalogJob",
      "row": 9,
      "from": "$from"
    },
    {
      "path": "AppIcon76x76@2x~ipad.png",
      "size": 17,
      "sha256": "$png",
      "producer": "assetCatalogJob",
      "row": 9,
      "from": "$from"
    },
    {
      "path": "Assets.car",
      "size": 45,
      "sha256": "cefec9a3859d16b82983905d8d8574b1ed85798847f848cc7701935ed2b1c3b3",
      "producer": "assetCatalogJob",
      "row": 8,
      "from": "$from"
    },
    {
      "path": "Pkg_Target.bundle/Assets.car",
      "size": 37,
      "sha256": "5e95a3ba5f7449d1546385b0d196e885cc80d37199893b24e28538d0ac005df1",
      "producer": "assetCatalogJob",
      "row": 7,
      "from": "$from"
    }
  ]
}
''');
    });

    test('output made for other inputs is not used', () async {
      await expectLater(
        AppPart.assetCatalogs(resources: job, expectedInputsSha256: 'b' * 64),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('the catalog compiler as a producer', () {
    late Directory compiled;
    setUp(() {
      compiled = Directory('${temp.path}/catalog');
      compileSample(compiled);
    });

    test('names winCode in its files, which is no leak of a repository called wincode', () async {
      final part = await AppPart.compiledCatalog(compiled);
      List<String> found(List<AppPart> parts, LeakKind kind, String word) => [
        for (final f in checkPartLeaks(parts, [LeakWord(kind, word)]).findings)
          '${f.file} ${f.kind.name}',
      ];
      for (final kind in [LeakKind.remoteName, LeakKind.projectName]) {
        expect(found([part], kind, 'wincode'), isEmpty);
        // The same name in another producer's file is the project's.
        expect(
          found(
            [
              part,
              AppPart.bytes(
                'other',
                utf8.encode('from winCode'),
                producer: Producer.rootFile,
                from: 'test',
              ),
            ],
            kind,
            'wincode',
          ),
          ['other ${kind.name}'],
        );
        // Any other name is looked for in the compiler's files too: this one is in its tool strings.
        expect(found([part], kind, 'catalog compiler'), [
          'Assets.car ${kind.name}',
        ]);
      }
      // A person or a listed word of that name still counts.
      for (final kind in [LeakKind.userName, LeakKind.listedWord]) {
        expect(found([part], kind, 'wincode'), ['Assets.car ${kind.name}']);
      }
    });

    test('places the app\'s catalog and its loose icons, each with the compiler\'s version and the hash of its '
        'manifest', () async {
      final part = await AppPart.compiledCatalog(compiled);
      final manifest = assembleApp(parts: [...sample(), part], ipa: ipa);
      final manifestSha = sha(
        File('${compiled.path}/manifest.json').readAsBytesSync(),
      );
      expect(
        [
          for (final f in manifest.files)
            if (f.producer == Producer.catalogCompiler) (f.path, f.row, f.from),
        ],
        [
          for (final (path, row) in [
            ('AppIcon60x60@2x.png', 9),
            ('AppIcon76x76@2x~ipad.png', 9),
            ('Assets.car', 8),
          ])
            (
              path,
              row,
              'the catalog compiler $catalogCompilerVersion, manifest $manifestSha',
            ),
        ],
      );
      final zip = ZipArchive.open(ipa);
      addTearDown(zip.close);
      final car = readAssetsCar(zip.read('Payload/Runner.app/Assets.car'));
      expect(car.authoringTool, 'winCode catalog compiler 3');
      expect(car.assets.map((a) => a.name), ['AppIcon', 'LaunchBackground']);
      expect(
        BuildManifest.parse(manifest.toJson()).toJson(),
        manifest.toJson(),
      );
    });

    test('does not place a file that is not the one its manifest records', () {
      File('${compiled.path}/app/Assets.car')
          .writeAsBytesSync(bytes('changed'));
      expect(
        AppPart.compiledCatalog(compiled),
        throwsA(
          isA<AssetInputsException>().having(
            (e) => e.message,
            'message',
            contains('app/Assets.car'),
          ),
        ),
      );
    });

    test('is not taken for the cloud job, nor the cloud job for it', () async {
      final inputs = (await readAssetManifest(compiled)).inputsSha256;
      await expectLater(
        AppPart.assetCatalogs(
          resources: compiled,
          expectedInputsSha256: inputs,
        ),
        throwsA(isA<AssetInputsException>()),
      );
      await expectLater(
        AppPart.compiledCatalog(job),
        throwsA(isA<AssetInputsException>()),
      );
    });

    test('goes beside the cloud job\'s package catalogs, once the job\'s app catalog is left out', () async {
      Future<BuildManifest> assembled(Set<String> leaveOut) async =>
          assembleApp(
            parts: [
              ...sample(),
              await AppPart.compiledCatalog(compiled),
              await AppPart.assetCatalogs(
                resources: job,
                expectedInputsSha256: jobInputs,
                leaveOut: leaveOut,
              ),
            ],
            ipa: ipa,
          );
      expect(
        {
          for (final f in (await assembled({'app'})).files)
            if (f.path.endsWith('.car') || f.path.endsWith('.png'))
              f.path: f.producer,
        },
        {
          'AppIcon60x60@2x.png': Producer.catalogCompiler,
          'AppIcon76x76@2x~ipad.png': Producer.catalogCompiler,
          'Assets.car': Producer.catalogCompiler,
          'Pkg_Target.bundle/Assets.car': Producer.assetCatalogJob,
        },
      );
      await expectLater(
        assembled({}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('is in two parts: catalogCompiler and assetCatalogJob'),
          ),
        ),
      );
    });

    test('and the cloud job are the only sources of the app\'s catalog and its loose icons', () {
      for (final path in ['Assets.car', 'AppIcon60x60@2x.png', 'Icon.PNG']) {
        for (final producer in Producer.values) {
          BuildManifest assemble() =>
              assembleApp(parts: [one(path, 'x', producer)], ipa: ipa);
          if (const {
            Producer.assetCatalogJob,
            Producer.catalogCompiler,
          }.contains(producer)) {
            expect(assemble().files.single.producer, producer);
            ipa.deleteSync();
          } else {
            expect(
              assemble,
              throwsA(
                isA<FormatException>().having(
                  (e) => e.message,
                  'message',
                  allOf(
                    startsWith('$path is '),
                    contains('cloud job'),
                    contains('catalog compiler'),
                    contains(producer.name),
                  ),
                ),
              ),
              reason: '$path from ${producer.name}',
            );
            expect(ipa.existsSync(), isFalse);
          }
        }
      }
    });

    test(
      'leaves its manifest beside the build manifest, never in the app',
      () async {
        final output = Directory('${temp.path}/out');
        List<String> names() =>
            [for (final f in output.listSync()) f.uri.pathSegments.last]
              ..sort();
        final manifest = assembleApp(
          parts: [...sample(), await AppPart.compiledCatalog(compiled)],
          ipa: ipa,
        );
        final written = writeBuildOutput(
          output,
          ipa: ipa,
          manifest: manifest,
          catalogManifest: File('${compiled.path}/manifest.json'),
        );
        expect(names(), [
          'build-manifest.json',
          'catalog-manifest.json',
          'unsigned.ipa',
        ]);
        final kept = File('${output.path}/catalog-manifest.json')
            .readAsBytesSync();
        expect(kept, File('${compiled.path}/manifest.json').readAsBytesSync());
        final recorded = BuildManifest.parse(
          written.manifest.readAsStringSync(),
        ).files.singleWhere((f) => f.path == 'Assets.car');
        expect(recorded.from, endsWith('manifest ${sha(kept)}'));

        final zip = ZipArchive.open(written.ipa);
        final inApp = {
          for (final name in zip.names)
            if (!name.endsWith('/')) name: sha(zip.read(name)),
        };
        zip.close();
        expect(inApp.values, isNot(contains(sha(kept))));
        expect(
          inApp.keys.where((n) => n.contains(RegExp('manifest|partial'))),
          isEmpty,
        );

        // A later build whose catalog the cloud job made leaves none behind from this one.
        writeBuildOutput(output, ipa: ipa, manifest: manifest);
        expect(names(), ['build-manifest.json', 'unsigned.ipa']);
      },
    );

    test('places nothing but those files', () {
      for (final path in [
        'Pkg.bundle/icon.png',
        'Info.plist',
        'catalog-manifest.json',
        'manifest.json',
      ]) {
        expect(
          () => assembleApp(
            parts: [one(path, 'x', Producer.catalogCompiler)],
            ipa: ipa,
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(contains(path), contains('catalog compiler')),
            ),
          ),
          reason: path,
        );
      }
    });
  });

  group("the git remote's name in what the app declares", () {
    final remote = [LeakWord(LeakKind.remoteName, 'myapp')];

    AppPart infoPlist(PlistMap values) => AppPart.bytes(
      'Info.plist',
      bytes(writePlist(values)),
      producer: Producer.infoPlist,
      from: 'test',
    );
    List<String> found(List<AppPart> parts, [List<LeakWord>? words]) => [
      for (final f in checkPartLeaks(parts, words ?? remote).findings) '$f',
    ];

    test('is no leak in the bundle ID', () {
      expect(
        found([
          infoPlist({'CFBundleIdentifier': 'com.company.myapp'}),
        ]),
        isEmpty,
      );
    });

    test('is no leak in the display name, in any case', () {
      expect(
        found([
          infoPlist({'CFBundleDisplayName': 'MyApp Notes'}),
        ]),
        isEmpty,
      );
    });

    test(
      'is a leak in a path in the same file, and the finding names the key',
      () {
        expect(
          found([
            infoPlist({'SourceRoot': 'work/myapp/ios'}),
          ]),
          ["Info.plist, key SourceRoot: the project's git remote name"],
        );
      },
    );

    test('stops for the path only, when the bundle ID has the name too', () {
      final report = checkPartLeaks([
        infoPlist({
          'CFBundleIdentifier': 'com.company.myapp',
          'CFBundleDisplayName': 'MyApp',
          'SourceRoot': 'work/myapp/ios',
        }),
      ], remote);
      final message = PathLeakException(report).message;
      expect(
        message,
        contains("  Info.plist, key SourceRoot: the project's git remote name"),
      );
      expect('Info.plist'.allMatches(message), hasLength(1));
      expect(message, isNot(contains('CFBundle')));
      expect(message.toLowerCase(), isNot(contains('myapp')));
    });

    test(
      "is a leak as the remote's address, or in a path, in a declared key too",
      () {
        for (final key in ['CFBundleIdentifier', 'CFBundleDisplayName']) {
          for (final value in [
            'https://github.com/company/myapp',
            'git@github.com:company/myapp.git',
            'host:myapp.git',
            'work/myapp',
            r'work\myapp',
          ]) {
            expect(
              found([
                infoPlist({key: value}),
              ]),
              ["Info.plist, key $key: the project's git remote name"],
              reason: '$key: $value',
            );
          }
        }
      },
    );

    test('is a leak in a file with more than its values', () {
      final file = writePlist({'CFBundleIdentifier': 'com.company.myapp'});
      expect(
        found([
          AppPart.bytes(
            'Info.plist',
            bytes(file.replaceFirst('<dict>', '<!-- myapp --><dict>')),
            producer: Producer.infoPlist,
            from: 'test',
          ),
        ]),
        ["Info.plist: the project's git remote name (2 times)"],
      );
    });

    test(
      "is no leak in the bundle name, nor in a URL type's name and schemes",
      () {
        expect(
          found([
            infoPlist({
              'CFBundleName': 'myapp',
              'CFBundleURLTypes': [
                {
                  'CFBundleTypeRole': 'Editor',
                  'CFBundleURLName': 'com.company.myapp',
                  'CFBundleURLSchemes': ['myapp', 'myapp-dev'],
                },
              ],
            }),
          ]),
          isEmpty,
        );
      },
    );

    test('is a leak in the rest of a URL type', () {
      for (final type in [
        {'CFBundleURLName': 'https://github.com/company/myapp'},
        {
          'CFBundleURLSchemes': ['myapp', 'work/myapp'],
        },
        {
          'CFBundleURLSchemes': ['myapp'],
          'Source': 'myapp',
        },
      ]) {
        expect(
          found([
            infoPlist({
              'CFBundleURLTypes': [type],
            }),
          ]),
          ["Info.plist, key CFBundleURLTypes: the project's git remote name"],
          reason: '$type',
        );
      }
    });

    test('is no leak as the name of the folder that the repository was cloned into', () {
      final parts = [
        infoPlist({'CFBundleIdentifier': 'com.company.myapp'}),
      ];
      expect(
        found(parts, [...remote, LeakWord(LeakKind.projectName, 'MyApp')]),
        isEmpty,
      );
      // A folder with another name is the PC's own.
      expect(
        found(parts, [...remote, LeakWord(LeakKind.projectName, 'company')]),
        ["Info.plist: the project's folder name"],
      );
      expect(found(parts, [LeakWord(LeakKind.projectName, 'myapp')]), [
        "Info.plist: the project's folder name",
      ]);
    });

    test('covers no other private word in the same value', () {
      final parts = [
        infoPlist({'CFBundleIdentifier': 'com.company.myapp'}),
      ];
      for (final kind in LeakKind.values) {
        if (kind == LeakKind.remoteName || kind == LeakKind.projectName) {
          continue;
        }
        expect(found(parts, [...remote, LeakWord(kind, 'myapp')]), [
          'Info.plist: ${kind.label}',
        ], reason: kind.name);
      }
    });

    test('is a leak in a key that declares nothing where it is', () {
      expect(
        found([
          infoPlist({
            'CFBundleURLSchemes': ['myapp'],
            'CFBundleURLTypes': [
              {'CFBundleIdentifier': 'com.company.myapp'},
            ],
          }),
        ]),
        [
          "Info.plist, key CFBundleURLSchemes: the project's git remote name",
          "Info.plist, key CFBundleURLTypes: the project's git remote name",
        ],
      );
    });

    test('is no leak in the Dart package name, where the snapshot names a library of it', () {
      List<String> inApp(String text, [String? package = 'myapp_client']) => [
        for (final f in checkPartLeaks(
          [one('Frameworks/App.framework/App', text, Producer.appSnapshot)],
          remote,
          dartPackage: package,
        ).findings)
          '$f',
      ];
      const leak =
          "Frameworks/App.framework/App: the project's git remote name";
      expect(inApp('\u0000package:myapp_client/main.dart\u0000'), isEmpty);
      for (final text in [
        'package:myapp_client/myapp/main.dart',
        'package:myapp_client2/main.dart',
        'package:myapp/main.dart',
        'file:///work/myapp_client/lib/main.dart',
        'myapp_client',
      ]) {
        expect(inApp(text), [leak], reason: text);
      }
      expect(inApp('package:myapp_client/main.dart', null), [leak]);
      // Another producer's file has no library of the app.
      expect(
        [
          for (final f in checkPartLeaks(
            [one('other', 'package:myapp_client/main.dart')],
            remote,
            dartPackage: 'myapp_client',
          ).findings)
            '$f',
        ],
        ["other: the project's git remote name"],
      );
    });

    test('shows a key without any private word in it', () {
      final shown = found(
        [
          infoPlist({'ZebrafishMyappRoot': 'work/myapp'}),
        ],
        [...remote, LeakWord(LeakKind.listedWord, 'zebrafish')],
      ).join('\n');
      expect(shown, contains('Info.plist, key ******Root: the project'));
      expect(shown.toLowerCase(), isNot(contains('zebrafish')));
    });

    test('is a leak in a binary Info.plist, which is searched whole', () {
      expect(
        found([
          AppPart.bytes(
            'Info.plist',
            writePlistBinary({'CFBundleIdentifier': 'com.company.myapp'}),
            producer: Producer.infoPlist,
            from: 'test',
          ),
        ]),
        ["Info.plist: the project's git remote name"],
      );
    });
  });

  group("the git remote's name, when the user says that it is public", () {
    const app = 'Frameworks/App.framework/App';
    final remote = [LeakWord(LeakKind.remoteName, 'myapp')];

    /// What the check finds in [text], as a file of the app's code, or as the value of [key] in its `Info.plist`.
    List<String> found(
      String text, {
      String? key,
      List<LeakWord>? words,
      bool public = true,
    }) => [
      for (final f in checkPartLeaks(
        [
          key == null
              ? one(app, text, Producer.appSnapshot)
              : one('Info.plist', writePlist({key: text}), Producer.infoPlist),
        ],
        words ?? remote,
        publicRepositoryName: public,
      ).findings)
        '$f',
    ];

    test('is no leak in a title in the code, and is one otherwise', () {
      const title = '\u0000Welcome to MyApp\u0000';
      expect(found(title), isEmpty);
      expect(found(title, public: false), [
        "$app: the project's git remote name",
      ]);
    });

    test("is a leak in the remote's address and in a path, in any file", () {
      for (final text in [
        'https://github.com/company/myapp',
        'https://github.com/company/myapp.git',
        'git@github.com:company/myapp.git',
        'git@host:myapp',
        'jdoe@host:myapp',
        'company/myapp',
        'myapp.git',
        'myapp-client.git',
        'work/myapp/ios',
        r'work\myapp\ios',
        'myapp/lib/main.dart',
        'work/myapp-client/lib',
        'work/old.myapp',
        r'D:\myapp',
        '/myapp',
      ]) {
        expect(found('\u0000see $text now\u0000'), [
          "$app: the project's git remote name, in a path or an address",
        ], reason: text);
        expect(found('see $text now', key: 'Source'), [
          "Info.plist, key Source: the project's git remote name, in a path or an address",
        ], reason: text);
      }
    });

    test('is no leak in a purpose string, and is one otherwise', () {
      const text = 'MyApp needs the camera to scan a code.';
      const key = 'NSCameraUsageDescription';
      expect(found(text, key: key), isEmpty);
      expect(found(text, key: key, public: false), [
        "Info.plist, key $key: the project's git remote name",
      ]);
    });

    test("is no leak in the app's own links", () {
      for (final text in [
        'https://myapp.com/terms',
        'http://www.myapp.com',
        'https://api.myapp.com:8443/v1',
        'support@myapp.com',
        'myapp.github.io',
        'myapp://login/callback',
        'com.company.myapp.refresh',
        'https://example.org/?app=myapp',
      ]) {
        expect(found('\u0000$text\u0000'), isEmpty, reason: text);
      }
      // A repository's address, or a path, beside the app's own link.
      for (final text in [
        'https://myapp.com/company/myapp',
        'https://git@myapp.com/other',
        'git@myapp.com:other',
        'ssh://myapp/other',
        'file://myapp/share',
        '//myapp.com/terms',
      ]) {
        expect(found('\u0000$text\u0000'), hasLength(1), reason: text);
      }
    });

    test(
      'is no leak after a line break that a text file writes as an escape',
      () {
        for (final escape in [r'\n', r'\r', r'\t']) {
          expect(found('{"a": "Welcome to${escape}MyApp"}'), isEmpty);
          expect(found('{"a": "work\\${escape}MyApp"}'), hasLength(1));
        }
      },
    );

    test('is found in a path in UTF-16 too, and not as a word', () {
      List<String> wide(String text) => [
        for (final f in checkPartLeaks(
          [
            for (final little in [true, false])
              AppPart.bytes(
                '$little',
                Uint8List.fromList([
                  for (final unit in text.codeUnits)
                    ...little
                        ? [unit & 0xFF, unit >> 8]
                        : [unit >> 8, unit & 0xFF],
                ]),
                producer: Producer.runner,
                from: 'test',
              ),
          ],
          remote,
          publicRepositoryName: true,
        ).findings)
          f.file,
      ];
      expect(wide('see company/MyApp-client now'), ['true', 'false']);
      expect(wide('see MyApp.git now'), ['true', 'false']);
      expect(wide('Welcome to MyApp, https://myapp.com/terms'), isEmpty);
    });

    test('covers no other private word that is the same', () {
      for (final kind in LeakKind.values) {
        if (kind == LeakKind.remoteName || kind == LeakKind.projectName) {
          continue;
        }
        expect(
          found(
            'Welcome to MyApp',
            words: [...remote, LeakWord(kind, 'MyApp')],
          ),
          ['$app: ${kind.label}'],
          reason: kind.name,
        );
      }
    });

    test("covers the project folder's name only when it is the same", () {
      const title = 'Welcome to MyApp';
      final same = [...remote, LeakWord(LeakKind.projectName, 'MyApp')];
      expect(found(title, words: same), isEmpty);
      expect(found('work/myapp/ios', words: same), [
        "$app: the project's folder name, in a path or an address",
        "$app: the project's git remote name, in a path or an address",
      ]);
      expect(
        found(
          title,
          words: [...remote, LeakWord(LeakKind.projectName, 'welcome')],
        ),
        ["$app: the project's folder name"],
      );
      // No remote: there is no repository whose name could be public.
      expect(found(title, words: [LeakWord(LeakKind.projectName, 'myapp')]), [
        "$app: the project's folder name",
      ]);
    });

    group('is suggested by the message', () {
      String next(String text, {List<LeakWord>? words, bool public = false}) =>
          PathLeakException(
            checkPartLeaks(
              [
                one(app, text, Producer.appSnapshot),
                one(
                  'Info.plist',
                  writePlist({'NSCameraUsageDescription': text}),
                  Producer.infoPlist,
                ),
              ],
              words ?? remote,
              publicRepositoryName: public,
            ),
          ).next;
      final suggestion = contains('public_repository_name: true');

      test('when the name as a word is all that was found', () {
        expect(next('Welcome to MyApp'), suggestion);
        expect(
          next(
            'Welcome to MyApp',
            words: [...remote, LeakWord(LeakKind.projectName, 'myapp')],
          ),
          suggestion,
        );
      });

      test('and not when it would leave something', () {
        for (final (text, words) in [
          ('Welcome to MyApp, company/myapp', remote),
          ('company/myapp', remote),
          ('Welcome to MyApp, /home/me/x', remote),
          (
            'Welcome to MyApp',
            [...remote, LeakWord(LeakKind.projectName, 'welcome')],
          ),
          (
            'Welcome to MyApp',
            [...remote, LeakWord(LeakKind.listedWord, 'welcome')],
          ),
          ('Welcome', [LeakWord(LeakKind.projectName, 'welcome')]),
        ]) {
          expect(next(text, words: words), isNot(suggestion), reason: text);
        }
      });

      test('and not when it is on: then the message says what it covers', () {
        final said = next('company/myapp', public: true);
        expect(said, isNot(suggestion));
        expect(
          said,
          contains('public_repository_name covers the name on its own'),
        );
        expect(said, contains('take it out'));
      });
    });
  });

  group('the build manifest', () {
    test('is text that reads back as itself', () {
      final manifest = assembleApp(
        parts: sample(),
        ipa: ipa,
        info: {'wincode_commit': 'abc', 'flutter': '3.47.5'},
      );
      final text = manifest.toJson();
      final again = BuildManifest.parse(text);
      expect(again.toJson(), text);
      expect(again.app, 'Runner.app');
      expect(again.info, {'flutter': '3.47.5', 'wincode_commit': 'abc'});
      expect(
        text.indexOf('"flutter"'),
        lessThan(text.indexOf('"wincode_commit"')),
      );
      expect(text, endsWith('}\n'));
    });

    Map<String, Object?> parsedSample() =>
        jsonDecode(assembleApp(parts: sample(), ipa: ipa).toJson())
            as Map<String, Object?>;

    void refuses(void Function(Map<String, Object?> m) change, String reason) {
      final m = parsedSample();
      change(m);
      expect(
        () => BuildManifest.parse(jsonEncode(m)),
        throwsFormatException,
        reason: reason,
      );
    }

    List<Map<String, Object?>> files(Map<String, Object?> m) =>
        (m['files']! as List<Object?>).cast<Map<String, Object?>>();

    test(
      'is refused when a file has no producer, or one that is not known',
      () {
        refuses((m) => files(m).first.remove('producer'), 'no producer');
        refuses(
          (m) => files(m).first['producer'] = 'actoolStandIn',
          'a stand-in',
        );
        refuses((m) => files(m).first['producer'] = '', 'empty');
      },
    );

    test(
      'is refused when a file has no origin, a bad hash or a negative size',
      () {
        refuses((m) => files(m).first.remove('from'), 'no from');
        refuses((m) => files(m).first['from'] = '  ', 'blank from');
        refuses((m) => files(m).first['sha256'] = 'abc', 'short hash');
        refuses((m) => files(m).first['sha256'] = 'G' * 64, 'not hex');
        refuses((m) => files(m).first['size'] = -1, 'negative size');
      },
    );

    test('is refused for another format, a repeated or an unsafe path, or no files', () {
      refuses((m) => m['format'] = 2, 'format');
      refuses((m) => files(m).add(Map.of(files(m).first)), 'twice');
      refuses((m) => files(m).first['path'] = '../x', 'unsafe');
      refuses((m) => m.remove('files'), 'no files');
      refuses((m) => m.remove('info'), 'no info');
      expect(() => BuildManifest.parse('not json'), throwsFormatException);
      expect(() => BuildManifest.parse('[]'), throwsFormatException);
    });

    test('keeps a row that the file gives, and the producer\'s otherwise', () {
      final m = parsedSample();
      files(m).first['row'] = 9;
      files(m).last.remove('row');
      final read = BuildManifest.parse(jsonEncode(m));
      expect(read.files.first.row, 9);
      expect(
        read.files.last.row,
        Producer.values
            .firstWhere((p) => p.name == files(m).last['producer'])
            .row,
      );
    });
  });

  group('verifyIpaAgainstManifest', () {
    late BuildManifest manifest;
    setUp(() => manifest = assembleApp(parts: sample(), ipa: ipa));

    /// An IPA with the sample's files, changed by [change], written by the writer directly.
    File variant(
      void Function(Map<String, Uint8List> files, ZipWriter extra) change,
    ) {
      final source = ZipArchive.open(ipa);
      final files = <String, Uint8List>{
        for (final n in source.names)
          if (!n.endsWith('/')) n: source.read(n),
      };
      source.close();
      final out = File('${temp.path}/variant.ipa');
      final writer = ZipWriter(out);
      change(files, writer);
      for (final e in files.entries) {
        writer.addFile(e.key, e.value);
      }
      writer.close();
      return out;
    }

    ManifestCheck check(File file) {
      final zip = ZipArchive.open(file);
      addTearDown(zip.close);
      return verifyIpaAgainstManifest(zip, manifest);
    }

    test('an IPA the assembler wrote is the manifest, folders aside', () {
      final result = check(ipa);
      expect(result.ok, isTrue);
      expect(result.problems, isEmpty);
    });

    test('a file the manifest does not list has no producer', () {
      final result = check(
        variant((files, _) => files['Payload/Runner.app/Stray.o'] = bytes('o')),
      );
      expect(result.ok, isFalse);
      expect(result.unlisted, ['Stray.o']);
      expect(result.problems, [
        'Stray.o has no producer in the build manifest',
      ]);
    });

    test('an entry outside Payload/<app>/ is unlisted by its whole name', () {
      final result = check(
        variant((files, _) => files['Extra.txt'] = bytes('x')),
      );
      expect(result.unlisted, ['Extra.txt']);
      final inOtherApp = check(
        variant((files, _) => files['Payload/Other.app/Runner'] = bytes('x')),
      );
      expect(inOtherApp.unlisted, ['Payload/Other.app/Runner']);
    });

    test('a file that is gone is reported as missing', () {
      final result = check(
        variant((files, _) => files.remove('Payload/Runner.app/PkgInfo')),
      );
      expect(result.missing, ['PkgInfo']);
      expect(result.unlisted, isEmpty);
    });

    test('a file with other bytes, of the same size or not, is changed', () {
      final same = check(
        variant(
          (files, _) => files['Payload/Runner.app/PkgInfo'] = bytes(
            'APPL????'.replaceFirst('A', 'B'),
          ),
        ),
      );
      expect(same.changed, ['PkgInfo']);
      final longer = check(
        variant(
          (files, _) =>
              files['Payload/Runner.app/PkgInfo'] = bytes('APPL????!'),
        ),
      );
      expect(longer.changed, ['PkgInfo']);
    });

    test('folder entries are not files', () {
      final result = check(
        variant((files, writer) {
          writer.addFolder('Payload/');
          writer.addFolder('Payload/Runner.app/');
          writer.addFolder('Payload/Runner.app/Empty/');
        }),
      );
      expect(result.ok, isTrue);
    });
  });
}

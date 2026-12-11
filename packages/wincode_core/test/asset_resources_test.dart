import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/src/asset_inputs.dart';
import 'package:wincode_core/src/asset_resources.dart';
import 'package:wincode_core/src/plist.dart';

const recipeSha256Golden =
    '698cd797b8e247ae1cae3ea6732a5d9a571a73fe9c9765d245dd7140f4759006';

/// The fixture is the output of `tools/asset-recipe/compile_job.py --write-sample`: what the job writes, made by
/// stand-ins for Apple's tools. It makes the manifest's shape a contract between the Python writer and this reader.
final fixture = Directory('test/fixtures/assets_resources');
final fixtureInputs = 'a' * 64;

Future<Directory> copyOfFixture() async {
  final copy = await Directory.systemTemp.createTemp('wincode-resources-');
  await for (final entity in fixture.list(recursive: true)) {
    final relative = entity.path.substring(fixture.path.length + 1);
    if (entity is File) {
      final target = File('${copy.path}/$relative');
      await target.parent.create(recursive: true);
      await entity.copy(target.path);
    }
  }
  return copy;
}

Future<Map<String, Object?>> manifestOf(Directory dir) async =>
    jsonDecode(await File('${dir.path}/manifest.json').readAsString())
        as Map<String, Object?>;

Future<void> writeManifest(Directory dir, Map<String, Object?> manifest) =>
    File('${dir.path}/manifest.json').writeAsString(jsonEncode(manifest));

void main() {
  group('the manifest of the job', () {
    test('the fixture made by the Python job is read and verified', () async {
      final manifest = await readAssetManifest(fixture);
      expect(manifest.inputsSha256, fixtureInputs);
      expect(manifest.recipeSha256, recipeSha256Golden);
      expect(manifest.files.map((f) => f.path), [
        'app/Assets.car',
        'app/AppIcon60x60@2x.png',
        'app/AppIcon76x76@2x~ipad.png',
        'app/partial-Info.plist',
        'pkg/Assets.car',
      ]);
      await verifyAssetResources(
        fixture,
        manifest,
        expectedInputsSha256: fixtureInputs,
        expectedRecipeSha256: recipeSha256Golden,
      );
    });

    test(
      'refuses output made for other inputs, or with another recipe',
      () async {
        final manifest = await readAssetManifest(fixture);
        await expectLater(
          verifyAssetResources(
            fixture,
            manifest,
            expectedInputsSha256: 'b' * 64,
          ),
          throwsA(
            isA<AssetInputsException>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('made for the inputs $fixtureInputs,'),
                contains('the current inputs are ${'b' * 64}:'),
              ),
            ),
          ),
        );
        await expectLater(
          verifyAssetResources(
            fixture,
            manifest,
            expectedInputsSha256: fixtureInputs,
            expectedRecipeSha256: 'c' * 64,
          ),
          throwsA(isA<AssetInputsException>()),
        );
      },
    );

    group('refuses a file that is not what the manifest says', () {
      late Directory copy;
      setUp(() async => copy = await copyOfFixture());
      tearDown(() => copy.delete(recursive: true));

      Future<void> expectRefused(Pattern reason) async => expectLater(
        verifyAssetResources(
          copy,
          await readAssetManifest(copy),
          expectedInputsSha256: fixtureInputs,
        ),
        throwsA(
          isA<AssetInputsException>().having(
            (e) => e.message,
            'message',
            contains(reason),
          ),
        ),
      );

      test('one byte changed', () async {
        final file = File('${copy.path}/app/Assets.car');
        final bytes = await file.readAsBytes();
        bytes[3] ^= 1;
        await file.writeAsBytes(bytes);
        await expectRefused('SHA-256');
      });

      test('a different size', () async {
        await File('${copy.path}/pkg/Assets.car').writeAsBytes([1, 2, 3]);
        await expectRefused('bytes');
      });

      test('a file that is not there', () async {
        await File('${copy.path}/pkg/Assets.car').delete();
        await expectRefused('not there');
      });
    });

    group('refuses a manifest that is not safe or not whole', () {
      late Directory copy;
      setUp(() async => copy = await copyOfFixture());
      tearDown(() => copy.delete(recursive: true));

      Future<void> expectRefusedAfter(
        void Function(Map<String, Object?> manifest) change,
      ) async {
        final manifest = await manifestOf(copy);
        change(manifest);
        await writeManifest(copy, manifest);
        await expectLater(
          readAssetManifest(copy),
          throwsA(isA<AssetInputsException>()),
        );
      }

      List<Map<String, Object?>> files(Map<String, Object?> m) => [
        for (final f in m['files'] as List) f as Map<String, Object?>,
      ];

      test('a path that leaves the folder', () async {
        await expectRefusedAfter((m) => files(m)[0]['path'] = '../x');
      });

      test('an install path that leaves the app', () async {
        await expectRefusedAfter((m) => files(m)[0]['install'] = '../../x');
      });

      test('an absolute install path', () async {
        await expectRefusedAfter((m) => files(m)[0]['install'] = '/x');
      });

      test('a file listed twice', () async {
        await expectRefusedAfter(
          (m) => files(m)[1]['path'] = files(m)[0]['path'],
        );
      });

      test('two files for one install path', () async {
        await expectRefusedAfter(
          (m) => files(m)[1]['install'] = files(m)[0]['install'],
        );
      });

      test('another format', () async {
        await expectRefusedAfter((m) => m['format'] = 2);
      });

      test('a malformed SHA-256', () async {
        await expectRefusedAfter((m) => files(m)[0]['sha256'] = 'XYZ');
      });

      test('no files', () async {
        await expectRefusedAfter((m) => m['files'] = []);
      });
    });

    test('there is no manifest', () async {
      final empty = await Directory.systemTemp.createTemp('wincode-resources-');
      addTearDown(() => empty.delete(recursive: true));
      await expectLater(
        readAssetManifest(empty),
        throwsA(isA<AssetInputsException>()),
      );
    });
  });

  group('placing the files', () {
    late Directory app;
    setUp(
      () async => app = await Directory.systemTemp.createTemp('wincode-app-'),
    );
    tearDown(() => app.delete(recursive: true));

    test('each file with an install path goes there, byte for byte', () async {
      final manifest = await readAssetManifest(fixture);
      final placed = await placeAssetResources(fixture, manifest, app);
      expect(placed.map((p) => p.install), [
        'Assets.car',
        'AppIcon60x60@2x.png',
        'AppIcon76x76@2x~ipad.png',
        'Pkg_Target.bundle/Assets.car',
      ]);
      expect(placed.map((p) => p.row), [8, 9, 9, 7]);
      expect(placed.every((p) => !p.replaced), isTrue);
      for (final p in placed) {
        final source = manifest.files.firstWhere((f) => f.install == p.install);
        expect(
          File('${app.path}/${p.install}').readAsBytesSync(),
          File('${fixture.path}/${source.path}').readAsBytesSync(),
        );
      }
      expect(File('${app.path}/partial-Info.plist').existsSync(), isFalse);
    });

    test('a file that is already there is replaced, and said so', () async {
      await File('${app.path}/Assets.car')
          .writeAsString('the Xcode-built copy');
      final placed = await placeAssetResources(
        fixture,
        await readAssetManifest(fixture),
        app,
      );
      expect(placed.first.replaced, isTrue);
      expect(placed.skip(1).every((p) => !p.replaced), isTrue);
      expect(
        File('${app.path}/Assets.car').readAsBytesSync(),
        File('${fixture.path}/app/Assets.car').readAsBytesSync(),
      );
    });
  });

  group('the icon keys of the partial Info.plist', () {
    final partial = {
      'CFBundleIcons': {
        'CFBundlePrimaryIcon': {'CFBundleIconName': 'AppIcon'},
      },
    };

    test('equal keys give no difference', () {
      expect(
        iconKeyDifferences(partial, {...partial, 'CFBundleName': 'x'}),
        isEmpty,
      );
    });

    test('a missing key and a different value are reported', () {
      expect(iconKeyDifferences(partial, {'CFBundleName': 'x'}), hasLength(1));
      expect(
        iconKeyDifferences(partial, {
          'CFBundleIcons': {
            'CFBundlePrimaryIcon': {'CFBundleIconName': 'Other'},
          },
        }),
        hasLength(1),
      );
    });
  });

  group('the assembler, with the real hash of real inputs', () {
    late Directory repo;
    late Directory resources;
    late Directory app;
    late Directory scratch;
    late String recipe;

    Future<ProcessResult> git(List<String> args) => Process.run('git', [
      '-c',
      'user.name=Test',
      '-c',
      'user.email=test@example.com',
      '-c',
      'commit.gpgsign=false',
      ...args,
    ], workingDirectory: repo.path);

    Map<String, Object?> inputs() => {
      'format': 1,
      'xcode': {'version': '26.6', 'build': '17F113'},
      'platform': 'iphoneos',
      'minimum_deployment_target': '15.0',
      'target_devices': ['iphone', 'ipad'],
      'catalogs': [
        {
          'name': 'app',
          'kind': 'app',
          'app_icon': 'AppIcon',
          'source': {'repo': 'ios/Runner/Assets.xcassets'},
          'install': 'Assets.car',
        },
      ],
    };

    Future<String> currentHash() async => (await planAssetInputs(
      inputs: AssetInputs.parse(jsonEncode(inputs())),
      recipeJson: recipe,
      repoDir: repo,
      out: await Directory.systemTemp.createTemp('wincode-plan-'),
    )).inputsSha256;

    /// What the job would have written for [hash]: the files and a manifest that names them.
    Future<void> writeResources(String hash, Uint8List partialPlist) async {
      final files = <String, List<int>>{
        'app/Assets.car': utf8.encode('compiled catalog'),
        'app/partial-Info.plist': partialPlist,
      };
      final entries = <Map<String, Object?>>[];
      for (final entry in files.entries) {
        final file = File('${resources.path}/${entry.key}');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(entry.value);
        entries.add({
          'path': entry.key,
          'size': entry.value.length,
          'sha256': sha256.convert(entry.value).toString(),
          'install': entry.key == 'app/Assets.car' ? 'Assets.car' : null,
          'row': entry.key == 'app/Assets.car' ? 8 : null,
        });
      }
      await writeManifest(resources, {
        'format': 1,
        'inputs_sha256': hash,
        'recipe_sha256': recipeSha256Golden,
        'files': entries,
        'warnings': <String>[],
      });
    }

    setUp(() async {
      repo = await Directory.systemTemp.createTemp('wincode-assembler-repo-');
      await git(['init', '-q', '-b', 'main']);
      final catalog = File(
        '${repo.path}/ios/Runner/Assets.xcassets/Contents.json',
      );
      await catalog.parent.create(recursive: true);
      await catalog.writeAsString('{"info":1}\n');
      await git(['add', '-A']);
      await git(['commit', '-q', '-m', 'one']);
      resources = await Directory.systemTemp.createTemp(
        'wincode-assembler-res-',
      );
      app = await Directory.systemTemp.createTemp('wincode-assembler-app-');
      scratch = await Directory.systemTemp.createTemp('wincode-assembler-x-');
      recipe = File('../../tools/asset-recipe/recipe.json').readAsStringSync();
    });

    tearDown(() async {
      for (final d in [repo, resources, app, scratch]) {
        await d.delete(recursive: true);
      }
    });

    Uint8List plist(Object? value) =>
        Uint8List.fromList(utf8.encode(writePlist(value)));

    test('output made for the current inputs is placed, and the icon keys compared', () async {
      final icons = {
        'CFBundleIcons': {
          'CFBundlePrimaryIcon': {'CFBundleIconName': 'AppIcon'},
        },
      };
      await writeResources(await currentHash(), plist(icons));
      final info = File('${scratch.path}/Info.plist')
        ..writeAsBytesSync(plist({'CFBundleName': 'x', ...icons}));
      final assembly = await assembleAssetResources(
        resources: resources,
        expectedInputsSha256: await currentHash(),
        expectedRecipeSha256: recipeSha256Golden,
        appDir: app,
        infoPlist: info,
      );
      expect(
        File('${app.path}/Assets.car').readAsStringSync(),
        'compiled catalog',
      );
      expect(assembly.placed.single.install, 'Assets.car');
      expect(assembly.iconDifferences, isEmpty);
    });

    test('a difference in the icon keys is reported, not hidden', () async {
      await writeResources(
        await currentHash(),
        plist({
          'CFBundleIcons': {
            'CFBundlePrimaryIcon': {'CFBundleIconName': 'AppIcon'},
          },
        }),
      );
      final info = File('${scratch.path}/Info.plist')
        ..writeAsBytesSync(plist({'CFBundleName': 'x'}));
      final assembly = await assembleAssetResources(
        resources: resources,
        expectedInputsSha256: await currentHash(),
        appDir: app,
        infoPlist: info,
      );
      expect(assembly.iconDifferences, hasLength(1));
    });

    test(
      'output made for other inputs is refused, and nothing is placed',
      () async {
        await writeResources(await currentHash(), plist({}));
        await File('${repo.path}/ios/Runner/Assets.xcassets/Contents.json')
            .writeAsString('{"info":2}\n');
        await git(['commit', '-q', '-am', 'the catalog changed']);
        await expectLater(
          assembleAssetResources(
            resources: resources,
            expectedInputsSha256: await currentHash(),
            appDir: app,
          ),
          throwsA(
            isA<AssetInputsException>().having(
              (e) => e.message,
              'message',
              contains('made for the inputs'),
            ),
          ),
        );
        expect(app.listSync(), isEmpty);
      },
    );

    test(
      'a file changed after the job is refused, and nothing is placed',
      () async {
        await writeResources(await currentHash(), plist({}));
        await File('${resources.path}/app/Assets.car')
            .writeAsString('compiled catalg');
        await expectLater(
          assembleAssetResources(
            resources: resources,
            expectedInputsSha256: await currentHash(),
            appDir: app,
          ),
          throwsA(isA<AssetInputsException>()),
        );
        expect(app.listSync(), isEmpty);
      },
    );
  });
}

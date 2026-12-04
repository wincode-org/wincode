import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wincode_core/src/asset_inputs.dart';
import 'package:wincode_core/src/process.dart';

/// `tools/asset-recipe/compile.py --self-test` holds the same value: the two implementations of the recipe's hash
/// must agree, because `plan` (Dart) and `compile` (Python) both name it.
const recipeSha256Golden =
    '698cd797b8e247ae1cae3ea6732a5d9a571a73fe9c9765d245dd7140f4759006';

const commit = '0123456789abcdef0123456789abcdef01234567';

String inputsJson({
  Object? commitValue = commit,
  Map<String, Object?>? extra,
}) => jsonEncode({
  'format': 1,
  'xcode': {'version': '26.6', 'build': '17F113'},
  'platform': 'iphoneos',
  'minimum_deployment_target': '15.0',
  'target_devices': ['iphone', 'ipad'],
  'development_region': 'en',
  'catalogs': [
    {
      'name': 'app',
      'kind': 'app',
      'app_icon': 'AppIcon',
      'source': {'repo': 'ios/Runner/Assets.xcassets'},
      'install': 'Assets.car',
    },
    {
      'name': 'package-one',
      'kind': 'bundle',
      'source': {
        'git': 'https://example.com/owner/package.git',
        'commit': commitValue,
        'path': 'Sources/Target/Media.xcassets',
      },
      'install': 'Package_Target.bundle/Assets.car',
      ...?extra,
    },
  ],
});

Future<ProcessResult> git(Directory dir, List<String> args) =>
    Process.run('git', [
      '-c',
      'user.name=Test',
      '-c',
      'user.email=test@example.com',
      '-c',
      'commit.gpgsign=false',
      ...args,
    ], workingDirectory: dir.path);

Future<Directory> makeRepo(Map<String, String> files) async {
  final dir = await Directory.systemTemp.createTemp('wincode-assets-test-');
  await git(dir, ['init', '-q', '-b', 'main']);
  for (final entry in files.entries) {
    final file = File('${dir.path}/${entry.key}');
    await file.parent.create(recursive: true);
    await file.writeAsString(entry.value);
  }
  await git(dir, ['add', '-A']);
  final result = await git(dir, ['commit', '-q', '-m', 'one']);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return dir;
}

Future<String> head(Directory dir) async =>
    ('${(await git(dir, ['rev-parse', 'HEAD'])).stdout}').trim();

void main() {
  group('the input file', () {
    test('a valid file is read', () {
      final inputs = AssetInputs.parse(inputsJson());
      expect(inputs.xcodeVersion, '26.6');
      expect(inputs.xcodeBuild, '17F113');
      expect(inputs.devices, ['iphone', 'ipad']);
      expect(inputs.catalogs.map((c) => c.name), ['app', 'package-one']);
      expect(inputs.catalogs[1].source.isGit, isTrue);
      expect(inputs.catalogs[0].appIcon, 'AppIcon');
    });

    test('the development region defaults to en', () {
      final map = jsonDecode(inputsJson()) as Map<String, Object?>
        ..remove('development_region');
      expect(AssetInputs.parse(jsonEncode(map)).region, 'en');
    });

    for (final bad in <String, String>{
      'not json': 'nope',
      'a branch name instead of a commit': inputsJson(commitValue: 'main'),
      'a short commit': inputsJson(commitValue: '0123456'),
      'an upper-case commit': inputsJson(commitValue: commit.toUpperCase()),
      'a wrong format': inputsJson().replaceFirst('"format":1', '"format":2'),
      'two names alike': inputsJson().replaceFirst('package-one', 'app'),
      'a path that leaves the root': inputsJson().replaceFirst(
        'Sources/Target/Media.xcassets',
        '../Media.xcassets',
      ),
      'a folder that is not an xcassets': inputsJson().replaceFirst(
        'Sources/Target/Media.xcassets',
        'Sources/Target/Media',
      ),
      'an unknown kind': inputsJson().replaceFirst(
        '"kind":"bundle"',
        '"kind":"x"',
      ),
      'an app without an icon': inputsJson().replaceFirst(
        '"app_icon":"AppIcon",',
        '',
      ),
      'an unknown device': inputsJson().replaceFirst('"ipad"', '"watch"'),
      'a source with both repo and git': inputsJson(extra: null)
          .replaceFirst('"git":', '"repo":"a.xcassets","git":'),
    }.entries) {
      test('refuses ${bad.key}', () {
        expect(
          () => AssetInputs.parse(bad.value),
          throwsA(isA<AssetInputsException>()),
        );
      });
    }
  });

  group('the hash', () {
    test('the recipe of tools/asset-recipe has the value that the Python tool makes', () {
      final recipe = jsonDecode(
        File('../../tools/asset-recipe/recipe.json').readAsStringSync(),
      );
      expect(assetRecipeSha256(recipe), recipeSha256Golden);
    });

    test('the canonical text and its SHA-256 are fixed', () {
      final text = canonicalInputsText(
        AssetInputs.parse(inputsJson()),
        recipeSha256: recipeSha256Golden,
        treeIds: {
          'app': '1111111111111111111111111111111111111111',
          'package-one': '2222222222222222222222222222222222222222',
        },
      );
      expect(
        text,
        'wincode-assets 1\n'
        'xcode 26.6 17F113\n'
        'recipe $recipeSha256Golden\n'
        'platform iphoneos\n'
        'minimum 15.0\n'
        'devices iphone,ipad\n'
        'region en\n'
        'catalog app app AppIcon Assets.car - 1111111111111111111111111111111111111111\n'
        'catalog package-one bundle - Package_Target.bundle/Assets.car - 2222222222222222222222222222222222222222\n',
      );
      expect(assetInputsSha256(text), goldenHash);
    });

    test('a changed tree ID, device order or Xcode build changes the hash', () {
      String hash(String json, {String tree = '2'}) => assetInputsSha256(
        canonicalInputsText(
          AssetInputs.parse(json),
          recipeSha256: recipeSha256Golden,
          treeIds: {'app': '1' * 40, 'package-one': tree * 40},
        ),
      );
      final base = hash(inputsJson());
      expect(hash(inputsJson(), tree: '3'), isNot(base));
      expect(
        hash(
          inputsJson().replaceFirst('["iphone","ipad"]', '["ipad","iphone"]'),
        ),
        isNot(base),
      );
      expect(hash(inputsJson().replaceFirst('17F113', '17F114')), isNot(base));
      expect(hash(inputsJson()), base);
    });
  });

  group('plan', () {
    late Directory app;
    late Directory pkg;
    late Directory out;
    late String recipe;

    setUp(() async {
      app = await makeRepo({
        'ios/Runner/Assets.xcassets/Contents.json': '{"info":1}\n',
        'ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json': '{}\n',
        'ios/Other/readme.txt': 'not a catalog\n',
      });
      pkg = await makeRepo({
        'Sources/Target/Media.xcassets/Contents.json': '{"info":2}\n',
        'Sources/Target/Media.xcassets/Dot.imageset/Contents.json': '{}\n',
      });
      out = await Directory.systemTemp.createTemp('wincode-assets-out-');
      recipe = File('../../tools/asset-recipe/recipe.json').readAsStringSync();
    });

    tearDown(() async {
      for (final d in [app, pkg, out]) {
        await d.delete(recursive: true);
      }
    });

    String json(String packageCommit) => inputsJson(commitValue: packageCommit)
        .replaceFirst(
          'https://example.com/owner/package.git',
          Uri.file(pkg.path).toString(),
        );

    test('fetches each source, takes its tree ID and copies the folder', () async {
      final packageCommit = await head(pkg);
      final plan = await planAssetInputs(
        inputs: AssetInputs.parse(json(packageCommit)),
        recipeJson: recipe,
        repoDir: app,
        out: out,
      );
      final appTree =
          ('${(await git(app, ['rev-parse', 'HEAD:ios/Runner/Assets.xcassets'])).stdout}')
              .trim();
      final pkgTree =
          ('${(await git(pkg, ['rev-parse', 'HEAD:Sources/Target/Media.xcassets'])).stdout}')
              .trim();
      expect(plan.catalogs.map((c) => c.treeId), [appTree, pkgTree]);
      expect(plan.catalogs[0].folder, 'inputs/app/Assets.xcassets');
      expect(plan.catalogs[1].folder, 'inputs/package-one/Media.xcassets');
      expect(
        File(
          '${out.path}/inputs/app/Assets.xcassets/AppIcon.appiconset/Contents.json',
        ).existsSync(),
        isTrue,
      );
      expect(
        File(
          '${out.path}/inputs/package-one/Media.xcassets/Dot.imageset/Contents.json',
        ).readAsStringSync(),
        '{}\n',
      );
      expect(plan.recipeSha256, recipeSha256Golden);
      expect(plan.inputsSha256, assetInputsSha256(plan.canonicalText));
      expect(plan.toJson()['inputs_sha256'], plan.inputsSha256);
      expect(jsonEncode(plan.toJson()), isNot(contains(app.path)));
    });

    test('catalogs of one commit are fetched once', () async {
      await File('${pkg.path}/Sources/Other/More.xcassets/Contents.json')
          .create(recursive: true);
      await git(pkg, ['add', '-A']);
      await git(pkg, ['commit', '-q', '-m', 'a second catalog']);
      final packageCommit = await head(pkg);
      final map = jsonDecode(json(packageCommit)) as Map<String, Object?>;
      final catalogs = map['catalogs'] as List;
      final second = jsonDecode(jsonEncode(catalogs[1])) as Map<String, Object?>
        ..['name'] = 'package-two'
        ..['install'] = 'Other_Target.bundle/Assets.car';
      (second['source'] as Map<String, Object?>)['path'] =
          'Sources/Other/More.xcassets';
      catalogs.add(second);
      var fetches = 0;
      Future<ProcessResult> counting(
        String executable,
        List<String> arguments, {
        String? workingDirectory,
      }) {
        if (arguments.contains('fetch')) fetches++;
        return runProcess(
          executable,
          arguments,
          workingDirectory: workingDirectory,
        );
      }

      final plan = await planAssetInputs(
        inputs: AssetInputs.parse(jsonEncode(map)),
        recipeJson: recipe,
        repoDir: app,
        out: out,
        run: counting,
      );
      expect(plan.catalogs.map((c) => c.catalog.name), [
        'app',
        'package-one',
        'package-two',
      ]);
      expect(fetches, 1);
      expect(plan.catalogs[2].treeId, isNot(plan.catalogs[1].treeId));
    });

    test(
      'the same commits give the same hash, and a changed catalog another',
      () async {
        final packageCommit = await head(pkg);
        Future<String> hashNow() async => (await planAssetInputs(
          inputs: AssetInputs.parse(json(packageCommit)),
          recipeJson: recipe,
          repoDir: app,
          out: await Directory.systemTemp.createTemp('wincode-assets-out-'),
        )).inputsSha256;
        final first = await hashNow();
        expect(await hashNow(), first);
        await File('${app.path}/ios/Runner/Assets.xcassets/Contents.json')
            .writeAsString('{"info":3}\n');
        await git(app, ['commit', '-q', '-am', 'two']);
        expect(await hashNow(), isNot(first));
      },
    );

    test(
      'a file that is changed but not committed does not change the hash',
      () async {
        final packageCommit = await head(pkg);
        Future<String> hashNow() async => (await planAssetInputs(
          inputs: AssetInputs.parse(json(packageCommit)),
          recipeJson: recipe,
          repoDir: app,
          out: await Directory.systemTemp.createTemp('wincode-assets-out-'),
        )).inputsSha256;
        final first = await hashNow();
        await File('${app.path}/ios/Runner/Assets.xcassets/Contents.json')
            .writeAsString('edited\n');
        expect(await hashNow(), first);
      },
    );

    test('stops, before any Mac, when the commit is not there', () async {
      await expectLater(
        planAssetInputs(
          inputs: AssetInputs.parse(json('f' * 40)),
          recipeJson: recipe,
          repoDir: app,
          out: out,
        ),
        throwsA(isA<AssetInputsException>()),
      );
    });

    test('stops when a folder is not in the commit', () async {
      final packageCommit = await head(pkg);
      await expectLater(
        planAssetInputs(
          inputs: AssetInputs.parse(
            json(packageCommit).replaceFirst('Media.xcassets', 'Gone.xcassets'),
          ),
          recipeJson: recipe,
          repoDir: app,
          out: out,
        ),
        throwsA(
          isA<AssetInputsException>().having(
            (e) => e.message,
            'message',
            contains('Gone.xcassets'),
          ),
        ),
      );
    });

    test('stops when the recipe is for another Xcode build', () async {
      final packageCommit = await head(pkg);
      await expectLater(
        planAssetInputs(
          inputs: AssetInputs.parse(
            json(packageCommit).replaceFirst('17F113', '99Z999'),
          ),
          recipeJson: recipe,
          repoDir: app,
          out: out,
        ),
        throwsA(
          isA<AssetInputsException>().having(
            (e) => e.message,
            'message',
            contains('before a Mac starts'),
          ),
        ),
      );
    });
  });
}

const goldenHash =
    'c6f3e4c148280e22c14f8dac455e62c4253c638fafdb52a8813f8dffefc2109a';

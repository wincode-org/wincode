import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wincode_cli/src/build_pc.dart';
import 'package:wincode_cli/src/preflight.dart' show Finding;
import 'package:wincode_cli/wincode_cli.dart';
import 'package:wincode_core/wincode_core.dart'
    show PcBuildFolders, assetRecipeSha256;

/// The word that a stop asks the maintainer for. Whole, since a temporary folder may be under `RUNNER~1`.
final _run = matches(RegExp(r'\bRUN\b'));

/// `wincode build --lane pc` (ADR-0017): the `lane` key, and what the command refuses before it builds anything.
void main() {
  late Directory dir;
  final sep = Platform.pathSeparator;
  setUp(() => dir = Directory.systemTemp.createTempSync('build_pc_'));
  tearDown(() => dir.deleteSync(recursive: true));

  WincodeSettings load(String yaml) {
    final file = File('${dir.path}${sep}wincode.yaml')..writeAsStringSync(yaml);
    return loadSettings(file.path);
  }

  const flat = 'bundle_id: com.example.demo\nteam_id: TEAM000001\n';

  group('lane in wincode.yaml', () {
    test('is mac when absent, and mac or pc when written', () {
      expect(load(flat).apps.single.lane, 'mac');
      expect(load('${flat}lane: pc\n').apps.single.lane, 'pc');
      expect(load('${flat}lane: mac\n').apps.single.lane, 'mac');
    });

    test('may be shared through defaults', () {
      final settings = load(
        'defaults:\n  lane: pc\n'
        'apps:\n  one:\n    bundle_id: com.example.one\n    team_id: TEAM000001\n    credentials: team-one\n',
      );
      expect(settings.app('one')!.lane, 'pc');
    });

    test('anything else is refused', () {
      expect(
        () => load('${flat}lane: linux\n'),
        throwsA(
          isA<WincodeException>()
              .having((e) => e.exitCode, 'exitCode', ExitCode.config)
              .having((e) => e.what, 'what', contains('lane is not mac or pc')),
        ),
      );
    });
  });

  group('catalog_compiler in wincode.yaml', () {
    test('says nothing when absent, and what is written otherwise', () {
      expect(load(flat).apps.single.catalogCompiler, isNull);
      expect(
        load('${flat}catalog_compiler: true\n').apps.single.catalogCompiler,
        isTrue,
      );
      expect(
        load('${flat}catalog_compiler: false\n').apps.single.catalogCompiler,
        isFalse,
      );
    });

    test('may be shared through defaults, and an app may say otherwise', () {
      final settings = load(
        'defaults:\n  team_id: TEAM000001\n  credentials: team-one\n  catalog_compiler: true\n'
        'apps:\n  one:\n    bundle_id: com.example.one\n'
        '  two:\n    bundle_id: com.example.two\n    catalog_compiler: false\n',
      );
      expect(settings.app('one')!.catalogCompiler, isTrue);
      expect(settings.app('two')!.catalogCompiler, isFalse);
    });

    test(
      'anything but true or false is refused, in an app and in defaults',
      () {
        for (final written in ['"true"', 'yes', '1', 'on', '', '[true]']) {
          for (final yaml in [
            '${flat}catalog_compiler: $written\n',
            'defaults:\n  catalog_compiler: $written\n'
                'apps:\n  one:\n    bundle_id: com.example.one\n    team_id: TEAM000001\n    credentials: team-one\n',
          ]) {
            expect(
              () => load(yaml),
              throwsA(
                isA<WincodeException>()
                    .having((e) => e.exitCode, 'exitCode', ExitCode.config)
                    .having(
                      (e) => e.what,
                      'what',
                      contains('catalog_compiler is not true or false'),
                    )
                    .having(
                      (e) => e.next,
                      'next',
                      stringContainsInOrder([
                        'catalog_compiler: false',
                        'turn it off',
                        'catalog_compiler: true',
                        'an image for each size',
                      ]),
                    ),
              ),
              reason: yaml,
            );
          }
        }
      },
    );
  });

  group('public_repository_name in wincode.yaml', () {
    test('is off when absent, and what is written otherwise', () {
      bool on(String key) => load('$flat$key').apps.single.publicRepositoryName;
      expect(on(''), isFalse);
      expect(on('public_repository_name: true\n'), isTrue);
      expect(on('public_repository_name: false\n'), isFalse);
    });

    test('may be shared through defaults, and an app may say otherwise', () {
      final settings = load(
        'defaults:\n  team_id: TEAM000001\n  credentials: team-one\n  public_repository_name: true\n'
        'apps:\n  one:\n    bundle_id: com.example.one\n'
        '  two:\n    bundle_id: com.example.two\n    public_repository_name: false\n',
      );
      expect(settings.app('one')!.publicRepositoryName, isTrue);
      expect(settings.app('two')!.publicRepositoryName, isFalse);
    });

    test('anything but true or false is refused, without repeating it', () {
      for (final written in [
        'my-repository',
        '"true"',
        'yes',
        '1',
        '',
        '[a]',
      ]) {
        for (final yaml in [
          '${flat}public_repository_name: $written\n',
          'defaults:\n  public_repository_name: $written\n'
              'apps:\n  one:\n    bundle_id: com.example.one\n    team_id: TEAM000001\n    credentials: team-one\n',
        ]) {
          expect(
            () => load(yaml),
            throwsA(
              isA<WincodeException>()
                  .having((e) => e.exitCode, 'exitCode', ExitCode.config)
                  .having(
                    (e) => e.what,
                    'what',
                    contains('public_repository_name is not true or false'),
                  )
                  .having(
                    (e) => e.next,
                    'next',
                    contains('write public_repository_name: true'),
                  )
                  .having(
                    (e) => '${e.what} ${e.why} ${e.next}',
                    'the message',
                    isNot(contains('my-repository')),
                  ),
            ),
            reason: yaml,
          );
        }
      }
    });
  });

  test("the pinned recipe hash is tools/asset-recipe/recipe.json's", () {
    final recipe = File('../../tools/asset-recipe/recipe.json')
        .readAsStringSync();
    expect(assetRecipePinnedSha256, assetRecipeSha256(jsonDecode(recipe)));
  });

  group('pcBuildFindings stops before it builds', () {
    Future<List<Finding>> findings(
      String yaml, {
      Map<String, String> environment = const {},
      String? buildNumber,
      bool windows = true,
      int wslExit = 0,
      String wslAnswer = '',
    }) {
      File('${dir.path}${sep}pubspec.yaml')
          .writeAsStringSync('name: demo\nversion: 1.2.3+7\n');
      return pcBuildFindings(
        load(yaml).apps.single,
        buildName: null,
        buildNumber: buildNumber,
        environment: environment,
        progress: StringBuffer(),
        isWindows: windows,
        host: (e, a, {workingDirectory}) async => ProcessResult(0, 1, '', ''),
        wsl: (e, a, {workingDirectory}) async =>
            ProcessResult(0, wslExit, wslAnswer, 'not there'),
      );
    }

    Directory flutter(String version) {
      final root = Directory('${dir.path}${sep}flutter');
      File('${root.path}${sep}bin${sep}cache${sep}flutter.version.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({'frameworkVersion': version}));
      return root;
    }

    void expectStop(List<Finding> found, String what, ExitCode code) {
      expect(found.first.status, 'INFO');
      expect(found.first.what, contains('Xcode and Apple SDKs Agreement'));
      expect(found.last.status, 'FAIL');
      expect(found.last.what, contains(what));
      expect(found.last.problem!.exitCode, code);
    }

    test('on another host than Windows', () async {
      expectStop(
        await findings(flat, windows: false),
        'runs on Windows with WSL2',
        ExitCode.unavailable,
      );
    });

    test('without flutter_version', () async {
      expectStop(await findings(flat), 'no flutter_version', ExitCode.config);
    });

    test('when the Flutter SDK is another release', () async {
      final root = flutter('3.47.7');
      expectStop(
        await findings(
          '${flat}flutter_version: 3.47.5\n',
          environment: {'FLUTTER_ROOT': root.path},
        ),
        'is 3.47.7, and flutter_version is 3.47.5',
        ExitCode.unavailable,
      );
    });

    test('when the build number is auto', () async {
      final root = flutter('3.47.5');
      expectStop(
        await findings(
          '${flat}flutter_version: 3.47.5\n',
          environment: {'FLUTTER_ROOT': root.path},
          buildNumber: 'auto',
        ),
        'the build number auto is not a whole number',
        ExitCode.usage,
      );
    });

    test('when the Flutter SDK has Windows line ends: a store build is not made from it', () async {
      final root = flutter('3.47.5');
      File('${root.path}${sep}LICENSE')
          .writeAsStringSync('Copyright\r\nAll rights reserved.\r\n');
      final found = await findings(
        '${flat}flutter_version: 3.47.5\n',
        environment: {'FLUTTER_ROOT': root.path},
        wslAnswer: '/srv/u\nUbuntu-test\nu\n',
      );
      expectStop(found, 'line endings', ExitCode.failed);
      expect(
        found.last.problem!.next,
        allOf(contains('core.autocrlf=false'), contains('FLUTTER_ROOT')),
      );
    });

    test('when WSL2 does not answer', () async {
      final root = flutter('3.47.5');
      expectStop(
        await findings(
          '${flat}flutter_version: 3.47.5\n',
          environment: {'FLUTTER_ROOT': root.path},
          wslExit: 1,
        ),
        'WSL2 cannot be reached',
        ExitCode.unavailable,
      );
    });
  });

  group('pcBuildFindings with a key of the pure lane', () {
    /// The public sample as a commit of its own, with an image set in its catalog that cannot be read.
    Future<Directory> sample() async {
      final project = Directory('${dir.path}${sep}app');
      final from = Directory('../../samples/plugins_demo');
      for (final name in [
        'ios',
        'packages',
        'pubspec.yaml',
        'wincode-assets.json',
      ]) {
        final entity = FileSystemEntity.isDirectorySync('${from.path}/$name')
            ? Directory('${from.path}/$name').listSync(recursive: true)
            : [File('${from.path}/$name')];
        for (final f in entity.whereType<File>()) {
          final path = f.path.substring(from.path.length + 1);
          f.copySync(
            (File(
              '${project.path}$sep$path',
            )..parent.createSync(recursive: true)).path,
          );
        }
      }
      // In this repository the sample's paths start at the repository's root, and here the sample is the root.
      final assets = File('${project.path}/wincode-assets.json');
      assets.writeAsStringSync(
        assets.readAsStringSync().replaceAll('samples/plugins_demo/', ''),
      );
      final catalog = '${project.path}/ios/Runner/Assets.xcassets';
      File('$catalog/Broken.imageset/Contents.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"images": [],}');
      for (final args in [
        ['init', '-q'],
        ['add', '-A'],
        [
          ...['-c', 'user.name=Test', '-c', 'user.email=test@example.org'],
          ...['-c', 'commit.gpgsign=false', 'commit', '-qm', 'a commit'],
        ],
      ]) {
        final r = await Process.run('git', ['-C', project.path, ...args]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
      }
      return project;
    }

    Future<(List<Finding>, String)> build(String key) async {
      final project = await sample();
      final flutter = Directory('${dir.path}${sep}flutter');
      for (final (path, text) in [
        ('bin/cache/flutter.version.json', '{"frameworkVersion": "3.47.5"}'),
        ('bin/internal/engine.version', '${'e' * 40}\n'),
        ('bin/cache/dart-sdk/version', '3.13.4\n'),
      ]) {
        File('${flutter.path}/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
      }
      final config = File('${project.path}${sep}wincode.yaml')
        ..writeAsStringSync('${flat}flutter_version: 3.47.5\n$key');
      final progress = StringBuffer();
      final findings = await pcBuildFindings(
        loadSettings(config.path).apps.single,
        buildName: '1.0.0',
        buildNumber: '1',
        environment: {
          'FLUTTER_ROOT': flutter.path,
          'USERPROFILE': '${dir.path}${sep}home',
        },
        progress: progress,
        isWindows: true,
        folders: PcBuildFolders(
          windows: Directory('${dir.path}${sep}win'),
          linux: '${dir.path}${sep}linux',
          distribution: '',
        ),
        wsl: (e, a, {workingDirectory}) async =>
            ProcessResult(0, 0, '/srv/u\nUbuntu-test\nu\n', ''),
      );
      return (findings, '$progress');
    }

    test(
      'says a probable mistake at once, and lists it before the stop',
      () async {
        final (found, progress) = await build('catalog_compiler: true\n');
        expect([for (final f in found) f.status], ['INFO', 'WARN', 'FAIL']);
        expect(
          found[1].what,
          allOf(contains('probably a mistake'), contains('Broken.imageset')),
        );
        expect(found[1].check, 'pc-build-catalog');
        expect(progress, contains(found[1].what));
        expect(
          found.last.what,
          contains('out of scope for the catalog compiler'),
        );
        expect(found.last.problem!.next, _run);
      },
    );

    test('reads the catalog without a key too', () async {
      final (found, _) = await build('');
      expect([for (final f in found) f.status], ['INFO', 'WARN', 'FAIL']);
      expect(
        found.last.what,
        contains('out of scope for the catalog compiler'),
      );
    });

    test(
      'is off with catalog_compiler: false: the catalog is not read',
      () async {
        final (found, progress) = await build('catalog_compiler: false\n');
        expect([for (final f in found) f.status], ['INFO', 'FAIL']);
        expect(
          found.last.what,
          startsWith('the store has no result of the asset job'),
        );
        expect('$progress${found.last.what}', isNot(contains('compiler')));
      },
    );

    test('says that public_repository_name is on', () async {
      final (found, _) = await build(
        'catalog_compiler: false\npublic_repository_name: true\n',
      );
      expect([for (final f in found) f.status], ['INFO', 'INFO', 'FAIL']);
      expect(found[1].what, contains('public_repository_name is on'));
    });
  });

  group('wincode build --lane pc', () {
    Future<(int, String, String)> wincode(List<String> args) async {
      File('${dir.path}${sep}wincode.yaml').writeAsStringSync(flat);
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runWincode(
        ['--config', '${dir.path}${sep}wincode.yaml', ...args],
        out,
        err,
        environment: const {},
      );
      return (code, '$out', '$err');
    }

    test('refuses the options of the cloud Mac lane', () async {
      for (final (args, says) in [
        (
          ['build', '--lane', 'pc', '--ref', 'main'],
          '--ref is for the cloud Mac lane',
        ),
        (
          ['build', '--lane', 'pc', '--run', '12'],
          '--run is for the cloud Mac lane',
        ),
        (
          ['--dry-run', 'build', '--lane', 'pc'],
          '--dry-run is for the cloud Mac lane',
        ),
        (
          ['build', '--lane', 'pc', '--events'],
          '--events is not written by --lane pc yet',
        ),
      ]) {
        final (code, _, err) = await wincode(args);
        expect(code, 64, reason: '${args.join(' ')}: $err');
        expect(err, contains(says), reason: args.join(' '));
      }
    });

    test('refuses a lane that does not exist', () async {
      final (code, _, err) = await wincode(['build', '--lane', 'linux']);
      expect(code, 64);
      expect(err, contains('"linux" is not an allowed value'));
    });
  });
}

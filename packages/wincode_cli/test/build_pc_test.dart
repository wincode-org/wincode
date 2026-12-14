import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wincode_cli/src/build_pc.dart';
import 'package:wincode_cli/src/preflight.dart' show Finding;
import 'package:wincode_cli/wincode_cli.dart';
import 'package:wincode_core/wincode_core.dart' show assetRecipeSha256;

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

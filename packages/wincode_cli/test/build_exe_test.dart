@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../tool/build_exe.dart';

Future<void> _git(Directory repository, List<String> arguments) async {
  final r = await Process.run('git', [
    ...['-C', repository.path, '-c', 'user.name=Test'],
    ...['-c', 'user.email=test@example.org', '-c', 'commit.gpgsign=false'],
    ...arguments,
  ]);
  expect(r.exitCode, 0, reason: '${r.stderr}');
}

/// The wincode.exe that tool/build_exe.dart makes, started as a user starts it: as a program of its own, with the
/// environment and the current folder that it is given.
void main() {
  late Directory temp;
  late Directory made;
  late String exe;
  late String commit;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('wincode_exe_');
    made = Directory('${temp.path}\\made');
    // A commit whose manifest is that of release-please's pull request for 0.1.0.
    final release = Directory('${temp.path}\\release')..createSync();
    File('${release.path}\\.release-please-manifest.json')
        .writeAsStringSync('{\n  ".": "0.1.0"\n}\n');
    await _git(release, ['init', '-q']);
    await _git(release, ['add', '.']);
    await _git(release, ['commit', '-qm', 'chore(main): release 0.1.0']);
    commit = await cleanCommit(release);
    await buildExe(
      repository: Directory('../..').absolute,
      into: made,
      version: releasedVersion(release),
      commit: commit,
    );
    exe = '${made.path}\\$exeName';
  });
  tearDownAll(() => temp.deleteSync(recursive: true));

  test(
    'from the commit of release 0.1.0 prints that version and commit',
    () async {
      final text = await Process.run(exe, ['--version']);
      expect(text.exitCode, 0);
      expect('${text.stdout}'.trim(), 'wincode 0.1.0 (commit $commit)');
      final json = await Process.run(exe, ['--version', '--json']);
      expect(jsonDecode('${json.stdout}'), {
        'version': '0.1.0',
        'commit': commit,
      });
    },
  );

  group('the notices beside it', () {
    late String notices;
    setUpAll(
      () => notices = File('${made.path}\\$noticesName').readAsStringSync(),
    );

    test('are the only other file, with winCode\'s licence', () {
      expect(
        {for (final f in made.listSync()) f.path.split('\\').last},
        {exeName, noticesName, 'LICENSE'},
      );
      expect(
        File('${made.path}\\LICENSE').readAsStringSync(),
        File('../../LICENSE').readAsStringSync(),
      );
    });

    test('cover the Dart SDK, LZFSE once, and the packages compiled in', () {
      for (final (what, notice) in [
        ('Dart SDK ', 'Copyright 2012, the Dart project authors.'),
        ('lzfse_encode.dart', 'Copyright (c) 2015-2016, Apple Inc.'),
        ('args ', 'Copyright 2013, the Dart project authors.'),
        ('yaml_edit ', 'Copyright 2020, the Dart project authors.'),
        ('xml ', 'Lukas Renggli'),
        // pointycastle keeps the licences of the code that it ports in a folder of its own.
        ('pointycastle ', 'The Legion of the Bouncy Castle Inc.'),
        ('pointycastle ', 'Apache License'),
      ]) {
        expect(notices, contains(what));
        expect(notices, contains(notice));
      }
      expect(
        'Copyright (c) 2015-2016, Apple Inc.'.allMatches(notices).length,
        1,
      );
    });

    test(
      'leave out what is not compiled in, and name no folder of this PC',
      () {
        expect(notices, isNot(contains('\nlints ')));
        expect(notices, isNot(contains('\ntest ')));
        expect(notices, isNot(contains(Platform.environment['USERPROFILE']!)));
        expect(notices.toLowerCase(), isNot(contains('pub.dev\\')));
      },
    );
  });

  group('keeps the FLUTTER_ROOT that the user set', () {
    late Directory project;
    Directory sdk(String name, String version) {
      final root = Directory('${temp.path}\\$name');
      File('${root.path}\\bin\\cache\\flutter.version.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({'frameworkVersion': version}));
      File('${root.path}\\bin\\flutter.bat')
          .writeAsStringSync('@exit /b 1\r\n');
      return root;
    }

    setUpAll(() {
      project = Directory('${temp.path}\\app')..createSync();
      File('${project.path}\\wincode.yaml').writeAsStringSync(
        'bundle_id: com.example.demo\nteam_id: TEAM000001\nflutter_version: 3.47.5\n',
      );
    });

    // The build stops at the version of the SDK, and names the SDK that it looked at. Only the end of its path is
    // compared: where.exe writes a short name such as RUNNER~1 out in full.
    for (final (where, folder) in [
      ('from the project', () => project),
      ('from another folder', () => made),
    ]) {
      test('started $where, with another Flutter first on PATH', () async {
        final mine = sdk('mine', '9.9.1');
        final onPath = sdk('on-path', '9.9.2');
        Future<String> build(Map<String, String> environment) async {
          final r = await Process.run(
            exe,
            [
              'build',
              '--lane',
              'pc',
              '--config',
              '${project.path}\\wincode.yaml',
            ],
            workingDirectory: folder().path,
            environment: {
              for (final e in Platform.environment.entries)
                if (!const {
                  'FLUTTER_ROOT',
                  'PATH',
                  'CI',
                }.contains(e.key.toUpperCase()))
                  e.key: e.value,
              'PATH': '${onPath.path}\\bin;${Platform.environment['PATH']}',
              ...environment,
            },
            includeParentEnvironment: false,
          );
          return '${r.stdout}${r.stderr}';
        }

        expect(
          await build({'FLUTTER_ROOT': mine.path}),
          contains(r'\mine is 9.9.1,'),
        );
        // Without it, the Flutter on PATH is used: so the one above came from the variable.
        expect(await build({}), contains(r'\on-path is 9.9.2,'));
      });
    }
  });

  test('a checkout with changes is refused: the commit would not say what is in the exe', () async {
    final repository = Directory('${temp.path}\\repository')..createSync();
    final file = File('${repository.path}\\a.txt')..writeAsStringSync('a');
    await _git(repository, ['init', '-q']);
    await _git(repository, ['add', '.']);
    await _git(repository, ['commit', '-qm', 'a']);
    expect(await cleanCommit(repository), matches(RegExp(r'^[0-9a-f]{40}$')));
    file.writeAsStringSync('b');
    await expectLater(
      cleanCommit(repository),
      throwsA(isA<BuildExeException>()),
    );
  });
}

import 'dart:io';

import 'package:test/test.dart';

const _alone = 'WINCODE_TEST_OWN_PROCESS';

/// A test of [file] whose [body] runs with [folder] as the current folder, so that it can use the default
/// `wincode.yaml`. The current folder belongs to the whole process, which the test files share, so the test runs itself
/// again in a process of its own. Windows only, as the paths that it is for.
void testInFolder(
  String name,
  Future<void> Function() body, {
  required String file,
  required Directory Function() folder,
}) => test(
  name,
  () async {
    if (Platform.environment[_alone] == null) {
      final r = await Process.run(
        '${File(Platform.resolvedExecutable).parent.path}\\dart.exe',
        ['test', file, '--plain-name', name],
        environment: {_alone: '1'},
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      return;
    }
    final before = Directory.current;
    Directory.current = folder();
    addTearDown(() => Directory.current = before);
    await body();
  },
  testOn: 'windows',
  timeout: const Timeout(Duration(minutes: 2)),
);

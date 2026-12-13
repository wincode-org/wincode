import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

void main() {
  late Directory temp;
  late String path;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('build_root_');
    path = '${temp.path}/build';
  });
  tearDown(() => temp.deleteSync(recursive: true));

  BuildRootException refusal(void Function() body) {
    try {
      body();
    } on BuildRootException catch (e) {
      return e;
    }
    fail('no BuildRootException');
  }

  test('makes the folder, with the marker, when there is none', () {
    final root = BuildRoot.acquire(path);
    addTearDown(root.release);
    expect(Directory(path).existsSync(), isTrue);
    expect(File('$path/$buildRootMarker').existsSync(), isTrue);
    expect(File('$path/$buildRootLock').existsSync(), isTrue);
    expect(root.path, endsWith('build'));
  });

  test('makes the folders above it too', () {
    final root = BuildRoot.acquire('$path/deeper/still');
    addTearDown(root.release);
    expect(File('$path/deeper/still/$buildRootMarker').existsSync(), isTrue);
  });

  test('empties a folder that has the marker, and keeps the marker', () {
    BuildRoot.acquire(path).release();
    File('$path/a.txt').writeAsStringSync('a');
    Directory('$path/sub/deeper').createSync(recursive: true);
    File('$path/sub/deeper/b.txt').writeAsStringSync('b');
    final root = BuildRoot.acquire(path);
    addTearDown(root.release);
    final left = [
      for (final e in Directory(path).listSync())
        e.path.split(RegExp(r'[\\/]')).last,
    ]..sort();
    expect(left, [buildRootMarker, buildRootLock]..sort());
  });

  test('never empties a folder that has no marker, and touches nothing', () {
    Directory(path).createSync();
    File('$path/precious.txt').writeAsStringSync('keep me');
    final e = refusal(() => BuildRoot.acquire(path));
    expect(e.problem, BuildRootProblem.notOwned);
    expect(e.message, contains(buildRootMarker));
    expect(e.message, contains('will not empty it'));
    expect(File('$path/precious.txt').readAsStringSync(), 'keep me');
    expect(File('$path/$buildRootLock').existsSync(), isFalse);
  });

  test('an empty folder without the marker is not taken either', () {
    Directory(path).createSync();
    expect(
      refusal(() => BuildRoot.acquire(path)).problem,
      BuildRootProblem.notOwned,
    );
  });

  test('a file in the place of the folder is refused', () {
    File(path).writeAsStringSync('x');
    expect(
      refusal(() => BuildRoot.acquire(path)).problem,
      BuildRootProblem.notOwned,
    );
    expect(File(path).readAsStringSync(), 'x');
  });

  test('a link in the place of the folder is refused, and its target kept', () {
    final target = Directory('${temp.path}/elsewhere')..createSync();
    File('${target.path}/$buildRootMarker').writeAsStringSync('');
    File('${target.path}/theirs.txt').writeAsStringSync('theirs');
    try {
      Link(path).createSync(target.path);
    } on FileSystemException {
      markTestSkipped('this account cannot make links');
      return;
    }
    expect(
      refusal(() => BuildRoot.acquire(path)).problem,
      BuildRootProblem.notOwned,
    );
    expect(File('${target.path}/theirs.txt').existsSync(), isTrue);
  });

  test(
    'a second build in the same process is refused until the first lets go',
    () {
      final first = BuildRoot.acquire(path);
      expect(
        refusal(() => BuildRoot.acquire(path)).problem,
        BuildRootProblem.busy,
      );
      first.release();
      BuildRoot.acquire(path).release();
    },
  );

  test('release is safe twice', () {
    final root = BuildRoot.acquire(path);
    root.release();
    root.release();
    BuildRoot.acquire(path).release();
  });

  test(
    'a build in another process holds the folder, and nothing is emptied',
    () async {
      BuildRoot.acquire(path).release();
      final child = await Process.start(Platform.resolvedExecutable, [
        'test/tool/hold_build_root.dart',
        path,
      ]);
      final errors = child.stderr.transform(utf8.decoder).join();
      addTearDown(child.kill);
      final first = await child.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 90));
      expect(first, 'held');

      File('$path/work.txt').writeAsStringSync('the running build\'s file');
      final e = refusal(() => BuildRoot.acquire(path));
      expect(e.problem, BuildRootProblem.busy);
      expect(e.message, contains('another winCode build holds'));
      expect(File('$path/work.txt').existsSync(), isTrue);

      await child.stdin.close();
      expect(await child.exitCode, 0, reason: await errors);
      final again = BuildRoot.acquire(path);
      addTearDown(again.release);
      expect(File('$path/work.txt').existsSync(), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

Directory _temp(String name) {
  final d = Directory.systemTemp.createTempSync(name);
  addTearDown(() {
    if (d.existsSync()) d.deleteSync(recursive: true);
  });
  return d;
}

Future<ProcessResult> _ok(
  String e,
  List<String> a, {
  String? workingDirectory,
}) async => ProcessResult(0, 0, '', '');

const _skipWindows = 'needs sh';

void main() {
  group('PcBuildFolders', () {
    test('a WSL2 path is read through the distribution on Windows, and as it is on Linux', () {
      final windows = PcBuildFolders(
        windows: Directory(r'C:\build'),
        linux: '/var/tmp/build',
        distribution: r'\\wsl.localhost\Ubuntu',
      );
      expect(
        windows.onHost('/var/tmp/build/hooks').path,
        r'\\wsl.localhost\Ubuntu\var\tmp\build\hooks',
      );
      expect(
        toWslPath(windows.onHost('/var/tmp/build/hooks').path),
        '/var/tmp/build/hooks',
      );
      expect(windows.hooks, '/var/tmp/build/hooks');
      final linux = PcBuildFolders(
        windows: Directory('/b/win'),
        linux: '/b/linux',
        distribution: '',
      );
      expect(linux.onHost('/b/linux/fw').path, '/b/linux/fw');
    });
  });

  group('prepareBuildRoot', () {
    test('takes the Windows folder, then prepares the WSL2 one, and gives the folder back on a refusal', () async {
      final base = _temp('pc_root_');
      final folders = PcBuildFolders(
        windows: Directory('${base.path}/win'),
        linux: '/var/tmp/build',
        distribution: '',
      );
      final calls = <List<String>>[];
      final root = await prepareBuildRoot(
        folders,
        run: (e, a, {workingDirectory}) async {
          calls.add([e, ...a]);
          return ProcessResult(0, 0, '', '');
        },
      );
      root.release();
      expect(calls.single.first, 'sh');
      expect(calls.single.last, '/var/tmp/build');
      expect(File('${base.path}/win/$buildRootMarker').existsSync(), isTrue);

      await expectLater(
        prepareBuildRoot(
          folders,
          run: (e, a, {workingDirectory}) async => ProcessResult(0, 3, '', ''),
        ),
        throwsA(
          isA<BuildRootException>()
              .having((e) => e.problem, 'problem', BuildRootProblem.notOwned)
              .having(
                (e) => e.message,
                'message',
                contains('/var/tmp/build in WSL2'),
              ),
        ),
      );
      // The lock was given back: the next build takes the folder.
      (await prepareBuildRoot(folders, run: _ok)).release();
    });

    test('the WSL2 side: makes a missing folder with its marker, empties its own, and refuses another', () async {
      final base = _temp('pc_root_linux_');
      PcBuildFolders folders(String linux) => PcBuildFolders(
        windows: Directory('${base.path}/win-$linux'),
        linux: '${base.path}/$linux',
        distribution: '',
      );

      (await prepareBuildRoot(folders('new'), run: runProcess)).release();
      expect(File('${base.path}/new/$buildRootMarker').existsSync(), isTrue);

      File('${base.path}/new/old.txt').writeAsStringSync('x');
      Directory('${base.path}/new/sub').createSync();
      (await prepareBuildRoot(folders('new'), run: runProcess)).release();
      expect(
        Directory('${base.path}/new')
            .listSync()
            .map((e) => e.path.split('/').last),
        [buildRootMarker],
      );

      Directory('${base.path}/theirs').createSync();
      File('${base.path}/theirs/keep.txt').writeAsStringSync('mine');
      await expectLater(
        prepareBuildRoot(folders('theirs'), run: runProcess),
        throwsA(isA<BuildRootException>()),
      );
      expect(File('${base.path}/theirs/keep.txt').readAsStringSync(), 'mine');

      File('${base.path}/file').writeAsStringSync('a file');
      await expectLater(
        prepareBuildRoot(folders('file'), run: runProcess),
        throwsA(isA<BuildRootException>()),
      );
    }, skip: Platform.isWindows ? _skipWindows : false);
  });

  group('copyCommit', () {
    Future<Directory> repo() async {
      final dir = _temp('pc_repo_');
      Future<void> git(List<String> a) async {
        final r = await Process.run('git', ['-C', dir.path, ...a]);
        if (r.exitCode != 0) throw StateError('${r.stderr}');
      }

      await git(['init', '-q']);
      await git(['config', 'user.email', 'test@example.org']);
      await git(['config', 'user.name', 'Test']);
      await git(['config', 'core.autocrlf', 'false']);
      await git(['config', 'commit.gpgsign', 'false']);
      File('${dir.path}/pubspec.yaml').writeAsStringSync('name: demo\n');
      File('${dir.path}/lib/main.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('void main() {}\n');
      await git(['add', '.']);
      await git(['commit', '-q', '-m', 'one']);
      return dir;
    }

    test('copies the tracked files of the commit and returns it', () async {
      final project = await repo();
      File('${project.path}/notes.txt').writeAsStringSync('untracked');
      final into = Directory('${_temp('pc_copy_').path}/app');
      final commit = await copyCommit(project: project, into: into);
      expect(commit, matches(RegExp(r'^[0-9a-f]{40}$')));
      expect(
        File('${into.path}/lib/main.dart').readAsStringSync(),
        'void main() {}\n',
      );
      expect(File('${into.path}/pubspec.yaml').existsSync(), isTrue);
      expect(File('${into.path}/notes.txt').existsSync(), isFalse);
    });

    test("gives the commit's line ends, whatever git's settings made of them on disk", () async {
      final project = await repo();
      Future<void> git(List<String> a) async {
        final r = await Process.run('git', ['-C', project.path, ...a]);
        if (r.exitCode != 0) throw StateError('${r.stderr}');
      }

      final committed = {
        '.gitattributes': '*.bat text eol=crlf\n',
        'app/assets/notes.txt': 'one\ntwo\n',
        'app/assets/theirs.txt': 'one\r\ntwo\r\n',
        'app/assets/picture.bin': '\x00one\ntwo\n',
        'app/run.bat': 'one\r\ntwo\r\n',
        'app/local.txt': 'one\n',
      };
      committed.forEach(
        (path, text) => File('${project.path}/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(text),
      );
      await git(['add', '.']);
      await git(['commit', '-q', '-m', 'text']);
      // The same commit, checked out again as Git for Windows does by default.
      await git(['config', 'core.autocrlf', 'true']);
      await git(['rm', '-q', '-r', '--cached', '.']);
      await git(['reset', '-q', '--hard']);
      expect(
        File('${project.path}/app/assets/notes.txt').readAsStringSync(),
        'one\r\ntwo\r\n',
      );
      // Git does not report a change in such a file.
      await git(['update-index', '--skip-worktree', 'app/local.txt']);
      File('${project.path}/app/local.txt').writeAsStringSync('mine\n');

      for (final (folder, prefix) in [('', ''), ('/app', 'app/')]) {
        final into = Directory('${_temp('pc_copy_').path}/app');
        await copyCommit(
          project: Directory('${project.path}$folder'),
          into: into,
        );
        for (final MapEntry(key: path, value: text) in committed.entries) {
          if (!path.startsWith(prefix)) continue;
          expect(
            File('${into.path}/${path.substring(prefix.length)}')
                .readAsStringSync(),
            text,
            reason: '$path from "$folder"',
          );
        }
        expect(into.parent.listSync(), hasLength(1));
      }
    });

    test(
      'a tracked file that differs from the commit stops the build',
      () async {
        final project = await repo();
        File('${project.path}/lib/main.dart')
            .writeAsStringSync('void main() { print(1); }\n');
        await expectLater(
          copyCommit(
            project: project,
            into: Directory('${_temp('pc_copy_').path}/app'),
          ),
          throwsA(
            isA<PcBuildException>().having(
              (e) => e.message,
              'message',
              contains('differ from the commit'),
            ),
          ),
        );
      },
    );

    test('copies a folder of a larger repository: only its files, and only its changes count', () async {
      final repository = await repo();
      final project = Directory('${repository.path}/lib');
      File('${repository.path}/pubspec.yaml')
          .writeAsStringSync('name: changed\n');
      final into = Directory('${_temp('pc_copy_').path}/app');
      await copyCommit(project: project, into: into);
      expect(File('${into.path}/main.dart').existsSync(), isTrue);
      expect(File('${into.path}/pubspec.yaml').existsSync(), isFalse);
      File('${project.path}/main.dart')
          .writeAsStringSync('void main() { print(2); }\n');
      await expectLater(
        copyCommit(
          project: project,
          into: Directory('${_temp('pc_copy_').path}/app'),
        ),
        throwsA(isA<PcBuildException>()),
      );
    });

    for (final (what, setup, says) in [
      ('without a repository', <String>[], 'is not in a git repository'),
      ('without a commit', ['init', '-q'], 'has no commit yet'),
    ]) {
      test(
        'a project $what stops the build and says which commands to run',
        () async {
          final folder = _temp('no_commit_');
          if (setup.isNotEmpty) {
            await Process.run('git', ['-C', folder.path, ...setup]);
          }
          await expectLater(
            copyCommit(
              project: folder,
              into: Directory('${_temp('pc_copy_').path}/app'),
            ),
            throwsA(
              isA<PcBuildException>()
                  .having((e) => e.message, 'message', contains(says))
                  .having(
                    (e) => e.next!.split('\n').map((l) => l.trim()),
                    'next',
                    containsAllInOrder([
                      if (setup.isEmpty) 'git init',
                      'git add .',
                      'git commit -m "First commit"',
                    ]),
                  ),
            ),
          );
        },
      );
    }
  });

  test('a package that pub fetched from git with CRLF line ends stops the build, and the stop says how to check it out '
      'again', () async {
    final commit = 'd' * 40;
    final checkout = Directory('${_temp('pc_cache_').path}/git/words-$commit');
    final package = Directory('${checkout.path}/packages/words')
      ..createSync(recursive: true);
    Future<void> git(List<String> a) async {
      final r = await Process.run('git', ['-C', checkout.path, ...a]);
      if (r.exitCode != 0) throw StateError('${r.stderr}');
    }

    File('${package.path}/LICENSE').writeAsStringSync('All\nrights\n');
    // One that the package wants so is no matter.
    File('${checkout.path}/.gitattributes')
        .writeAsStringSync('* text=auto\n*.bat text eol=crlf\n');
    File('${package.path}/run.bat').writeAsStringSync('one\r\n');
    await git(['init', '-q']);
    await git(['config', 'core.autocrlf', 'false']);
    await git(['add', '.']);
    await git([
      ...['-c', 'user.name=Test', '-c', 'user.email=test@example.org'],
      ...['-c', 'commit.gpgsign=false', 'commit', '-q', '-m', 'one'],
    ]);
    final project = _temp('pc_app_');
    void lock(String commit) =>
        File('${project.path}/pubspec.lock')
            .writeAsStringSync('      resolved-ref: "$commit"\n');
    lock(commit);
    Future<void> check() => requireGitPackagesWithLf(project);

    await check(); // Before the first `flutter pub get`.
    File('${project.path}/.dart_tool/package_config.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'configVersion': 2,
          'packages': [
            {
              'name': 'words',
              'rootUri': '${package.uri}',
              'packageUri': 'lib/',
            },
            {'name': 'demo', 'rootUri': '../', 'packageUri': 'lib/'},
          ],
        }),
      );
    await check();

    await git(['config', 'core.autocrlf', 'true']);
    await git(['read-tree', '--empty']);
    await git(['reset', '-q', '--hard']);
    late final PcBuildException stop;
    try {
      await check();
      fail('it did not stop');
    } on PcBuildException catch (e) {
      stop = e;
    }
    expect(
      stop.message,
      allOf(contains('words'), contains('CRLF'), contains('1 file')),
    );

    // A package that the app has moved on from is no matter.
    lock('e' * 40);
    await check();
    lock(commit);

    final commands = [
      for (final line in stop.next!.split('\n'))
        if (line.startsWith('    git ')) line.trim(),
    ];
    expect(commands, isNotEmpty);
    for (final command in commands) {
      final r = await Process.run('git', [
        for (final m in RegExp(
          r'"([^"]*)"|(\S+)',
        ).allMatches(command.substring('git '.length)))
          m[1] ?? m[2]!,
      ]);
      expect(r.exitCode, 0, reason: '$command: ${r.stderr}');
    }
    await check();
    expect(File('${package.path}/LICENSE').readAsStringSync(), 'All\nrights\n');
  });

  group('provideEngineArtifact', () {
    test(
      'records the hash on first use, accepts it after, and stops on another',
      () async {
        final hashes = ArtifactHashes(
          File('${_temp('pc_hashes_').path}/engine-artifacts.json'),
        );
        var hash = 'a' * 64;
        final calls = <List<String>>[];
        Future<String> provide() => provideEngineArtifact(
          engine: 'e' * 40,
          name: 'dart-sdk-linux-x64.zip',
          folder: '/srv/u/.wincode/engines/${'e' * 40}',
          hashes: hashes,
          run: (e, a, {workingDirectory}) async {
            calls.add([e, ...a]);
            return ProcessResult(0, 0, '$hash  ${a.last}\n', '');
          },
        );
        expect(
          await provide(),
          '/srv/u/.wincode/engines/${'e' * 40}/dart-sdk-linux-x64.zip',
        );
        expect(
          calls.single,
          contains('$flutterArtifacts/${'e' * 40}/dart-sdk-linux-x64.zip'),
        );
        expect(hashes['${'e' * 40}/dart-sdk-linux-x64.zip'], 'a' * 64);
        await provide();
        hash = 'b' * 64;
        await expectLater(
          provide(),
          throwsA(
            isA<PcBuildException>().having(
              (e) => e.message,
              'message',
              contains('winCode recorded ${'a' * 64}'),
            ),
          ),
        );
        expect(hashes['${'e' * 40}/dart-sdk-linux-x64.zip'], 'a' * 64);
      },
    );

    test('a download that fails stops the build', () async {
      await expectLater(
        provideEngineArtifact(
          engine: 'e' * 40,
          name: 'ios-release/artifacts.zip',
          folder: '/x',
          hashes: ArtifactHashes(File('${_temp('pc_hashes_').path}/h.json')),
          run: (e, a, {workingDirectory}) async =>
              ProcessResult(0, 22, '', 'curl: (22) 404'),
        ),
        throwsA(
          isA<PcBuildException>().having(
            (e) => e.message,
            'message',
            contains('404'),
          ),
        ),
      );
    });

    test('a file that is there is not fetched again', () async {
      final dir = _temp('pc_artifact_');
      File('${dir.path}/x.zip').writeAsStringSync('zip');
      final path = await provideEngineArtifact(
        engine: 'e' * 40,
        name: 'x.zip',
        folder: dir.path,
        hashes: ArtifactHashes(File('${dir.path}/h.json')),
        run: runProcess,
      );
      expect(path, '${dir.path}/x.zip');
      expect(
        ArtifactHashes(File('${dir.path}/h.json'))['${'e' * 40}/x.zip'],
        sha256.convert(utf8.encode('zip')).toString(),
      );
    }, skip: Platform.isWindows ? _skipWindows : false);
  });

  group('the actool stand-in', () {
    test('answers the version probe, makes the files asked for, compiles nothing, and logs each call', () async {
      final dir = _temp('pc_actool_');
      final tool = File('${dir.path}/actool')
        ..writeAsStringSync(actoolStandIn(log: '${dir.path}/actool.log'));
      final version = await Process.run('sh', [
        tool.path,
        '--version',
        '--output-format',
        'xml1',
      ]);
      expect(version.stdout, contains('<key>com.apple.actool.version</key>'));
      final compile = await Process.run('sh', [
        tool.path,
        '${dir.path}/in/Media.xcassets',
        '--compile',
        '${dir.path}/Intermediates/Pkg_Pkg-b.build/assetcatalog_output/thinned',
        '--output-partial-info-plist',
        '${dir.path}/tmp/partial.plist',
        '--export-dependency-info',
        '${dir.path}/tmp/deps',
        '--generate-swift-asset-symbols',
        '${dir.path}/tmp/symbols.swift',
      ]);
      expect(compile.exitCode, 0);
      expect(
        Directory(
          '${dir.path}/Intermediates/Pkg_Pkg-b.build/assetcatalog_output/thinned',
        ).listSync(),
        isEmpty,
      );
      expect(
        File('${dir.path}/tmp/partial.plist').readAsStringSync(),
        contains('<dict/></plist>'),
      );
      expect(File('${dir.path}/tmp/deps').readAsBytesSync(), [
        0,
        ...utf8.encode('actool-stand-in'),
        0,
      ]);
      expect(
        File('${dir.path}/tmp/symbols.swift').readAsStringSync(),
        contains('No asset symbols'),
      );
      final log = File('${dir.path}/actool.log').readAsStringSync();
      expect(const LineSplitter().convert(log), hasLength(2));
      expect(catalogCompilesOf(log).single.bundle, 'Pkg_Pkg.bundle');
    }, skip: Platform.isWindows ? _skipWindows : false);

    test('the bundle compiles are read from the log: each bundle once, with its catalogs', () {
      const thinned = '/b/Intermediates.noindex/P.build/Release-iphoneos';
      final compiles = catalogCompilesOf(
        '--version --output-format xml1\n'
        '/s/A/Media.xcassets --compile /b/Products/Release-iphoneos --generate-swift-asset-symbols /b/x.swift\n'
        '/s/A/Media.xcassets --compile $thinned/P_A-b.build/assetcatalog_output/thinned --platform iphoneos\n'
        '/s/A/More.xcassets --compile $thinned/P_A-b.build/assetcatalog_output/thinned --platform iphoneos\n'
        '/s/C/Media.xcassets --compile $thinned/P_C-b.build/assetcatalog_output/thinned\n',
      );
      expect(
        [for (final c in compiles) '${c.bundle}: ${c.catalogs.join(' ')}'],
        [
          'P_A.bundle: /s/A/Media.xcassets /s/A/More.xcassets',
          'P_C.bundle: /s/C/Media.xcassets',
        ],
      );
      expect(
        () => catalogCompilesOf('x.xcassets --compile /b/elsewhere\n'),
        throwsA(
          isA<PcBuildException>().having(
            (e) => e.message,
            'message',
            contains('/b/elsewhere'),
          ),
        ),
      );
    });

    test('a catalog with nothing but its Contents.json is empty; one with an entry is not', () {
      final dir = _temp('pc_catalog_');
      final empty = Directory('${dir.path}/Empty.xcassets')..createSync();
      File('${empty.path}/Contents.json').writeAsStringSync('{}');
      expect(isEmptyCatalog(empty), isTrue);
      final full = Directory('${dir.path}/Full.xcassets/Icon.imageset')
        ..createSync(recursive: true);
      File('${full.parent.path}/Contents.json').writeAsStringSync('{}');
      File('${full.path}/Contents.json').writeAsStringSync('{}');
      File('${full.path}/icon.png').writeAsBytesSync([1]);
      expect(isEmptyCatalog(full.parent), isFalse);
    });

    test('a catalog is read at its real path in WSL2, and an empty one needs no file from the job', () async {
      final dir = _temp('pc_real_');
      final empty = Directory('${dir.path}/real/Empty.xcassets')
        ..createSync(recursive: true);
      File('${empty.path}/Contents.json').writeAsStringSync('{}');
      final full = Directory('${dir.path}/real/Full.xcassets/Image.imageset')
        ..createSync(recursive: true);
      File('${full.path}/image.png').writeAsBytesSync([1]);
      // The log names the catalogs through a link (/link/...), which only realpath resolves.
      const log =
          '/link/Empty.xcassets --compile /o/P_E-b.build/assetcatalog_output/thinned\n'
          '/link/Full.xcassets --compile /o/P_F-b.build/assetcatalog_output/thinned\n';
      final asked = <String>[];
      final bundles = await bundlesNeedingCatalogs(
        log,
        run: (e, a, {workingDirectory}) async {
          asked.add(a.last);
          return ProcessResult(
            0,
            0,
            '${a.last.replaceFirst('/link', '/real')}\n',
            '',
          );
        },
        onHost: (path) => Directory('${dir.path}$path'),
      );
      expect(bundles, ['P_F.bundle']);
      expect(asked, ['/link/Empty.xcassets', '/link/Full.xcassets']);
      await expectLater(
        bundlesNeedingCatalogs(
          log,
          run: (e, a, {workingDirectory}) async =>
              ProcessResult(0, 1, '', 'No such file or directory'),
          onHost: (path) => Directory(path),
        ),
        throwsA(
          isA<PcBuildException>().having(
            (e) => e.message,
            'message',
            contains('/link/Empty.xcassets'),
          ),
        ),
      );
    });

    test('every catalog asked for must be delivered by the job', () {
      final manifest = AssetManifest(
        inputsSha256: 'a' * 64,
        recipeSha256: 'b' * 64,
        warnings: const [],
        files: [
          AssetManifestFile(
            path: 'app/Assets.car',
            size: 1,
            sha256: 'c' * 64,
            install: 'Assets.car',
            row: 7,
          ),
          AssetManifestFile(
            path: 'p/Assets.car',
            size: 1,
            sha256: 'd' * 64,
            install: 'A_A.bundle/Assets.car',
            row: 8,
          ),
        ],
      );
      requireCatalogsDelivered(['A_A.bundle'], manifest, appCatalog: true);
      requireCatalogsDelivered([], null);
      expect(
        () => requireCatalogsDelivered(['A_A.bundle', 'C_C.bundle'], manifest),
        throwsA(
          isA<PcBuildException>().having(
            (e) => e.message,
            'message',
            contains('C_C.bundle/Assets.car'),
          ),
        ),
      );
      expect(
        () => requireCatalogsDelivered(['A_A.bundle'], null),
        throwsA(
          isA<PcBuildException>().having(
            (e) => e.message,
            'message',
            contains('no result of the asset job'),
          ),
        ),
      );
    });

    test(
      'says that the catalog compiler makes no package catalog, when it is on',
      () {
        expect(
          () => requireCatalogsDelivered(
            ['C_C.bundle'],
            null,
            catalogCompiler: true,
          ),
          throwsA(
            isA<PcBuildException>()
                .having((e) => e.message, 'message', contains('C_C.bundle'))
                .having(
                  (e) => e.next,
                  'next',
                  "list every package's catalog in wincode-assets.json and run the asset job for it (ADR-0016); the catalog "
                      "compiler makes only the app's own.",
                ),
          ),
        );
      },
    );

    test('says word for word what is missing, with the compiler off', () {
      // Written down before the catalog compiler had a key (ADR-0018, section 3).
      expect(
        () => requireCatalogsDelivered(['C_C.bundle'], null, appCatalog: true),
        throwsA(
          isA<PcBuildException>()
              .having(
                (e) => e.message,
                'message',
                "the build needs compiled catalogs (the app's own catalog (Assets.car), C_C.bundle/Assets.car) and has "
                    'no result of the asset job',
              )
              .having(
                (e) => e.next,
                'next',
                'list every catalog in wincode-assets.json and run the asset job for it (ADR-0016); winCode compiles '
                    'no catalog on the PC.',
              ),
        ),
      );
    });
  });

  group('recorded patches', () {
    const source = '''
import SwiftUI

struct Card: View {
    var body: some View { Text("x") }
}

@available(iOS 17.0, *)
#Preview {
    VStack {
        Card()
    }
}
#if DEBUG
    @available(iOS 16.0, *)
    #Preview {
        Card()
    }
#endif
#Preview {
    Card()
}
''';

    test('a #Preview block below an @available line is removed with it; other text stays', () {
      expect(removePreviewBlocks(source), '''
import SwiftUI

struct Card: View {
    var body: some View { Text("x") }
}

#if DEBUG
#endif
#Preview {
    Card()
}
''');
      expect(
        () => removePreviewBlocks('@available(iOS 17, *)\n#Preview {\n  {\n'),
        throwsFormatException,
      );
    });

    test('the diff of the checkout must have the recorded SHA-256', () async {
      final checkouts = _temp('pc_checkouts_');
      final file = File('${checkouts.path}/pkg/Sources/Card.swift')
        ..createSync(recursive: true)
        ..writeAsStringSync(source);
      final diff = 'diff --git a/Sources/Card.swift b/Sources/Card.swift\n';
      final patch = RecordedPatch(
        package: 'pkg',
        folder: 'Sources',
        what: 'the previews removed',
        diffSha256: sha256.convert(utf8.encode(diff)).toString(),
      );
      final calls = <List<String>>[];
      Future<ProcessResult> run(
        String e,
        List<String> a, {
        String? workingDirectory,
      }) async {
        calls.add([e, ...a]);
        return ProcessResult(0, 0, e == 'git' ? diff : '', '');
      }

      final made = await applyRecordedPatches(
        checkouts: '/scratch/checkouts',
        checkoutsOnHost: checkouts,
        run: run,
        patches: [patch],
      );
      expect(made.single, startsWith('pkg: the previews removed'));
      expect(file.readAsStringSync(), isNot(contains('@available')));
      expect(calls, [
        ['chmod', '-R', 'u+w', '/scratch/checkouts/pkg/Sources'],
        ['git', '-C', '/scratch/checkouts/pkg', 'diff'],
      ]);

      await expectLater(
        applyRecordedPatches(
          checkouts: '/scratch/checkouts',
          checkoutsOnHost: checkouts,
          run: run,
          patches: [
            RecordedPatch(
              package: 'pkg',
              folder: 'Sources',
              what: 'w',
              diffSha256: '0' * 64,
            ),
          ],
        ),
        throwsA(
          isA<PcBuildException>().having(
            (e) => e.message,
            'message',
            contains('the record says ${'0' * 64}'),
          ),
        ),
      );
      expect(
        await applyRecordedPatches(
          checkouts: '/s',
          checkoutsOnHost: checkouts,
          run: run,
          patches: [
            RecordedPatch(
              package: 'other',
              folder: 'Sources',
              what: 'w',
              diffSha256: '0' * 64,
            ),
          ],
        ),
        isEmpty,
      );
    });

    test('the Stripe patch is the one third_party/README.md records', () {
      final readme = File('../../third_party/README.md').readAsStringSync();
      expect(readme, contains(recordedPatches.single.diffSha256));
      expect(readme, contains('stripe-ios-spm'));
    });
  });

  group('pcAssetInputsSha256', () {
    test('takes the tree IDs from the app\'s commit and from fetched commits, and hashes the canonical text', () async {
      final inputs = AssetInputs.parse(
        jsonEncode({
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
              'name': 'pkg',
              'kind': 'bundle',
              'source': {
                'git': 'https://example.org/pkg.git',
                'commit': 'c' * 40,
                'path': 'Res/Media.xcassets',
              },
              'install': 'Pkg_Pkg.bundle/Assets.car',
            },
          ],
        }),
      );
      final wsl = <List<String>>[];
      final hash = await pcAssetInputsSha256(
        inputs: inputs,
        recipeSha256: 'r' * 64,
        repo: Directory('/repo'),
        scratch: '/build/assets',
        run: (e, a, {workingDirectory}) async {
          wsl.add([e, ...a]);
          return ProcessResult(0, 0, '${'2' * 40}\n', '');
        },
        git: (e, a, {workingDirectory}) async =>
            ProcessResult(0, 0, '${'1' * 40}\n', ''),
      );
      expect(
        hash,
        assetInputsSha256(
          canonicalInputsText(
            inputs,
            recipeSha256: 'r' * 64,
            treeIds: {'app': '1' * 40, 'pkg': '2' * 40},
          ),
        ),
      );
      expect(wsl.single.sublist(wsl.single.length - 4), [
        '/build/assets/source-0.git',
        'https://example.org/pkg.git',
        'c' * 40,
        'Res/Media.xcassets',
      ]);
    });
  });
}

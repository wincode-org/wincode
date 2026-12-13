import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';
import 'package:yaml/yaml.dart';

String _hosted(
  String name,
  String version,
  String sha256, {
  String dependency = 'transitive',
}) =>
    '''
  $name:
    dependency: "$dependency"
    description:
      name: $name
      sha256: "$sha256"
      url: "https://pub.dev"
    source: hosted
    version: "$version"
''';

/// An app folder as `flutter pub get` leaves it. Package a has a hook and needs b; c has a hook and nothing uses it; d has
/// a hook and is only a dev dependency; p is a path package. [hooks] are the packages given a `hook/build.dart`.
Directory _app({
  Set<String> hooks = const {'a', 'c', 'd'},
  String pubspec = 'name: demo_app\n',
  Set<String> unlocked = const {},
}) {
  final app = Directory.systemTemp.createTempSync('hooks_app_');
  addTearDown(() => app.deleteSync(recursive: true));
  const names = ['a', 'b', 'c', 'd', 'p'];
  for (final name in names) {
    Directory('${app.path}/pkgs/$name/lib').createSync(recursive: true);
  }
  for (final name in hooks) {
    final root = name == 'demo_app' ? app.path : '${app.path}/pkgs/$name';
    File('$root/hook/build.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('void main(List<String> args) {}\n');
  }
  File('${app.path}/pubspec.yaml').writeAsStringSync(pubspec);
  File('${app.path}/pubspec.lock').writeAsStringSync(
    [
      'packages:\n',
      if (!unlocked.contains('a'))
        _hosted('a', '1.0.0', 'aa11', dependency: 'direct main'),
      if (!unlocked.contains('b')) _hosted('b', '2.0.0', 'bb22'),
      _hosted('c', '1.0.0', 'cc33'),
      _hosted('d', '1.0.0', 'dd44', dependency: 'direct dev'),
      '''
  p:
    dependency: "direct main"
    description:
      path: "pkgs/p"
      relative: true
    source: path
    version: "0.0.1"
sdks:
  dart: ">=3.0.0 <4.0.0"
''',
    ].join(),
  );
  Directory('${app.path}/.dart_tool').createSync();
  File('${app.path}/.dart_tool/package_config.json').writeAsStringSync(
    jsonEncode({
      'configVersion': 2,
      'packages': [
        for (final name in names)
          {
            'name': name,
            'rootUri': '../pkgs/$name',
            'packageUri': 'lib/',
            'languageVersion': '3.0',
          },
        {
          'name': 'demo_app',
          'rootUri': '../',
          'packageUri': 'lib/',
          'languageVersion': '3.0',
        },
      ],
    }),
  );
  File('${app.path}/.dart_tool/package_graph.json').writeAsStringSync(
    jsonEncode({
      'roots': ['demo_app'],
      'packages': [
        {
          'name': 'demo_app',
          'version': '1.0.0',
          'dependencies': ['a', 'p'],
          'devDependencies': ['d'],
        },
        {
          'name': 'a',
          'version': '1.0.0',
          'dependencies': ['b'],
        },
        for (final name in ['b', 'c', 'd', 'p'])
          {'name': name, 'version': '1.0.0', 'dependencies': <String>[]},
      ],
      'configVersion': 1,
    }),
  );
  return app;
}

const _flutterToolsPubspec = '''
name: flutter_tools
dependencies:
  archive: 3.6.1
  file: 7.0.1
  package_config: 2.2.0
  logging: 1.3.0
  hooks_runner: 1.5.0
  hooks: 2.0.2
  code_assets: 1.2.1
  data_assets: 0.20.0
dev_dependencies:
  test: 1.26.0
''';

Directory _flutter({String pubspec = _flutterToolsPubspec}) {
  final root = Directory.systemTemp.createTempSync('hooks_flutter_');
  addTearDown(() => root.deleteSync(recursive: true));
  File('${root.path}/bin/cache/dart-sdk/version')
    ..createSync(recursive: true)
    ..writeAsStringSync('3.13.4\n');
  File('${root.path}/packages/flutter_tools/pubspec.yaml')
    ..createSync(recursive: true)
    ..writeAsStringSync(pubspec);
  return root;
}

/// A [RunProcess] that answers as WSL2 would for a hook run in [folder], and records the calls.
class _FakeRun {
  _FakeRun(this.folder);

  final Directory folder;
  final calls = <List<String>>[];
  final directories = <String?>[];
  String dartVersion =
      'Dart SDK version: 3.13.4 (stable) (Tue Sep 15 01:01:15 2026 -0700) on "linux_x64"';
  String shaOfA = 'aa11';
  String? refusedCall;
  int runnerExitCode = 0;
  String? runnerStdout;

  String get inRun => toWslPath(folder.path);
  String get assetFile =>
      '$inRun/packages/.dart_tool/hooks_runner/shared/a/build/0123456789/liba.dylib';

  Future<ProcessResult> call(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) async {
    calls.add([executable, ...arguments]);
    directories.add(workingDirectory);
    if (arguments.contains('--version')) {
      return ProcessResult(0, 0, dartVersion, '');
    }
    if (arguments.contains('pub') && arguments.last == '$inRun/packages') {
      File('${folder.path}/packages/pubspec.lock').writeAsStringSync(
        'packages:\n${_hosted('a', '1.0.0', shaOfA, dependency: 'direct main')}${_hosted('b', '2.0.0', 'bb22')}',
      );
      File('${folder.path}/packages/.dart_tool/package_config.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'configVersion': 2,
            'packages': [
              for (final (name, version) in [('a', '1.0.0'), ('b', '2.0.0')])
                {
                  'name': name,
                  'rootUri':
                      'file://$inRun/pub-cache/hosted/pub.dev/$name-$version/',
                  'packageUri': 'lib/',
                },
            ],
          }),
        );
    }
    if (arguments.contains('run')) {
      if (refusedCall != null) {
        File('${folder.path}/xcrun.log').writeAsStringSync(
          '$inRun/pub-cache/hosted/pub.dev/a-1.0.0\t$refusedCall\n',
        );
      }
      return ProcessResult(
        0,
        runnerExitCode,
        runnerStdout ??
            'some line\n${jsonEncode({
              'assets': [
                {'id': 'package:a/liba.dylib', 'file': assetFile, 'linkMode': 'bundled'},
              ],
            })}\n',
        'INFO: Running hooks\n',
      );
    }
    return ProcessResult(0, 0, '', '');
  }
}

void main() {
  group('findHookPackages', () {
    test('finds the packages with hooks that the app reaches, and pins what they need from pubspec.lock', () {
      final packages = findHookPackages(_app());
      expect(packages.withHooks, ['a']);
      expect(packages.pins, [
        (name: 'a', version: '1.0.0', url: 'https://pub.dev', sha256: 'aa11'),
        (name: 'b', version: '2.0.0', url: 'https://pub.dev', sha256: 'bb22'),
      ]);
    });

    test('finds none, and reads nothing else, when no package the app reaches has a hook', () {
      final app = _app(hooks: {'c', 'd'});
      File('${app.path}/pubspec.lock').deleteSync();
      final packages = findHookPackages(app);
      expect(packages.withHooks, isEmpty);
      expect(packages.pins, isEmpty);
    });

    test(
      'lists the packages with hooks in the order of package_config.json',
      () {
        final app = _app(hooks: {'a', 'b'});
        expect(findHookPackages(app).withHooks, ['a', 'b']);
      },
    );

    test(
      'refuses a package the hooks need that is not hosted, and names it',
      () {
        expect(
          () => findHookPackages(_app(hooks: {'a', 'p'})),
          throwsA(
            isA<BuildHookException>().having(
              (e) => e.message,
              'message',
              allOf(contains('package:p'), contains('comes from path')),
            ),
          ),
        );
      },
    );

    test("refuses a package the hooks need that pubspec.lock does not list, such as the app's own hook", () {
      expect(
        () => findHookPackages(_app(unlocked: {'b'})),
        throwsA(
          isA<BuildHookException>().having(
            (e) => e.message,
            'message',
            startsWith('package:b '),
          ),
        ),
      );
      expect(
        () => findHookPackages(_app(hooks: {'demo_app'})),
        throwsA(
          isA<BuildHookException>().having(
            (e) => e.message,
            'message',
            startsWith('package:demo_app '),
          ),
        ),
      );
    });

    test('refuses user defines for hooks, which are not passed on yet', () {
      expect(
        () => findHookPackages(
          _app(
            pubspec:
                'name: demo_app\nhooks:\n  user_defines:\n    a:\n      x: 1\n',
          ),
        ),
        throwsA(
          isA<BuildHookException>().having(
            (e) => e.message,
            'message',
            contains('user_defines'),
          ),
        ),
      );
    });
  });

  group('the files of the hook run', () {
    test('the hooks package depends on the packages with hooks and fixes every version and source', () {
      final pubspec =
          loadYaml(hookPackagesPubspec(findHookPackages(_app()))) as Map;
      expect(pubspec['name'], 'wincode_hooks');
      expect(pubspec['dependencies'], {'a': 'any'});
      expect(pubspec['dependency_overrides'], {
        'a': {'hosted': 'https://pub.dev', 'version': '1.0.0'},
        'b': {'hosted': 'https://pub.dev', 'version': '2.0.0'},
      });
    });

    test("the runner's pubspec pins hooks_runner and its companions at flutter_tools' versions", () {
      final pubspec = loadYaml(hooksRunnerPubspec(_flutterToolsPubspec)) as Map;
      expect(pubspec['dependencies'], {
        'code_assets': '1.2.1',
        'file': '7.0.1',
        'hooks_runner': '1.5.0',
        'logging': '1.3.0',
        'package_config': '2.2.0',
        'data_assets': '0.20.0',
        'hooks': '2.0.2',
      });
    });

    test(
      'a Flutter that does not pin the runner to one version is refused',
      () {
        for (final tools in [
          _flutterToolsPubspec.replaceFirst('  hooks_runner: 1.5.0\n', ''),
          _flutterToolsPubspec.replaceFirst(
            'hooks_runner: 1.5.0',
            'hooks_runner: ^1.5.0',
          ),
        ]) {
          expect(
            () => hooksRunnerPubspec(tools),
            throwsA(
              isA<BuildHookException>().having(
                (e) => e.message,
                'message',
                contains('hooks_runner'),
              ),
            ),
          );
        }
        final noDataAssets = loadYaml(
          hooksRunnerPubspec(
            _flutterToolsPubspec.replaceFirst('  data_assets: 0.20.0\n', ''),
          ),
        );
        expect(
          (noDataAssets as Map)['dependencies'],
          isNot(contains('data_assets')),
        );
      },
    );

    test('the wrapper and the shim quote their paths for the shell', () {
      expect(
        hookCompilerWrapper(
          clang: "/opt/it's/clang",
          toolset: '/opt/toolset/bin',
        ),
        contains(
          r"exec '/opt/it'\''s/clang' -B '/opt/toolset/bin' -fuse-ld=lld -Wno-unused-command-line-argument "
          r'"$@"',
        ),
      );
      final shim = xcrunShim(
        sdk: '/opt/sdk/iPhoneOS.sdk',
        log: '/build/hooks/xcrun.log',
      );
      expect(shim, contains("echo '/opt/sdk/iPhoneOS.sdk'"));
      expect(shim, contains(">>'/build/hooks/xcrun.log'"));
    });

    test(
      'the shim answers the SDK path, and logs and refuses any other call',
      () async {
        final dir = Directory.systemTemp.createTempSync('hooks_shim_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final shim = File('${dir.path}/xcrun')
          ..writeAsStringSync(
            xcrunShim(
              sdk: '/opt/sdk/iPhoneOS.sdk',
              log: '${dir.path}/xcrun.log',
            ),
          );
        final answered = await Process.run('sh', [
          shim.path,
          '--show-sdk-path',
          '--sdk',
          'iphoneos',
        ]);
        expect(
          (answered.exitCode, answered.stdout),
          (0, '/opt/sdk/iPhoneOS.sdk\n'),
        );
        expect(File('${dir.path}/xcrun.log').existsSync(), isFalse);
        final refused = await Process.run('sh', [
          shim.path,
          '--sdk',
          'macosx',
          '--show-sdk-path',
        ], workingDirectory: dir.path);
        expect(refused.exitCode, 64);
        expect(
          refused.stderr,
          contains('not: xcrun --sdk macosx --show-sdk-path'),
        );
        expect(
          File('${dir.path}/xcrun.log').readAsStringSync(),
          '${dir.resolveSymbolicLinksSync()}\t--sdk macosx --show-sdk-path\n',
        );
      },
      skip: Platform.isWindows ? 'needs sh' : false,
    );

    test(
      'the wrapper runs clang with the toolset and the arguments it is given',
      () async {
        final dir = Directory.systemTemp.createTempSync('hooks_wrapper_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final wrapper = File('${dir.path}/clang')
          ..writeAsStringSync(
            hookCompilerWrapper(clang: 'echo', toolset: '/opt/toolset/bin'),
          );
        final result = await Process.run('sh', [wrapper.path, '-c', 'a b.c']);
        expect(
          result.stdout,
          '-B /opt/toolset/bin -fuse-ld=lld -Wno-unused-command-line-argument -c a b.c\n',
        );
      },
      skip: Platform.isWindows ? 'needs sh' : false,
    );
  });

  group('runBuildHooks', () {
    late Directory folder;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('hooks_folder_');
      addTearDown(() => folder.deleteSync(recursive: true));
    });

    Future<List<HookCodeAsset>> runWith(
      _FakeRun fake, {
      Directory? app,
      Directory? flutter,
    }) => runBuildHooks(
      app: app ?? _app(),
      flutterRoot: flutter ?? _flutter(),
      folder: folder,
      dart: '/sdk/bin/dart',
      clang: '/toolchain/clang',
      archiver: '/toolchain/llvm-ar',
      darwinSdkBundle: '/sdks/darwin.artifactbundle',
      run: fake.call,
    );

    test('fetches the packages and the runner into the folder, runs the hooks there, and returns their assets', () async {
      final fake = _FakeRun(folder);
      final assets = await runWith(fake);
      final f = fake.inRun;
      expect(fake.calls, [
        ['/sdk/bin/dart', '--version'],
        ['chmod', '+x', '$f/bin/clang', '$f/xcrun/xcrun'],
        [
          'env',
          'PUB_CACHE=$f/pub-cache',
          '/sdk/bin/dart',
          'pub',
          'get',
          '--directory',
          '$f/packages',
        ],
        [
          'env',
          'PUB_CACHE=$f/pub-cache',
          '/sdk/bin/dart',
          'pub',
          'get',
          '--directory',
          '$f/runner',
        ],
        [
          'env',
          'PUB_CACHE=$f/pub-cache',
          '/sdk/bin/dart',
          'run',
          'bin/run_hooks.dart',
          '$f/packages/.dart_tool/package_config.json',
          'wincode_hooks',
          '$f/bin/clang',
          '/sdks/darwin.artifactbundle/toolset/bin/ld64.lld',
          '/toolchain/llvm-ar',
          '$f/xcrun',
          '15',
        ],
      ]);
      expect(fake.directories.last, '${folder.path}/runner');
      expect(assets.single.id, 'package:a/liba.dylib');
      expect(assets.single.linkMode, 'bundled');
      expect(
        assets.single.file.path,
        '${folder.path}/packages/.dart_tool/hooks_runner/shared/a/build/0123456789/liba.dylib',
      );

      expect(
        File('${folder.path}/runner/bin/run_hooks.dart').readAsStringSync(),
        hooksRunnerProgram,
      );
      expect(
        (loadYaml(File('${folder.path}/runner/pubspec.yaml').readAsStringSync())
            as Map)['dependencies']['hooks_runner'],
        '1.5.0',
      );
      expect(
        (loadYaml(
          File('${folder.path}/packages/pubspec.yaml').readAsStringSync(),
        ) as Map)['dependencies'],
        {'a': 'any'},
      );
      expect(
        File('${folder.path}/bin/clang').readAsStringSync(),
        contains(
          "exec '/toolchain/clang' -B '/sdks/darwin.artifactbundle/toolset/bin'",
        ),
      );
      expect(
        File('${folder.path}/xcrun/xcrun').readAsStringSync(),
        allOf(
          contains(
            "echo '/sdks/darwin.artifactbundle/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk'",
          ),
          contains(">>'$f/xcrun.log'"),
        ),
      );
    });

    test('runs nothing when no package has a hook', () async {
      final fake = _FakeRun(folder);
      expect(await runWith(fake, app: _app(hooks: {'c'})), isEmpty);
      expect(fake.calls, isEmpty);
    });

    test(
      "stops before anything else when the Dart is not the app's Flutter's",
      () async {
        final fake = _FakeRun(folder)
          ..dartVersion = 'Dart SDK version: 3.13.5 (stable)';
        await expectLater(
          runWith(fake),
          throwsA(
            isA<BuildHookException>().having(
              (e) => e.message,
              'message',
              "/sdk/bin/dart is Dart 3.13.5, and the app's Flutter uses Dart 3.13.4",
            ),
          ),
        );
        expect(fake.calls, hasLength(1));
      },
    );

    test("stops when a fetched package is not the app's", () async {
      final fake = _FakeRun(folder)..shaOfA = 'ffff';
      await expectLater(
        runWith(fake),
        throwsA(
          isA<BuildHookException>().having(
            (e) => e.message,
            'message',
            startsWith('package:a as fetched'),
          ),
        ),
      );
      expect(fake.calls.where((c) => c.contains('run')), isEmpty);
    });

    test('stops on a call the shim refused, with the package and the call, even when the hooks succeeded', () async {
      final fake = _FakeRun(folder)
        ..refusedCall = '--show-sdk-path --sdk iphonesimulator';
      await expectLater(
        runWith(fake),
        throwsA(
          isA<BuildHookException>().having(
            (e) => e.message,
            'message',
            'The build hook of package:a asked for `xcrun --show-sdk-path --sdk iphonesimulator`, which winCode does not '
                'answer: its xcrun answers only `xcrun --show-sdk-path --sdk iphoneos` (ADR-0010).',
          ),
        ),
      );
    });

    test('stops with the errors of a hook that failed', () async {
      final fake = _FakeRun(folder)
        ..runnerExitCode = 1
        ..runnerStdout =
            '${jsonEncode({
              'errors': ['Building assets for package:a failed.\nbuild.dart returned with exit code: 1.'],
            })}\n';
      await expectLater(
        runWith(fake),
        throwsA(
          isA<BuildHookException>().having(
            (e) => e.message,
            'message',
            'The build hooks failed:\nBuilding assets for package:a failed.\nbuild.dart returned with exit code: 1.',
          ),
        ),
      );
    });

    test('stops with what the runner said when it printed no report', () async {
      final fake = _FakeRun(folder)
        ..runnerExitCode = 255
        ..runnerStdout = '';
      await expectLater(
        runWith(fake),
        throwsA(
          isA<BuildHookException>().having(
            (e) => e.message,
            'message',
            contains('INFO: Running hooks'),
          ),
        ),
      );
    });

    test('stops on an asset that is not in the build folder', () async {
      final fake = _FakeRun(folder)
        ..runnerStdout = jsonEncode({
          'assets': [
            {
              'id': 'package:a/liba.dylib',
              'file': '/elsewhere/liba.dylib',
              'linkMode': 'bundled',
            },
          ],
        });
      await expectLater(
        runWith(fake),
        throwsA(
          isA<BuildHookException>().having(
            (e) => e.message,
            'message',
            contains('not in the build folder'),
          ),
        ),
      );
    });
  });

  group('buildHookFrameworks', () {
    test('makes a framework for each library and gives the framework name of each asset id', () async {
      final dir = Directory.systemTemp.createTempSync('hooks_frameworks_');
      addTearDown(() => dir.deleteSync(recursive: true));
      File dylib(String path) => File('${dir.path}/$path')
        ..createSync(recursive: true)
        ..writeAsBytesSync(_dylib());
      final names = await buildHookFrameworks(
        [
          (
            id: 'package:a/liba.dylib',
            file: dylib('a/liba.dylib'),
            linkMode: 'bundled',
          ),
          (
            id: 'package:b/liba.dylib',
            file: dylib('b/liba.dylib'),
            linkMode: 'bundled',
          ),
        ],
        outDirectory: Directory('${dir.path}/out'),
        objcopy: 'llvm-objcopy',
        run: (e, a, {workingDirectory}) async => ProcessResult(0, 0, '', ''),
      );
      expect(names, {
        'package:a/liba.dylib': 'a',
        'package:b/liba.dylib': 'a1',
      });
      expect(
        File('${dir.path}/out/a1.framework/Info.plist').readAsStringSync(),
        contains('<string>15.0</string>'),
      );
      expect(
        nativeAssetsManifest(names),
        contains('"package:b/liba.dylib":["absolute","a1.framework/a1"]'),
      );
    });

    test('refuses a link mode other than a bundled dynamic library, before making anything', () async {
      final dir = Directory.systemTemp.createTempSync('hooks_frameworks_');
      addTearDown(() => dir.deleteSync(recursive: true));
      await expectLater(
        buildHookFrameworks(
          [
            (
              id: 'package:a/a',
              file: File('${dir.path}/a'),
              linkMode: 'StaticLinking()',
            ),
          ],
          outDirectory: Directory('${dir.path}/out'),
          objcopy: 'llvm-objcopy',
        ),
        throwsA(
          isA<BuildHookException>().having(
            (e) => e.message,
            'message',
            'package:a/a: a hook asked for link mode StaticLinking(); winCode bundles only dynamic libraries '
                '(DynamicLoadingBundled)',
          ),
        ),
      );
      expect(Directory('${dir.path}/out').existsSync(), isFalse);
    });
  });
}

/// A 64-bit Mach-O header with one `LC_ID_DYLIB` that has room for a 64-byte name.
List<int> _dylib() {
  final out = BytesBuilder();
  void u32(int v) =>
      out.add([v & 0xff, v >> 8 & 0xff, v >> 16 & 0xff, v >> 24 & 0xff]);
  for (final v in [0xfeedfacf, 0x0100000c, 0, 6, 1, 24 + 64, 0, 0]) {
    u32(v);
  }
  for (final v in [0xd, 24 + 64, 24, 0, 0, 0]) {
    u32(v);
  }
  out.add(List.filled(64, 0)..setRange(0, 4, utf8.encode('/x/y')));
  return out.takeBytes();
}

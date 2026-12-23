import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

Directory _temp(String name) {
  final d = Directory.systemTemp.createTempSync(name);
  addTearDown(() {
    if (d.existsSync()) d.deleteSync(recursive: true);
  });
  return d;
}

/// The flavored sample's project with a Resources phase of [resources] and a Sources phase of [sources], all files of
/// the `Runner` group.
String _projectWithPhases({
  required List<String> resources,
  required List<String> sources,
}) {
  var text = File(
    'test/fixtures/flavored_sample/ios/Runner.xcodeproj/project.pbxproj',
  ).readAsStringSync();
  final files = [...resources, ...sources];
  String ref(int i) => 'AA${i.toString().padLeft(22, '0')}';
  String build(int i) => 'BB${i.toString().padLeft(22, '0')}';
  text = text.replace(
    '/* Begin PBXFileReference section */\n',
    '/* Begin PBXBuildFile section */\n'
        '${[for (var i = 0; i < files.length; i++) '\t\t${build(i)} = {isa = PBXBuildFile; fileRef = ${ref(i)}; };\n'].join()}'
        '/* End PBXBuildFile section */\n\n'
        '/* Begin PBXFileReference section */\n'
        '${[for (var i = 0; i < files.length; i++) '\t\t${ref(i)} = {isa = PBXFileReference; path = "${files[i]}"; sourceTree = "<group>"; };\n'].join()}',
  );
  text = text.replace(
    '\t\t\t\tA00000000000000000000004 /* Info.plist */,\n',
    '\t\t\t\tA00000000000000000000004 /* Info.plist */,\n'
        '${[for (var i = 0; i < files.length; i++) '\t\t\t\t${ref(i)},\n'].join()}',
  );
  text = text.replace(
    'buildPhases = (\n\t\t\t);',
    'buildPhases = (\n\t\t\t\tCC000000000000000000000001,\n\t\t\t\tCC000000000000000000000002,\n\t\t\t);',
  );
  String phase(String id, String isa, List<int> indexes) =>
      '\t\t$id = {\n\t\t\tisa = $isa;\n\t\t\tfiles = (\n'
      '${[for (final i in indexes) '\t\t\t\t${build(i)},\n'].join()}'
      '\t\t\t);\n\t\t};\n';
  return text.replace(
    '/* Begin PBXProject section */\n',
    '${phase('CC000000000000000000000001', 'PBXResourcesBuildPhase', [for (var i = 0; i < resources.length; i++) i])}'
        '${phase('CC000000000000000000000002', 'PBXSourcesBuildPhase', [for (var i = resources.length; i < files.length; i++) i])}'
        '/* Begin PBXProject section */\n',
  );
}

extension on String {
  String replace(String from, String to) {
    if (!this.contains(from)) throw StateError('the fixture changed: $from');
    return replaceFirst(from, to);
  }
}

/// A project folder: the flavored sample with phases, as a git commit.
Future<Directory> _project({
  List<String> resources = const ['Assets.xcassets', 'AppFrameworkInfo.plist'],
  List<String> sources = const [
    'AppDelegate.swift',
    'GeneratedPluginRegistrant.m',
  ],
  bool inputsFile = true,
}) async {
  final dir = _temp('pc_project_');
  final ios = Directory('${dir.path}/ios');
  for (final f in Directory(
    'test/fixtures/flavored_sample/ios',
  ).listSync(recursive: true).whereType<File>()) {
    final relative = f.path
        .substring('test/fixtures/flavored_sample/ios'.length + 1)
        .replaceAll(r'\', '/');
    File('${ios.path}/$relative')
      ..createSync(recursive: true)
      ..writeAsBytesSync(f.readAsBytesSync());
  }
  File('${ios.path}/Runner.xcodeproj/project.pbxproj').writeAsStringSync(
    _projectWithPhases(resources: resources, sources: sources),
  );
  for (final name in [...resources, ...sources]) {
    if (name.endsWith('.xcassets')) {
      File('${ios.path}/Runner/$name/Contents.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"info":{"version":1,"author":"xcode"}}\n');
    } else {
      File('${ios.path}/Runner/$name').writeAsStringSync('// $name\n');
    }
  }
  File('${dir.path}/pubspec.yaml')
      .writeAsStringSync('name: demo\nversion: 1.0.0+1\n');
  if (inputsFile) {
    File('${dir.path}/wincode-assets.json').writeAsStringSync(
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
        ],
      }),
    );
  }
  for (final args in [
    ['init', '-q'],
    ['add', '.'],
    [
      '-c',
      'user.name=Test',
      '-c',
      'user.email=test@example.org',
      '-c',
      'commit.gpgsign=false',
      'commit',
      '-q',
      '-m',
      'app',
    ],
  ]) {
    final r = await Process.run('git', [
      '-C',
      dir.path,
      '-c',
      'core.autocrlf=false',
      ...args,
    ]);
    if (r.exitCode != 0) throw StateError('${r.stderr}');
  }
  return dir;
}

Directory _flutter() {
  final root = _temp('pc_flutter_');
  File('${root.path}/bin/internal/engine.version')
    ..createSync(recursive: true)
    ..writeAsStringSync('${'e' * 40}\n');
  File('${root.path}/bin/cache/dart-sdk/version')
    ..createSync(recursive: true)
    ..writeAsStringSync('3.13.4\n');
  return root;
}

/// What WSL2 answers: everything succeeds, except `test -x` of the gen_snapshot when [genSnapshot] is false.
class _Wsl {
  _Wsl({this.genSnapshot = true});

  final bool genSnapshot;
  final calls = <List<String>>[];

  Future<ProcessResult> call(
    String e,
    List<String> a, {
    String? workingDirectory,
  }) async {
    calls.add([e, ...a]);
    if (e == 'test') return ProcessResult(0, genSnapshot ? 0 : 1, '', '');
    return ProcessResult(0, 0, '', '');
  }
}

PcBuildRequest _request(
  Directory project,
  _Wsl wsl, {
  Directory? store,
  Directory? flutter,
  void Function(String line)? log,
}) {
  final base = _temp('pc_folders_');
  return PcBuildRequest(
    project: project,
    flutterRoot: flutter ?? _flutter(),
    folders: PcBuildFolders(
      windows: Directory('${base.path}/win'),
      linux: '${base.path}/linux',
      distribution: '',
    ),
    configuration: 'Release-alpha',
    flavor: 'alpha',
    target: 'lib/main.dart',
    buildName: '1.0.0',
    buildNumber: '19',
    bundleId: 'org.example.demo',
    teamId: 'TEAM000000',
    output: Directory('${base.path}/out'),
    wslHome: '/srv/u',
    assetStore: store ?? _temp('pc_store_'),
    recipeSha256: 'r' * 64,
    hashes: ArtifactHashes(File('${base.path}/hashes.json')),
    run: wsl.call,
    log: log,
  );
}

void main() {
  test('the Sources phase is read like the Resources phase', () {
    final settings = resolveBuildSettings(
      iosDir: Directory('test/fixtures/flavored_sample/ios'),
      configuration: 'Release-alpha',
      generated: flutterGeneratedSettings(buildName: '1.0.0', buildNumber: '1'),
    );
    final text = _projectWithPhases(
      resources: ['AppFrameworkInfo.plist'],
      sources: ['AppDelegate.swift', 'GeneratedPluginRegistrant.m'],
    );
    expect(readSourcesPhase(text, settings), [
      'Runner/AppDelegate.swift',
      'Runner/GeneratedPluginRegistrant.m',
    ]);
    expect(
      readResourcesPhase(text, settings).single.path,
      'Runner/AppFrameworkInfo.plist',
    );
  });

  group('buildPcLane stops, before anything is built or emptied,', () {
    test('on a Flutter SDK checked out with Windows line ends', () async {
      final wsl = _Wsl();
      final flutter = _flutter();
      File('${flutter.path}/LICENSE')
          .writeAsStringSync('Copyright\r\nAll rights reserved.\r\n');
      await expectLater(
        buildPcLane(_request(await _project(), wsl, flutter: flutter)),
        throwsA(
          isA<PcBuildException>()
              .having((e) => e.message, 'message', contains('line endings'))
              .having((e) => e.next, 'next', contains('core.autocrlf=false')),
        ),
      );
      expect(wsl.calls, isEmpty);
    });

    test('on a Resources entry with no rule', () async {
      final wsl = _Wsl();
      await expectLater(
        buildPcLane(
          _request(await _project(resources: ['Settings.bundle']), wsl),
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Runner/Settings.bundle'),
          ),
        ),
      );
      expect(wsl.calls, isEmpty);
    });

    test('on a source the pure lane does not build', () async {
      final wsl = _Wsl();
      await expectLater(
        buildPcLane(
          _request(
            await _project(sources: ['AppDelegate.swift', 'Helper.m']),
            wsl,
          ),
        ),
        throwsA(
          isA<PcBuildException>().having(
            (e) => e.message,
            'message',
            contains('Runner/Helper.m'),
          ),
        ),
      );
      expect(wsl.calls, isEmpty);
    });

    test('on an app catalog with no wincode-assets.json', () async {
      final wsl = _Wsl();
      await expectLater(
        buildPcLane(_request(await _project(inputsFile: false), wsl)),
        throwsA(
          isA<PcBuildException>().having(
            (e) => e.message,
            'message',
            contains('no wincode-assets.json'),
          ),
        ),
      );
      expect(wsl.calls, isEmpty);
    });

    test(
      'when winCode has no gen_snapshot for the engine of the app\'s Flutter',
      () async {
        final wsl = _Wsl(genSnapshot: false);
        final request = _request(await _project(), wsl);
        await expectLater(
          buildPcLane(request),
          throwsA(
            isA<PcBuildException>()
                .having(
                  (e) => e.message,
                  'message',
                  contains('no gen_snapshot for engine eeeeeeeeee'),
                )
                .having(
                  (e) => e.next,
                  'next',
                  contains('engine/sync.sh and engine/build.sh'),
                ),
          ),
        );
        expect(wsl.calls, [
          ['test', '-x', '/srv/u/.wincode/engines/${'e' * 40}/gen_snapshot'],
        ]);
        expect(request.folders.windows.existsSync(), isFalse);
      },
    );
  });

  group('with the catalog compiler off, buildPcLane says word for word', () {
    // Written down before the compiler had a key, and never to change with it (ADR-0018, section 3).
    test('that the app has no wincode-assets.json', () async {
      await expectLater(
        buildPcLane(_request(await _project(inputsFile: false), _Wsl())),
        throwsA(
          isA<PcBuildException>()
              .having(
                (e) => e.message,
                'message',
                'the Resources phase lists an asset catalog, and the app has no wincode-assets.json',
              )
              .having(
                (e) => e.next,
                'next',
                'write wincode-assets.json (ADR-0016) and run the asset job for it; winCode compiles no catalog on the '
                    'PC.',
              ),
        ),
      );
    });

    test('that the store has no result', () async {
      final log = <String>[];
      final store = _temp('pc_store_');
      final project = await _project();
      final tree = await Process.run('git', [
        '-C',
        project.path,
        'rev-parse',
        'HEAD:ios/Runner/Assets.xcassets',
      ]);
      final hash = assetInputsSha256(
        canonicalInputsText(
          AssetInputs.parse(
            File('${project.path}/wincode-assets.json').readAsStringSync(),
          ),
          recipeSha256: 'r' * 64,
          treeIds: {'app': '${tree.stdout}'.trim()},
        ),
      );
      await expectLater(
        buildPcLane(_request(project, _Wsl(), store: store, log: log.add)),
        throwsA(
          isA<PcBuildException>()
              .having(
                (e) => e.message,
                'message',
                'the store has no result of the asset job for these catalogs: inputs_sha256 $hash is not in '
                    '${store.path}',
              )
              .having(
                (e) => e.next,
                'next',
                'run the asset job for this commit (ADR-0016; a macOS run, which needs the maintainer\'s word RUN), and '
                    'put its checked result at ${store.path}/$hash.',
              ),
        ),
      );
      expect(
        [for (final line in log) line.substring(line.indexOf(']') + 2)],
        [
          'reading the project',
          startsWith('preparing the build folders '),
          startsWith('copied the tracked files of commit '),
          'hashing the inputs of the catalogs',
        ],
      );
    });
  });

  test('buildPcLane stops when the store has no result of the asset job for the catalogs\' hash', () async {
    final wsl = _Wsl();
    final store = _temp('pc_store_');
    final request = _request(await _project(), wsl, store: store);
    await expectLater(
      buildPcLane(request),
      throwsA(
        isA<PcBuildException>()
            .having(
              (e) => e.message,
              'message',
              allOf(
                contains('no result of the asset job'),
                contains(store.path),
              ),
            )
            .having((e) => e.next, 'next', contains('RUN')),
      ),
    );
    // It got as far as the copy of the commit, and the lock was given back.
    expect(
      File('${request.folders.app.path}/ios/Runner/AppDelegate.swift')
          .existsSync(),
      isTrue,
    );
    BuildRoot.acquire(request.folders.windows.path).release();
  });
}

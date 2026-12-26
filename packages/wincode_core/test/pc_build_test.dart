import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import 'fake_sdk.dart' show writeWslSdk;
import 'icon_sets.dart';
import 'png_builder.dart';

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

final _appFrameworkInfo = writePlist({'CFBundleIdentifier': 'io.flutter.app'});

/// A package's catalog in a repository of its own, as `wincode-assets.json` and a job's result name it.
final _otherRepository = {
  'git': 'https://example.org/other.git',
  'commit': 'c' * 40,
  'path': 'Sources/Media.xcassets',
};

/// The storyboard of the view controller in Flutter's template (3.47.5).
final _mainStoryboard = File('test/fixtures/flutter_launch/Main.storyboard')
    .readAsStringSync()
    .replaceAll('\r\n', '\n');

/// A project folder: the flavored sample with phases, as a git commit. As in every app of Flutter, its target has a
/// `Main.storyboard`: [main], or none when that is null. With [french], it is localised and has that text in French.
Future<Directory> _project({
  String? main = '',
  String? french,
  List<String> resources = const ['Assets.xcassets', 'AppFrameworkInfo.plist'],
  List<String> sources = const [
    'AppDelegate.swift',
    'GeneratedPluginRegistrant.m',
  ],
  bool inputsFile = true,
  List<String> kinds = const ['app'],
  Map<String, Object> catalog = const {},
  Map<String, String> settings = const {},
  String? region,
  String packageType = 'APPL',
  Map<String, String> files = const {},
  PlistMap launch = const {'UILaunchScreen': <String, Object?>{}},
}) async {
  if (main != null) {
    resources = [...resources, 'Main.storyboard'];
    files = {
      ...files,
      'Main.storyboard': main.isEmpty ? _mainStoryboard : main,
    };
  }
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
  var text = _projectWithPhases(resources: resources, sources: sources);
  if (french != null) {
    String file(String id, String path) =>
        '$id = {isa = PBXFileReference; path = "$path"; sourceTree = "<group>"; };';
    text = text.replace(
      '{isa = PBXFileReference; path = "Main.storyboard"; sourceTree = "<group>"; };',
      '{isa = PBXVariantGroup; children = (DD01, DD02, DD03); name = Main.storyboard; sourceTree = "<group>"; };\n'
          '${file('DD01', 'Main.storyboard')}\n${file('DD02', 'fr.lproj/Main.storyboard')}\n'
          '${file('DD03', 'de.lproj/Main.strings')}',
    );
    File('${ios.path}/Runner/fr.lproj/Main.storyboard')
      ..createSync(recursive: true)
      ..writeAsStringSync(french);
  }
  settings.forEach(
    (configuration, lines) => text = text.replaceFirstMapped(
      RegExp(
        '/\\* ${RegExp.escape(configuration)} \\*/ = \\{\\s+isa = XCBuildConfiguration;'
        r'[^{]*buildSettings = \{',
      ),
      (m) => '${m[0]}\n$lines',
    ),
  );
  if (region != null) {
    text = text.replace(
      'isa = PBXProject;',
      'isa = PBXProject;\n\t\t\tdevelopmentRegion = $region;',
    );
  }
  File('${ios.path}/Runner.xcodeproj/project.pbxproj').writeAsStringSync(text);
  for (final name in [...resources, ...sources]) {
    if (name.endsWith('.xcassets')) {
      File('${ios.path}/Runner/$name/Contents.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"info":{"version":1,"author":"xcode"}}\n');
    } else {
      File('${ios.path}/Runner/$name').writeAsStringSync(
        files[name] ??
            (name == 'AppFrameworkInfo.plist'
                ? _appFrameworkInfo
                : '// $name\n'),
      );
    }
  }
  catalog.forEach(
    (path, content) => File('${ios.path}/Runner/Assets.xcassets/$path')
      ..createSync(recursive: true)
      ..writeAsBytesSync(switch (content) {
        List<int>() => content,
        String() => utf8.encode(content),
        _ => utf8.encode(jsonEncode(content)),
      }),
  );
  // What every project that Flutter makes has, and the flavored sample leaves out.
  final info = File('${ios.path}/Runner/Info.plist');
  info.writeAsStringSync(
    writePlist(
      {
        ...parsePlist(info.readAsStringSync())! as PlistMap,
        'CFBundlePackageType': packageType,
        'CFBundleSignature': '????',
        ...launch,
      }..removeWhere((_, value) => value == null),
    ),
  );
  File('${ios.path}/Flutter/AppFrameworkInfo.plist')
      .writeAsStringSync(_appFrameworkInfo);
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
          if (kinds.contains('app'))
            {
              'name': 'app',
              'kind': 'app',
              'app_icon': 'AppIcon',
              'source': {'repo': 'ios/Runner/Assets.xcassets'},
              'install': 'Assets.car',
            },
          if (kinds.contains('bundle'))
            {
              'name': 'pkg',
              'kind': 'bundle',
              'source': {'repo': 'ios/Runner/Assets.xcassets'},
              'install': 'Pkg_Target.bundle/Assets.car',
            },
          if (kinds.contains('other repository'))
            {
              'name': 'other',
              'kind': 'bundle',
              'source': _otherRepository,
              'install': 'Other_Target.bundle/Assets.car',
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
/// With [foreignRoot], the build folder in WSL2 is one that winCode did not make.
class _Wsl {
  _Wsl({this.genSnapshot = true, this.foreignRoot = false});

  final bool genSnapshot;
  final bool foreignRoot;
  final calls = <List<String>>[];

  Future<ProcessResult> call(
    String e,
    List<String> a, {
    String? workingDirectory,
  }) async {
    calls.add([e, ...a]);
    if (e == 'test') return ProcessResult(0, genSnapshot ? 0 : 1, '', '');
    if (foreignRoot && a.last.endsWith('/linux')) {
      return ProcessResult(0, 3, '', '');
    }
    return ProcessResult(0, 0, '', '');
  }
}

PcBuildRequest _request(
  Directory project,
  _Wsl wsl, {
  Directory? store,
  Directory? flutter,
  void Function(String line)? log,
  bool catalogCompiler = false,
  void Function(String line)? warn,
  String? recipe,
  bool sdk = true,
}) {
  final base = _temp('pc_folders_');
  final wslHome = '${base.path}/home';
  if (sdk) writeWslSdk(wslHome);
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
    wslHome: wslHome,
    assetStore: store ?? _temp('pc_store_'),
    recipeSha256: recipe ?? 'r' * 64,
    hashes: ArtifactHashes(File('${base.path}/hashes.json')),
    catalogCompiler: catalogCompiler,
    run: wsl.call,
    log: log,
    warn: warn,
  );
}

/// The build settings of Flutter's app template (3.47.5) that are about catalogs, where it has them.
const _templateSettings = {
  'Release-alpha':
      'ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;',
  'Release-alpha (Runner)': 'ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;',
};

/// The files of the public sample's catalog, which is in scope: an app icon set and a colour set.
final _inScope = {
  for (final file in Directory(
    '../../samples/plugins_demo/ios/Runner/Assets.xcassets',
  ).listSync(recursive: true).whereType<File>())
    file.path.replaceAll(r'\', '/').split('Runner/Assets.xcassets/').last: file
        .readAsBytesSync(),
};

/// The word that a stop asks the maintainer for. Whole, since a temporary folder may be under `RUNNER~1`.
final _run = matches(RegExp(r'\bRUN\b'));

/// What a build said, up to where it stopped.
class _Stop {
  _Stop(this.error, this.warnings, this.log);

  final Object error;

  /// What was said before the stop.
  final List<String> warnings;
  final String log;

  String get message => (error as PcBuildException).message;
  String get next => (error as PcBuildException).next ?? '';

  /// Whether the build went on after its catalogs: the fake WSL2 fails at the next step, the engine's artifacts.
  bool get pastTheCatalogs => message.contains('dart-sdk-linux-x64.zip');
}

/// The git tree ID of the app's catalog in [project].
Future<String> _catalogTree(Directory project) async {
  final tree = await Process.run('git', [
    '-C',
    project.path,
    'rev-parse',
    'HEAD:ios/Runner/Assets.xcassets',
  ]);
  return '${tree.stdout}'.trim();
}

/// The `inputs_sha256` of the catalogs of [project], whose folders are all the app's own catalog.
Future<String> _inputsHash(Directory project, String recipe) async {
  final tree = await _catalogTree(project);
  final inputs = AssetInputs.parse(
    File('${project.path}/wincode-assets.json').readAsStringSync(),
  );
  return assetInputsSha256(
    canonicalInputsText(
      inputs,
      recipeSha256: recipe,
      treeIds: {for (final c in inputs.catalogs) c.name: tree},
    ),
  );
}

/// A store that holds the asset job's result for [project]: the files of the fixture, made by stand-ins for Apple's tools.
Future<Directory> _storeWithResult(Directory project, String recipe) async {
  final store = _temp('pc_store_');
  final hash = await _inputsHash(project, recipe);
  const fixture = 'test/fixtures/assets_resources';
  for (final f in Directory(
    fixture,
  ).listSync(recursive: true).whereType<File>()) {
    final to = File(
      '${store.path}/$hash/${f.path.substring(fixture.length + 1)}',
    )..parent.createSync(recursive: true);
    f.copySync(to.path);
  }
  // The fixture's partial Info.plist is not a property list, and the build reads it.
  final partial = File('${store.path}/$hash/app/partial-Info.plist')
    ..writeAsStringSync(writePlist(const <String, Object?>{}));
  final manifest = File('${store.path}/$hash/manifest.json');
  final json = jsonDecode(manifest.readAsStringSync()) as Map<String, Object?>;
  manifest.writeAsStringSync(
    jsonEncode({
      ...json,
      'inputs_sha256': hash,
      'recipe_sha256': recipe,
      'catalogs': [
        {
          'name': 'other',
          'source': _otherRepository,
          'tree_id': await _catalogTree(project),
        },
      ],
      'files': [
        for (final f in (json['files']! as List).cast<Map<String, Object?>>())
          if (f['path'] == 'app/partial-Info.plist')
            {
              ...f,
              'size': partial.lengthSync(),
              'sha256': '${sha256.convert(partial.readAsBytesSync())}',
            }
          else
            f,
      ],
    }),
  );
  return store;
}

/// Runs a build with the catalog compiler on, or with what [key] says. It always stops, at the latest after the catalogs.
Future<_Stop> _compilerOn(
  Directory project, {
  Directory? store,
  String? recipe,
  bool key = true,
}) async {
  final warnings = <String>[];
  final log = StringBuffer();
  try {
    await buildPcLane(
      _request(
        project,
        _Wsl(),
        store: store,
        recipe: recipe,
        catalogCompiler: key,
        warn: warnings.add,
        log: log.writeln,
      ),
    );
  } on Object catch (e) {
    return _Stop(e, warnings, '$log');
  }
  throw StateError('the fake build cannot finish');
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
          [
            'test',
            '-x',
            '${request.wslHome}/.wincode/engines/${'e' * 40}/gen_snapshot',
          ],
        ]);
        expect(request.folders.windows.existsSync(), isFalse);
      },
    );

    /// What stops a build of [request], and that nothing was made for it.
    Future<Object> stopOf(PcBuildRequest request) async {
      try {
        await buildPcLane(request);
      } on Object catch (e) {
        expect(request.folders.windows.existsSync(), isFalse);
        return e;
      }
      throw StateError('the build did not stop');
    }

    test('on a tracked file that differs from the commit', () async {
      final wsl = _Wsl();
      final project = await _project();
      File('${project.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\nversion: 1.0.0+2\n');
      expect(
        await stopOf(_request(project, wsl)),
        isA<PcBuildException>().having(
          (e) => e.message,
          'message',
          contains('1 tracked file(s) of the app differ from the commit'),
        ),
      );
      expect(wsl.calls, isEmpty);
    });

    test('on a wincode-assets.json that cannot be read', () async {
      final project = await _project();
      File('${project.path}/wincode-assets.json').writeAsStringSync('{}');
      expect(
        await stopOf(_request(project, _Wsl())),
        isA<AssetInputsException>(),
      );
    });

    test('on a build folder in WSL2 that winCode did not make', () async {
      expect(
        await stopOf(_request(await _project(), _Wsl(foreignRoot: true))),
        isA<BuildRootException>().having(
          (e) => e.problem,
          'problem',
          BuildRootProblem.notOwned,
        ),
      );
    });

    test('when WSL2 has no iOS SDK', () async {
      expect(
        await stopOf(_request(await _project(), _Wsl(), sdk: false)),
        isA<PcBuildException>()
            .having(
              (e) => e.message,
              'message',
              contains('the iOS SDK is not in WSL2'),
            )
            .having(
              (e) => e.next,
              'next',
              contains('tools/setup-wsl-toolchain.sh'),
            ),
      );
    });

    test('on an Info.plist that the root files cannot be made from', () async {
      expect(
        await stopOf(_request(await _project(packageType: 'FMWK'), _Wsl())),
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('CFBundlePackageType'),
        ),
      );
    });
  });

  test(
    'checkPcBuild leaves a folder that is not winCode\'s alone, and makes none',
    () async {
      final recipe = 'b' * 64;
      final project = await _project();
      final request = _request(
        project,
        _Wsl(),
        store: await _storeWithResult(project, recipe),
        recipe: recipe,
      );
      await checkPcBuild(request);
      expect(request.folders.windows.existsSync(), isFalse);
      final file = File('${request.folders.windows.path}/theirs.txt')
        ..createSync(recursive: true);
      await expectLater(
        checkPcBuild(request),
        throwsA(isA<BuildRootException>()),
      );
      expect(file.existsSync(), isTrue);
    },
  );

  group('with the catalog compiler off, buildPcLane says word for word', () {
    // Written down before the compiler had a key, and never to change with it (ADR-0018, section 3). It is off only with
    // catalog_compiler: false.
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
      final hash = await _inputsHash(project, 'r' * 64);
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
        ['reading the project'],
      );
    });
  });

  // Both lists, by the maintainer's decision (ADR-0018, section 3).
  for (final (list, icons) in [
    ('Flutter\'s template', flutterIcons),
    ('flutter_launcher_icons', launcherIcons),
  ]) {
    group(
      'with an app icon with an image for each size, as $list has it, buildPcLane',
      () {
        test('makes the catalog itself, with no wincode-assets.json', () async {
          final stop = await _compilerOn(
            await _project(
              inputsFile: false,
              catalog: perSizeSet('AppIcon', null, icons),
              settings: _templateSettings,
            ),
          );
          expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
          expect(
            stop.log,
            contains("the catalog compiler made the app's catalog"),
          );
          expect(stop.warnings, isEmpty);
        });

        test(
          'makes it when the store has the asset job\'s result too',
          () async {
            final recipe = 'b' * 64;
            final project = await _project(
              catalog: perSizeSet('AppIcon', null, icons),
              settings: _templateSettings,
            );
            final stop = await _compilerOn(
              project,
              store: await _storeWithResult(project, recipe),
              recipe: recipe,
            );
            expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
            expect(
              stop.log,
              allOf(
                contains("the catalog compiler made the app's catalog"),
                isNot(contains('the asset job makes')),
              ),
            );
          },
        );

        test('leaves it to the asset job when the key is false', () async {
          final recipe = 'b' * 64;
          final project = await _project(
            catalog: perSizeSet('AppIcon', null, icons),
            settings: _templateSettings,
          );
          final stop = await _compilerOn(
            project,
            store: await _storeWithResult(project, recipe),
            recipe: recipe,
            key: false,
          );
          expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
          expect(
            stop.log,
            allOf(
              contains('hashing the inputs of the catalogs'),
              isNot(contains('catalog compiler')),
            ),
          );
        });
      },
    );
  }

  group('with the catalog compiler on, buildPcLane', () {
    test('makes the app\'s catalog itself when it is in scope, with no wincode-assets.json', () async {
      final stop = await _compilerOn(
        await _project(
          inputsFile: false,
          catalog: _inScope,
          settings: _templateSettings,
          region: 'en',
        ),
      );
      expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
      expect(stop.log, contains("the catalog compiler made the app's catalog"));
      expect(stop.log, isNot(contains('hashing the inputs')));
      expect(stop.warnings, isEmpty);
    });

    test('needs no result of the asset job when that would make only the app\'s catalog', () async {
      final stop = await _compilerOn(
        await _project(
          catalog: _inScope,
          settings: _templateSettings,
          region: 'en',
        ),
      );
      expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
      expect(stop.log, isNot(contains('hashing the inputs')));
    });

    test('still needs the asset job for a package catalog', () async {
      final store = _temp('pc_store_');
      final project = await _project(
        kinds: ['app', 'bundle'],
        catalog: _inScope,
        settings: _templateSettings,
        region: 'en',
      );
      final hash = await _inputsHash(project, 'r' * 64);
      final stop = await _compilerOn(project, store: store);
      expect(
        stop.message,
        'the store has no result of the asset job for these catalogs: inputs_sha256 $hash is not in ${store.path}',
      );
      expect(
        stop.next,
        allOf(
          _run,
          contains('${store.path}/$hash'),
          contains('take its "app" entry out of wincode-assets.json'),
        ),
      );

      // Without that entry there is nothing to say about it.
      final packages = await _compilerOn(
        await _project(
          kinds: ['bundle'],
          catalog: _inScope,
          settings: _templateSettings,
        ),
      );
      expect(packages.message, contains('no result of the asset job'));
      expect(packages.next, isNot(contains('"app" entry')));

      // With the job's result, the build goes on.
      final recipe = 'b' * 64;
      final stored = await _compilerOn(
        project,
        store: await _storeWithResult(project, recipe),
        recipe: recipe,
      );
      expect(stored.pastTheCatalogs, isTrue, reason: stored.message);
      expect(
        stored.log,
        contains("the catalog compiler made the app's catalog"),
      );
    });

    group('gives an out-of-scope catalog to the asset job,', () {
      final dark = {
        ..._inScope,
        'Dark.colorset/Contents.json': '{"colors":[{"idiom":"universal","appearances":[]}],"info":{"author":"xcode","version":1}}',
      };

      test('whole, when the store has its result', () async {
        final recipe = 'b' * 64;
        final project = await _project(
          catalog: dark,
          settings: _templateSettings,
        );
        final stop = await _compilerOn(
          project,
          store: await _storeWithResult(project, recipe),
          recipe: recipe,
        );
        expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
        expect(
          stop.log,
          allOf(
            contains("the asset job makes the app's catalog"),
            contains('Dark.colorset'),
            isNot(contains('the catalog compiler made')),
          ),
        );
      });

      test('and says which run is needed when the store has no result', () async {
        final store = _temp('pc_store_');
        final project = await _project(
          catalog: dark,
          settings: _templateSettings,
        );
        final hash = await _inputsHash(project, 'r' * 64);
        final stop = await _compilerOn(project, store: store);
        expect(
          stop.message,
          stringContainsInOrder([
            "the app's asset catalog is out of scope for the catalog compiler",
            'Dark.colorset',
            'the store has no result of the asset job',
            hash,
            store.path,
          ]),
        );
        expect(
          stop.next,
          allOf(
            startsWith('run the asset job for this commit'),
            _run,
            contains('${store.path}/$hash'),
          ),
        );
      });

      for (final (what, inputsFile, kinds, why) in [
        (
          'no wincode-assets.json',
          false,
          <String>[],
          'has no wincode-assets.json',
        ),
        (
          'only packages in it',
          true,
          ['bundle'],
          'wincode-assets.json lists no catalog of kind "app"',
        ),
      ]) {
        test('and says what to change when the app has $what', () async {
          final stop = await _compilerOn(
            await _project(
              inputsFile: inputsFile,
              kinds: kinds,
              catalog: dark,
              settings: _templateSettings,
            ),
          );
          expect(
            stop.message,
            stringContainsInOrder([
              "the app's asset catalog is out of scope for the catalog compiler",
              'Dark.colorset',
              'no asset job',
              why,
            ]),
          );
          expect(
            stop.next,
            stringContainsInOrder([
              'change what the reason names',
              'docs/formats/assets-car.md',
              'or add the catalog to wincode-assets.json',
              'RUN',
            ]),
          );
        });
      }
    });

    test(
      'says each probable mistake and warning before anything suggests a run',
      () async {
        final broken = {
          ..._inScope,
          'AppIcon.appiconset/Contents.json': jsonEncode({
            'images': [
              {'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'},
            ],
            'info': {'author': 'xcode', 'version': 1},
          }),
          'Broken.imageset/Contents.json': '{"images": [,]}',
          'Logo.imageset/Contents.json': jsonEncode({
            'images': [
              {'idiom': 'universal', 'scale': '1x', 'filename': 'gone.png'},
            ],
            'info': {'author': 'xcode', 'version': 1},
          }),
        }..remove('AppIcon.appiconset/icon-1024.png');
        final said = [
          allOf(
            startsWith("the app's asset catalog: "),
            contains('AppIcon.appiconset'),
          ),
          allOf(startsWith('probably a mistake'), contains('Broken.imageset')),
          allOf(startsWith('probably a mistake'), contains('gone.png')),
        ];
        for (final inputsFile in [true, false]) {
          final stop = await _compilerOn(
            await _project(
              inputsFile: inputsFile,
              catalog: broken,
              settings: _templateSettings,
            ),
          );
          // The stop is the first to speak of a run, and the last thing said.
          expect(stop.next, _run);
          expect(stop.warnings, unorderedMatches(said));
          expect('${stop.warnings} ${stop.log}', isNot(_run));
        }
      },
    );

    test('warns of an app with no icon, and goes on', () async {
      final stop = await _compilerOn(
        await _project(
          inputsFile: false,
          catalog: {
            'AppIcon.appiconset/Contents.json': jsonEncode({
              'images': [
                {'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'},
              ],
              'info': {'author': 'xcode', 'version': 1},
            }),
          },
          settings: _templateSettings,
        ),
      );
      expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
      expect(stop.warnings.single, contains('no icon'));
      expect(stop.log, contains("made the app's catalog: no file"));
    });

    group(
      'reads the settings that apply to the app and its configuration:',
      () {
        const accent =
            'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;';
        Future<_Stop> build(
          Map<String, String> settings, {
          String? region = 'en',
          List<String> resources = const ['Assets.xcassets'],
        }) async => _compilerOn(
          await _project(
            inputsFile: false,
            resources: resources,
            catalog: _inScope,
            settings: settings,
            region: region,
          ),
        );
        Map<String, String> beside(String configuration, String line) => {
          ..._templateSettings,
          configuration: '${_templateSettings[configuration] ?? ''}\n$line',
        };

        for (final (what, settings, region) in [
          ("those of Flutter's template", _templateSettings, 'en'),
          ('no development region', _templateSettings, null),
          ('another development region', _templateSettings, 'fr'),
          (
            'a development region set by the configuration',
            beside('Release-alpha', 'DEVELOPMENT_LANGUAGE = de;'),
            'en',
          ),
          (
            'the iPad alone',
            beside('Release-alpha (Runner)', 'TARGETED_DEVICE_FAMILY = 2;'),
            'en',
          ),
          (
            'a catalog setting of another configuration',
            beside('Release-beta (Runner)', accent),
            'en',
          ),
          (
            'a catalog setting for the Mac',
            beside(
              'Release-alpha (Runner)',
              '"ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME[sdk=macosx*]" = AccentColor;',
            ),
            'en',
          ),
          (
            'every setting about the names of assets in code',
            beside(
              'Release-alpha (Runner)',
              'ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS = YES;\n'
                  'ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOL_FRAMEWORKS = "SwiftUI UIKit";',
            ),
            'en',
          ),
        ]) {
          test('in scope with $what', () async {
            final stop = await build(settings, region: region);
            expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
          });
        }

        for (final (what, settings, region, reason) in [
          (
            "a catalog setting of the app's target",
            beside('Release-alpha (Runner)', accent),
            'en',
            ['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME', '"AccentColor"'],
          ),
          (
            'a catalog setting of the whole project',
            beside('Release-alpha', accent),
            'en',
            ['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME', '"AccentColor"'],
          ),
          (
            'no app icon name',
            {'Release-alpha': _templateSettings['Release-alpha']!},
            'en',
            ['ASSETCATALOG_COMPILER_APPICON_NAME'],
          ),
          (
            'a device beside the iPhone and the iPad',
            beside(
              'Release-alpha (Runner)',
              'TARGETED_DEVICE_FAMILY = "1,2,7";',
            ),
            'en',
            ['target devices', '7'],
          ),
        ]) {
          test('out of scope with $what', () async {
            final stop = await build(settings, region: region);
            expect(
              stop.message,
              stringContainsInOrder([
                'out of scope',
                ...reason,
                'no asset job',
              ]),
            );
          });
        }

        test(
          'no run is suggested when none of two catalogs has the app icon set',
          () async {
            final stop = await _compilerOn(
              await _project(
                inputsFile: false,
                resources: ['Assets.xcassets', 'More.xcassets'],
                settings: _templateSettings,
              ),
            );
            expect(stop.message, contains('"AppIcon"'));
            expect('${stop.message} ${stop.next}', isNot(_run));
          },
        );

        test('a stop with two catalogs says what is wrong in both', () async {
          final stop = await _compilerOn(
            await _project(
              inputsFile: false,
              resources: ['Assets.xcassets', 'More.xcassets'],
              catalog: {
                ..._inScope,
                'Logo.imageset/Contents.json': '{"images": [',
                'Mark.imageset/Contents.json': '{"images": [,]}',
                '../More.xcassets/Sky.colorset/Contents.json': '{',
                '../More.xcassets/Sea.imageset/Contents.json':
                    '{"images": [,]}',
              },
              settings: _templateSettings,
            ),
          );
          expect(
            stop.message,
            stringContainsInOrder([
              '"Logo.imageset/Contents.json"',
              '"Sky.colorset/Contents.json"',
            ]),
          );
          expect(stop.warnings, [
            contains('"Mark.imageset/Contents.json"'),
            contains('"Sea.imageset/Contents.json"'),
          ]);
          expect('restore'.allMatches(stop.next), hasLength(1));
        });

        // The name has to be the same letter for letter, on Windows too.
        for (final (what, more) in [
          ('in a group folder', 'Brand/AppIcon'),
          ('beside one that differs in case', 'AppIcon'),
        ]) {
          test(
            'the app icon set is found in the second catalog, $what',
            () async {
              final stop = await _compilerOn(
                await _project(
                  inputsFile: false,
                  resources: ['Assets.xcassets', 'More.xcassets'],
                  catalog: {
                    for (final MapEntry(:key, :value) in _inScope.entries)
                      if (key.startsWith('AppIcon.appiconset/')) ...{
                        if (more == 'AppIcon')
                          key.replaceFirst('AppIcon', 'appicon'): value,
                        '../More.xcassets/${key.replaceFirst('AppIcon', more)}':
                            value,
                      } else
                        key: value,
                  },
                  settings: _templateSettings,
                ),
              );
              expect(
                stop.message,
                stringContainsInOrder(['out of scope', '2 asset catalogs']),
              );
              expect(stop.warnings, isEmpty);
            },
          );
        }

        test('out of scope with two catalogs', () async {
          final stop = await build(
            _templateSettings,
            resources: ['Assets.xcassets', 'More.xcassets'],
          );
          expect(
            stop.message,
            stringContainsInOrder([
              'out of scope',
              'Runner/Assets.xcassets',
              'Runner/More.xcassets',
            ]),
          );
        });
      },
    );

    test('stops when the catalog is not in the commit', () async {
      final project = await _project(
        inputsFile: false,
        resources: ['Assets.xcassets', 'AppFrameworkInfo.plist'],
        settings: _templateSettings,
      );
      for (final args in [
        ['rm', '-rq', 'ios/Runner/Assets.xcassets'],
        [
          ...['-c', 'user.name=Test', '-c', 'user.email=test@example.org'],
          ...['-c', 'commit.gpgsign=false', 'commit', '-qm', 'no catalog'],
        ],
      ]) {
        final r = await Process.run('git', ['-C', project.path, ...args]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
      }
      final stop = await _compilerOn(project);
      expect(
        stop.message,
        allOf(contains("the app's asset catalog"), contains('cannot be read')),
      );
    });

    test(
      'stops on a catalog that actool refuses too, and suggests no run',
      () async {
        for (final kinds in [
          <String>[],
          ['app'],
        ]) {
          final stop = await _compilerOn(
            await _project(
              inputsFile: kinds.isNotEmpty,
              kinds: kinds,
              settings: _templateSettings,
            ),
          );
          expect(
            stop.message,
            stringContainsInOrder(["the app's asset catalog", '"AppIcon"']),
          );
          expect(
            stop.next,
            stringContainsInOrder(['AppIcon.appiconset', 'actool refuses']),
          );
          expect('${stop.message} ${stop.next}', isNot(_run));
        }
      },
    );

    test('stops on a cut-off or empty Contents.json and on a square icon of a wrong size, and says what to fix', () async {
      for (final (more, problem, fix) in [
        (
          <String, Object>{
            'Logo.imageset/Contents.json': '{"images": [',
            // Out of scope as well, which changes nothing.
            'Font.dataset/Contents.json': '{}',
          },
          '"Logo.imageset/Contents.json"',
          'Contents.json',
        ),
        (
          <String, Object>{
            'Logo.imageset/Contents.json': '',
            // Out of scope as well, which changes nothing.
            'Font.dataset/Contents.json': '{}',
          },
          '"Logo.imageset/Contents.json"',
          'Contents.json',
        ),
        for (final side in [512, 180])
          (
            <String, Object>{
              'AppIcon.appiconset/icon-1024.png': buildPng(
                side,
                side,
                2,
                List.filled(side * side * 3, 9)..[0] = 8,
              ),
            },
            '"AppIcon.appiconset/icon-1024.png"',
            '1024 x 1024',
          ),
      ]) {
        for (final inputsFile in [true, false]) {
          final stop = await _compilerOn(
            await _project(
              inputsFile: inputsFile,
              catalog: {..._inScope, ...more},
              settings: _templateSettings,
            ),
          );
          expect(
            stop.message,
            stringContainsInOrder(["the app's asset catalog", problem]),
          );
          expect(stop.next, stringContainsInOrder([fix, 'actool refuses']));
          expect(
            '${stop.message} ${stop.next} ${stop.warnings} ${stop.log}',
            isNot(_run),
          );
        }
      }
    });

    test('says in the log which app icon set it leaves out', () async {
      final stop = await _compilerOn(
        await _project(
          inputsFile: false,
          catalog: {
            ..._inScope,
            for (final MapEntry(:key, :value) in _inScope.entries)
              if (key.startsWith('AppIcon.appiconset/'))
                key.replaceFirst('AppIcon', 'BrandIcon'): value,
          },
          settings: _templateSettings,
        ),
      );
      expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
      expect(stop.log, contains('"BrandIcon.appiconset" is left out'));
      expect(stop.warnings, isEmpty);
    });
  });

  group('the first step, with the catalogs,', () {
    final recipe = 'b' * 64;
    final dark = {
      ..._inScope,
      'Dark.colorset/Contents.json': '{"colors":[{"idiom":"universal","appearances":[]}],"info":{"author":"xcode","version":1}}',
    };

    /// What the first step says of a project, or null when it says nothing. It makes nothing, and fetches nothing.
    Future<({PcBuildException? stop, List<String> warnings})> check(
      Directory project, {
      Directory? store,
    }) async {
      final warnings = <String>[];
      final wsl = _Wsl();
      final request = _request(
        project,
        wsl,
        store: store,
        recipe: recipe,
        catalogCompiler: true,
        warn: warnings.add,
      );
      PcBuildException? stop;
      try {
        await checkPcBuild(request);
      } on PcBuildException catch (e) {
        stop = e;
      }
      expect(request.folders.windows.existsSync(), isFalse);
      expect('${wsl.calls}', isNot(contains('fetch')));
      return (stop: stop, warnings: warnings);
    }

    Future<Directory> app(
      Map<String, Object> catalog, {
      List<String> kinds = const ['app'],
      bool inputsFile = true,
    }) => _project(
      catalog: catalog,
      kinds: kinds,
      inputsFile: inputsFile,
      settings: _templateSettings,
      region: 'en',
    );

    test(
      'says why the catalog is out of scope when there is no asset job for it',
      () async {
        final (:stop, warnings: _) = await check(
          await app(dark, inputsFile: false),
        );
        expect(
          stop?.message,
          stringContainsInOrder([
            "the app's asset catalog is out of scope for the catalog compiler",
            'Dark.colorset',
            'has no wincode-assets.json',
          ]),
        );
      },
    );

    test('says why it is out of scope when the store has no result, and passes when it has', () async {
      final project = await app(dark);
      final store = _temp('pc_store_');
      final (:stop, warnings: _) = await check(project, store: store);
      expect(
        stop?.message,
        stringContainsInOrder([
          "the app's asset catalog is out of scope for the catalog compiler",
          'Dark.colorset',
          'the store has no result of the asset job',
          await _inputsHash(project, recipe),
          store.path,
        ]),
      );
      final stored = await check(
        project,
        store: await _storeWithResult(project, recipe),
      );
      expect(stored.stop?.message, isNull);
    });

    test("finds the result for a package's catalog of another repository without fetching it", () async {
      final project = await app(_inScope, kinds: ['app', 'other repository']);
      final store = _temp('pc_store_');
      final (:stop, warnings: _) = await check(project, store: store);
      expect(
        stop?.message,
        stringContainsInOrder([
          'the store has no result of the asset job',
          store.path,
          'https://example.org/other.git',
          'c' * 40,
        ]),
      );
      expect(stop?.next, _run);
      final stored = await check(
        project,
        store: await _storeWithResult(project, recipe),
      );
      expect(stored.stop?.message, isNull);
    });

    test('says the probable mistakes when it stops, and leaves them to the build when it does not', () async {
      final broken = {
        ...dark,
        'Broken.imageset/Contents.json': '{"images": [,]}',
      };
      final project = await app(broken);
      final stopped = await check(project);
      expect(stopped.stop, isNotNull);
      expect(stopped.warnings.single, contains('Broken.imageset'));
      final passed = await check(
        project,
        store: await _storeWithResult(project, recipe),
      );
      expect(passed.stop?.message, isNull);
      expect(passed.warnings, isEmpty);
    });
  });

  group('the storyboard of the view controller', () {
    /// What the first step says of a project, or null when it says nothing.
    Future<PcBuildException?> stop(Directory project) async {
      final request = _request(project, _Wsl(), catalogCompiler: true);
      try {
        await checkPcBuild(request);
        return null;
      } on PcBuildException catch (e) {
        expect(request.folders.windows.existsSync(), isFalse);
        return e;
      }
    }

    Future<Directory> app({
      String? main = '',
      String? french,
      Map<String, String> files = const {},
      PlistMap launch = const {},
    }) => _project(
      main: main,
      french: french,
      resources: ['Assets.xcassets', ...files.keys],
      files: files,
      launch: {'UILaunchScreen': <String, Object?>{}, ...launch},
      catalog: _inScope,
      settings: _templateSettings,
      region: 'en',
    );

    test(
      "passes when it is that of Flutter's template, with LF or CRLF",
      () async {
        expect(await stop(await app()), isNull);
        expect(
          await stop(await app(main: _mainStoryboard.replaceAll('\n', '\r\n'))),
          isNull,
        );
      },
    );

    test('passes beside an untouched launch storyboard that Info.plist no longer names', () async {
      final launch = File(
        'test/fixtures/flutter_launch/LaunchScreen.storyboard',
      ).readAsStringSync();
      final said = await stop(
        await app(
          files: {'LaunchScreen.storyboard': launch},
          launch: {'UILaunchStoryboardName': null},
        ),
      );
      expect(said?.message, isNull);
    });

    test('stops when only its French text is changed', () async {
      expect(await stop(await app(french: _mainStoryboard)), isNull);
      final said = await stop(
        await app(
          french: _mainStoryboard.replaceFirst('white="1"', 'white="0"'),
        ),
      );
      expect(
        said?.message,
        startsWith(
          "ios/Runner/fr.lproj/Main.storyboard is not in Flutter's template",
        ),
      );
    });

    test('stops when another one is in the app, and on a nib file that Info.plist names', () async {
      final other = await stop(await app(files: {'Extra.storyboard': 'x'}));
      expect(
        other?.message,
        startsWith("ios/Runner/Extra.storyboard is not in Flutter's template"),
      );
      expect(
        other?.next,
        stringContainsInOrder([
          'take ios/Runner/Extra.storyboard out of the Runner target',
          '--lane mac',
        ]),
      );
      final nib = await stop(
        await app(launch: {'NSMainNibFile': 'MainWindow'}),
      );
      expect(
        nib?.message,
        contains('ios/Runner/Info.plist names a nib file (NSMainNibFile)'),
      );
      expect(nib?.next, contains('--lane mac'));
    });

    for (final (what, main, lost) in [
      (
        'another view controller',
        _mainStoryboard.replaceFirst(
          'customClass="FlutterViewController"',
          'customClass="HomeViewController" customModule="Runner"',
        ),
        'the view controller HomeViewController',
      ),
      (
        'a second view controller',
        _mainStoryboard.replaceFirst(
          '            </objects>',
          '<navigationController id="a" sceneMemberID="viewController"/></objects>',
        ),
        'the navigationController',
      ),
      (
        'views',
        _mainStoryboard.replaceFirst(
          '                    </view>',
          '<subviews><label id="a"/><imageView id="b"/></subviews></view>',
        ),
        'the views in it (label, imageView)',
      ),
      (
        'connections',
        _mainStoryboard.replaceFirst(
          '                </viewController>',
          '<connections><outlet property="a" destination="b" id="c"/></connections></viewController>',
        ),
        'its outlets, actions and segues',
      ),
      (
        'something else',
        _mainStoryboard.replaceFirst('white="1"', 'white="0"'),
        'what was changed in it. winCode sees no other view controller, view or connection there',
      ),
      ('text that is no XML', 'not a storyboard', 'what was changed in it'),
    ]) {
      test(
        'with $what stops the first step, which says what is lost and what to do',
        () async {
          final said = await stop(await app(main: main));
          expect(
            said?.message,
            stringContainsInOrder([
              "ios/Runner/Main.storyboard is not the one of Flutter's template",
              'would lose',
              lost,
            ]),
          );
          expect(
            said?.next,
            stringContainsInOrder([
              'delete ios/Runner/Main.storyboard',
              'flutter create --platforms ios .',
              '--lane mac',
            ]),
          );
        },
      );
    }
  });

  group('the launch screen', () {
    // Flutter's template, 3.47.5: the app names the storyboard, and its launch image has only clear pixels.
    final storyboard = File(
      'test/fixtures/flutter_launch/LaunchScreen.storyboard',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    List<int> picture(int alpha) => pngFile([
      ihdr(1, 1, 6),
      idat([0, 10, 20, 30, alpha]),
      chunk('IEND'),
    ]);
    Map<String, Object> launchImage(int alpha) => {
      'LaunchImage.imageset/Contents.json': {
        'images': [
          for (final (scale, name) in [
            ('1x', 'LaunchImage.png'),
            ('2x', 'LaunchImage@2x.png'),
          ])
            {'idiom': 'universal', 'filename': name, 'scale': scale},
        ],
        'info': {'version': 1, 'author': 'xcode'},
      },
      'LaunchImage.imageset/LaunchImage.png': picture(0),
      'LaunchImage.imageset/LaunchImage@2x.png': picture(alpha),
    };
    Future<Directory> newApp({
      String? text,
      int alpha = 0,
      PlistMap launch = const {},
      List<String> resources = const [
        'LaunchScreen.storyboard',
        'Assets.xcassets',
      ],
      Map<String, Object> catalog = const {},
      bool inputsFile = false,
    }) => _project(
      inputsFile: inputsFile,
      resources: resources,
      files: {'LaunchScreen.storyboard': text ?? storyboard},
      catalog: {..._inScope, ...launchImage(alpha), ...catalog},
      settings: _templateSettings,
      region: 'en',
      launch: launch,
    );

    for (final (ends, text) in [
      ('LF', storyboard),
      ('CRLF', storyboard.replaceAll('\n', '\r\n')),
    ]) {
      test(
        'of Flutter\'s template, with $ends, is made as a white UILaunchScreen, and the app\'s files stay as they are',
        () async {
          final project = await newApp(text: text);
          final request = _request(project, _Wsl(), catalogCompiler: true);
          final made = (await checkPcBuild(request)).launchScreen!;
          expect(made.keys, ['UIColorName']);
          await expectLater(
            buildPcLane(request),
            throwsA(
              isA<PcBuildException>().having(
                (e) => e.message,
                'message',
                contains('dart-sdk-linux-x64.zip'),
              ),
            ),
          );
          final car = readAssetsCar(
            File('${request.folders.out.path}/catalog/app/Assets.car')
                .readAsBytesSync(),
          );
          final colour = car.assets.singleWhere(
            (a) => a.name == made['UIColorName'],
          );
          // One rendition for every appearance: white in dark mode too, as the storyboard's literal colour is.
          final white = colour.renditions.single as CarColour;
          expect(
            [white.red, white.green, white.blue, white.alpha],
            [1, 1, 1, 1],
          );
          final status = await Process.run('git', [
            '-C',
            project.path,
            'status',
            '--porcelain',
          ]);
          expect(status.stdout, isEmpty);
        },
      );
    }

    test(
      'that the app describes itself is left as it is, whatever its storyboard',
      () async {
        final project = await newApp(
          text: 'not a template',
          alpha: 255,
          launch: {
            'UILaunchScreen': {'UIColorName': 'LaunchBackground'},
          },
        );
        final checked = await checkPcBuild(
          _request(project, _Wsl(), catalogCompiler: true),
        );
        expect(checked.launchScreen, isNull);
      },
    );

    for (final (what, project, catalogCompiler, says) in [
      (
        'whose storyboard was changed',
        () => newApp(text: storyboard.replaceFirst('red="1"', 'red="0.5"')),
        true,
        "ios/Runner/LaunchScreen.storyboard is not the launch screen of Flutter's template any more",
      ),
      (
        'whose picture was changed',
        () => newApp(alpha: 1),
        true,
        "the pictures of LaunchImage are not those of Flutter's template any more",
      ),
      (
        'whose storyboard is not in the target',
        () => newApp(resources: ['Assets.xcassets']),
        true,
        'ios/Runner/Info.plist names the launch storyboard LaunchScreen, which is not in the Resources phase',
      ),
      (
        'that is named nowhere',
        () => newApp(launch: {'UILaunchStoryboardName': null}),
        true,
        'ios/Runner/Info.plist names no launch screen',
      ),
      (
        'of the template, with the catalog compiler off',
        () => newApp(inputsFile: true),
        false,
        'winCode does not make that catalog',
      ),
    ]) {
      test(
        '$what stops in the first step, and the stop says what to add to Info.plist',
        () async {
          final request = _request(
            await project(),
            _Wsl(),
            catalogCompiler: catalogCompiler,
          );
          await expectLater(
            checkPcBuild(request),
            throwsA(
              isA<PcBuildException>()
                  .having((e) => e.message, 'message', contains(says))
                  .having(
                    (e) => e.next,
                    'next',
                    stringContainsInOrder([
                      'ios/Runner/Info.plist',
                      '<key>UILaunchScreen</key>',
                      '<key>UIColorName</key>',
                      '<key>UIImageName</key>',
                      '</dict>',
                    ]),
                  ),
            ),
          );
          expect(request.folders.windows.existsSync(), isFalse);
        },
      );
    }

    test("of the template stops when the asset job makes the app's catalog, which then has no white", () async {
      final recipe = 'b' * 64;
      final project = await newApp(
        inputsFile: true,
        catalog: {'Photo.imageset/photo.pdf': 'a PDF'},
      );
      final stop = await _compilerOn(
        project,
        store: await _storeWithResult(project, recipe),
        recipe: recipe,
      );
      expect(
        stop.message,
        contains('is out of scope for the catalog compiler'),
      );
      expect(stop.next, contains('<key>UILaunchScreen</key>'));
    });
  });

  test('buildPcLane gives the lock back when it stops after the copy of the commit', () async {
    final recipe = 'b' * 64;
    final project = await _project();
    final request = _request(
      project,
      _Wsl(),
      store: await _storeWithResult(project, recipe),
      recipe: recipe,
    );
    await expectLater(
      buildPcLane(request),
      throwsA(
        isA<PcBuildException>().having(
          (e) => e.message,
          'message',
          contains('dart-sdk-linux-x64.zip'),
        ),
      ),
    );
    expect(
      File('${request.folders.app.path}/ios/Runner/AppDelegate.swift')
          .existsSync(),
      isTrue,
    );
    BuildRoot.acquire(request.folders.windows.path).release();
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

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

/// A project folder: the flavored sample with phases, as a git commit.
Future<Directory> _project({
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
  var text = _projectWithPhases(resources: resources, sources: sources);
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
      File('${ios.path}/Runner/$name').writeAsStringSync('// $name\n');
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
  bool? catalogCompiler = false,
  void Function(String line)? warn,
  String? recipe,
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

/// The `inputs_sha256` of the catalogs of [project], whose folders are all the app's own catalog.
Future<String> _inputsHash(Directory project, String recipe) async {
  final tree = await Process.run('git', [
    '-C',
    project.path,
    'rev-parse',
    'HEAD:ios/Runner/Assets.xcassets',
  ]);
  final inputs = AssetInputs.parse(
    File('${project.path}/wincode-assets.json').readAsStringSync(),
  );
  return assetInputsSha256(
    canonicalInputsText(
      inputs,
      recipeSha256: recipe,
      treeIds: {
        for (final c in inputs.catalogs) c.name: '${tree.stdout}'.trim(),
      },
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

/// Runs a build with the catalog compiler on, or with what [key] says: null is a `wincode.yaml` without the key. It always
/// stops, at the latest after the catalogs.
Future<_Stop> _compilerOn(
  Directory project, {
  Directory? store,
  String? recipe,
  bool? key = true,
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
          ['test', '-x', '/srv/u/.wincode/engines/${'e' * 40}/gen_snapshot'],
        ]);
        expect(request.folders.windows.existsSync(), isFalse);
      },
    );
  });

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
        [
          'reading the project',
          startsWith('preparing the build folders '),
          startsWith('copied the tracked files of commit '),
          'hashing the inputs of the catalogs',
        ],
      );
    });
  });

  group('with no word about the catalog compiler, buildPcLane', () {
    test('makes the app\'s catalog itself when it is in scope, with no wincode-assets.json', () async {
      final stop = await _compilerOn(
        await _project(
          inputsFile: false,
          catalog: _inScope,
          settings: _templateSettings,
        ),
        key: null,
      );
      expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
      expect(stop.log, contains("the catalog compiler made the app's catalog"));
      expect(stop.warnings, isEmpty);
    });

    // No uploaded build has proven one yet (ADR-0018, section 3).
    for (final (list, icons) in [
      ('Flutter\'s template', flutterIcons),
      ('flutter_launcher_icons', launcherIcons),
    ]) {
      group('leaves an app icon with an image for each size, as $list has it,', () {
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
          test(
            'and says how to turn the compiler on when the app has $what',
            () async {
              final stop = await _compilerOn(
                await _project(
                  inputsFile: inputsFile,
                  kinds: kinds,
                  catalog: perSizeSet('AppIcon', null, icons),
                  settings: _templateSettings,
                ),
                key: null,
              );
              expect(
                stop.message,
                stringContainsInOrder([
                  'an image for each size',
                  'catalog_compiler: true',
                  'no asset job',
                  why,
                ]),
              );
              // It is in scope, and what to change is the key, not the catalog.
              expect(stop.message, isNot(contains('out of scope')));
              expect(
                stop.next,
                stringContainsInOrder([
                  'write catalog_compiler: true in wincode.yaml',
                  'or add the catalog to wincode-assets.json',
                  'RUN',
                ]),
              );
            },
          );
        }

        test('to the asset job, when the store has its result', () async {
          final recipe = 'b' * 64;
          final project = await _project(
            catalog: perSizeSet('AppIcon', null, icons),
            settings: _templateSettings,
          );
          final stop = await _compilerOn(
            project,
            store: await _storeWithResult(project, recipe),
            recipe: recipe,
            key: null,
          );
          expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
          expect(
            stop.log,
            allOf(
              contains("the asset job makes the app's catalog"),
              contains('catalog_compiler: true'),
              isNot(contains('the catalog compiler made')),
            ),
          );
        });

        for (final (what, kinds, next) in [
          (
            'the key first, which needs no run',
            ['app'],
            stringContainsInOrder([
              'write catalog_compiler: true in wincode.yaml',
              'or run the asset job for this commit',
            ]),
          ),
          (
            'the run, which a package catalog needs anyway',
            ['app', 'bundle'],
            startsWith('run the asset job for this commit'),
          ),
        ]) {
          test('and suggests $what, when the store has no result', () async {
            final store = _temp('pc_store_');
            final project = await _project(
              kinds: kinds,
              catalog: perSizeSet('AppIcon', null, icons),
              settings: _templateSettings,
            );
            final hash = await _inputsHash(project, 'r' * 64);
            final stop = await _compilerOn(project, store: store, key: null);
            expect(
              stop.message,
              stringContainsInOrder([
                'an image for each size',
                'catalog_compiler: true',
                'the store has no result of the asset job',
                hash,
              ]),
            );
            expect(stop.next, allOf(next, _run));
          });
        }

        test('unless the key is true', () async {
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
        });
      });
    }

    test(
      'makes a catalog whose icon for each size is not the one asked for',
      () async {
        final stop = await _compilerOn(
          await _project(
            inputsFile: false,
            catalog: {..._inScope, ...perSizeSet('BrandIcon')},
            settings: _templateSettings,
          ),
          key: null,
        );
        expect(stop.pastTheCatalogs, isTrue, reason: stop.message);
        expect(stop.log, contains('"BrandIcon.appiconset" is left out'));
      },
    );

    test('still needs the asset job for a package catalog', () async {
      final store = _temp('pc_store_');
      final stop = await _compilerOn(
        await _project(
          kinds: ['app', 'bundle'],
          catalog: _inScope,
          settings: _templateSettings,
        ),
        store: store,
        key: null,
      );
      expect(stop.log, contains("the catalog compiler made the app's catalog"));
      expect(stop.message, contains('no result of the asset job'));
      expect(stop.next, _run);
    });
  });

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
      expect(stop.log, contains("the catalog compiler made the app's catalog"));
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
            .having((e) => e.next, 'next', _run),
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

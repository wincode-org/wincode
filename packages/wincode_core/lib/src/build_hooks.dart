import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

import 'native_assets.dart';
import 'process.dart';
import 'wsl.dart';

/// The iOS version that the hooks build for, and the `MinimumOSVersion` of their frameworks: flutter_tools'
/// `targetIOSVersion` in Flutter 3.47.
const hookIosVersion = 15;

/// A build hook run that stopped: a hook asked for a tool or an SDK that winCode does not give it, a hook failed, or a
/// hook made something that winCode does not bundle (ADR-0010).
class BuildHookException implements Exception {
  const BuildHookException(this.message);

  final String message;

  @override
  String toString() => 'BuildHookException: $message';
}

/// A package that the build hooks need, as the app's `pubspec.lock` has it.
typedef HookPin = ({String name, String version, String url, String sha256});

/// The packages of an app that have a build hook, and every package that those hooks need.
class HookPackages {
  const HookPackages({required this.withHooks, required this.pins});

  /// The packages that have `hook/build.dart`, in the order of `package_config.json`.
  final List<String> withHooks;

  /// The packages with hooks and all that they depend on, by name, at the versions of the app's `pubspec.lock`.
  final List<HookPin> pins;
}

/// A code asset that a build hook made. [file] is the library as this process reads it.
typedef HookCodeAsset = ({String id, File file, String linkMode});

/// The packages of the app in [app] that have a build hook, from its resolved package graph, as hooks_runner finds them
/// for a build: the packages that the root package reaches through its dependencies and theirs (dev dependencies left
/// out, from `.dart_tool/package_graph.json`), whose folder in `.dart_tool/package_config.json` has `hook/build.dart`.
///
/// The hooks are run on packages fetched again, so every package they need must be one that `pubspec.lock` lists as
/// hosted; another (a path, git or SDK package) stops the build, and so do user defines for hooks in `pubspec.yaml`
/// (`hooks: user_defines:`), which are not carried over yet.
HookPackages findHookPackages(Directory app) {
  final configFile = File('${app.path}/.dart_tool/package_config.json');
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, Object?>;
  final graph = jsonDecode(
    File('${app.path}/.dart_tool/package_graph.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final edges = {
    for (final p in (graph['packages']! as List).cast<Map<String, Object?>>())
      p['name']! as String: [
        ...((p['dependencies'] as List?) ?? const []).cast<String>(),
      ],
  };
  Set<String> reach(Iterable<String> from) {
    final seen = <String>{};
    final queue = [...from];
    while (queue.isNotEmpty) {
      final name = queue.removeLast();
      if (seen.add(name)) queue.addAll(edges[name] ?? const []);
    }
    return seen;
  }

  final runtime = reach((graph['roots']! as List).cast<String>());
  final base = Uri.file(configFile.absolute.path);
  final withHooks = [
    for (final p in (config['packages']! as List).cast<Map<String, Object?>>())
      if (runtime.contains(p['name']) &&
          File.fromUri(
            base
                .resolve('${p['rootUri']}'.replaceFirst(RegExp(r'/?$'), '/'))
                .resolve('hook/build.dart'),
          ).existsSync())
        p['name']! as String,
  ];
  if (withHooks.isEmpty) return const HookPackages(withHooks: [], pins: []);

  final pubspec = loadYaml(File('${app.path}/pubspec.yaml').readAsStringSync());
  if (pubspec is Map &&
      pubspec['hooks'] is Map &&
      (pubspec['hooks'] as Map).containsKey('user_defines')) {
    throw const BuildHookException(
      'pubspec.yaml has user defines for build hooks (hooks: user_defines:), which winCode does not pass to the hooks yet',
    );
  }
  final lock =
      (loadYaml(File('${app.path}/pubspec.lock').readAsStringSync())
              as Map)['packages']
          as Map;
  final pins = <HookPin>[];
  for (final name in reach(withHooks).toList()..sort()) {
    final entry = lock[name];
    if (entry is! Map) {
      throw BuildHookException(
        'package:$name has a build hook or is needed by one, and pubspec.lock does not list it',
      );
    }
    final description = entry['description'];
    if (entry['source'] != 'hosted' || description is! Map) {
      throw BuildHookException(
        'package:$name is needed by the build hooks and comes from ${entry['source']}; '
        'winCode runs the hooks on hosted packages only',
      );
    }
    pins.add((
      name: name,
      version: '${entry['version']}',
      url: '${description['url']}',
      sha256: '${description['sha256']}',
    ));
  }
  return HookPackages(withHooks: withHooks, pins: pins);
}

/// The `pubspec.yaml` of the package that the hooks are run from: it depends on the packages with hooks, and every package
/// they need is fixed at the app's version and source. It is JSON, which YAML reads.
String hookPackagesPubspec(HookPackages packages) =>
    const JsonEncoder.withIndent('  ').convert({
      'name': 'wincode_hooks',
      'publish_to': 'none',
      'environment': {'sdk': '^3.0.0'},
      'dependencies': {for (final name in packages.withHooks) name: 'any'},
      'dependency_overrides': {
        for (final p in packages.pins)
          p.name: {'hosted': p.url, 'version': p.version},
      },
    });

/// The packages the hooks runner program imports, and those that flutter_tools pins with them.
const _runnerImports = [
  'code_assets',
  'file',
  'hooks_runner',
  'logging',
  'package_config',
];
const _runnerAlso = ['data_assets', 'hooks'];

/// The `pubspec.yaml` of the hooks runner program, from flutter_tools' own `pubspec.yaml` ([flutterToolsPubspec]): the
/// runner, `hooks_runner`, and the packages it imports, at the versions that the app's Flutter pins, so the hooks run
/// through the runner that `flutter build ios` would use.
String hooksRunnerPubspec(String flutterToolsPubspec) {
  final dependencies =
      (loadYaml(flutterToolsPubspec) as Map)['dependencies'] as Map;
  final pins = <String, String>{};
  for (final name in [..._runnerImports, ..._runnerAlso]) {
    final version = dependencies[name];
    if (version is String && RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) {
      pins[name] = version;
    } else if (_runnerImports.contains(name)) {
      throw BuildHookException(
        "this Flutter's flutter_tools does not pin $name to one version, so its hooks runner is not known",
      );
    }
  }
  return const JsonEncoder.withIndent('  ').convert({
    'name': 'wincode_hooks_runner',
    'publish_to': 'none',
    'environment': {'sdk': '^3.0.0'},
    'dependencies': pins,
  });
}

/// The hooks runner program, `bin/run_hooks.dart` of the package of [hooksRunnerPubspec]. It runs the build hooks of the
/// package whose `package_config.json` it is given, with the input flutter_tools gives them for an iOS release build
/// (`IOSAssetTarget`: arm64, the iPhoneOS SDK, dynamic linking, linking enabled), then the link hooks, and prints the code
/// assets as JSON, or the errors.
const hooksRunnerProgram = r'''
// winCode's build hook runner (ADR-0010). Written into the build folder and run there; do not edit.
// Usage: run_hooks <package_config.json> <package> <cc> <ld> <ar> <xcrun folder> <iOS version>
import 'dart:convert';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:file/local.dart';
import 'package:hooks_runner/hooks_runner.dart';
import 'package:logging/logging.dart';
import 'package:package_config/package_config.dart';

Future<void> main(List<String> args) async {
  if (args.length != 7) {
    stderr.writeln('usage: run_hooks <package_config.json> <package> <cc> <ld> <ar> <xcrun folder> <iOS version>');
    exit(64);
  }
  final [packageConfig, package, cc, ld, ar, xcrun, iosVersion] = args;
  final packageConfigUri = Uri.file(packageConfig);
  final errors = <String>[];
  final logger = Logger.detached('hooks')
    ..level = Level.INFO
    ..onRecord.listen((r) {
      stderr.writeln('${r.level.name}: ${r.message}');
      if (r.level >= Level.SEVERE) errors.add(r.message);
    });
  void fail(Object failure) {
    stdout.writeln(jsonEncode({'errors': errors.isEmpty ? ['$failure'] : errors}));
    exit(1);
  }

  const fileSystem = LocalFileSystem();
  final runner = NativeAssetsBuildRunner(
    logger: logger,
    dartExecutable: Uri.file(Platform.resolvedExecutable),
    fileSystem: fileSystem,
    packageLayout: PackageLayout.fromPackageConfig(
      fileSystem,
      await loadPackageConfigUri(packageConfigUri),
      packageConfigUri,
      package,
      includeDevDependencies: false,
    ),
    hookEnvironment: {
      for (final e in Platform.environment.entries)
        if (NativeAssetsBuildRunner.includeHookEnvironmentVariable(e.key)) e.key: e.value,
      'PATH': '$xcrun:/usr/local/bin:/usr/bin:/bin',
    },
    userDefines: UserDefines(workspacePubspec: packageConfigUri.resolve('../pubspec.yaml')),
  );
  final extensions = [
    CodeAssetExtension(
      targetArchitecture: Architecture.arm64,
      targetOS: OS.iOS,
      linkModePreference: LinkModePreference.dynamic,
      cCompiler: CCompilerConfig(compiler: Uri.file(cc), linker: Uri.file(ld), archiver: Uri.file(ar)),
      iOS: IOSCodeConfig(targetSdk: IOSSdk.iPhoneOS, targetVersion: int.parse(iosVersion)),
    ),
  ];
  final build = await runner.build(linkingEnabled: true, extensions: extensions);
  if (!build.isSuccess) fail(build.failure);
  final link = await runner.link(extensions: extensions, buildResult: build.success);
  if (!link.isSuccess) fail(link.failure);
  stdout.writeln(jsonEncode({
    'assets': [
      for (final encoded in [...build.success.encodedAssets, ...link.success.encodedAssets])
        if (encoded.isCodeAsset)
          {
            'id': CodeAsset.fromEncoded(encoded).id,
            'file': CodeAsset.fromEncoded(encoded).file?.toFilePath(),
            'linkMode': switch (CodeAsset.fromEncoded(encoded).linkMode) {
              DynamicLoadingBundled() => 'bundled',
              final other => '$other',
            },
          },
    ],
  }));
}
''';

String _sh(String s) => "'${s.replaceAll("'", r"'\''")}'";

/// The C compiler that the hooks are given: the Swift toolchain's [clang], linking with the Darwin SDK's `ld64.lld` from
/// [toolset]. `-fuse-ld=lld` makes clang pass lld's flags, and `-B` makes it find the toolset's `ld64.lld` (spike E).
String hookCompilerWrapper({required String clang, required String toolset}) =>
    '''
#!/bin/sh
# winCode's C compiler for Dart build hooks (ADR-0010). Written into the build folder; do not edit.
exec ${_sh(clang)} -B ${_sh(toolset)} -fuse-ld=lld -Wno-unused-command-line-argument "\$@"
''';

/// The `xcrun` that the hooks find first on their `PATH`: it answers the path of the iPhoneOS SDK with [sdk], and refuses
/// any other call, which it writes to [log] with the folder it was called from (a hook runs in its package's folder).
String xcrunShim({required String sdk, required String log}) =>
    '''
#!/bin/sh
# winCode's xcrun for Dart build hooks (ADR-0010). Written into the build folder; do not edit.
if [ "\$*" = '--show-sdk-path --sdk iphoneos' ]; then
  echo ${_sh(sdk)}
  exit 0
fi
printf '%s\\t%s\\n' "\$PWD" "\$*" >>${_sh(log)}
echo "winCode's xcrun answers only 'xcrun --show-sdk-path --sdk iphoneos', not: xcrun \$*" >&2
exit 64
''';

/// Runs the build hooks of the app in [app] (its `.dart_tool` from `flutter pub get`, and `pubspec.lock`) in [folder], a
/// folder of the neutral build folder, and returns the code assets they made. It needs no Mac (ADR-0010):
///
/// - The packages with hooks come from the app's resolved package graph ([findHookPackages]). With none, nothing runs.
/// - They are fetched again into `pub-cache` with [dart]'s `pub get`, at the app's versions, and their content hashes must
///   equal those of the app's `pubspec.lock`. The hooks then read their sources from a path that names nobody.
/// - The hooks runner is the one that the app's Flutter in [flutterRoot] pins ([hooksRunnerPubspec]), and [dart] must be
///   the Dart of that Flutter.
/// - The compiler wrapper and the `xcrun` shim are written into [folder] only; the shim's folder is put first on the
///   hooks' own `PATH`, nobody else's.
/// - A call that the shim refuses stops the build with the package and the call, whether the hook failed or not.
///
/// [run] runs the programs, and every path given to it is [toWslPath] of the folder as this process sees it: [dart],
/// [clang], [archiver] and [darwinSdkBundle] (the folder of `darwin.artifactbundle`) are paths as [run] sees them.
Future<List<HookCodeAsset>> runBuildHooks({
  required Directory app,
  required Directory flutterRoot,
  required Directory folder,
  required String dart,
  required String clang,
  required String archiver,
  required String darwinSdkBundle,
  required RunProcess run,
}) async {
  final packages = findHookPackages(app);
  if (packages.withHooks.isEmpty) return const [];

  final expected = File('${flutterRoot.path}/bin/cache/dart-sdk/version')
      .readAsStringSync()
      .trim();
  final version = await run(dart, ['--version']);
  final actual = RegExp(r'Dart SDK version: (\S+)')
      .firstMatch('${version.stdout}${version.stderr}')?[1];
  if (actual != expected) {
    throw BuildHookException(
      "$dart is Dart ${actual ?? 'of no known version'}, and the app's Flutter uses Dart $expected",
    );
  }

  final inRun = toWslPath(folder.path);
  final hooks = Directory('${folder.path}/packages')
    ..createSync(recursive: true);
  File('${hooks.path}/pubspec.yaml')
      .writeAsStringSync(hookPackagesPubspec(packages));
  final runner = Directory('${folder.path}/runner/bin')
    ..createSync(recursive: true);
  File('${runner.parent.path}/pubspec.yaml').writeAsStringSync(
    hooksRunnerPubspec(
      File('${flutterRoot.path}/packages/flutter_tools/pubspec.yaml')
          .readAsStringSync(),
    ),
  );
  File('${runner.path}/run_hooks.dart').writeAsStringSync(hooksRunnerProgram);
  Directory('${folder.path}/bin').createSync();
  Directory('${folder.path}/xcrun').createSync();
  File('${folder.path}/bin/clang').writeAsStringSync(
    hookCompilerWrapper(clang: clang, toolset: '$darwinSdkBundle/toolset/bin'),
  );
  File('${folder.path}/xcrun/xcrun').writeAsStringSync(
    xcrunShim(
      sdk:
          '$darwinSdkBundle/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk',
      log: '$inRun/xcrun.log',
    ),
  );
  final log = File('${folder.path}/xcrun.log');
  if (log.existsSync()) log.deleteSync();

  Future<ProcessResult> step(
    String what,
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) async {
    final result = await run(
      executable,
      arguments,
      workingDirectory: workingDirectory,
    );
    if (result.exitCode != 0 && what.isNotEmpty) {
      throw BuildHookException(
        '$what failed (exit code ${result.exitCode}):\n${result.stdout}\n${result.stderr}'
            .trim(),
      );
    }
    return result;
  }

  await step(
    'Making the compiler wrapper and the xcrun shim executable',
    'chmod',
    ['+x', '$inRun/bin/clang', '$inRun/xcrun/xcrun'],
  );
  final pubCache = 'PUB_CACHE=$inRun/pub-cache';
  await step('Fetching the packages of the build hooks', 'env', [
    pubCache,
    dart,
    'pub',
    'get',
    '--directory',
    '$inRun/packages',
  ]);
  final fetched =
      (loadYaml(File('${hooks.path}/pubspec.lock').readAsStringSync())
              as Map)['packages']
          as Map;
  for (final pin in packages.pins) {
    final got = fetched[pin.name] as Map?;
    if (got?['version'] != pin.version ||
        (got?['description'] as Map?)?['sha256'] != pin.sha256) {
      throw BuildHookException(
        'package:${pin.name} as fetched for the build hooks is not the one in the app\'s pubspec.lock '
        '(${pin.version}, sha256 ${pin.sha256})',
      );
    }
  }
  await step('Fetching the hooks runner', 'env', [
    pubCache,
    dart,
    'pub',
    'get',
    '--directory',
    '$inRun/runner',
  ]);
  final result = await step('', 'env', [
    pubCache,
    dart,
    'run',
    'bin/run_hooks.dart',
    '$inRun/packages/.dart_tool/package_config.json',
    'wincode_hooks',
    '$inRun/bin/clang',
    '$darwinSdkBundle/toolset/bin/ld64.lld',
    archiver,
    '$inRun/xcrun',
    '$hookIosVersion',
  ], workingDirectory: runner.parent.path);

  if (log.existsSync() && log.readAsStringSync().trim().isNotEmpty) {
    final roots = {
      for (final p
          in ((jsonDecode(
                    File('${hooks.path}/.dart_tool/package_config.json')
                        .readAsStringSync(),
                  ) as Map)['packages']!
                  as List)
              .cast<Map<String, Object?>>())
        Uri.parse('${p['rootUri']}').path.replaceFirst(RegExp(r'/$'), ''):
            p['name'],
    };
    throw BuildHookException(
      [
        for (final line in const LineSplitter().convert(
          log.readAsStringSync().trim(),
        ))
          if (line.split('\t') case [final cwd, final call])
            'The build hook of ${roots[cwd] == null ? 'the package in $cwd' : 'package:${roots[cwd]}'} asked for '
                "`xcrun $call`, which winCode does not answer: its xcrun answers only `xcrun --show-sdk-path --sdk iphoneos` "
                '(ADR-0010).',
      ].join('\n'),
    );
  }
  final lines = const LineSplitter()
      .convert('${result.stdout}')
      .where((l) => l.trim().isNotEmpty);
  Object? report;
  try {
    report = lines.isEmpty ? null : jsonDecode(lines.last);
  } on FormatException {
    report = null;
  }
  if (result.exitCode != 0 || report is! Map || report['assets'] is! List) {
    final errors = report is Map && report['errors'] is List
        ? (report['errors'] as List).join('\n')
        : '${result.stderr}';
    throw BuildHookException('The build hooks failed:\n$errors'.trim());
  }
  return [
    for (final asset in (report['assets'] as List).cast<Map<String, Object?>>())
      (
        id: asset['id']! as String,
        file: _inFolder(folder, inRun, asset),
        linkMode: asset['linkMode']! as String,
      ),
  ];
}

File _inFolder(Directory folder, String inRun, Map<String, Object?> asset) {
  final path = asset['file'];
  if (path is! String || !path.startsWith('$inRun/')) {
    throw BuildHookException(
      '${asset['id']}: the hook gave ${path ?? 'no file'}, which is not in the build folder $inRun',
    );
  }
  return File('${folder.path}${path.substring(inRun.length)}');
}

/// Makes a framework in [outDirectory] for each library that the hooks made ([buildNativeAssetFramework], named by
/// [nativeAssetFrameworkName]), with `MinimumOSVersion` [hookIosVersion], and returns the framework name of each asset id
/// for [nativeAssetsManifest]. Only a dynamic library bundled with the app (`DynamicLoadingBundled`) is supported; any
/// other link mode stops the build.
Future<Map<String, String>> buildHookFrameworks(
  List<HookCodeAsset> assets, {
  required Directory outDirectory,
  required String objcopy,
  RunProcess run = runProcess,
}) async {
  for (final asset in assets) {
    if (asset.linkMode != 'bundled') {
      throw BuildHookException(
        '${asset.id}: a hook asked for link mode ${asset.linkMode}; winCode bundles only dynamic libraries '
        '(DynamicLoadingBundled)',
      );
    }
  }
  final taken = <String>{};
  final names = <String, String>{};
  for (final asset in assets) {
    final name = nativeAssetFrameworkName(
      asset.file.uri.pathSegments.last,
      taken,
    );
    await buildNativeAssetFramework(
      dylib: asset.file,
      name: name,
      outDirectory: outDirectory,
      objcopy: objcopy,
      minimumIosVersion: '$hookIosVersion.0',
      run: run,
    );
    names[asset.id] = name;
  }
  return names;
}

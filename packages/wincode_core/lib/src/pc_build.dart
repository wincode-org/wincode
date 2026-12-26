import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'app_snapshot.dart';
import 'assemble_app.dart';
import 'asset_inputs.dart';
import 'asset_resources.dart';
import 'build_hooks.dart';
import 'build_settings.dart';
import 'catalog_compiler.dart';
import 'catalog_producer.dart';
import 'doctor.dart';
import 'flutter_assets.dart';
import 'info_plist.dart';
import 'ios_flavor.dart';
import 'native_assets.dart';
import 'package_pins.dart';
import 'path_leak.dart';
import 'pc_build_steps.dart';
import 'plist.dart';
import 'plugin_discovery.dart';
import 'process.dart';
import 'resource_bundle_inputs.dart';
import 'resources_phase.dart';
import 'root_files.dart';
import 'runner.dart';
import 'storyboards.dart';
import 'wsl.dart';

/// The Swift release that winCode's WSL2 toolchain installs (`tools/setup-wsl-toolchain.sh`).
const pcSwiftVersion = '6.4.0';

/// What `wincode build --lane pc` builds, and where its tools are (ADR-0017).
class PcBuildRequest {
  PcBuildRequest({
    required this.project,
    required this.flutterRoot,
    required this.folders,
    required this.configuration,
    this.flavor,
    required this.target,
    required this.buildName,
    required this.buildNumber,
    required this.bundleId,
    required this.teamId,
    this.displayName,
    required this.output,
    required this.wslHome,
    required this.assetStore,
    required this.recipeSha256,
    required this.hashes,
    this.dartPackage,
    this.leakWords = const [],
    this.info = const {},
    required this.catalogCompiler,
    this.publicRepositoryName = false,
    required this.run,
    this.host = runProcess,
    this.log,
    this.warn,
  });

  /// The app's git checkout: `pubspec.yaml`, `ios/`, and `wincode-assets.json` when it has catalogs.
  final Directory project;

  /// The app's Flutter SDK on this machine.
  final Directory flutterRoot;
  final PcBuildFolders folders;

  /// The Xcode configuration, such as `Release-<flavor>`.
  final String configuration;
  final String? flavor;

  /// The Dart entry point, such as `lib/main.dart`.
  final String target;
  final String buildName;
  final String buildNumber;
  final String bundleId;
  final String teamId;
  final String? displayName;

  /// Where `unsigned.ipa` and `build-manifest.json` go.
  final Directory output;

  /// The home folder inside WSL2, where winCode's toolchain is (`tools/setup-wsl-toolchain.sh`, `engine/build.sh`).
  final String wslHome;

  /// The PC's store of the asset job's results, `<store>/<inputs_sha256>/` (ADR-0016, section 4).
  final Directory assetStore;

  /// The SHA-256 of the recipe of the asset job (`tools/asset-recipe/recipe.json`, [assetRecipeSha256]).
  final String recipeSha256;
  final ArtifactHashes hashes;

  /// The app's Dart package name, which `App` holds in the names of its libraries.
  final String? dartPackage;

  /// The words of the path-leak check: the PC's (`pcLeakWords`) and those of the optional list.
  final List<LeakWord> leakWords;

  /// More lines for the build manifest, such as winCode's version.
  final Map<String, String> info;

  /// Whether the catalog compiler makes the app's own catalog when that is in scope (ADR-0018, section 3). Without it, the
  /// cloud job makes every catalog.
  final bool catalogCompiler;

  /// Whether the user says that the repository's name is public, for the path-leak check ([checkPartLeaks]).
  final bool publicRepositoryName;

  /// Runs a program inside WSL2 (paths as WSL2 sees them).
  final RunProcess run;

  /// Runs `git` and Flutter on this machine.
  final RunProcess host;
  final void Function(String line)? log;

  /// Gets what the user should know about the app's catalog, a warning or a probable mistake, as soon as the catalog
  /// compiler finds it: before anything that suggests a run of the cloud job.
  final void Function(String line)? warn;

  String get toolchain =>
      '$wslHome/.local/share/swiftly/toolchains/$pcSwiftVersion/usr/bin';
  String get darwinSdkBundle =>
      '$wslHome/.swiftpm/swift-sdks/darwin.artifactbundle';
  String get iPhoneOsSdk =>
      '$darwinSdkBundle/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk';
  String engineFolder(String engine) => '$wslHome/.wincode/engines/$engine';
}

/// What a pure-lane build made.
class PcBuildResult {
  PcBuildResult({
    required this.ipa,
    required this.manifestFile,
    required this.manifest,
    required this.commit,
    required this.notes,
  });

  final File ipa;
  final File manifestFile;
  final BuildManifest manifest;
  final String commit;

  /// Lines to show: a pins file written, the patches made.
  final List<String> notes;
}

/// What [checkPcBuild] read, which the build goes on with.
typedef PcBuildInputs = ({
  BuildSettings settings,
  List<ResourceEntry> resources,
  List<String> sources,
  String deploymentTarget,
  List<int> deviceFamily,

  /// The app's own catalogs, by their path from `ios`.
  List<String> appCatalogs,

  /// `wincode-assets.json`, when the app has one.
  AssetInputs? assetInputs,
  String engine,
  String dartVersion,
  SdkKeys sdk,

  /// The `UILaunchScreen` that the build makes in place of the template's storyboard, or null when the app has its own.
  PlistMap? launchScreen,
});

/// Every refusal of the pure lane that is quick and only reads: `ship` makes these checks in its first step, and
/// [buildPcLane] starts with them. Nothing is made, emptied, fetched or built.
///
/// It stops on a Flutter SDK checked out with CRLF line ends (its licence list and the app's snapshot would differ from
/// Flutter's own build), a Resources entry or a source that has no rule, a `wincode-assets.json` that cannot be read, a
/// tracked file that differs from the commit, a build folder winCode does not own, no `gen_snapshot` for the app's
/// engine, no iOS SDK in WSL2, a storyboard, a nib file or a launch screen that the pure lane does not make, an
/// `Info.plist` or a file at the app's root that cannot be made, and catalogs that neither the catalog compiler nor a
/// stored result of the asset job gives. The exceptions are [PcBuildException], [BuildRootException], [AssetInputsException], [FormatException] and [FileSystemException].
Future<PcBuildInputs> checkPcBuild(PcBuildRequest r) async {
  final run = r.run;
  // A CRLF checkout of Flutter changes the licence list and the app's snapshot: not the app that Flutter builds.
  if (checkFlutterSdkLineEndings(r.flutterRoot) case final lineEnds?) {
    final version = _flutterVersion(r.flutterRoot);
    throw PcBuildException(
      lineEnds.message,
      next:
          'check out Flutter $version for winCode with LF line ends, apart from the checkout other builds use '
          '(git -c core.autocrlf=false clone --branch $version https://github.com/flutter/flutter.git <folder>), and '
          'set FLUTTER_ROOT to it. Start wincode.exe, not dart run: Flutter\'s dart.bat sets FLUTTER_ROOT to its own '
          'SDK.',
    );
  }
  final ios = Directory('${r.project.path}/ios');
  final projectText = File('${ios.path}/Runner.xcodeproj/project.pbxproj')
      .readAsStringSync();
  final generated = flutterGeneratedSettings(
    buildName: r.buildName,
    buildNumber: r.buildNumber,
    target: r.target,
  );
  final settings = resolveBuildSettings(
    iosDir: ios,
    configuration: r.configuration,
    generated: generated,
  );
  final resources = readResourcesPhase(projectText, settings);
  requireSupportedResources(resources);
  final sources = readSourcesPhase(projectText, settings);
  final other = [
    for (final s in sources)
      if (!s.endsWith('.swift') &&
          s.split('/').last != 'GeneratedPluginRegistrant.m')
        s,
  ];
  if (other.isNotEmpty) {
    throw PcBuildException(
      'the Sources phase of Runner lists ${other.join(', ')}, which the pure lane does not build: it compiles the '
      "app target's Swift files and writes its own plugin registrant",
      next: 'build this app with the cloud Mac lane (--lane mac).',
    );
  }
  final deploymentTarget =
      settings['IPHONEOS_DEPLOYMENT_TARGET'] ??
      (throw const PcBuildException(
        'the configuration sets no IPHONEOS_DEPLOYMENT_TARGET',
      ));
  final deviceFamily = [
    for (final v in (settings['TARGETED_DEVICE_FAMILY'] ?? '1').split(','))
      int.parse(v.trim()),
  ];

  final appCatalogs = [
    for (final e in resources)
      if (e.kind == ResourceKind.catalog) e.path,
  ];
  final inputsFile = File('${r.project.path}/wincode-assets.json');
  final assetInputs = inputsFile.existsSync()
      ? AssetInputs.parse(inputsFile.readAsStringSync())
      : null;
  if (appCatalogs.isNotEmpty && assetInputs == null && !r.catalogCompiler) {
    throw const PcBuildException(
      'the Resources phase lists an asset catalog, and the app has no wincode-assets.json',
      next: 'write wincode-assets.json (ADR-0016) and run the asset job for it; winCode compiles no catalog on the PC.',
    );
  }

  final engine = File('${r.flutterRoot.path}/bin/internal/engine.version')
      .readAsStringSync()
      .trim();
  final dartVersion = File('${r.flutterRoot.path}/bin/cache/dart-sdk/version')
      .readAsStringSync()
      .trim();
  await readCommit(project: r.project, git: r.host);
  await requireGitPackagesWithLf(r.project, git: r.host);
  final genSnapshot = '${r.engineFolder(engine)}/gen_snapshot';
  final hasGenSnapshot = await run('test', ['-x', genSnapshot]);
  if (hasGenSnapshot.exitCode != 0) {
    throw PcBuildException(
      'winCode has no gen_snapshot for engine ${engine.substring(0, 10)}, the engine of the app\'s Flutter '
      '(${r.flutterRoot.path}): $genSnapshot is not in WSL2',
      next:
          'build it with engine/sync.sh and engine/build.sh (engine/README.md), or build this app with the cloud Mac '
          'lane (--lane mac).',
    );
  }
  await requireBuildRootsOwned(r.folders, run: run);
  final SdkKeys sdk;
  try {
    sdk = SdkKeys.read(r.folders.onHost(r.iPhoneOsSdk));
  } on FileSystemException {
    throw PcBuildException(
      'the iOS SDK is not in WSL2: ${r.iPhoneOsSdk} cannot be read',
      next: 'install the toolchain with tools/setup-wsl-toolchain.sh.',
    );
  }
  final infoPlist = settings['INFOPLIST_FILE'] ?? '';
  final info =
      parsePlist(File('${ios.path}/$infoPlist').readAsStringSync()) as PlistMap;
  final launchScreen = templateLaunchScreen(
    ios: ios,
    info: info,
    infoPlist: infoPlist,
    resources: resources,
    catalogCompiler: r.catalogCompiler,
  );
  requireTemplateStoryboards(
    ios: ios,
    info: info,
    infoPlist: infoPlist,
    resources: resources,
  );
  final inputs = (
    settings: settings,
    resources: resources,
    sources: sources,
    deploymentTarget: deploymentTarget,
    deviceFamily: deviceFamily,
    appCatalogs: appCatalogs,
    assetInputs: assetInputs,
    engine: engine,
    dartVersion: dartVersion,
    sdk: sdk,
    launchScreen: launchScreen,
  );
  // Made here only to see that they can be: the build makes them again from its copy of the commit, minutes from now.
  _plists(r, inputs, ios: ios);
  await _checkCatalogs(r, inputs, ios: ios);
  return inputs;
}

/// Stops when nobody has made the catalogs of the app in [ios] and the catalog compiler cannot: the app's own is a
/// mistake or out of its scope, or the store has no result of the asset job for the ones that are left to that job. It
/// writes nothing and fetches nothing. The build compiles and hashes again, from its copy of the commit.
Future<void> _checkCatalogs(
  PcBuildRequest r,
  PcBuildInputs checked, {
  required Directory ios,
}) async {
  final warnings = <String>[];
  try {
    final result = r.catalogCompiler && checked.appCatalogs.isNotEmpty
        ? _appCatalog(r, checked, ios: ios, warn: warnings.add)
        : null;
    final isMade = result is CompiledCatalog;
    final inputs = checked.assetInputs;
    if (inputs == null ||
        isMade && inputs.catalogs.every((c) => c.kind == 'app')) {
      return;
    }
    PcBuildException missing(String what, {String? folder}) => _noStoredResult(
      r,
      missing: what,
      folder: folder,
      outOfScope: result is CatalogOutOfScope ? _outOfScope(result) : null,
      appIsMade: isMade && inputs.catalogs.any((c) => c.kind == 'app'),
    );
    final known = storedTreeIds(r.assetStore);
    for (final c in inputs.catalogs) {
      final source = c.source;
      if (source.isGit &&
          !known.containsKey((
            url: source.gitUrl!,
            commit: source.commit!,
            path: source.path,
          ))) {
        throw missing(
          'none in ${r.assetStore.path} has the catalog ${c.name}, ${source.path} of ${source.gitUrl} at '
          '${source.commit}',
        );
      }
    }
    final hash = await pcAssetInputsSha256(
      inputs: inputs,
      recipeSha256: r.recipeSha256,
      repo: r.project,
      scratch: r.folders.assets,
      run: r.run,
      git: r.host,
      known: known,
    );
    if (!File('${r.assetStore.path}/$hash/manifest.json').existsSync()) {
      throw missing(
        'inputs_sha256 $hash is not in ${r.assetStore.path}',
        folder: hash,
      );
    }
  } on PcBuildException {
    // A build that goes on says them itself.
    if (r.warn case final warn?) warnings.forEach(warn);
    rethrow;
  }
}

/// What the catalog compiler makes of the app's own catalog in [ios], with its files in [into] when that is given, or
/// that it is out of scope and left to the asset job. Any other answer stops: a mistake, or an out-of-scope catalog that
/// the asset job is not asked for or cannot make as the app needs it. [warn] gets the warnings and the probable mistakes.
CatalogResult _appCatalog(
  PcBuildRequest r,
  PcBuildInputs checked, {
  required Directory ios,
  Directory? into,
  void Function(String line)? warn,
}) {
  final CatalogResult result;
  try {
    result = compileAppCatalog(
      ios: ios,
      catalogs: checked.appCatalogs,
      settings: checked.settings,
      deploymentTarget: checked.deploymentTarget,
      deviceFamily: checked.deviceFamily,
      into: into,
    );
  } on FileSystemException catch (e) {
    throw PcBuildException(
      "the app's asset catalog cannot be read: ${e.message}, ${e.path}${e.osError == null ? '' : ' (${e.osError!.message})'}",
      next: 'commit the catalog that the Resources phase of the project lists, or take it out of the project.',
    );
  }
  for (final warning in result.warnings) {
    warn?.call("the app's asset catalog: $warning");
  }
  switch (result) {
    case CompiledCatalog():
      break;
    case CatalogMistake(:final problem, :final fix):
      throw PcBuildException(
        "the app's asset catalog: $problem",
        next:
            '$fix. actool refuses such a catalog too, so the asset job would not make it either.',
      );
    case CatalogOutOfScope(:final probableMistakes):
      for (final mistake in probableMistakes) {
        warn?.call("probably a mistake in the app's asset catalog: $mistake");
      }
      final inputs = checked.assetInputs;
      if (!(inputs?.catalogs.any((c) => c.kind == 'app') ?? false)) {
        throw PcBuildException(
          '${_outOfScope(result)}. There is no asset job for it: ${inputs != null ? 'wincode-assets.json lists no '
                    'catalog of kind "app"' : 'the app has no wincode-assets.json'}',
          next:
              'change what the reason names, so that the catalog is in scope (docs/formats/assets-car.md, section 1), '
              'or add the catalog to wincode-assets.json with the kind "app" and run the asset job for it (ADR-0016; '
              "a macOS run, which needs the maintainer's word RUN).",
        );
      }
      if (checked.launchScreen != null) {
        throw launchScreenProblem(
          "${_outOfScope(result)}. The asset job makes it from the commit, without the white background that the "
          "launch screen of Flutter's template needs",
          infoPlist: checked.settings['INFOPLIST_FILE']!,
        );
      }
  }
  return result;
}

String _outOfScope(CatalogOutOfScope result) =>
    "the app's asset catalog is out of scope for the catalog compiler: ${result.reason}";

/// The stop for catalogs that only the asset job makes, and whose result is not in the store. [missing] says what the
/// store lacks, [folder] is the result's `inputs_sha256` when it is known, [outOfScope] why the app's own catalog is left
/// to the job, and [appIsMade] whether the job is asked for the app's catalog although the PC makes it.
PcBuildException _noStoredResult(
  PcBuildRequest r, {
  required String missing,
  required String? folder,
  required String? outOfScope,
  required bool appIsMade,
}) => PcBuildException(
  '${outOfScope == null ? '' : '$outOfScope. The asset job makes it, and '}'
  'the store has no result of the asset job for these catalogs: $missing',
  next:
      'run the asset job for this commit (ADR-0016; a macOS run, which needs the maintainer\'s word RUN), and '
      'put its checked result at ${r.assetStore.path}/${folder ?? '<its inputs_sha256>'}.'
      "${appIsMade ? " The catalog compiler makes the app's own catalog: take its \"app\" entry out "
                'of wincode-assets.json before that run, and a change of the icon needs no other.' : ''}",
);

/// The app's `Info.plist`, the files at its root and the `Info.plist` of `App.framework`, from the project in [ios] and
/// [partial], what the app's catalog adds.
({PlistMap info, Map<String, Uint8List> rootFiles, String appFramework})
_plists(
  PcBuildRequest r,
  PcBuildInputs inputs, {
  required Directory ios,
  PlistMap? partial,
}) {
  var info = readIosFlavor(
    iosDir: ios,
    sdk: inputs.sdk,
    teamId: r.teamId,
    buildName: r.buildName,
    buildNumber: r.buildNumber,
    flavor: r.flavor,
    dartTarget: r.target,
  ).infoPlist;
  if (partial != null) info = mergeAssetPartialPlist(info, partial);
  info = applyIdentity(info, bundleId: r.bundleId, displayName: r.displayName);
  if (inputs.launchScreen case final made?) info['UILaunchScreen'] = made;
  return (
    info: info,
    rootFiles: rootResourceFiles(
      resources: inputs.resources,
      infoPlist: info,
      read: (path) {
        final file = File('${ios.path}/$path');
        return file.existsSync() ? file.readAsBytesSync() : null;
      },
    ),
    appFramework: appFrameworkInfoPlist(
      File('${ios.path}/Flutter/AppFrameworkInfo.plist').readAsStringSync(),
      minimumOsVersion: inputs.deploymentTarget,
    ),
  );
}

/// Builds the app's unsigned IPA on the PC, from its commit, with no file of an Xcode-built IPA (ADR-0017): the
/// pure lane. Every file comes from a named producer, recorded in `build-manifest.json` beside `unsigned.ipa`.
///
/// It starts with [checkPcBuild], and stops as soon as it can on what only the build can know: another build that holds
/// the build folders, catalogs whose asset job has no result in the store, a published artifact whose hash changed, a
/// recorded patch whose diff differs, a catalog that `swift build` asked for and the job does not deliver, and private
/// text in a file of the app. The exceptions are those of [checkPcBuild], [BuildHookException], [PathLeakException] and
/// [ProcessException].
Future<PcBuildResult> buildPcLane(PcBuildRequest r) async {
  final watch = Stopwatch()..start();
  void step(String what) => r.log?.call(
    '[${(watch.elapsedMilliseconds / 1000).toStringAsFixed(0).padLeft(4)}s] $what',
  );
  final f = r.folders;
  final run = r.run;
  final notes = <String>[];

  // 1. What the design refuses, read before anything is emptied or built.
  step('reading the project');
  final checked = await checkPcBuild(r);
  final (
    :settings,
    :resources,
    :sources,
    :deploymentTarget,
    :deviceFamily,
    :appCatalogs,
    assetInputs: inputs,
    :engine,
    :dartVersion,
    :sdk,
    :launchScreen,
  ) = checked;
  final ios = Directory('${r.project.path}/ios');
  final engines = r.engineFolder(engine);
  final genSnapshot = '$engines/gen_snapshot';

  // 2. The build folders, and the commit.
  step('preparing the build folders ${f.windows.path} and ${f.linux}');
  final root = await prepareBuildRoot(f, run: run);
  try {
    final commit = await copyCommit(
      project: r.project,
      into: f.app,
      git: r.host,
    );
    step(
      'copied the tracked files of commit ${commit.substring(0, 12)} into ${f.app.path}',
    );
    for (final d in [f.out, f.snap, f.runnerLayout]) {
      d.createSync(recursive: true);
    }
    await _sh(run, 'mkdir -p "\$@"', [
      f.pub,
      f.scratch,
      f.fw,
      f.stubs,
      f.hooks,
      f.assets,
    ], 'the WSL2 build folder');

    // 3. The catalogs: the app's own from the catalog compiler, when that is on and the catalog is in scope, and the
    // others from the cloud job's result for their inputs, in the PC's store.
    AppPart? compiled;
    AppPart? catalogs;
    AssetManifest? jobManifest;
    PlistMap? partial;
    String? inputsSha256;
    String? outOfScope;
    final compiledFiles = Directory('${f.out.path}/catalog');
    if (launchScreen != null) {
      addLaunchColour(Directory('${f.app.path}/ios/${appCatalogs.first}'));
      notes.add(
        "the app has the launch screen of Flutter's template: the IPA has an equal one, made as UILaunchScreen "
        '(ADR-0022)',
      );
    }
    if (r.catalogCompiler && appCatalogs.isNotEmpty) {
      final result = _appCatalog(
        r,
        checked,
        ios: Directory('${f.app.path}/ios'),
        into: compiledFiles,
        warn: r.warn,
      );
      if (result is CatalogOutOfScope) {
        outOfScope = _outOfScope(result);
        notes.add("the asset job makes the app's catalog. $outOfScope");
        step(notes.last);
      } else {
        for (final note in result.notes) {
          step("the app's asset catalog: $note");
        }
        compiled = await AppPart.compiledCatalog(compiledFiles);
        partial = await assetPartialInfoPlist(compiledFiles);
        step(
          "the catalog compiler made the app's catalog: ${compiled.files.isEmpty ? 'no file' : compiled.files.map((f) => f.path).join(', ')}",
        );
      }
    }
    // With the app's catalog made, only the packages' catalogs are left for the job.
    if (inputs != null &&
        (compiled == null || inputs.catalogs.any((c) => c.kind != 'app'))) {
      step('hashing the inputs of the catalogs');
      inputsSha256 = await pcAssetInputsSha256(
        inputs: inputs,
        recipeSha256: r.recipeSha256,
        repo: r.project,
        scratch: f.assets,
        run: run,
        git: r.host,
      );
      final appNames = {
        if (compiled != null)
          for (final c in inputs.catalogs)
            if (c.kind == 'app') c.name,
      };
      final stored = Directory('${r.assetStore.path}/$inputsSha256');
      if (!File('${stored.path}/manifest.json').existsSync()) {
        throw _noStoredResult(
          r,
          missing: 'inputs_sha256 $inputsSha256 is not in ${r.assetStore.path}',
          folder: inputsSha256,
          outOfScope: outOfScope,
          appIsMade: appNames.isNotEmpty,
        );
      }
      catalogs = await AppPart.assetCatalogs(
        resources: stored,
        expectedInputsSha256: inputsSha256,
        expectedRecipeSha256: r.recipeSha256,
        leaveOut: appNames,
      );
      jobManifest = await readAssetManifest(stored);
      if (compiled == null) partial = await assetPartialInfoPlist(stored);
    }

    // 4. The toolchain pieces that come from the engine's published artifacts.
    step(
      'providing the Linux Dart SDK and the iOS engine of engine ${engine.substring(0, 10)}',
    );
    final dartZip = await provideEngineArtifact(
      engine: engine,
      name: 'dart-sdk-linux-x64.zip',
      folder: engines,
      hashes: r.hashes,
      run: run,
    );
    await unzipOnce(
      zip: dartZip,
      into: engines,
      marker: 'dart-sdk/bin/dart',
      run: run,
    );
    final dart = '$engines/dart-sdk/bin/dart';
    final engineZip = await provideEngineArtifact(
      engine: engine,
      name: 'ios-release/artifacts.zip',
      folder: engines,
      hashes: r.hashes,
      run: run,
    );
    const frameworkPath = 'Flutter.xcframework/ios-arm64/Flutter.framework';
    await unzipOnce(
      zip: engineZip,
      into: '$engines/ios-release',
      marker: '$frameworkPath/Flutter',
      paths: ['$frameworkPath/*'],
      run: run,
    );
    await _sh(run, r'rm -rf "$2/Flutter.framework" && cp -a "$1" "$2/"', [
      '$engines/ios-release/$frameworkPath',
      f.fw,
    ], 'the engine');
    final engineHash = r.hashes['$engine/ios-release/artifacts.zip']!;

    // 5. The Dart side: packages, kernel, App, assets.
    final flutter =
        '${r.flutterRoot.path}/bin/${Platform.isWindows ? 'flutter.bat' : 'flutter'}';
    step('flutter pub get --enforce-lockfile');
    final pubGet = await r.host(flutter, [
      'pub',
      'get',
      '--enforce-lockfile',
    ], workingDirectory: f.app.path);
    if (pubGet.exitCode != 0) {
      throw PcBuildException(
        'flutter pub get --enforce-lockfile failed in ${f.app.path}: ${pubGet.stdout}\n${pubGet.stderr}'
            .trim(),
        next: 'the commit\'s pubspec.lock must resolve as it is: run flutter pub get in the app, commit pubspec.lock.',
      );
    }
    // Again: this may have fetched one that the first step could not see.
    await requireGitPackagesWithLf(f.app, git: r.host);
    step('the kernel');
    final kernel = await buildKernel(
      projectDir: f.app,
      flutterRoot: r.flutterRoot,
      flavor: r.flavor,
      target: r.target,
      run: r.host,
    );
    final dill = kernel.copySync('${f.out.path}/app.dill');
    step('App.framework/App (gen_snapshot)');
    await buildAppBinary(
      kernel: dill,
      genSnapshot: File(genSnapshot),
      workDir: f.snap,
      minOsVersion: deploymentTarget,
      run: run,
    );
    final app = (await finishAppBinary(
      workDir: f.snap,
      dsymutil: '${r.darwinSdkBundle}/toolset/bin/dsymutil',
      objcopy: '${r.toolchain}/llvm-objcopy',
      run: run,
    )).copySync('${f.out.path}/App');
    step('flutter_assets');
    final assets = Directory('${f.out.path}/flutter_assets');
    await buildFlutterAssets(
      projectDir: f.app,
      flutterRoot: r.flutterRoot,
      outputDir: assets,
      flavor: r.flavor,
      target: r.target,
      run: r.host,
    );

    // 6. The build hooks.
    step('the build hooks');
    final hookAssets = await runBuildHooks(
      app: f.app,
      flutterRoot: r.flutterRoot,
      folder: f.onHost(f.hooks),
      dart: dart,
      clang: '${r.toolchain}/clang',
      archiver: '${r.toolchain}/llvm-ar',
      darwinSdkBundle: r.darwinSdkBundle,
      run: run,
    );
    final hookFrameworks = f.onHost('${f.hooks}/frameworks');
    final frameworkNames = await buildHookFrameworks(
      hookAssets,
      outDirectory: hookFrameworks,
      objcopy: '${r.toolchain}/llvm-objcopy',
      run: run,
    );
    if (frameworkNames.isNotEmpty) {
      File('${assets.path}/NativeAssetsManifest.json')
          .writeAsStringSync(nativeAssetsManifest(frameworkNames));
    }

    // 7. The runner: plugins, pins, recorded patches, swift build.
    step('the plugins');
    final plugins = discoverSwiftPlugins(f.app, packagesRoot: f.pub);
    for (final p in plugins) {
      await _sh(run, r'mkdir -p "$2" && cp -a "$1/." "$2/"', [
        toWslPath(p.source),
        '${f.pub}/${p.plugin.basename}',
      ], 'plugin ${p.plugin.name}');
    }
    final appIos = Directory('${f.app.path}/ios');
    final pins = File('${appIos.path}/$packageResolvedPath');
    await writeRunnerPackage(
      root: f.runnerLayout,
      appSources: [
        for (final s in sources)
          if (s.endsWith('.swift')) File('${appIos.path}/$s'),
      ],
      plugins: [for (final p in plugins) p.plugin],
      deploymentTarget: deploymentTarget,
      packageResolved: pins.existsSync() ? pins : null,
      run: run,
    );
    final layoutRunner = '${f.layout}/ios/Runner';
    await _sh(run, r'rm -rf "$2" && cp -a "$1" "$2"', [
      toWslPath(f.runnerLayout.path),
      f.layout,
    ], 'the runner package');
    File('${f.onHost(f.stubs).path}/actool')
        .writeAsStringSync(actoolStandIn(log: '${f.stubs}/actool.log'));
    // swift build runs `actool` from the runner package's folder (and finds it on PATH as well).
    await _sh(run, r'chmod +x "$1" && install -m755 "$1" "$2/actool"', [
      '${f.stubs}/actool',
      layoutRunner,
    ], 'the actool stand-in');
    step('resolving the Swift packages');
    final resolve = await run('env', [
      'PATH=${r.toolchain}:/usr/local/bin:/usr/bin:/bin',
      '${r.toolchain}/swift',
      'package',
      '--package-path',
      layoutRunner,
      '--scratch-path',
      f.scratch,
      'resolve',
    ]);
    if (resolve.exitCode != 0) {
      throw PcBuildException(
        'swift package resolve failed: ${resolve.stdout}\n${resolve.stderr}'
            .trim(),
      );
    }
    // SwiftPM writes no Package.resolved when no package comes from a repository (only local plugins): nothing is pinned.
    final resolvedFile = File(
      '${f.onHost(layoutRunner).path}/Package.resolved',
    );
    final resolved = resolvedFile.existsSync()
        ? resolvedFile.readAsStringSync()
        : '{"pins": [], "version": 3}';
    final decision = settlePins(
      existing: pins.existsSync() ? pins.readAsStringSync() : null,
      resolved: resolved,
    );
    if (decision.action == PinsAction.write && resolvedFile.existsSync()) {
      final own = File('${ios.path}/$packageResolvedPath')
        ..parent.createSync(recursive: true);
      own.writeAsStringSync(decision.text);
      notes.add(
        'wrote ${own.path}: the app had no Swift package pins; commit the file',
      );
    }
    final patches = await applyRecordedPatches(
      checkouts: '${f.scratch}/checkouts',
      checkoutsOnHost: f.onHost('${f.scratch}/checkouts'),
      run: run,
    );
    notes.addAll(patches);
    step('swift build of the runner');
    final runnerFile = File('${f.out.path}/Runner');
    final built = await buildRunner(
      runnerPackage: Directory(layoutRunner),
      scratchPath: f.scratch,
      darwinSdkBundle: r.darwinSdkBundle,
      sdk: f.onHost(r.iPhoneOsSdk),
      deploymentTarget: deploymentTarget,
      flutterFrameworkFolder: f.fw,
      output: runnerFile,
      swift: '${r.toolchain}/swift',
      path: '${f.stubs}:${r.toolchain}:/usr/local/bin:/usr/bin:/bin',
      run: run,
    );
    final standInLog = File('${f.onHost(f.stubs).path}/actool.log');
    final asked = await bundlesNeedingCatalogs(
      standInLog.existsSync() ? standInLog.readAsStringSync() : '',
      run: run,
      onHost: f.onHost,
    );
    requireCatalogsDelivered(
      asked,
      jobManifest,
      appCatalog: appCatalogs.isNotEmpty && compiled == null,
      catalogCompiler: r.catalogCompiler,
    );

    // 8. The resource bundles, with their Info.plist from the packages.
    step('the resource bundles');
    final productsPath = built.build.library.substring(
      0,
      built.build.library.lastIndexOf('/'),
    );
    final bundles = findResourceBundles(f.onHost(productsPath));
    final packages = <SwiftPackage>[
      for (final p in plugins)
        SwiftPackage(
          directoryName: p.plugin.basename,
          dump: await dumpSwiftPackage(
            packagePath: p.plugin.packagePath,
            swift: '${r.toolchain}/swift',
            run: run,
            scratchPath: '${f.linux}/dump-scratch',
          ),
        ),
    ];
    final checkouts = f.onHost('${f.scratch}/checkouts');
    if (checkouts.existsSync()) {
      final names = [
        for (final d in checkouts.listSync().whereType<Directory>())
          d.path.split(RegExp(r'[\\/]')).last,
      ]..sort();
      for (final name in names) {
        packages.add(
          SwiftPackage.checkout(
            folder: name,
            dump: await dumpSwiftPackage(
              packagePath: '${f.scratch}/checkouts/$name',
              swift: '${r.toolchain}/swift',
              run: run,
              scratchPath: '${f.linux}/dump-scratch',
            ),
          ),
        );
      }
    }
    final bundleInputs = resourceBundleInputs(
      bundles: [for (final b in bundles) b.path.split(RegExp(r'[\\/]')).last],
      packages: packages,
    );
    final staged = Directory('${f.out.path}/bundles');
    final parts = <AppPart>[];
    for (var i = 0; i < bundles.length; i++) {
      final input = bundleInputs[i];
      final copy = Directory('${staged.path}/${input.bundle}');
      _copyTree(bundles[i], copy);
      final plist = File('${copy.path}/Info.plist');
      plist.writeAsBytesSync(
        input.infoPlist(
          built: plist.readAsBytesSync(),
          deviceFamily: deviceFamily,
          sdk: sdk,
        ),
      );
      parts.add(
        AppPart.directory(
          input.bundle,
          copy,
          producer: Producer.resourceBundle,
          from:
              'swift build of ${input.packageDirectory}, target ${input.target}',
        ),
      );
    }

    // 9. The app's Info.plist and the files at its root.
    step('Info.plist and the root files');
    final (:info, :rootFiles, :appFramework) = _plists(
      r,
      checked,
      ios: appIos,
      partial: partial,
    );

    // 10. The parts, the path-leak check, the IPA and its manifest.
    step('assembling');
    parts
      ..add(
        AppPart.file(
          'Runner',
          runnerFile,
          producer: Producer.runner,
          from: 'swift build of commit $commit',
        ),
      )
      ..add(
        AppPart.bytes(
          'Info.plist',
          Uint8List.fromList(utf8.encode(writePlist(info))),
          producer: Producer.infoPlist,
          from:
              'the project at commit $commit, configuration ${r.configuration}',
        ),
      )
      ..add(
        AppPart.file(
          'Frameworks/App.framework/App',
          app,
          producer: Producer.appSnapshot,
          from: 'gen_snapshot of engine $engine, kernel of commit $commit',
        ),
      )
      ..add(
        AppPart.bytes(
          'Frameworks/App.framework/Info.plist',
          Uint8List.fromList(utf8.encode(appFramework)),
          producer: Producer.flutterAssets,
          from: 'ios/Flutter/AppFrameworkInfo.plist at commit $commit',
        ),
      )
      ..add(
        AppPart.directory(
          'Frameworks/App.framework/flutter_assets',
          assets,
          producer: Producer.flutterAssets,
          from:
              'flutter assemble and impellerc of Flutter ${_flutterVersion(r.flutterRoot)}, commit $commit',
        ),
      )
      ..add(
        AppPart.directory(
          'Frameworks/Flutter.framework',
          f.onHost('${f.fw}/Flutter.framework'),
          producer: Producer.engine,
          from:
              "Google's ios-release artifact of engine $engine, sha256 $engineHash",
        ),
      );
    for (final e in frameworkNames.entries) {
      parts.add(
        AppPart.directory(
          'Frameworks/${e.value}.framework',
          Directory('${hookFrameworks.path}/${e.value}.framework'),
          producer: Producer.nativeAsset,
          from: 'the build hook of ${e.key}',
        ),
      );
    }
    for (final e in rootFiles.entries) {
      parts.add(
        AppPart.bytes(
          e.key,
          e.value,
          producer: Producer.rootFile,
          from: 'the project, ${e.key}',
        ),
      );
    }
    parts.addAll([?compiled, ?catalogs]);

    final report = checkPartLeaks(
      parts,
      r.leakWords,
      dartPackage: r.dartPackage,
      publicRepositoryName: r.publicRepositoryName,
    );
    requireNoPathLeaks(report);

    final ipa = File('${f.out.path}/unsigned.ipa');
    final manifest = assembleApp(
      parts: parts,
      ipa: ipa,
      info: {
        ...r.info,
        'commit': commit,
        'flutter': _flutterVersion(r.flutterRoot),
        'engine': engine,
        'dart': dartVersion,
        'swift': pcSwiftVersion,
        'sdk': '${sdk.sdkName} (${sdk.sdkBuild})',
        'configuration': r.configuration,
        'deployment target': deploymentTarget,
        'build': '${r.buildName} (${r.buildNumber})',
        'inputs_sha256': ?inputsSha256,
        for (final (i, p) in patches.indexed) 'patch ${i + 1}': p,
        for (final e in report.inBuildFolder.entries)
          'paths under the build folder in ${e.key}': '${e.value}',
      },
    );
    final written = writeBuildOutput(
      r.output,
      ipa: ipa,
      manifest: manifest,
      catalogManifest: compiled == null
          ? null
          : File('${compiledFiles.path}/manifest.json'),
    );
    step(
      'done: ${manifest.files.length} files, ${written.ipa.lengthSync()} bytes',
    );
    return PcBuildResult(
      ipa: written.ipa,
      manifestFile: written.manifest,
      manifest: manifest,
      commit: commit,
      notes: notes,
    );
  } finally {
    root.release();
  }
}

String _flutterVersion(Directory flutterRoot) {
  try {
    if (jsonDecode(
          File('${flutterRoot.path}/bin/cache/flutter.version.json')
              .readAsStringSync(),
        )
        case {'frameworkVersion': final String v}) {
      return v;
    }
  } on Object {
    // An SDK that never ran has no version file.
  }
  return 'unknown';
}

Future<void> _sh(
  RunProcess run,
  String script,
  List<String> arguments,
  String what,
) async {
  final r = await run('sh', ['-c', script, 'sh', ...arguments]);
  if (r.exitCode != 0) {
    throw PcBuildException(
      '$what: the step in WSL2 failed: ${r.stderr}'.trim(),
    );
  }
}

void _copyTree(Directory from, Directory to) {
  to.createSync(recursive: true);
  for (final e in from.listSync(followLinks: false)) {
    final name = e.path.split(RegExp(r'[\\/]')).last;
    if (e is Directory) {
      _copyTree(e, Directory('${to.path}/$name'));
    } else if (e is File) {
      e.copySync('${to.path}/$name');
    } else {
      throw PcBuildException(
        '${e.path} is a link, which a resource bundle may not hold',
      );
    }
  }
}

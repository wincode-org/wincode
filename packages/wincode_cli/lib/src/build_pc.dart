import 'dart:convert';
import 'dart:io';

import 'package:wincode_core/wincode_core.dart';

import 'config.dart';
import 'failure.dart';
import 'preflight.dart' show Finding;
import 'store.dart';
import 'zsign.dart'
    show
        distroVariable,
        machineFile,
        recordWslDistributionOnce,
        wslDistribution;

/// The SHA-256 of the asset job's recipe, `tools/asset-recipe/recipe.json` as [assetRecipeSha256] reads it. The catalogs'
/// hash names it, so a result of the job made with another recipe is never used. `test/build_pc_test.dart` checks it
/// against the file.
const assetRecipePinnedSha256 =
    '698cd797b8e247ae1cae3ea6732a5d9a571a73fe9c9765d245dd7140f4759006';

/// What `build --lane pc` says each time it runs (ADR-0017, section 3).
const pcLaneLicence =
    "the pure lane runs Apple's iOS SDK on this PC, which the Xcode and Apple SDKs Agreement allows only on "
    'Apple-branded computers (docs/PLAN.md, "Licence and account risk"); until the legal review, its builds go to a '
    'test app record only';

/// [pcBuildFindings] as the commands call it. Tests give a fake that builds nothing.
typedef PcBuild = Future<List<Finding>> Function(
  WincodeConfig config, {
  required String? buildName,
  required String? buildNumber,
  required Map<String, String> environment,
  required StringSink progress,
  RunProcess host,
});

/// What the pure lane builds with, known before it touches WSL2: the app's Flutter SDK, the version and the build number.
typedef PcBuildPlan = ({Directory flutterRoot, String name, String number});

/// Everything of `build --lane pc` that is quick and only reads, for the first step of `ship`: [_pcBuildPlan], WSL2, and
/// `checkPcBuild` of `wincode_core`, with which the build starts too. Gives the plan when nothing stops the build, else
/// the problem.
Future<({PcBuildPlan? plan, Finding finding})> pcBuildChecks(
  WincodeConfig config, {
  required String? buildName,
  required String? buildNumber,
  required Map<String, String> environment,
  RunProcess host = runProcess,
  RunProcess? wsl,
  bool? isWindows,
  PcBuildFolders? folders,
}) async {
  final (:plan, :problem) = await _pcBuildPlan(
    config,
    buildName: buildName,
    buildNumber: buildNumber,
    environment: environment,
    host: host,
    isWindows: isWindows,
  );
  if (plan == null) return (plan: null, finding: problem!);
  final stop = await _stopOf(() async {
    final (:request, distribution: _) = await _pcRequest(
      config,
      plan,
      environment: environment,
      host: host,
      wsl: wsl,
      folders: folders,
    );
    await checkPcBuild(request);
  });
  return stop != null
      ? (plan: null, finding: stop)
      : (
          plan: plan,
          finding: Finding.pass(
            'pc-build',
            'this PC can start the build: Flutter ${config.flutterVersion} with LF line ends, a project that the pc lane '
                'builds with no change since its commit, and gen_snapshot and the iOS SDK in WSL2',
          ),
        );
}

/// The checks that read no more than the settings and the Flutter SDK's version: this is Windows, the Flutter SDK is
/// `flutter_version`, and the build has a version and a build number. Gives the plan, or the problem that stops the
/// build.
Future<({PcBuildPlan? plan, Finding? problem})> _pcBuildPlan(
  WincodeConfig config, {
  required String? buildName,
  required String? buildNumber,
  required Map<String, String> environment,
  RunProcess host = runProcess,
  bool? isWindows,
}) async {
  ({PcBuildPlan? plan, Finding? problem}) stop(Finding problem) =>
      (plan: null, problem: problem);
  if (!(isWindows ?? Platform.isWindows)) {
    return stop(
      _pcFailure(
        'the pure lane runs on Windows with WSL2 in this version',
        code: ExitCode.unavailable,
        next:
            'build on the Windows PC, or with the cloud Mac lane (--lane mac).',
      ),
    );
  }
  final project = config.file.parent;
  final flutterVersion = config.flutterVersion;
  if (flutterVersion == null) {
    return stop(
      _pcFailure(
        'wincode.yaml names no flutter_version',
        code: ExitCode.config,
        next: "add flutter_version: <the release the app is made with>, such as 3.47.5.",
      ),
    );
  }
  final flutterRoot = await _flutterRoot(environment, host);
  final found = flutterRoot == null ? null : _flutterVersion(flutterRoot);
  if (flutterRoot == null || found != flutterVersion) {
    return stop(
      _pcFailure(
        flutterRoot == null
            ? 'no Flutter SDK was found: FLUTTER_ROOT is not set and flutter is not on PATH'
            : 'the Flutter SDK at ${flutterRoot.path} is ${found ?? 'of no known release'}, and flutter_version is '
                  '$flutterVersion',
        code: ExitCode.unavailable,
        why: 'the pure lane builds with the app\'s own Flutter release, whose engine its gen_snapshot belongs to.',
        next: 'set FLUTTER_ROOT to a Flutter SDK of release $flutterVersion.',
      ),
    );
  }

  final pubspec = File('${project.path}/pubspec.yaml');
  final version = RegExp(
    r'^version:\s*([0-9][^\s+]*)(?:\+(\d+))?',
    multiLine: true,
  ).firstMatch(pubspec.existsSync() ? pubspec.readAsStringSync() : '');
  final name = buildName ?? config.buildName ?? version?[1];
  final number = buildNumber ?? version?[2];
  if (name == null || number == null) {
    return stop(
      _pcFailure(
        'the build has no ${name == null ? 'version' : 'build number'}',
        code: ExitCode.config,
        next: 'give --build-name and --build-number, or set version: x.y.z+n in pubspec.yaml.',
      ),
    );
  }
  if (!RegExp(r'^\d{1,9}$').hasMatch(number)) {
    return stop(
      _pcFailure(
        'the build number $number is not a whole number',
        code: ExitCode.usage,
        why:
            'auto asks App Store Connect, which the pure lane does not do yet.',
        next: 'give the number: --build-number <n> (wincode preflight shows the next free one).',
      ),
    );
  }
  return (
    plan: (flutterRoot: flutterRoot, name: name, number: number),
    problem: null,
  );
}

Finding _pcFailure(
  String message, {
  String? why,
  String? next,
  ExitCode code = ExitCode.failed,
}) => Finding.fail(
  'pc-build',
  WincodeException(code, 'pc-build', message, why: why, next: next),
);

/// `wincode build --lane pc` (ADR-0017): the unsigned IPA made on this PC from the app's commit, with no Mac, then
/// `doctor --store` on it. The findings say what was made or why it stopped; progress lines go to [progress].
///
/// It runs on Windows with WSL2: the distribution of [distroVariable] (an override), else the one recorded for this PC,
/// else the default one; after a build that succeeds, its distribution is recorded when none is. The app's Flutter SDK is
/// `FLUTTER_ROOT`, else the `flutter` on `PATH`, and must be `flutter_version`. [folders] is for tests: a build owns
/// [windowsBuildRoot] and [linuxBuildRoot].
Future<List<Finding>> pcBuildFindings(
  WincodeConfig config, {
  required String? buildName,
  required String? buildNumber,
  required Map<String, String> environment,
  required StringSink progress,
  RunProcess host = runProcess,
  RunProcess? wsl,
  bool? isWindows,
  PcBuildFolders? folders,
}) async {
  final findings = <Finding>[
    Finding.info('lane', 'lane pc: $pcLaneLicence'),
    if (config.publicRepositoryName)
      Finding.info(
        'public-repository-name',
        "public_repository_name is on: the name of the project's git remote may stand on its own in any file of the "
            'app. Its address and any path that holds it still stop the build',
      ),
  ];
  final (:plan, :problem) = await _pcBuildPlan(
    config,
    buildName: buildName,
    buildNumber: buildNumber,
    environment: environment,
    host: host,
    isWindows: isWindows,
  );
  if (plan == null) return [...findings, problem!];
  late final PcBuildResult result;
  late final String distribution;
  final stop = await _stopOf(() async {
    final made = await _pcRequest(
      config,
      plan,
      environment: environment,
      host: host,
      wsl: wsl,
      folders: folders,
      log: progress.writeln,
      // Said at once, and listed before whatever the build ends with.
      warn: (line) {
        progress.writeln(line);
        findings.add(
          Finding.warn(
            'pc-build-catalog',
            WincodeException(ExitCode.failed, 'pc-build-catalog', line),
          ),
        );
      },
    );
    distribution = made.distribution;
    result = await buildPcLane(made.request);
  });
  if (stop != null) return [...findings, stop];
  return [
    ...findings,
    Finding.pass(
      'pc-build',
      'unsigned.ipa made on this PC from commit ${result.commit.substring(0, 12)}: ${result.manifest.files.length} files, '
          '${result.ipa.lengthSync()} bytes, each with its producer in build-manifest.json',
    ),
    for (final note in result.notes) Finding.info('pc-build-note', note),
    if (recordWslDistributionOnce(environment, distribution))
      Finding.info(
        'wsl-recorded',
        '$distribution is now recorded as this PC\'s WSL2 distribution in ${machineFile(environment).path}; '
            '$distroVariable overrides it',
      ),
    ...storeFindings(config, environment: environment, ipa: result.ipa),
  ];
}

/// What `buildPcLane` is asked for, and the WSL2 distribution that it runs in. Throws a [WincodeException] when WSL2 does
/// not answer.
Future<({PcBuildRequest request, String distribution})> _pcRequest(
  WincodeConfig config,
  PcBuildPlan plan, {
  required Map<String, String> environment,
  required RunProcess host,
  RunProcess? wsl,
  PcBuildFolders? folders,
  void Function(String line)? log,
  void Function(String line)? warn,
}) async {
  final project = config.file.parent;
  final pubspec = File('${project.path}/pubspec.yaml');

  final run = wsl ?? wslRunner(wslDistribution(environment));
  final about = await run('sh', [
    '-c',
    r'printf "%s\n%s\n%s\n" "$HOME" "$WSL_DISTRO_NAME" "$(id -un)"',
  ]);
  final lines = const LineSplitter().convert('${about.stdout}');
  if (about.exitCode != 0 ||
      lines.length < 3 ||
      lines.any((l) => l.trim().isEmpty)) {
    throw const WincodeException(
      ExitCode.unavailable,
      'pc-build',
      'WSL2 cannot be reached, or it does not say its home folder and distribution',
      why: 'the pure lane runs Swift, gen_snapshot and the build hooks inside WSL2 (ADR-0017).',
      next:
          'install the toolchain with tools/setup-wsl-toolchain.sh, or set $distroVariable to the distribution that has it.',
    );
  }
  final [wslHome, distribution, wslUser, ...] = lines;

  final local =
      environment['LOCALAPPDATA'] ??
      '${environment['USERPROFILE']}\\AppData\\Local';
  final wordList = File('$local\\wincode\\leak-words.txt');
  final remote = await host('git', [
    '-C',
    project.path,
    'remote',
    'get-url',
    'origin',
  ]);
  final remoteName = remote.exitCode == 0
      ? '${remote.stdout}'
            .trim()
            .split(RegExp(r'[\\/:]'))
            .last
            .replaceFirst(RegExp(r'\.git$'), '')
      : null;
  final dartPackage = RegExp(
    r'^name:\s*(\S+)',
    multiLine: true,
  ).firstMatch(pubspec.existsSync() ? pubspec.readAsStringSync() : '')?[1];
  final request = PcBuildRequest(
    project: project,
    dartPackage: dartPackage,
    flutterRoot: plan.flutterRoot,
    folders:
        folders ??
        PcBuildFolders(
          windows: Directory(windowsBuildRoot),
          linux: linuxBuildRoot,
          distribution: '\\\\wsl.localhost\\$distribution',
        ),
    configuration: config.configuration,
    flavor: config.flavor,
    target: config.target ?? 'lib/main.dart',
    buildName: plan.name,
    buildNumber: plan.number,
    bundleId: config.bundleId,
    teamId: config.teamId,
    displayName: config.displayName,
    output: config.output,
    wslHome: wslHome,
    assetStore: Directory('${environment['USERPROFILE']}\\.wincode\\resources'),
    recipeSha256: assetRecipePinnedSha256,
    hashes: ArtifactHashes(File('$local\\wincode\\engine-artifacts.json')),
    leakWords: [
      ...pcLeakWords(
        windowsUser: environment['USERNAME'],
        wslUser: wslUser,
        machineName: Platform.localHostname,
        projectPath: project.absolute.path,
        remoteName: remoteName,
        appName: dartPackage,
      ),
      if (wordList.existsSync()) ...readLeakWordList(wordList),
    ],
    run: run,
    host: host,
    log: log,
    warn: warn,
    catalogCompiler: config.catalogCompiler,
    publicRepositoryName: config.publicRepositoryName,
  );
  return (request: request, distribution: distribution);
}

/// Runs [work] of the pure lane, and gives the finding of what stopped it, or null when nothing did.
Future<Finding?> _stopOf(Future<void> Function() work) async {
  try {
    await work();
    return null;
  } on WincodeException catch (e) {
    return Finding.fail('pc-build', e);
  } on PcBuildException catch (e) {
    return _pcFailure(e.message, next: e.next);
  } on BuildRootException catch (e) {
    return _pcFailure(
      e.message,
      why: 'the build folder is winCode\'s own (ADR-0017, section 4).',
    );
  } on BuildHookException catch (e) {
    return _pcFailure(
      e.message,
      why: 'winCode runs the build hooks itself (ADR-0010).',
    );
  } on PathLeakException catch (e) {
    return _pcFailure(
      e.message,
      why: 'nothing that names a person, a home folder or the project may go to Apple (ADR-0017, section 4).',
      next: e.next,
    );
  } on AssetInputsException catch (e) {
    return _pcFailure('the catalogs: ${e.message}');
  } on FormatException catch (e) {
    return _pcFailure(e.message);
  } on ProcessException catch (e) {
    return _pcFailure(
      '${e.executable} failed (exit code ${e.errorCode}): ${e.message}',
    );
  } on FileSystemException catch (e) {
    return _pcFailure(
      '${e.path} cannot be read or written: ${e.osError?.message ?? e.message}',
    );
  }
}

Future<Directory?> _flutterRoot(
  Map<String, String> environment,
  RunProcess host,
) async {
  final root = environment['FLUTTER_ROOT'];
  if (root != null && root.trim().isNotEmpty) return Directory(root.trim());
  final where = await host(Platform.isWindows ? 'where.exe' : 'which', [
    'flutter',
  ]);
  if (where.exitCode != 0) return null;
  final flutter = const LineSplitter()
      .convert('${where.stdout}')
      .firstOrNull
      ?.trim();
  if (flutter == null || flutter.isEmpty) return null;
  return File(flutter).parent.parent;
}

String? _flutterVersion(Directory root) {
  try {
    if (jsonDecode(
          File('${root.path}/bin/cache/flutter.version.json')
              .readAsStringSync(),
        )
        case {'frameworkVersion': final String v}) {
      return v;
    }
  } on Object {
    // An SDK that never ran.
  }
  return null;
}

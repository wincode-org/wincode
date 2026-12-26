import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'asset_inputs.dart';
import 'asset_resources.dart';
import 'build_root.dart';
import 'process.dart';

/// A stop of `wincode build --lane pc` that the design asks for (ADR-0017): what was found, and what to do.
class PcBuildException implements Exception {
  const PcBuildException(this.message, {this.next});

  final String message;
  final String? next;

  @override
  String toString() => 'PcBuildException: $message';
}

/// The neutral build folders of a pure-lane build on a Windows host with WSL2 (ADR-0017, section 4): [windows] (in which
/// Dart reads and writes), and [linux] inside the WSL2 distribution, which the processes of the build see by that path
/// and Dart by [onHost] (`\\wsl.localhost\<distribution>` + the path). On a Linux host [distribution] is empty, and the
/// two views are the same.
class PcBuildFolders {
  PcBuildFolders({
    required this.windows,
    required this.linux,
    required this.distribution,
  });

  final Directory windows;
  final String linux;

  /// `\\wsl.localhost\<distribution>`, or empty on a Linux host.
  final String distribution;

  /// [path], a path inside WSL2, as this process reads it.
  Directory onHost(String path) => Directory(
    distribution.isEmpty ? path : '$distribution${path.replaceAll('/', r'\')}',
  );

  Directory get linuxOnHost => onHost(linux);

  /// The Windows side: the copy of the commit, the kernel and `App`, the runner package, the bundles before assembly.
  Directory get app => Directory('${windows.path}/app');
  Directory get out => Directory('${windows.path}/out');
  Directory get snap => Directory('${windows.path}/snap');
  Directory get runnerLayout => Directory('${windows.path}/runner-layout');

  /// The WSL2 side: the plugins' packages, the runner package, SwiftPM's scratch folder, the engine, the `actool`
  /// stand-in, the build hooks and the sources of the catalogs' hash.
  String get pub => '$linux/pub';
  String get layout => '$linux/layout';
  String get scratch => '$linux/scratch';
  String get fw => '$linux/fw';
  String get stubs => '$linux/stubs';
  String get hooks => '$linux/hooks';
  String get assets => '$linux/assets';
}

/// Owns both build folders for one build (ADR-0017, section 4): [BuildRoot.acquire] on the Windows side (the marker, the
/// lock for the whole PC, then emptying), and the same rule on the WSL2 side, run inside WSL2 by [run]: a folder made by
/// winCode is emptied, a missing one is made with its marker, and anything else stops the build untouched. The lock of
/// the Windows side covers both, so it is taken first. The caller releases the returned root at the end.
Future<BuildRoot> prepareBuildRoot(
  PcBuildFolders folders, {
  required RunProcess run,
}) async {
  final root = BuildRoot.acquire(folders.windows.path);
  try {
    await _linuxRoot(folders, _linuxOwnedScript + _linuxEmptyScript, run);
  } catch (_) {
    root.release();
    rethrow;
  }
  return root;
}

/// Stops when one of the build folders exists and winCode did not make it, as [prepareBuildRoot] does, and only looks:
/// nothing is made, locked or emptied. Whether another build holds them is known only when a build takes them.
Future<void> requireBuildRootsOwned(
  PcBuildFolders folders, {
  required RunProcess run,
}) async {
  BuildRoot.requireOwned(folders.windows.path);
  await _linuxRoot(folders, _linuxOwnedScript, run);
}

Future<void> _linuxRoot(
  PcBuildFolders folders,
  String script,
  RunProcess run,
) async {
  final result = await run('sh', ['-c', script, 'sh', folders.linux]);
  if (result.exitCode == 3) {
    throw BuildRootException(
      BuildRootProblem.notOwned,
      '${folders.linux} in WSL2 exists and winCode did not make it (it has no $buildRootMarker), or it is not a '
      'folder. It is left as it is. Move it away, or create $buildRootMarker in it to hand it to winCode, which then '
      'empties it before every build',
    );
  }
  if (result.exitCode != 0) {
    throw PcBuildException(
      'the build folder ${folders.linux} in WSL2 could not be prepared: ${result.stderr}'
          .trim(),
    );
  }
}

const _linuxOwnedScript =
    r'd=$1; m="$d/.wincode-build-root"; '
    r'if [ -L "$d" ] || { [ -e "$d" ] && [ ! -d "$d" ]; }; then exit 3; fi; '
    r'if [ -d "$d" ] && [ ! -f "$m" ]; then exit 3; fi; ';

const _linuxEmptyScript =
    r'if [ -d "$d" ]; then '
    r'find "$d" -mindepth 1 -maxdepth 1 ! -name .wincode-build-root -exec rm -rf {} + || exit 4; '
    r'else mkdir -p "$d" && printf "%s\n" "winCode made this folder (ADR-0017). It is emptied before every build." > "$m" || exit 4; fi';

/// Copies the tracked files of the commit checked out in [project] into [into], and returns the commit, as [readCommit]
/// reads and checks it. Git writes them, with the line ends of the commit and of the repository's `.gitattributes`. The
/// files on disk can have others: Git for Windows makes CRLF of LF by default (`core.autocrlf`), and a text asset would
/// go into the IPA with it (ADR-0023).
Future<String> copyCommit({
  required Directory project,
  required Directory into,
  RunProcess git = runProcess,
}) async {
  final commit = await readCommit(project: project, git: git);
  Future<String> output(List<String> arguments) async {
    final r = await git('git', ['-C', project.path, ...arguments]);
    if (r.exitCode != 0) {
      throw PcBuildException(
        'the files of commit $commit cannot be written to ${into.path}: ${r.stderr}'
            .trim(),
      );
    }
    return '${r.stdout}'.trim();
  }

  // Git writes a file by its path from the root of the repository, also when the app is a folder in it.
  final folder = await output(['rev-parse', '--show-prefix']);
  final tree = folder.isEmpty ? into : Directory('${into.path}.commit');
  tree.createSync(recursive: true);
  await output([
    for (final setting in [
      'core.autocrlf=false',
      'core.eol=lf',
      'core.longpaths=true',
    ]) ...['-c', setting],
    'checkout-index',
    '--all',
    '--ignore-skip-worktree-bits',
    '--prefix=${tree.absolute.path.replaceAll(r'\', '/')}/',
  ]);
  if (folder.isNotEmpty) {
    Directory('${tree.path}/$folder').renameSync(into.path);
    tree.deleteSync(recursive: true);
  }
  return commit;
}

/// A checkout that pub made of a git package: the folder's name ends in the commit.
final _pubCheckout = RegExp(r'^(.*/git/[^/]+-([0-9a-f]{40}))/');

/// Stops on a package of the app in [project] that pub fetched from git and that git checked out with CRLF line ends:
/// its licence goes into the app's notices, and its text assets into the app, so the IPA would not be the one that a
/// checkout with LF gives (ADR-0023). The packages are those of the last `flutter pub get`, as far as `pubspec.lock`
/// still names them. Only reads: the checkouts are pub's, and other apps use them too.
Future<void> requireGitPackagesWithLf(
  Directory project, {
  RunProcess git = runProcess,
}) async {
  final config = File('${project.path}/.dart_tool/package_config.json');
  final lock = File('${project.path}/pubspec.lock');
  if (!config.existsSync() || !lock.existsSync()) return;
  final locked = lock.readAsStringSync();
  final json = jsonDecode(config.readAsStringSync()) as Map<String, Object?>;
  for (final package
      in (json['packages']! as List).cast<Map<String, Object?>>()) {
    final root = Directory.fromUri(
      config.absolute.uri.resolve('${package['rootUri']}/'),
    ).path.replaceAll(r'\', '/');
    final checkout = _pubCheckout.firstMatch(root);
    if (checkout == null || !locked.contains(checkout[2]!)) continue;
    final listed = await git('git', ['-C', root, 'ls-files', '--eol']);
    if (listed.exitCode != 0) {
      throw PcBuildException(
        'the package ${package['name']}, which pub fetched from git, cannot be read in $root: ${listed.stderr}'
            .trim(),
      );
    }
    final changed = const LineSplitter()
        .convert('${listed.stdout}')
        .where(
          (line) =>
              line.startsWith('i/lf') &&
              line.contains(RegExp(r' w/(crlf|mixed) ')) &&
              !line.contains('eol=crlf'),
        )
        .length;
    if (changed == 0) continue;
    throw PcBuildException(
      'the package ${package['name']}, which pub fetched from git, has Windows line ends (CRLF) in $changed '
      'file${changed == 1 ? '' : 's'} that have LF in its commit, because of the git setting core.autocrlf. They would '
      "change the app's notices and the package's text assets",
      next: [
        "run these commands, which check out pub's copy again with LF, then run wincode again:\n",
        for (final command in [
          'config core.autocrlf false',
          'config core.eol lf',
          'read-tree --empty',
          'reset --hard',
        ])
          '    git -C "${checkout[1]}" $command',
      ].join('\n'),
    );
  }
}

/// The commit checked out in [project], which may be a folder of a larger repository: only its own files are checked. A tracked file of it that differs from the commit stops
/// the build: what is built is a commit (ADR-0017, section 4). So does one that is a link or a submodule. [git] runs
/// `git` on this machine.
Future<String> readCommit({
  required Directory project,
  RunProcess git = runProcess,
}) async {
  Future<String> output(List<String> arguments) async {
    final r = await git('git', ['-C', project.path, ...arguments]);
    if (r.exitCode != 0) {
      throw PcBuildException(
        '${project.path} is not a git checkout that winCode can read: git ${arguments.first} failed: ${r.stderr}'
            .trim(),
        next: 'build from the app\'s git repository; the pure lane builds a commit (ADR-0017, section 4).',
      );
    }
    return '${r.stdout}';
  }

  // Exit 1 and no message: a repository whose first commit is still to be made.
  final head = await git('git', [
    '-C',
    project.path,
    'rev-parse',
    '--verify',
    '--quiet',
    'HEAD',
  ]);
  final inRepository = _inRepository(project);
  if (head.exitCode == 1 || head.exitCode != 0 && !inRepository) {
    throw PcBuildException(
      'the app ${inRepository ? 'has no commit yet' : 'is not in a git repository'}, and the pure lane builds a '
      'commit (ADR-0017, section 4)',
      next: [
        "run these commands in the app's folder, then run wincode again:\n",
        if (!inRepository) '    git init',
        '    git add .',
        '    git commit -m "First commit"',
      ].join('\n'),
    );
  }
  final changed = (await output([
    'status',
    '--porcelain',
    '--untracked-files=no',
    '--',
    '.',
  ])).trim();
  if (changed.isNotEmpty) {
    throw PcBuildException(
      '${const LineSplitter().convert(changed).length} tracked file(s) of the app differ from the commit',
      next:
          'commit or undo the changes: the pure lane builds the checked-out commit, so that the build manifest can '
          'name what was built.',
    );
  }
  final files = [
    for (final f in (await output(['ls-files', '-z'])).split('\x00'))
      if (f.isNotEmpty) f,
  ];
  for (final path in files) {
    if (FileSystemEntity.typeSync(
          '${project.path}/$path',
          followLinks: false,
        ) !=
        FileSystemEntityType.file) {
      throw PcBuildException(
        '$path is tracked and is not a regular file (a link or a submodule), which the pure lane does not copy yet',
      );
    }
  }
  return '${head.stdout}'.trim();
}

/// Whether [folder] or a folder above it holds a `.git`, whatever git says about it: a repository that git refuses to
/// read is one too.
bool _inRepository(Directory folder) {
  for (var d = folder.absolute; ; d = d.parent) {
    if (FileSystemEntity.typeSync('${d.path}/.git') !=
        FileSystemEntityType.notFound) {
      return true;
    }
    if (d.parent.path == d.path) return false;
  }
}

/// Where Flutter publishes the artifacts of an engine (`flutter_infra_release`), by engine commit.
const flutterArtifacts =
    'https://storage.googleapis.com/flutter_infra_release/flutter';

/// The SHA-256 of each published artifact that winCode used, recorded the first time ([record]) and checked every time
/// after (ADR-0017, as `wincode doctor --sign` does for zsign). A JSON file outside every repository.
class ArtifactHashes {
  ArtifactHashes(this.file);

  final File file;

  Map<String, Object?> _read() {
    try {
      if (jsonDecode(file.readAsStringSync()) case {
        'artifacts': final Map<String, Object?> all,
      }) {
        return all;
      }
    } on Object {
      // No record yet, or one that cannot be read.
    }
    return {};
  }

  String? operator [](String key) => switch (_read()[key]) {
    final String hash => hash,
    _ => null,
  };

  void record(String key, String sha256) {
    final all = {..._read(), key: sha256};
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({'artifacts': all})}\n',
    );
  }
}

/// Puts the artifact [name] of [engine] (such as `dart-sdk-linux-x64.zip` or `ios-release/artifacts.zip`) at
/// `<folder>/<name>` inside WSL2, downloading it once, and checks its SHA-256 against [hashes]: the first use records
/// it, and a later file with another hash stops the build. Returns the file's path.
Future<String> provideEngineArtifact({
  required String engine,
  required String name,
  required String folder,
  required ArtifactHashes hashes,
  required RunProcess run,
}) async {
  final path = '$folder/$name';
  final url = '$flutterArtifacts/$engine/$name';
  final got = await run('sh', [
    '-c',
    r'[ -f "$2" ] || { mkdir -p "$(dirname "$2")" && curl -fsSL --retry 3 -o "$2.part" "$1" && mv "$2.part" "$2"; } '
        r'&& sha256sum "$2"',
    'sh',
    url,
    path,
  ]);
  final hash = '${got.stdout}'.split(RegExp(r'\s')).first;
  if (got.exitCode != 0 || !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
    throw PcBuildException(
      'Flutter\'s $name for engine ${engine.substring(0, 10)} could not be fetched into WSL2: ${got.stderr}'
          .trim(),
      next: 'check that WSL2 reaches storage.googleapis.com and has curl and sha256sum.',
    );
  }
  final key = '$engine/$name';
  final recorded = hashes[key];
  if (recorded == null) {
    hashes.record(key, hash);
  } else if (recorded != hash) {
    throw PcBuildException(
      '$path has the SHA-256 $hash, and winCode recorded $recorded for it in ${hashes.file.path} when it was first used',
      next:
          'delete the file in WSL2 so that winCode fetches it again; if Google really published a new file for the same '
          'engine, delete its line in the record first.',
    );
  }
  return path;
}

/// Unpacks [paths] of the zip file [zip] into [into] inside WSL2, once: when [marker] is there already, nothing runs.
Future<void> unzipOnce({
  required String zip,
  required String into,
  required String marker,
  List<String> paths = const [],
  required RunProcess run,
}) async {
  final r = await run('sh', [
    '-c',
    r'z=$1; d=$2; m=$3; shift 3; [ -e "$d/$m" ] || { mkdir -p "$d" && unzip -q -o "$z" "$@" -d "$d"; }',
    'sh',
    zip,
    into,
    marker,
    ...paths,
  ]);
  if (r.exitCode != 0) {
    throw PcBuildException(
      '$zip could not be unpacked into $into: ${r.stderr}'.trim(),
    );
  }
}

/// The `actool` that `swift build` finds first on its `PATH` (ADR-0017, section 1, the maintainer's decision 6). It
/// compiles nothing and writes nothing that ships: it answers the version probe, makes the empty output folder, the
/// partial property list, the dependency file and the asset-symbol sources that `swift build` asks for, and writes each
/// command line to [log]. The build then fails unless the cloud job's manifest delivers a catalog for every one.
String actoolStandIn({required String log}) {
  final quoted = "'${log.replaceAll("'", r"'\''")}'";
  return '''
#!/bin/sh
# winCode's actool stand-in (ADR-0017). Written into the build folder; do not edit. It compiles nothing.
printf '%s\\n' "\$*" >>$quoted
head='<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">'
for a in "\$@"; do
  if [ "\$a" = --version ]; then
    printf '%s\\n%s\\n' "\$head" '<dict><key>com.apple.actool.version</key><dict><key>bundle-version</key><string>0</string><key>short-bundle-version</key><string>0</string></dict></dict></plist>'
    exit 0
  fi
done
while [ \$# -gt 0 ]; do
  flag=\$1; shift
  [ \$# -gt 0 ] || break
  case \$flag in
    --compile) mkdir -p "\$1" ;;
    --output-partial-info-plist) mkdir -p "\$(dirname "\$1")" && printf '%s\\n%s\\n' "\$head" '<dict/></plist>' >"\$1" ;;
    --export-dependency-info) mkdir -p "\$(dirname "\$1")" && printf '\\000actool-stand-in\\000' >"\$1" ;;
    --generate-swift-asset-symbols|--generate-objc-asset-symbols) mkdir -p "\$(dirname "\$1")" && printf '%s\\n' '// No asset symbols: winCode compiles no catalog here.' >"\$1" ;;
    --generate-asset-symbol-index) mkdir -p "\$(dirname "\$1")" && printf '%s\\n%s\\n' "\$head" '<dict/></plist>' >"\$1" ;;
  esac
done
exit 0
''';
}

/// The catalogs that `swift build` asked the stand-in to compile into a resource bundle, from its [log]: for each call
/// whose `--compile` folder is `<bundle name>-b.build/assetcatalog_output/thinned` (the bundle's own pass), the bundle
/// and the `.xcassets` folders it names, once each and in order. The version probe and the pass that compiles into the
/// products folder (it writes the target's asset symbols) are not bundle compiles. Any other `--compile` folder stops
/// the build: there is no rule for it.
List<({String bundle, List<String> catalogs})> catalogCompilesOf(String log) {
  final compiles = <String, List<String>>{};
  for (final line in const LineSplitter().convert(log)) {
    final args = line.split(' ');
    final at = args.indexOf('--compile');
    if (at < 0 || at + 1 >= args.length) continue;
    final folder = args[at + 1];
    final bundle = RegExp(r'/([^/]+)-b\.build/assetcatalog_output/thinned$')
        .firstMatch(folder);
    if (bundle == null) {
      if (folder.endsWith('/Products/Release-iphoneos')) continue;
      throw PcBuildException(
        'actool was asked to compile a catalog into $folder, which is no resource bundle, and winCode has no rule for '
        'that',
      );
    }
    final catalogs = compiles.putIfAbsent('${bundle[1]}.bundle', () => []);
    for (final a in args) {
      if (a.endsWith('.xcassets') && !catalogs.contains(a)) catalogs.add(a);
    }
  }
  return [for (final e in compiles.entries) (bundle: e.key, catalogs: e.value)];
}

/// Whether the catalog folder [catalog] holds no entry, only its `Contents.json`: Xcode's `actool` writes no
/// `Assets.car` for it (measured: the payments SDK's `StripeiOS.xcassets`, and build 18's `Stripe_Stripe.bundle`, which
/// has none).
bool isEmptyCatalog(Directory catalog) => catalog
    .listSync(recursive: true)
    .every(
      (e) =>
          e is Directory ||
          e.path.split(RegExp(r'[\\/]')).last == 'Contents.json' &&
              e.parent.path == catalog.path,
    );

/// The bundles whose catalogs the job must deliver, from the stand-in's [log] ([catalogCompilesOf]): those with a catalog
/// that is not empty ([isEmptyCatalog]). Each catalog is read at its real path inside WSL2 (`realpath`, run by [run]): a
/// local plugin's catalog is reached through the link that Flutter makes in the runner package, which points to an
/// absolute path in WSL2 that Windows cannot follow. [onHost] gives a WSL2 path as this process reads it.
Future<List<String>> bundlesNeedingCatalogs(
  String log, {
  required RunProcess run,
  required Directory Function(String path) onHost,
}) async {
  final bundles = <String>[];
  for (final c in catalogCompilesOf(log)) {
    var empty = true;
    for (final path in c.catalogs) {
      final r = await run('realpath', ['-e', path]);
      final real = '${r.stdout}'.trim();
      if (r.exitCode != 0 || !real.startsWith('/')) {
        throw PcBuildException(
          'the catalog $path, which swift build asked for, cannot be found in WSL2: ${r.stderr}'
              .trim(),
        );
      }
      empty = empty && isEmptyCatalog(onHost(real));
    }
    if (!empty) bundles.add(c.bundle);
  }
  return bundles;
}

/// Stops the build unless the cloud job's [manifest] delivers `Assets.car` for each bundle in [bundles] that `swift
/// build` asked a catalog of, and for the app's own catalog when [appCatalog]: the stand-in made none of them
/// (ADR-0017, section 1). [catalogCompiler] says that the app has the catalog compiler on, which makes no bundle's
/// catalog.
void requireCatalogsDelivered(
  List<String> bundles,
  AssetManifest? manifest, {
  bool appCatalog = false,
  bool catalogCompiler = false,
}) {
  final installs = {
    for (final f in manifest?.files ?? const <AssetManifestFile>[]) ?f.install,
  };
  final missing = [
    if (appCatalog && !installs.contains('Assets.car'))
      "the app's own catalog (Assets.car)",
    for (final b in bundles)
      if (!installs.contains('$b/Assets.car')) '$b/Assets.car',
  ];
  if (missing.isEmpty) return;
  throw PcBuildException(
    manifest == null
        ? 'the build needs compiled catalogs (${missing.join(', ')}) and has no result of the asset job'
        : "the asset job's result does not deliver ${missing.join(', ')}",
    next: catalogCompiler
        ? "list every package's catalog in wincode-assets.json and run the asset job for it (ADR-0016); the catalog "
              "compiler makes only the app's own."
        : 'list every catalog in wincode-assets.json and run the asset job for it (ADR-0016); winCode compiles no catalog '
              'on the PC.',
  );
}

/// A change to a package's sources that a build needs and that is recorded with the SHA-256 of its `git diff`
/// (third_party/README.md). It is made in the scratch checkout only.
class RecordedPatch {
  const RecordedPatch({
    required this.package,
    required this.folder,
    required this.what,
    required this.diffSha256,
  });

  /// The package's identity, which is the name of its checkout folder.
  final String package;

  /// The folder of the checkout whose Swift files the change reads.
  final String folder;
  final String what;
  final String diffSha256;
}

/// The recorded patches (third_party/README.md).
const recordedPatches = [
  RecordedPatch(
    package: 'stripe-ios-spm',
    folder: 'StripePaymentSheet/StripePaymentSheet/Source',
    what: 'the #Preview blocks of StripePaymentSheet removed, each with the @available line above it',
    diffSha256:
        '5cfd56da879e69a352e8478d62c85abda1442253ec04384275242331e8fc77e3',
  ),
];

/// [source] without its `#Preview` blocks: each `#Preview` line that directly follows an `@available` line is removed
/// with that line and every line up to the one that closes its braces. Other text is unchanged.
String removePreviewBlocks(String source) {
  final lines = source.split('\n');
  final kept = <String>[];
  for (var i = 0; i < lines.length; i++) {
    if (i + 1 < lines.length &&
        lines[i].trimLeft().startsWith('@available') &&
        lines[i + 1].trimLeft().startsWith('#Preview')) {
      var depth = 0;
      var opened = false;
      var end = i + 1;
      for (; end < lines.length; end++) {
        final opens = '{'.allMatches(lines[end]).length;
        depth += opens - '}'.allMatches(lines[end]).length;
        if (opens > 0) opened = true;
        if (opened && depth <= 0) break;
      }
      if (end == lines.length) {
        throw const FormatException('a #Preview block does not close');
      }
      i = end;
      continue;
    }
    kept.add(lines[i]);
  }
  return kept.join('\n');
}

/// Makes each recorded patch whose package SwiftPM checked out in [checkouts] (as [run] sees it; [checkoutsOnHost] is the
/// same folder as this process reads it), then checks the SHA-256 of the checkout's `git diff` against the record. A
/// different diff stops the build. Returns a line for each patch made, for the build manifest.
Future<List<String>> applyRecordedPatches({
  required String checkouts,
  required Directory checkoutsOnHost,
  required RunProcess run,
  List<RecordedPatch> patches = recordedPatches,
}) async {
  final made = <String>[];
  for (final patch in patches) {
    final folder = Directory(
      '${checkoutsOnHost.path}/${patch.package}/${patch.folder}',
    );
    if (!Directory('${checkoutsOnHost.path}/${patch.package}').existsSync()) {
      continue;
    }
    if (!folder.existsSync()) {
      throw PcBuildException(
        '${patch.package} has no folder ${patch.folder}, which its recorded patch changes',
        next: 'this version of the package needs its own measured patch (third_party/README.md).',
      );
    }
    final files =
        folder
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.swift'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    // SwiftPM leaves its checkouts read-only.
    final writable = await run('chmod', [
      '-R',
      'u+w',
      '$checkouts/${patch.package}/${patch.folder}',
    ]);
    if (writable.exitCode != 0) {
      throw PcBuildException(
        'the checkout of ${patch.package} cannot be patched: ${writable.stderr}'
            .trim(),
      );
    }
    for (final file in files) {
      final text = file.readAsStringSync();
      final changed = removePreviewBlocks(text);
      if (changed != text) file.writeAsStringSync(changed);
    }
    final diff = await run('git', [
      '-C',
      '$checkouts/${patch.package}',
      'diff',
    ]);
    final hash = sha256.convert(utf8.encode('${diff.stdout}')).toString();
    if (diff.exitCode != 0 || hash != patch.diffSha256) {
      throw PcBuildException(
        'the recorded patch of ${patch.package} (${patch.what}) gives a diff with the SHA-256 $hash, and the record '
        'says ${patch.diffSha256}',
        next:
            'this version of the package is not the one the patch was measured on: it needs its own measured patch '
            '(third_party/README.md).',
      );
    }
    made.add(
      '${patch.package}: ${patch.what}, diff sha256 ${patch.diffSha256}',
    );
  }
  return made;
}

/// A folder of another repository: its address, the commit and the path. They name one git tree for good.
typedef GitFolder = ({String url, String commit, String path});

/// The tree IDs that the asset job's results in [store] record for the folders of other repositories. A result records
/// every catalog that it was made from, so a folder that is missing here is in no stored result.
Map<GitFolder, String> storedTreeIds(Directory store) {
  final trees = <GitFolder, String>{};
  if (!store.existsSync()) return trees;
  for (final result in store.listSync().whereType<Directory>()) {
    final manifest = File('${result.path}/manifest.json');
    if (!manifest.existsSync()) continue;
    final Object? json;
    try {
      json = jsonDecode(manifest.readAsStringSync());
    } on FormatException {
      continue; // The build says what is wrong with a result that it needs.
    }
    if (json case {'catalogs': final List<Object?> catalogs}) {
      for (final catalog in catalogs) {
        if (catalog case {
          'tree_id': final String tree,
          'source': {
            'git': final String url,
            'commit': final String commit,
            'path': final String path,
          },
        }) {
          trees[(url: url, commit: commit, path: path)] = tree;
        }
      }
    }
  }
  return trees;
}

/// The `inputs_sha256` of the asset job (ADR-0016, section 4) for [inputs], computed on the PC: the tree ID of each
/// catalog's folder, from the app's repository [repo] by [git] for a folder of the app, and from a commit fetched into
/// [scratch] inside WSL2 by [run] for a folder of another repository (Git for Windows cannot read some trees, ADR-0016).
/// A folder that is in [known] is not fetched.
Future<String> pcAssetInputsSha256({
  required AssetInputs inputs,
  required String recipeSha256,
  required Directory repo,
  required String scratch,
  required RunProcess run,
  RunProcess git = runProcess,
  Map<GitFolder, String> known = const {},
}) async {
  final treeIds = <String, String>{};
  final fetched = <String, String>{};
  for (final catalog in inputs.catalogs) {
    final source = catalog.source;
    final ProcessResult tree;
    if (source.isGit) {
      if (known[(
            url: source.gitUrl!,
            commit: source.commit!,
            path: source.path,
          )]
          case final id?) {
        treeIds[catalog.name] = id;
        continue;
      }
      final key = '${source.gitUrl} ${source.commit}';
      final bare = fetched[key] ??= '$scratch/source-${fetched.length}.git';
      tree = await run('sh', [
        '-c',
        r'[ -d "$1" ] || { git init -q --bare "$1" && git -C "$1" fetch -q --depth 1 "$2" "$3"; } && '
            r'git -C "$1" rev-parse "$3:$4"',
        'sh',
        bare,
        source.gitUrl!,
        source.commit!,
        source.path,
      ]);
    } else {
      tree = await git('git', [
        '-C',
        repo.path,
        'rev-parse',
        'HEAD:${source.path}',
      ]);
    }
    final id = '${tree.stdout}'.trim();
    if (tree.exitCode != 0 || !RegExp(r'^[0-9a-f]{40}$').hasMatch(id)) {
      throw PcBuildException(
        'catalog ${catalog.name}: the folder ${source.path} could not be read from '
                '${source.isGit ? '${source.gitUrl} at ${source.commit}' : 'the app\'s commit'}: ${tree.stderr}'
            .trim(),
      );
    }
    treeIds[catalog.name] = id;
  }
  return assetInputsSha256(
    canonicalInputsText(inputs, recipeSha256: recipeSha256, treeIds: treeIds),
  );
}

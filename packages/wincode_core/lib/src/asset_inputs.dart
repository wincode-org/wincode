import 'dart:convert';
import 'dart:io';

import 'file_digest.dart';
import 'process.dart';

/// The inputs of the asset catalog job (docs/adr/0016-asset-catalog-cloud-job.md, sections 3 and 4): the input file
/// `wincode-assets.json`, the hash of its inputs, and the job's `plan` step that fetches the sources, checks them and
/// makes the hash. The hash is made here, once, and runs on the PC and in the job's `plan`, so that both get the same
/// value from the same commits.

/// The contract version of the input file, of the hash and of the manifest.
const assetsContract = 1;

class AssetInputsException implements Exception {
  AssetInputsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Where a catalog's folder comes from: a folder of the repository's checked-out commit ([repoPath]), or a folder of a
/// commit of another repository ([gitUrl], [commit]). Only a full commit names its inputs: a branch or a tag is refused.
class AssetSource {
  AssetSource.repo(this.path) : gitUrl = null, commit = null;

  AssetSource.git(this.gitUrl, this.commit, this.path);

  final String? gitUrl;
  final String? commit;
  final String path;

  bool get isGit => gitUrl != null;
}

class AssetCatalog {
  AssetCatalog({
    required this.name,
    required this.kind,
    required this.source,
    required this.install,
    this.appIcon,
    this.minimum,
  });

  final String name;

  /// `app` (the app's catalog) or `bundle` (a package's resource bundle).
  final String kind;
  final AssetSource source;

  /// The path inside `Runner.app` that the catalog's `Assets.car` goes to.
  final String install;
  final String? appIcon;

  /// Overrides [AssetInputs.minimum] for this catalog.
  final String? minimum;
}

class AssetInputs {
  AssetInputs({
    required this.xcodeVersion,
    required this.xcodeBuild,
    required this.platform,
    required this.minimum,
    required this.devices,
    required this.region,
    required this.catalogs,
  });

  /// Reads and checks an input file. Throws [AssetInputsException] with the reason.
  factory AssetInputs.parse(String text) {
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException catch (error) {
      throw AssetInputsException(
        'the input file is not JSON: ${error.message}',
      );
    }
    if (root is! Map<String, Object?>) {
      throw AssetInputsException('the input file must hold one JSON object');
    }
    if (root['format'] != assetsContract) {
      throw AssetInputsException(
        'format must be $assetsContract (this winCode reads only that)',
      );
    }
    final xcode = _object(root, 'xcode');
    final version = _token(xcode, 'version', _versionPattern, 'xcode');
    final build = _token(xcode, 'build', _namePattern, 'xcode');
    final platform = root['platform'];
    if (platform != 'iphoneos') {
      throw AssetInputsException('platform must be "iphoneos"');
    }
    final minimum = _token(root, 'minimum_deployment_target', _versionPattern);
    final devicesJson = root['target_devices'];
    if (devicesJson is! List ||
        devicesJson.isEmpty ||
        devicesJson.any((d) => d != 'iphone' && d != 'ipad') ||
        devicesJson.toSet().length != devicesJson.length) {
      throw AssetInputsException(
        'target_devices must list "iphone" and "ipad", each at most once',
      );
    }
    final region = root['development_region'] ?? 'en';
    if (region is! String || !_namePattern.hasMatch(region)) {
      throw AssetInputsException('development_region is not a region code');
    }
    final catalogsJson = root['catalogs'];
    if (catalogsJson is! List || catalogsJson.isEmpty) {
      throw AssetInputsException('catalogs must list at least one catalog');
    }
    final catalogs = <AssetCatalog>[];
    final names = <String>{};
    for (final item in catalogsJson) {
      if (item is! Map<String, Object?>) {
        throw AssetInputsException('each catalog must be a JSON object');
      }
      final catalog = _catalog(item);
      if (!names.add(catalog.name)) {
        throw AssetInputsException('two catalogs are named "${catalog.name}"');
      }
      catalogs.add(catalog);
    }
    return AssetInputs(
      xcodeVersion: version,
      xcodeBuild: build,
      platform: 'iphoneos',
      minimum: minimum,
      devices: [for (final d in devicesJson) d as String],
      region: region,
      catalogs: catalogs,
    );
  }

  final String xcodeVersion;
  final String xcodeBuild;
  final String platform;
  final String minimum;
  final List<String> devices;
  final String region;
  final List<AssetCatalog> catalogs;
}

final _namePattern = RegExp(r'^[A-Za-z0-9._-]+$');
final _versionPattern = RegExp(r'^[0-9]+(\.[0-9]+)*$');
final _commitPattern = RegExp(r'^[0-9a-f]{40}$');

Map<String, Object?> _object(Map<String, Object?> parent, String key) {
  final value = parent[key];
  if (value is! Map<String, Object?>) {
    throw AssetInputsException('$key must be a JSON object');
  }
  return value;
}

String _token(
  Map<String, Object?> parent,
  String key,
  RegExp pattern, [
  String where = '',
]) {
  final value = parent[key];
  if (value is! String || !pattern.hasMatch(value)) {
    throw AssetInputsException(
      '${where.isEmpty ? '' : '$where.'}$key is missing or malformed',
    );
  }
  return value;
}

/// A relative folder or file path that stays inside its root: no `..`, no drive, no backslash, no space.
String _relativePath(Object? value, String what) {
  if (value is! String ||
      value.isEmpty ||
      value.startsWith('/') ||
      value.contains('\\') ||
      value.contains(RegExp(r'\s')) ||
      value.contains(':') ||
      value
          .split('/')
          .any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw AssetInputsException(
      '$what must be a relative path with no "..", no space and no backslash',
    );
  }
  return value;
}

AssetCatalog _catalog(Map<String, Object?> json) {
  final name = _token(json, 'name', _namePattern);
  final kind = json['kind'];
  if (kind != 'app' && kind != 'bundle') {
    throw AssetInputsException('catalog $name: kind must be "app" or "bundle"');
  }
  final appIcon = json['app_icon'];
  if (kind == 'app' &&
      (appIcon is! String || !_namePattern.hasMatch(appIcon))) {
    throw AssetInputsException('catalog $name: an app catalog needs app_icon');
  }
  if (kind == 'bundle' && appIcon != null) {
    throw AssetInputsException('catalog $name: a bundle has no app_icon');
  }
  final install = _relativePath(json['install'], 'catalog $name: install');
  final minimum = json['minimum_deployment_target'];
  if (minimum != null &&
      (minimum is! String || !_versionPattern.hasMatch(minimum))) {
    throw AssetInputsException(
      'catalog $name: minimum_deployment_target is malformed',
    );
  }
  final sourceJson = json['source'];
  if (sourceJson is! Map<String, Object?>) {
    throw AssetInputsException('catalog $name: source must be a JSON object');
  }
  final AssetSource source;
  if (sourceJson.containsKey('repo') == sourceJson.containsKey('git')) {
    throw AssetInputsException(
      'catalog $name: source needs exactly one of "repo" and "git"',
    );
  }
  if (sourceJson.containsKey('repo')) {
    source = AssetSource.repo(
      _relativePath(sourceJson['repo'], 'catalog $name: source.repo'),
    );
  } else {
    final url = sourceJson['git'];
    final commit = sourceJson['commit'];
    if (url is! String || url.isEmpty || url.contains(RegExp(r'\s'))) {
      throw AssetInputsException('catalog $name: source.git is not a URL');
    }
    if (commit is! String || !_commitPattern.hasMatch(commit)) {
      throw AssetInputsException(
        'catalog $name: source.commit must be a full commit (40 lower-case hex '
        'characters); a branch name or a tag is refused, because only a full '
        'commit names its inputs',
      );
    }
    source = AssetSource.git(
      url,
      commit,
      _relativePath(sourceJson['path'], 'catalog $name: source.path'),
    );
  }
  if (!source.path.endsWith('.xcassets')) {
    throw AssetInputsException(
      'catalog $name: the source folder must be named *.xcassets',
    );
  }
  return AssetCatalog(
    name: name,
    kind: kind as String,
    source: source,
    install: install,
    appIcon: appIcon as String?,
    minimum: minimum as String?,
  );
}

/// The text that the hash is made of (section 4): one line each, in a fixed order. Every field is a token with no
/// space, so that the text cannot be read two ways. [treeIds] maps a catalog's name to the git tree ID of its folder.
String canonicalInputsText(
  AssetInputs inputs, {
  required String recipeSha256,
  required Map<String, String> treeIds,
}) {
  final lines = <String>[
    'wincode-assets $assetsContract',
    'xcode ${inputs.xcodeVersion} ${inputs.xcodeBuild}',
    'recipe $recipeSha256',
    'platform ${inputs.platform}',
    'minimum ${inputs.minimum}',
    'devices ${inputs.devices.join(',')}',
    'region ${inputs.region}',
    for (final c in inputs.catalogs)
      'catalog ${c.name} ${c.kind} ${c.appIcon ?? '-'} ${c.install} '
          '${c.minimum ?? '-'} ${treeIds[c.name] ?? (throw AssetInputsException('no tree ID for ${c.name}'))}',
  ];
  return '${lines.join('\n')}\n';
}

/// `inputs_sha256`: the SHA-256 of [canonicalInputsText], as lower-case hexadecimal.
String assetInputsSha256(String canonicalText) => sha256OfText(canonicalText);

/// What `plan` found for one catalog.
class PlannedCatalog {
  PlannedCatalog(this.catalog, this.treeId, this.folder);

  final AssetCatalog catalog;

  /// The git tree ID of the source folder, as git stores it (so equal on every machine for the same commit).
  final String treeId;

  /// The folder that holds the checked copy, relative to the plan's output folder: `inputs/<name>/<folder name>`.
  final String folder;
}

class AssetPlan {
  AssetPlan(this.inputs, this.recipeSha256, this.catalogs, this.canonicalText);

  final AssetInputs inputs;
  final String recipeSha256;
  final List<PlannedCatalog> catalogs;
  final String canonicalText;

  String get inputsSha256 => assetInputsSha256(canonicalText);

  /// `plan.json`, which the `compile` job reads. It holds no path of the user's machine.
  Map<String, Object?> toJson() => {
    'format': assetsContract,
    'inputs_sha256': inputsSha256,
    'recipe_sha256': recipeSha256,
    'xcode': {'version': inputs.xcodeVersion, 'build': inputs.xcodeBuild},
    'platform': inputs.platform,
    'minimum_deployment_target': inputs.minimum,
    'target_devices': inputs.devices,
    'development_region': inputs.region,
    'catalogs': [
      for (final p in catalogs)
        {
          'name': p.catalog.name,
          'kind': p.catalog.kind,
          'app_icon': p.catalog.appIcon,
          'minimum_deployment_target': p.catalog.minimum,
          'install': p.catalog.install,
          'tree_id': p.treeId,
          'folder': p.folder,
          'source': p.catalog.source.isGit
              ? {
                  'git': p.catalog.source.gitUrl,
                  'commit': p.catalog.source.commit,
                  'path': p.catalog.source.path,
                }
              : {'repo': p.catalog.source.path},
        },
    ],
  };
}

/// The job's `plan` step: checks the recipe against the input file, fetches each source, checks that it got the commit
/// it asked for, takes the git tree ID of the folder, copies the folder (as git stores it) to
/// `<out>/inputs/<name>/<folder name>`, and makes the hash. Nothing here needs a Mac, and nothing leaves [out].
///
/// [repoDir] is the checked-out repository (the `repo` sources are folders of its HEAD).
Future<AssetPlan> planAssetInputs({
  required AssetInputs inputs,
  required String recipeJson,
  required Directory repoDir,
  required Directory out,
  RunProcess run = runProcess,
}) async {
  final Object? recipe = jsonDecode(recipeJson);
  final recipeSha256 = assetRecipeSha256(recipe);
  final xcode = recipe is Map ? recipe['xcode'] : null;
  if (xcode is! Map ||
      xcode['version'] != inputs.xcodeVersion ||
      xcode['build'] != inputs.xcodeBuild) {
    throw AssetInputsException(
      'the recipe is valid for Xcode ${xcode is Map ? '${xcode['version']} (${xcode['build']})' : '?'}, '
      'and the input file asks for ${inputs.xcodeVersion} (${inputs.xcodeBuild}): the recipe is '
      'captured again for a new Xcode build, and this run stops before a Mac starts',
    );
  }
  final scratch = await Directory.systemTemp.createTemp('wincode-assets-');
  try {
    final planned = <PlannedCatalog>[];
    final fetched = <String, String>{};
    for (final catalog in inputs.catalogs) {
      final source = catalog.source;
      final String git;
      final String rev;
      if (source.isGit) {
        // One fetch for each URL and commit, whatever the number of catalogs that come from it (the four Stripe
        // catalogs are folders of one commit).
        final key = '${source.gitUrl}\n${source.commit}';
        git = fetched[key] ??= await _fetchCommit(
          run,
          '${scratch.path}${Platform.pathSeparator}source-${fetched.length}',
          catalog.name,
          source,
        );
        rev = source.commit!;
      } else {
        git = repoDir.path;
        rev = 'HEAD';
      }
      final treeId = (await _git(
        run,
        ['rev-parse', '$rev:${source.path}'],
        git,
        'catalog ${catalog.name}: the folder ${source.path} is not in the commit',
      )).trim();
      final folderName = source.path.split('/').last;
      final destination = Directory(
        '${out.path}${Platform.pathSeparator}inputs${Platform.pathSeparator}${catalog.name}',
      );
      await destination.create(recursive: true);
      final archive = File(
        '${scratch.path}${Platform.pathSeparator}${catalog.name}.tar',
      );
      await _git(
        run,
        [
          '-c',
          'core.autocrlf=false',
          'archive',
          '--format=tar',
          '-o',
          archive.path,
          rev,
          source.path,
        ],
        git,
        'catalog ${catalog.name}: git archive failed',
      );
      final tmp = await Directory(
        '${scratch.path}${Platform.pathSeparator}${catalog.name}-x',
      ).create();
      final tar = await run('tar', ['-xf', archive.path, '-C', tmp.path]);
      if (tar.exitCode != 0) {
        throw AssetInputsException(
          'catalog ${catalog.name}: tar could not unpack the folder: ${tar.stderr}',
        );
      }
      final unpacked = Directory(
        '${tmp.path}${Platform.pathSeparator}${source.path}',
      );
      await _checkCopy(run, scratch, tmp, source.path, treeId, catalog.name);
      await _copyTree(
        unpacked,
        Directory('${destination.path}${Platform.pathSeparator}$folderName'),
      );
      planned.add(
        PlannedCatalog(catalog, treeId, 'inputs/${catalog.name}/$folderName'),
      );
    }
    final text = canonicalInputsText(
      inputs,
      recipeSha256: recipeSha256,
      treeIds: {for (final p in planned) p.catalog.name: p.treeId},
    );
    return AssetPlan(inputs, recipeSha256, planned, text);
  } finally {
    await scratch.delete(recursive: true);
  }
}

Future<String> _git(
  RunProcess run,
  List<String> arguments,
  String? workingDirectory,
  String failure,
) async {
  final result = await run(
    'git',
    arguments,
    workingDirectory: workingDirectory,
  );
  if (result.exitCode != 0) {
    final reason = '${result.stderr}'.trim().split('\n').first;
    throw AssetInputsException('$failure${reason.isEmpty ? '' : ': $reason'}');
  }
  return '${result.stdout}';
}

Future<void> _copyTree(Directory from, Directory to) async {
  await to.create(recursive: true);
  await for (final entity in from.list(recursive: true, followLinks: false)) {
    final relative = entity.path.substring(from.path.length + 1);
    final target = '${to.path}${Platform.pathSeparator}$relative';
    if (entity is Directory) {
      await Directory(target).create(recursive: true);
    } else if (entity is File) {
      await entity.copy(target);
    }
  }
}

/// The SHA-256 of a recipe's canonical JSON: keys sorted, no space, one line. Taken from the parsed recipe and not from
/// the file's bytes, so that a checkout that changes line endings gives the same value; `tools/asset-recipe/compile.py`
/// makes the same value, and both tests hold it. The recipe is ASCII.
String assetRecipeSha256(Object? recipe) {
  final text = _canonicalJson(recipe);
  if (text.codeUnits.any((c) => c > 0x7e || (c < 0x20))) {
    throw AssetInputsException('the recipe must be plain ASCII');
  }
  return sha256OfText(text);
}

String _canonicalJson(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${_canonicalJson(value[k])}').join(',')}}';
  }
  if (value is List) return '[${value.map(_canonicalJson).join(',')}]';
  return jsonEncode(value);
}

/// Checks that the unpacked folder is, byte for byte, the tree that the hash names: git writes a tree from the files
/// as they are (no line-ending change, no ignore file, no attribute), and the tree ID must equal [treeId]. A copy that
/// differs, because of line endings or of an export attribute, stops the run before a Mac starts.
Future<void> _checkCopy(
  RunProcess run,
  Directory scratch,
  Directory unpackedRoot,
  String path,
  String treeId,
  String name,
) async {
  final gitDir = await Directory(
    '${scratch.path}${Platform.pathSeparator}$name-verify',
  ).create();
  await _git(
    run,
    ['init', '-q', gitDir.path],
    null,
    'git init for the check of $name',
  );
  final base = [
    '--git-dir=${gitDir.path}${Platform.pathSeparator}.git',
    '--work-tree=.',
    '-c',
    'core.autocrlf=false',
  ];
  await _git(
    run,
    [...base, 'add', '-A', '-f', '--', path],
    unpackedRoot.path,
    'catalog $name: reading the copy',
  );
  final copyTree = (await _git(
    run,
    [...base, 'write-tree', '--prefix=$path/'],
    unpackedRoot.path,
    'catalog $name: hashing the copy',
  )).trim();
  if (copyTree != treeId) {
    throw AssetInputsException(
      'catalog $name: the copy of $path is not the tree $treeId (it hashes to $copyTree); '
      'a line-ending change or an export attribute altered it',
    );
  }
}

/// Fetches [source]'s commit into a new repository at [git], and checks that it got the commit it asked for.
Future<String> _fetchCommit(
  RunProcess run,
  String git,
  String name,
  AssetSource source,
) async {
  await _git(run, ['init', '-q', git], null, 'git init for $name');
  await _git(
    run,
    ['fetch', '-q', '--depth', '1', source.gitUrl!, source.commit!],
    git,
    'fetching $name (${source.gitUrl} at ${source.commit}) failed',
  );
  final got = (await _git(
    run,
    ['rev-parse', 'FETCH_HEAD^{commit}'],
    git,
    'reading what was fetched for $name',
  )).trim();
  if (got != source.commit) {
    throw AssetInputsException(
      'catalog $name: asked for commit ${source.commit}, got $got',
    );
  }
  return git;
}

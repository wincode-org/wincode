import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'asset_inputs.dart';
import 'plist.dart';

/// The assembler side of the asset catalog job (docs/adr/0016-asset-catalog-cloud-job.md, section 7): takes the job's
/// output, `resources/<inputs_sha256>/` with its `manifest.json`, as the producer of the compiled asset catalogs and the
/// loose icon PNGs. It refuses output made for other inputs, checks every file against the manifest, and puts each
/// file at `Runner.app/<install>` without changing a byte.

class AssetManifestFile {
  AssetManifestFile({
    required this.path,
    required this.size,
    required this.sha256,
    required this.install,
    required this.row,
  });

  /// The file's path in the resources folder.
  final String path;
  final int size;
  final String sha256;

  /// Where it goes inside `Runner.app`, or null for a file that is only recorded (the partial `Info.plist`).
  final String? install;

  /// The row of `docs/producer-matrix.md` that the file stands for, or null.
  final int? row;
}

/// The `manifest.json` of the cloud job's result, or of the catalog compiler's files, which have the same shape
/// (ADR-0018, section 2): the first names its recipe, and the second its version.
class AssetManifest {
  AssetManifest({
    required this.inputsSha256,
    required this.recipeSha256,
    this.compilerVersion,
    required this.files,
    required this.warnings,
  });

  /// Reads a manifest. Throws [AssetInputsException] with the reason when it is not one that this winCode reads.
  factory AssetManifest.parse(String text) {
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException catch (error) {
      throw AssetInputsException('manifest.json is not JSON: ${error.message}');
    }
    if (root is! Map<String, Object?> || root['format'] != assetsContract) {
      throw AssetInputsException(
        'manifest.json is not a format $assetsContract manifest',
      );
    }
    final inputs = root['inputs_sha256'];
    final recipe = root['recipe_sha256'];
    final compiler = root['catalog_compiler'];
    final filesJson = root['files'];
    if (inputs is! String ||
        !_sha256Pattern.hasMatch(inputs) ||
        !(recipe is String && _sha256Pattern.hasMatch(recipe) ||
            recipe == null && compiler is String && compiler.isNotEmpty) ||
        filesJson is! List ||
        filesJson.isEmpty) {
      throw AssetInputsException(
        'manifest.json lacks inputs_sha256, recipe_sha256 or files',
      );
    }
    final files = <AssetManifestFile>[];
    final paths = <String>{};
    final installs = <String>{};
    for (final item in filesJson) {
      if (item is! Map<String, Object?>) {
        throw AssetInputsException(
          'a file entry of manifest.json is not an object',
        );
      }
      final path = _safePath(item['path'], 'a file path');
      final size = item['size'];
      final sha = item['sha256'];
      final install = item['install'];
      final row = item['row'];
      if (size is! int ||
          size < 0 ||
          sha is! String ||
          !_sha256Pattern.hasMatch(sha) ||
          (row != null && row is! int)) {
        throw AssetInputsException(
          'the entry for $path has a bad size, sha256 or row',
        );
      }
      if (install != null) _safePath(install, 'the install path of $path');
      if (!paths.add(path)) {
        throw AssetInputsException('$path is listed twice');
      }
      if (install != null && !installs.add(install as String)) {
        throw AssetInputsException('two files would be installed at $install');
      }
      files.add(
        AssetManifestFile(
          path: path,
          size: size,
          sha256: sha,
          install: install as String?,
          row: row as int?,
        ),
      );
    }
    final warnings = root['warnings'];
    return AssetManifest(
      inputsSha256: inputs,
      recipeSha256: recipe as String?,
      compilerVersion: recipe == null ? compiler as String : null,
      files: files,
      warnings: warnings is List ? [for (final w in warnings) '$w'] : const [],
    );
  }

  final String inputsSha256;

  /// The recipe of the cloud job, or null in the catalog compiler's manifest.
  final String? recipeSha256;

  /// The version of the catalog compiler, or null in the cloud job's manifest.
  final String? compilerVersion;
  final List<AssetManifestFile> files;
  final List<String> warnings;
}

final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');

/// A relative path that stays inside its root: no `..`, no drive, no backslash, no empty part.
String _safePath(Object? value, String what) {
  if (value is! String ||
      value.isEmpty ||
      value.startsWith('/') ||
      value.contains('\\') ||
      value.contains(':') ||
      value.split('/').any((p) => p.isEmpty || p == '.' || p == '..')) {
    throw AssetInputsException(
      '$what in manifest.json is not a safe relative path',
    );
  }
  return value;
}

/// How the build manifest names the catalog compiler as the origin of a file (ADR-0018, section 3): by the [version]
/// that [manifest], the bytes of its `manifest.json`, gives, and by their SHA-256.
String catalogCompilerOrigin(String version, List<int> manifest) =>
    'the catalog compiler $version, manifest ${sha256.convert(manifest)}';

/// Reads `<resources>/manifest.json`.
Future<AssetManifest> readAssetManifest(Directory resources) async {
  final file = File('${resources.path}${Platform.pathSeparator}manifest.json');
  if (!await file.exists()) {
    throw AssetInputsException(
      'there is no manifest.json in ${resources.path}',
    );
  }
  return AssetManifest.parse(await file.readAsString());
}

/// Refuses output made for other inputs, and any file that is not what the manifest says. [expectedInputsSha256] is the
/// hash that the caller makes over the *current* inputs ([planAssetInputs]); [expectedRecipeSha256] is the recipe's.
Future<void> verifyAssetResources(
  Directory resources,
  AssetManifest manifest, {
  required String expectedInputsSha256,
  String? expectedRecipeSha256,
}) async {
  if (manifest.inputsSha256 != expectedInputsSha256) {
    throw AssetInputsException(
      'these resources were made for the inputs ${manifest.inputsSha256}, '
      'and the current inputs are $expectedInputsSha256: they are not used',
    );
  }
  if (expectedRecipeSha256 != null &&
      manifest.recipeSha256 != expectedRecipeSha256) {
    throw AssetInputsException('these resources were made with another recipe');
  }
  for (final entry in manifest.files) {
    final file = File(
      '${resources.path}${Platform.pathSeparator}${entry.path}',
    );
    if (!await file.exists()) {
      throw AssetInputsException(
        '${entry.path} is in the manifest and is not there',
      );
    }
    final bytes = await file.readAsBytes();
    if (bytes.length != entry.size) {
      throw AssetInputsException(
        '${entry.path} has ${bytes.length} bytes, and the manifest says ${entry.size}',
      );
    }
    if (sha256.convert(bytes).toString() != entry.sha256) {
      throw AssetInputsException(
        '${entry.path} is not the file that the manifest names (SHA-256)',
      );
    }
  }
}

class PlacedAsset {
  PlacedAsset(this.install, this.replaced, this.row);

  final String install;

  /// True when a file was already there (the Xcode-built copy's) and was replaced.
  final bool replaced;
  final int? row;
}

/// Puts each file that has an install path at `<appDir>/<install>`, byte for byte. It calls no check: use
/// [assembleAssetResources], which verifies first.
Future<List<PlacedAsset>> placeAssetResources(
  Directory resources,
  AssetManifest manifest,
  Directory appDir,
) async {
  final placed = <PlacedAsset>[];
  for (final entry in manifest.files) {
    final install = entry.install;
    if (install == null) continue;
    final target = File(
      '${appDir.path}${Platform.pathSeparator}${install.replaceAll('/', Platform.pathSeparator)}',
    );
    final replaced = await target.exists();
    await target.parent.create(recursive: true);
    await File('${resources.path}${Platform.pathSeparator}${entry.path}')
        .copy(target.path);
    placed.add(PlacedAsset(install, replaced, entry.row));
  }
  return placed;
}

/// The keys of [partial] (the job's `partial-Info.plist`, which holds the icon keys) that [info] does not hold, or holds
/// with another value. Reports only; taking those keys from the partial plist is a later step (ADR-0016, section 7).
List<String> iconKeyDifferences(Object? partial, Object? info) {
  if (partial is! Map || info is! Map) {
    return ['a property list is not a dictionary'];
  }
  final differences = <String>[];
  for (final key in partial.keys.cast<String>()) {
    if (!info.containsKey(key)) {
      differences.add(
        '$key is in the partial Info.plist and not in the Info.plist',
      );
    } else if (jsonEncode(_plain(partial[key])) !=
        jsonEncode(_plain(info[key]))) {
      differences.add(
        '$key differs between the partial Info.plist and the Info.plist',
      );
    }
  }
  return differences;
}

Object? _plain(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final k in keys) k: _plain(value[k])};
  }
  if (value is List) return [for (final v in value) _plain(v)];
  if (value is Uint8List) return base64Encode(value);
  if (value is DateTime) return value.toIso8601String();
  return value;
}

/// The job's `partial-Info.plist` of the app's catalog: the keys that `actool` makes for the app icon (`CFBundleIcons` and
/// `CFBundleIcons~ipad`), which Xcode puts into the app's `Info.plist`. It is the file of [resources] that the manifest
/// names, after its size and SHA-256 are checked against the manifest. Null when the output has none; more than one is
/// an error, since the merge could not tell which is the app's. The rest of the output is verified by
/// [verifyAssetResources], which the caller runs.
Future<PlistMap?> assetPartialInfoPlist(Directory resources) async {
  final manifest = await readAssetManifest(resources);
  final partials = [
    for (final f in manifest.files)
      if (f.path.endsWith('/partial-Info.plist') ||
          f.path == 'partial-Info.plist')
        f,
  ];
  if (partials.isEmpty) return null;
  if (partials.length > 1) {
    throw AssetInputsException(
      'the job output has ${partials.length} partial Info.plist files, and only the app\'s catalog makes one',
    );
  }
  final entry = partials.single;
  final bytes = await File(
    '${resources.path}${Platform.pathSeparator}${entry.path}',
  ).readAsBytes();
  if (bytes.length != entry.size ||
      sha256.convert(bytes).toString() != entry.sha256) {
    throw AssetInputsException(
      '${entry.path} is not the file that manifest.json records (size or SHA-256)',
    );
  }
  final value = parsePlistBytes(bytes);
  if (value is! PlistMap) {
    throw AssetInputsException(
      '${entry.path} is not a property list that holds a dictionary',
    );
  }
  return value;
}

/// [info] with the keys of [partial], the job's partial `Info.plist`, put in: what Xcode does with the output of `actool`
/// (ADR-0016, section 7). A key that [info] lacks is added. A key that it has with the same value stays. A key that it has
/// with another value is a conflict, which throws an [AssetInputsException] that names the key: the project's own
/// `Info.plist` and the catalog disagree about the icon, and neither is guessed to be right.
PlistMap mergeAssetPartialPlist(PlistMap info, PlistMap partial) {
  final merged = {...info};
  for (final MapEntry(:key, :value) in partial.entries) {
    if (merged.containsKey(key) &&
        jsonEncode(_plain(merged[key])) != jsonEncode(_plain(value))) {
      throw AssetInputsException(
        '$key is in the Info.plist and in the partial Info.plist of the catalog, with other values',
      );
    }
    merged[key] = value;
  }
  return merged;
}

class AssetAssembly {
  AssetAssembly(this.manifest, this.placed, this.iconDifferences);

  final AssetManifest manifest;
  final List<PlacedAsset> placed;

  /// What differs between the job's partial `Info.plist` and the `Info.plist` given, empty when none was given.
  final List<String> iconDifferences;
}

/// The assembler's whole step: reads the manifest, refuses output made for other inputs, checks every SHA-256, places
/// the files, and reports how the icon keys of the job's partial `Info.plist` differ from [infoPlist]'s.
Future<AssetAssembly> assembleAssetResources({
  required Directory resources,
  required String expectedInputsSha256,
  required Directory appDir,
  String? expectedRecipeSha256,
  File? infoPlist,
}) async {
  final manifest = await readAssetManifest(resources);
  await verifyAssetResources(
    resources,
    manifest,
    expectedInputsSha256: expectedInputsSha256,
    expectedRecipeSha256: expectedRecipeSha256,
  );
  final placed = await placeAssetResources(resources, manifest, appDir);
  var differences = <String>[];
  final partial = manifest.files
      .where((f) => f.path.endsWith('/partial-Info.plist'))
      .firstOrNull;
  if (partial != null && infoPlist != null) {
    differences = iconKeyDifferences(
      parsePlistBytes(
        await File('${resources.path}${Platform.pathSeparator}${partial.path}')
            .readAsBytes(),
      ),
      parsePlistBytes(await infoPlist.readAsBytes()),
    );
  }
  return AssetAssembly(manifest, placed, differences);
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'asset_inputs.dart' show AssetInputsException;
import 'asset_resources.dart';
import 'path_leak.dart';
import 'plist.dart';
import 'zip.dart';
import 'zip_writer.dart';

/// Who makes a file of the app (ADR-0017, section 1). The list is closed on purpose: a file that none of these made has
/// no place in the app, and the `actool` stand-in that lets `swift build` run is not one of them (ADR-0017).
enum Producer {
  /// The main executable: `swift build` with the Darwin SDK and `lld` (matrix row 1).
  runner(1),

  /// `App.framework/App`: `gen_snapshot` built on Linux (row 2).
  appSnapshot(2),

  /// `App.framework`'s `Info.plist` and `flutter_assets`: Flutter's tool and `impellerc` (row 3).
  flutterAssets(3),

  /// `Flutter.framework`: Google's published engine artifact (row 4).
  engine(4),

  /// A framework made from a package's build hook (row 5).
  nativeAsset(5),

  /// A package's resource bundle: `swift build` copies the files, winCode writes the `Info.plist` (row 6).
  resourceBundle(6),

  /// Compiled asset catalogs and the loose icon PNGs: the cloud job of ADR-0016 (rows 7 to 9, given per file).
  assetCatalogJob(null),

  /// The app's own `Assets.car` and the loose icon PNGs: the catalog compiler of ADR-0018 (rows 8 and 9, given per file).
  catalogCompiler(null),

  /// The app's `Info.plist`: the project's file merged with the build settings (row 11).
  infoPlist(11),

  /// `PkgInfo`, `AppFrameworkInfo.plist` and the app's privacy manifest, from the project (row 12).
  rootFile(12);

  const Producer(this.row);

  /// The row of `docs/producer-matrix.md`, or null when each file names its own.
  final int? row;
}

/// One file of the app, by its path from the `.app` folder, with where its bytes are.
class AppFile {
  AppFile._(this.path, this._bytes, this._file, this.row);

  final String path;
  final Uint8List? _bytes;
  final File? _file;

  /// The matrix row of this file when it differs from its part's producer's.
  final int? row;

  Uint8List read() => _bytes ?? _file!.readAsBytesSync();
}

/// Files of one producer and one origin. Every file of the app is in exactly one part: [Producer] says who made it, and
/// [from] says what it was made from (the app's commit, a plugin and its version, the engine version, the cloud job's
/// `inputs_sha256`, a recorded patch), which the build manifest keeps.
class AppPart {
  AppPart._(this.producer, this.from, this.files) {
    if (from.trim().isEmpty) {
      throw ArgumentError.value(
        from,
        'from',
        'a part says what it was made from',
      );
    }
  }

  /// One file whose bytes are in memory.
  AppPart.bytes(
    String path,
    Uint8List bytes, {
    required Producer producer,
    required String from,
  }) : this._(producer, from, [AppFile._(_safe(path), bytes, null, null)]);

  /// One file on disk.
  AppPart.file(
    String path,
    File file, {
    required Producer producer,
    required String from,
  }) : this._(producer, from, [AppFile._(_safe(path), null, file, null)]);

  /// Every regular file below [directory], at [path] in the app (`''` for the app's own folder), in whatever depth.
  /// A link, or anything else that is not a regular file, throws a [FormatException]: it has no bytes to attribute.
  factory AppPart.directory(
    String path,
    Directory directory, {
    required Producer producer,
    required String from,
  }) {
    final base = directory.absolute.path
        .replaceAll(r'\', '/')
        .replaceFirst(RegExp(r'/+$'), '');
    final prefix = path.isEmpty ? '' : '${_safe(path)}/';
    final files = <AppFile>[];
    for (final entity in directory.listSync(
      recursive: true,
      followLinks: false,
    )) {
      final relative = entity.absolute.path
          .replaceAll(r'\', '/')
          .substring(base.length + 1);
      switch (FileSystemEntity.typeSync(entity.path, followLinks: false)) {
        case FileSystemEntityType.directory:
          continue;
        case FileSystemEntityType.file:
          files.add(
            AppFile._('$prefix$relative', null, File(entity.path), null),
          );
        default:
          throw FormatException(
            '$prefix$relative is not a regular file (a link, or another kind of entry), so it has no bytes to attribute to ${producer.name}',
          );
      }
    }
    return AppPart._(producer, from, files);
  }

  /// The files of the cloud job's output that have an install path (ADR-0016), after the checks of
  /// [assembleAssetResources]'s own: the manifest is read, it must be for [expectedInputsSha256] (and the recipe
  /// [expectedRecipeSha256], when given), and every file must match its SHA-256. Each file keeps its matrix row. The
  /// files of the catalogs named in [leaveOut] are checked and not placed: another producer makes them.
  static Future<AppPart> assetCatalogs({
    required Directory resources,
    required String expectedInputsSha256,
    String? expectedRecipeSha256,
    Set<String> leaveOut = const {},
  }) async {
    final manifest = await readAssetManifest(resources);
    if (manifest.recipeSha256 == null) {
      throw AssetInputsException(
        'the files in ${resources.path} were made by the catalog compiler, not by the cloud job',
      );
    }
    await verifyAssetResources(
      resources,
      manifest,
      expectedInputsSha256: expectedInputsSha256,
      expectedRecipeSha256: expectedRecipeSha256,
    );
    return AppPart._(
      Producer.assetCatalogJob,
      'the cloud job, inputs ${manifest.inputsSha256}',
      [
        for (final f in _placed(resources, manifest))
          if (!leaveOut.contains(f.$1.path.split('/').first)) f.$2,
      ],
    );
  }

  /// The files that the catalog compiler wrote to [resources] with their `manifest.json` (`compileAppCatalog`), each
  /// checked against its SHA-256 there. Each file keeps its matrix row, and [from] names the compiler's version and the
  /// SHA-256 of that manifest (ADR-0018, section 3).
  static Future<AppPart> compiledCatalog(Directory resources) async {
    final manifest = await readAssetManifest(resources);
    final version = manifest.compilerVersion;
    if (version == null) {
      throw AssetInputsException(
        'the files in ${resources.path} were not made by the catalog compiler',
      );
    }
    await verifyAssetResources(
      resources,
      manifest,
      expectedInputsSha256: manifest.inputsSha256,
    );
    return AppPart._(
      Producer.catalogCompiler,
      catalogCompilerOrigin(
        version,
        File('${resources.path}/manifest.json').readAsBytesSync(),
      ),
      [for (final f in _placed(resources, manifest)) f.$2],
    );
  }

  /// The files of [manifest] that have an install path, with the file of the app that each one is.
  static Iterable<(AssetManifestFile, AppFile)> _placed(
    Directory resources,
    AssetManifest manifest,
  ) => [
    for (final f in manifest.files)
      if (f.install != null)
        (
          f,
          AppFile._(
            _safe(f.install!),
            null,
            File('${resources.path}${Platform.pathSeparator}${f.path}'),
            f.row,
          ),
        ),
  ];

  final Producer producer;
  final String from;
  final List<AppFile> files;
}

bool _isSafe(String path) {
  try {
    _safe(path);
    return true;
  } on ArgumentError {
    return false;
  }
}

/// [path] as a path inside the app: parts joined by `/`, none empty, `.` or `..`.
String _safe(String path) {
  final parts = path.split('/');
  if (path.contains(r'\') ||
      parts.any((p) => p.isEmpty || p == '.' || p == '..')) {
    throw ArgumentError.value(
      path,
      'path',
      'is not a safe path inside the app',
    );
  }
  return path;
}

/// A file of the app as the build manifest records it.
class ManifestFile {
  const ManifestFile({
    required this.path,
    required this.size,
    required this.sha256,
    required this.producer,
    required this.from,
    this.row,
  });

  /// From the `.app` folder.
  final String path;
  final int size;
  final String sha256;
  final Producer producer;
  final String from;

  /// The row of `docs/producer-matrix.md`.
  final int? row;
}

/// What a build made (ADR-0017, section 2): every file of the app, with its size, SHA-256, producer and origin, and a
/// few facts about the build ([info]: the winCode commit, the toolchain versions, the build settings) that the caller
/// states. It names the app's files, so it stays beside the IPA, outside git, and is never published.
class BuildManifest {
  BuildManifest({
    required this.files,
    this.info = const {},
    this.app = 'Runner.app',
  });

  /// Reads a manifest. Throws a [FormatException] for anything but a format 1 manifest in which every file has a size,
  /// a SHA-256, a known producer and an origin: a file with no producer is not accepted.
  factory BuildManifest.parse(String text) {
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException catch (e) {
      throw FormatException('the build manifest is not JSON: ${e.message}');
    }
    if (root is! Map<String, Object?> || root['format'] != 1) {
      throw const FormatException(
        'the build manifest is not a format 1 manifest',
      );
    }
    final app = root['app'];
    final info = root['info'];
    final list = root['files'];
    if (app is! String ||
        info is! Map<String, Object?> ||
        list is! List<Object?>) {
      throw const FormatException(
        'the build manifest lacks app, info or files',
      );
    }
    final files = <ManifestFile>[];
    final seen = <String>{};
    for (final item in list) {
      if (item case {
        'path': final String path,
        'size': final int size,
        'sha256': final String hash,
        'producer': final String producer,
        'from': final String from,
      }) {
        final known = Producer.values
            .where((p) => p.name == producer)
            .firstOrNull;
        if (known == null ||
            from.trim().isEmpty ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash) ||
            size < 0) {
          throw FormatException(
            'the build manifest: $path has no valid producer, origin, size or SHA-256',
          );
        }
        if (!_isSafe(path)) {
          throw FormatException('the build manifest: $path is not a safe path');
        }
        if (!seen.add(path)) {
          throw FormatException('the build manifest lists $path twice');
        }
        final row = (item as Map<String, Object?>)['row'];
        files.add(
          ManifestFile(
            path: path,
            size: size,
            sha256: hash,
            producer: known,
            from: from,
            row: row is int ? row : known.row,
          ),
        );
      } else {
        throw const FormatException(
          'the build manifest: a file has no path, size, SHA-256, producer and origin',
        );
      }
    }
    return BuildManifest(
      files: files,
      app: app,
      info: {for (final e in info.entries) e.key: '${e.value}'},
    );
  }

  final String app;
  final List<ManifestFile> files;
  final Map<String, String> info;

  /// The manifest as text: files by path, `info` by key, so the same build gives the same text.
  String toJson() {
    final sorted = [...files]..sort((a, b) => a.path.compareTo(b.path));
    final keys = info.keys.toList()..sort();
    return '${const JsonEncoder.withIndent('  ').convert({
      'format': 1,
      'app': app,
      'info': {for (final k in keys) k: info[k]},
      'files': [
        for (final f in sorted) {'path': f.path, 'size': f.size, 'sha256': f.sha256, 'producer': f.producer.name, 'row': ?f.row, 'from': f.from},
      ],
    })}\n';
  }
}

/// What differs between an IPA and a [BuildManifest]: files that the manifest does not list (so they have no producer),
/// files it lists that the IPA lacks, and files whose size or SHA-256 differs. All are paths from the `.app` folder, or
/// the entry's own name for an entry outside it.
class ManifestCheck {
  const ManifestCheck(this.unlisted, this.missing, this.changed);

  final List<String> unlisted;
  final List<String> missing;
  final List<String> changed;

  bool get ok => unlisted.isEmpty && missing.isEmpty && changed.isEmpty;

  /// One line for each difference.
  List<String> get problems => [
    for (final p in unlisted) '$p has no producer in the build manifest',
    for (final p in missing) '$p is in the build manifest and not in the IPA',
    for (final p in changed) '$p is not the file the build manifest records',
  ];
}

/// Checks the files of [zip] against [manifest]: each must be listed, with its size and SHA-256, and each listed file
/// must be there. Folder entries are not files. An entry outside `Payload/<app>/` is unlisted.
ManifestCheck verifyIpaAgainstManifest(ZipArchive zip, BuildManifest manifest) {
  final root = 'Payload/${manifest.app}/';
  final listed = {for (final f in manifest.files) f.path: f};
  final unlisted = <String>[];
  final changed = <String>[];
  final seen = <String>{};
  for (final name in zip.names) {
    if (name.endsWith('/')) continue;
    final file = name.startsWith(root)
        ? listed[name.substring(root.length)]
        : null;
    if (file == null) {
      unlisted.add(name.startsWith(root) ? name.substring(root.length) : name);
      continue;
    }
    seen.add(file.path);
    if (zip.sizeOf(name) != file.size ||
        sha256.convert(zip.read(name)).toString() != file.sha256) {
      changed.add(file.path);
    }
  }
  return ManifestCheck(
    unlisted..sort(),
    [
      for (final f in manifest.files)
        if (!seen.contains(f.path)) f.path,
    ]..sort(),
    changed..sort(),
  );
}

/// The path-leak check ([checkPathLeaks]) on every file of [parts], for [words].
///
/// The catalog compiler's files name winCode, which made them (ADR-0018, section 2). So in those files, and in no other, a
/// project folder or a git remote called `wincode` is no leak: that is winCode's own repository, or a copy of it.
///
/// The name of the project's git remote may be part of a name that the app declares, as `myapp` is of `com.company.myapp`.
/// It is no leak there: in the bundle ID, the display name, the bundle name and the URL types of `Info.plist`, and in
/// [dartPackage], the app's Dart package, where `App` names one of its libraries. Anywhere else it is one, and so is a
/// declared value that is a path or an address. That goes for the project folder's name too when it is the remote's. Every
/// other word is looked for in every file as it is.
///
/// With [publicRepositoryName] the user says that the repository's name is public. Then that name is a leak only in a path
/// or an address ([LeakWord.onlyInPath]), in every file. Without it, a report says whether it would have been enough
/// ([PathLeakReport.onlyRepositoryName]).
PathLeakReport checkPartLeaks(
  List<AppPart> parts,
  List<LeakWord> words, {
  String? dartPackage,
  bool publicRepositoryName = false,
}) {
  PathLeakReport checked({required bool public}) => _checkPartLeaks(
    parts,
    words,
    dartPackage: dartPackage,
    publicRepositoryName: public,
  );
  final report = checked(public: publicRepositoryName);
  return report.clean || publicRepositoryName
      ? report
      : PathLeakReport(
          report.findings,
          report.inBuildFolder,
          onlyRepositoryName: checked(public: true).clean,
        );
}

PathLeakReport _checkPartLeaks(
  List<AppPart> parts,
  List<LeakWord> words, {
  required String? dartPackage,
  required bool publicRepositoryName,
}) {
  PathLeakReport check(Iterable<AppPart> parts, List<LeakWord> words) {
    final files = {
      for (final p in parts)
        for (final file in p.files) file.path: file,
    };
    return checkPathLeaks(
      files.keys,
      (path) => files[path]!.read(),
      words: words,
    );
  }

  bool compiled(AppPart p) => p.producer == Producer.catalogCompiler;
  bool declares(AppPart p) =>
      p.producer == Producer.infoPlist || p.producer == Producer.appSnapshot;
  // The remote's name, and the project's folder when it has that name, as a clone has.
  final remotes = {
    for (final word in words)
      if (word.kind == LeakKind.remoteName) word.text.trim().toLowerCase(),
  };
  bool ofTheRemote(LeakWord word) =>
      const {LeakKind.remoteName, LeakKind.projectName}.contains(word.kind) &&
      remotes.contains(word.text.trim().toLowerCase());
  if (publicRepositoryName) {
    words = [
      for (final word in words)
        ofTheRemote(word)
            ? LeakWord(word.kind, word.text, onlyInPath: true)
            : word,
    ];
  }
  final others = check(parts.where((p) => !compiled(p) && !declares(p)), words);
  // A file that declares names twice: as it is, for all but the remote's name, and for that name without what it declares.
  final declaring = check(parts.where(declares), [
    for (final word in words)
      if (!ofTheRemote(word)) word,
  ]);
  final undeclared = {
    for (final p in parts.where(declares))
      for (final file in p.files)
        ...p.producer == Producer.infoPlist
            ? _undeclaredValues(file)
            : {file.path: _withoutLibrariesOf(dartPackage, file.read())},
  };
  // With every word, so that none of them is shown in the name of a key.
  final names = checkPathLeaks(
    undeclared.keys,
    (name) => undeclared[name]!,
    words: words,
  );
  final nameKinds = {for (final word in words.where(ofTheRemote)) word.kind};
  final own = check(parts.where(compiled), [
    for (final word in words)
      if (word.text.trim().toLowerCase() != 'wincode' ||
          !const {
            LeakKind.projectName,
            LeakKind.remoteName,
          }.contains(word.kind))
        word,
  ]);
  return PathLeakReport(
    [
      ...others.findings,
      ...declaring.findings,
      ...names.findings.where((f) => nameKinds.contains(f.kind)),
      ...own.findings,
    ],
    {...others.inBuildFolder, ...declaring.inBuildFolder, ...own.inBuildFolder},
  );
}

/// What the app's `Info.plist`, [file], holds besides the app's own names in the keys that declare them: each other key
/// with its value, by the name that a finding gives it. A file that is not exactly its values, as [writePlist] writes
/// them, comes back whole.
Map<String, Uint8List> _undeclaredValues(AppFile file) {
  final bytes = file.read();
  final Object? values;
  try {
    values = parsePlistBytes(bytes);
  } on FormatException {
    return {file.path: bytes};
  }
  if (values is! PlistMap ||
      writePlist(values) != utf8.decode(bytes, allowMalformed: true)) {
    return {file.path: bytes};
  }
  return {
    for (final MapEntry(:key, :value) in values.entries)
      '${file.path}, key $key': utf8.encode(
        writePlist({key: _withoutNames(key, value)}),
      ),
  };
}

/// [snapshot], the app's `App`, without the start of each URI of a library of [dartPackage], `package:<name>/`.
Uint8List _withoutLibrariesOf(String? dartPackage, Uint8List snapshot) =>
    dartPackage == null
    ? snapshot
    : latin1.encode(
        latin1.decode(snapshot).replaceAll('package:$dartPackage/', '\x00'),
      );

/// [value] of [key] in an `Info.plist` without the app's own names, where [key] declares them: the bundle ID, the display
/// name, the bundle name, and the name and the schemes of each URL type.
Object? _withoutNames(String key, Object? value) => switch ((key, value)) {
  (
    'CFBundleIdentifier' || 'CFBundleDisplayName' || 'CFBundleName',
    final String name,
  )
      when _isName(name) =>
    '',
  ('CFBundleURLTypes', final List<Object?> types) => [
    for (final type in types)
      if (type is PlistMap)
        {
          for (final MapEntry(:key, :value) in type.entries)
            key: switch ((key, value)) {
              ('CFBundleURLName', final String name) when _isName(name) => '',
              ('CFBundleURLSchemes', final List<Object?> schemes) => [
                for (final scheme in schemes)
                  if (scheme is! String || !_isName(scheme)) scheme,
              ],
              _ => value,
            },
        }
      else
        type,
  ],
  _ => value,
};

/// Whether [value] is a name, and not a path or an address: it has no slash, backslash or at sign, and no `.git` at its
/// end.
bool _isName(String value) =>
    !RegExp(r'[/\\@]|\.git$', caseSensitive: false).hasMatch(value.trim());

bool _isCatalog(String path) => path.toLowerCase().endsWith('.car');

/// A PNG at the app's root, beside the app's own `Assets.car`.
bool _isLooseIcon(String path) =>
    !path.contains('/') && path.toLowerCase().endsWith('.png');

/// Whether [producer] may place the file at [path], as far as the catalogs' rule goes (ADR-0017, section 1, as ADR-0018
/// amends it): compiled catalogs and loose icons come from the cloud job, and those of the app's own catalog from the
/// catalog compiler too, which places nothing else.
bool mayPlace(Producer producer, String path) => switch (producer) {
  Producer.assetCatalogJob => true,
  Producer.catalogCompiler => path == 'Assets.car' || _isLooseIcon(path),
  _ => !_isCatalog(path) && !_isLooseIcon(path),
};

String _misplaced(Producer producer, String path) {
  final catalog = _isCatalog(path);
  if (!catalog && !_isLooseIcon(path)) {
    return "$path is not a file of the app's own catalog, and the catalog compiler makes no other (ADR-0018)";
  }
  final what = catalog
      ? 'a compiled asset catalog'
      : "an icon beside the app's asset catalog";
  final who = catalog && path != 'Assets.car'
      ? 'the cloud job makes (ADR-0016)'
      : 'the cloud job (ADR-0016) or the catalog compiler (ADR-0018) makes';
  return '$path is $what, which only $who: ${producer.name} cannot place it';
}

/// Puts the files of [parts] into an unsigned IPA at [ipa], `Payload/<app>/...`, and returns the manifest that names a
/// producer for each of them (ADR-0017, section 1). The IPA reads no other IPA. Its entries are in sorted order, with
/// fixed times and modes, so the same files give the same bytes; a Mach-O file is executable.
///
/// It stops, and leaves no IPA, with a [FormatException] when
/// - a path is in two parts (it names both producers);
/// - a compiled asset catalog (`.car`) comes from anything but the cloud job, or the catalog compiler for the app's own:
///   `swift build` needs an `actool` to run, and whatever that stand-in leaves behind is never a catalog. The icons at
///   the app's root have the same rule, and the catalog compiler places nothing else;
/// - there is no file at all;
/// - the IPA that was written, read back, differs from the manifest: a file with no producer, a missing one, or a
///   changed one.
///
/// [info] is what the build says about itself (the winCode commit, the toolchain versions, the settings); the manifest
/// keeps it as given.
BuildManifest assembleApp({
  required List<AppPart> parts,
  required File ipa,
  String app = 'Runner.app',
  Map<String, String> info = const {},
}) {
  final claimed = <String, (AppFile, AppPart)>{};
  for (final part in parts) {
    for (final file in part.files) {
      if (!mayPlace(part.producer, file.path)) {
        throw FormatException(_misplaced(part.producer, file.path));
      }
      final earlier = claimed[file.path];
      if (earlier != null) {
        throw FormatException(
          '${file.path} is in two parts: ${earlier.$2.producer.name} and ${part.producer.name}',
        );
      }
      claimed[file.path] = (file, part);
    }
  }
  if (claimed.isEmpty) throw const FormatException('the app has no file');

  final prefix = 'Payload/$app/';
  final folders = <String>{'Payload/', prefix};
  for (final path in claimed.keys) {
    final parts = path.split('/');
    for (var i = 1; i < parts.length; i++) {
      folders.add('$prefix${parts.take(i).join('/')}/');
    }
  }
  final names = [...folders, for (final path in claimed.keys) '$prefix$path']
    ..sort();

  final entries = <ManifestFile>[];
  final zip = ZipWriter(ipa);
  try {
    for (final name in names) {
      if (name.endsWith('/')) {
        zip.addFolder(name);
        continue;
      }
      final (file, part) = claimed[name.substring(prefix.length)]!;
      final bytes = file.read();
      zip.addFile(
        name,
        bytes,
        mode: _isMachO(bytes) ? zipExecutableMode : zipFileMode,
      );
      entries.add(
        ManifestFile(
          path: file.path,
          size: bytes.length,
          sha256: sha256.convert(bytes).toString(),
          producer: part.producer,
          from: part.from,
          row: file.row ?? part.producer.row,
        ),
      );
    }
    zip.close();
  } on Object {
    zip.abort();
    if (ipa.existsSync()) ipa.deleteSync();
    rethrow;
  }

  final manifest = BuildManifest(files: entries, info: info, app: app);
  final opened = ZipArchive.open(ipa);
  try {
    final check = verifyIpaAgainstManifest(opened, manifest);
    if (!check.ok) {
      opened.close();
      ipa.deleteSync();
      throw FormatException(
        'the IPA that was written does not match its manifest:\n  ${check.problems.take(10).join('\n  ')}',
      );
    }
  } finally {
    opened.close();
  }
  return manifest;
}

/// Puts a finished build in the folder [output]: [ipa] as `unsigned.ipa`, [manifest] as `build-manifest.json`, and, when
/// the catalog compiler made the app's catalog, [catalogManifest] as `catalog-manifest.json`. The build manifest records
/// the SHA-256 of that last file, which is kept here so that it can be checked, and which is no part of the app. One that
/// an earlier build left is deleted when this build has none.
({File ipa, File manifest}) writeBuildOutput(
  Directory output, {
  required File ipa,
  required BuildManifest manifest,
  File? catalogManifest,
}) {
  output.createSync(recursive: true);
  final outIpa = ipa.copySync('${output.path}/unsigned.ipa');
  final manifestFile = File('${output.path}/build-manifest.json')
    ..writeAsStringSync(manifest.toJson());
  final kept = File('${output.path}/catalog-manifest.json');
  if (catalogManifest != null) {
    catalogManifest.copySync(kept.path);
  } else if (kept.existsSync()) {
    kept.deleteSync();
  }
  return (ipa: outIpa, manifest: manifestFile);
}

/// A Mach-O file, thin (`MH_MAGIC_64`, little endian) or fat: the files that an app has to be able to run.
bool _isMachO(Uint8List bytes) =>
    bytes.length >= 4 &&
    ((bytes[0] == 0xCF &&
            bytes[1] == 0xFA &&
            bytes[2] == 0xED &&
            bytes[3] == 0xFE) ||
        (bytes[0] == 0xCA &&
            bytes[1] == 0xFE &&
            bytes[2] == 0xBA &&
            bytes[3] == 0xBE));

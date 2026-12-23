// The catalog compiler as a producer of the pure lane (ADR-0018, section 3): the app's catalog compiled with the
// project's settings, and its files in the shape of the cloud job's result.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'asset_inputs.dart' show assetsContract;
import 'build_settings.dart';
import 'catalog_compiler.dart';
import 'openstep.dart';

/// The version of the catalog compiler: a number of its own, raised whenever the compiler makes other bytes from the same
/// input. The build manifest and the `Assets.car` name it. `test/catalog_compiler_version_test.dart` holds what this
/// version makes.
const catalogCompilerVersion = '2';

const _iconSetting = 'ASSETCATALOG_COMPILER_APPICON_NAME';

/// The catalog settings that change nothing in the compiled files: Xcode writes the Swift and Objective-C names of the
/// assets in a task of its own (ADR-0016, section 5).
final _symbolSetting = RegExp(
  r'^ASSETCATALOG_COMPILER_GENERATE_\w*ASSET_SYMBOL',
);

/// Compiles the app's asset catalog with the settings of its project, or says why it does not ([compileCatalog]). [ios] is
/// the folder that holds `Runner.xcodeproj`, [catalogs] the catalogs of the app target's Resources phase by their path
/// from it, and [settings] the app target's for the configuration that is built.
///
/// A project with more than one catalog, without an app icon name, or with a catalog setting that the compiler does not
/// know is out of scope too.
///
/// A catalog that is in scope has its files in the folder [into], with a `manifest.json`, in the shape of the cloud job's
/// result (ADR-0016, section 7): `app/Assets.car`, the loose icon PNGs beside it and `app/partial-Info.plist`. A
/// [FileSystemException] is a folder or a file that cannot be read.
CatalogResult compileAppCatalog({
  required Directory ios,
  required List<String> catalogs,
  required BuildSettings settings,
  required String deploymentTarget,
  required List<int> deviceFamily,
  required Directory into,
}) {
  final devices = {
    for (final family in deviceFamily)
      switch (family) {
        1 => 'iphone',
        2 => 'ipad',
        _ => 'device family $family',
      },
  };
  final region = _developmentRegion(ios, settings);
  final appIcon = settings[_iconSetting];
  final reason = [
    if (catalogs.length > 1)
      'the app has ${catalogs.length} asset catalogs (${catalogs.join(', ')}), and only one is compiled yet',
    if (appIcon == null)
      'the build setting $_iconSetting is not set, and only a catalog with an app icon name was observed',
    for (final key in settings.keys)
      if (key.startsWith('ASSETCATALOG_COMPILER_') &&
          key != _iconSetting &&
          !_symbolSetting.hasMatch(key))
        'the build setting $key is "${settings[key]}", and only an app icon name was observed',
  ].firstOrNull;
  // Each catalog is read whatever the reason is, so that its probable mistakes are found. The app icon set is asked of one
  // of them: the first that has it, or the first when none does.
  final withIcon = catalogs.firstWhere(
    (path) =>
        appIcon != null &&
        hasAppIconSet(Directory('${ios.path}/$path'), appIcon),
    orElse: () => catalogs.first,
  );
  final results = [
    for (final path in catalogs)
      compileCatalog(
        Directory('${ios.path}/$path'),
        deploymentTarget: deploymentTarget,
        devices: devices,
        appIcon: path == withIcon ? appIcon : null,
        version: 'catalog compiler $catalogCompilerVersion',
      ),
  ];
  final warnings = [for (final r in results) ...r.warnings];
  final notes = [for (final r in results) ...r.notes];
  final probableMistakes = [
    for (final r in results)
      if (r is CatalogOutOfScope) ...r.probableMistakes,
  ];
  final stops = results.whereType<CatalogMistake>();
  if (stops.isNotEmpty) {
    return CatalogMistake(
      problem: stops.map((r) => r.problem).join('; '),
      fix: {for (final r in stops) r.fix}.join(', and '),
      warnings: [...warnings, ...probableMistakes],
      notes: notes,
    );
  }
  if (reason != null) {
    return CatalogOutOfScope(
      reason: reason,
      probableMistakes: probableMistakes,
      warnings: warnings,
      notes: notes,
    );
  }
  final result = results.single;
  if (result is CompiledCatalog) {
    _write(result, into, {
      'name': 'app',
      'kind': 'app',
      'source': 'ios/${catalogs.first}',
      'files': _hashesOf(Directory('${ios.path}/${catalogs.first}')),
      'install': 'Assets.car',
      'app_icon': appIcon,
      'minimum_deployment_target': deploymentTarget,
      'target_devices': [...devices],
      'development_region': region,
    });
  }
  return result;
}

/// The project's development region, which Xcode gives `actool`: `DEVELOPMENT_LANGUAGE` where a build setting makes it
/// something else than `en`, which [flutterGeneratedSettings] gives every app, and else the project's own
/// `developmentRegion`, or null when it names none.
String? _developmentRegion(Directory ios, BuildSettings settings) {
  final set = settings['DEVELOPMENT_LANGUAGE'];
  if (set != null && set != 'en') return set;
  final root = parseOpenStep(
    File('${ios.path}/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
  ) as Map<String, Object?>;
  final objects = root['objects']! as Map<String, Object?>;
  final project = objects[root['rootObject']]! as Map<String, Object?>;
  return project['developmentRegion'] as String?;
}

/// The SHA-256 of each file in [catalog], by its path in it, in sorted order.
Map<String, String> _hashesOf(Directory catalog) {
  final start = catalog.path.length + 1;
  final files = {
    for (final file in catalog.listSync(recursive: true).whereType<File>())
      file.path.substring(start).replaceAll(r'\', '/'): file,
  };
  return {
    for (final path in files.keys.toList()..sort())
      path: '${sha256.convert(files[path]!.readAsBytesSync())}',
  };
}

void _write(
  CompiledCatalog compiled,
  Directory into,
  Map<String, Object?> catalog,
) {
  Directory('${into.path}/app').createSync(recursive: true);
  final files = <Map<String, Object?>>[];
  void add(String name, List<int> bytes, {String? install, int? row}) {
    File('${into.path}/app/$name').writeAsBytesSync(bytes);
    files.add({
      'path': 'app/$name',
      'size': bytes.length,
      'sha256': '${sha256.convert(bytes)}',
      'install': install,
      'row': row,
    });
  }

  if (compiled.assetsCar case final car?) {
    add('Assets.car', car, install: 'Assets.car', row: 8);
  }
  compiled.iconPngs.forEach(
    (name, png) => add(name, png, install: name, row: 9),
  );
  add('partial-Info.plist', compiled.partialInfoPlist);
  File('${into.path}/manifest.json').writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert({
      'format': assetsContract,
      'inputs_sha256': '${sha256.convert(utf8.encode(jsonEncode(catalog)))}',
      'catalog_compiler': catalogCompilerVersion,
      'catalogs': [catalog],
      'files': files,
      'warnings': compiled.warnings,
    })}\n',
  );
}

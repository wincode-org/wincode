import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'info_plist.dart';
import 'plist.dart';
import 'process.dart';
import 'resource_bundle.dart';

/// The resource bundles in a products folder of a Swift build (`.../Release-iphoneos`): the folders whose names end in
/// `.bundle`, by name. The folder also holds the executable, objects, module folders, a dSYM and more, and none of them is
/// a bundle. A file that has a `.bundle` name is not one either.
List<Directory> findResourceBundles(Directory products) =>
    [
      for (final e in products.listSync(followLinks: false))
        if (e is Directory &&
            e.path.split(RegExp(r'[\\/]')).last.endsWith('.bundle'))
          e,
    ]..sort(
      (a, b) => a.path
          .split(RegExp(r'[\\/]'))
          .last
          .compareTo(b.path.split(RegExp(r'[\\/]')).last),
    );

/// The manifest of the SwiftPM package at [packagePath], as JSON: the output of `swift package dump-package`. [packagePath]
/// is the folder that holds `Package.swift`, as [run] sees it; [swift] is the `swift` of the toolchain, and [scratchPath]
/// keeps SwiftPM from writing a `.build` folder into the package. It reads the manifest only: nothing is resolved or
/// fetched. Throws a [ProcessException] with what `swift` said when it fails.
Future<String> dumpSwiftPackage({
  required String packagePath,
  required String swift,
  required RunProcess run,
  String? scratchPath,
}) async {
  final arguments = [
    'package',
    '--package-path',
    packagePath,
    if (scratchPath != null) ...['--scratch-path', scratchPath],
    'dump-package',
  ];
  final result = await run(swift, arguments);
  if (result.exitCode != 0) {
    throw ProcessException(
      swift,
      arguments,
      '${result.stdout}\n${result.stderr}'.trim(),
      result.exitCode,
    );
  }
  return '${result.stdout}';
}

/// A SwiftPM package whose targets may have a resource bundle: [dump] is its `dump-package` JSON, and [directoryName] the
/// name Xcode gives the package in a bundle's identifier (see [resourceBundleIdentifier]): `<name>-<version>` for a Flutter
/// plugin (the name of its entry in `.packages`), and the package's identity, with no version, for one fetched from git (the
/// name of its folder among SwiftPM's checkouts).
class SwiftPackage {
  const SwiftPackage({required this.directoryName, required this.dump});

  /// A package that SwiftPM fetched from git, from the name of its folder among the checkouts ([folder]). The folder keeps
  /// the case of the last part of the URL (`GoogleSignIn-iOS`), and the identity Xcode uses is in lower case
  /// (`googlesignin-ios`, which is what `Package.resolved` lists).
  SwiftPackage.checkout({required String folder, required this.dump})
    : directoryName = folder.toLowerCase();

  final String directoryName;
  final String dump;
}

/// What it takes to write the `Info.plist` of one resource bundle (`resourceBundleInfo`): the package folder and the
/// target for its identifier, and the iOS version the package is built for.
class ResourceBundleInput {
  const ResourceBundleInput({
    required this.bundle,
    required this.packageDirectory,
    required this.target,
    required this.minimumOsVersion,
  });

  /// The bundle's folder name, `<package name>_<target>.bundle`.
  final String bundle;
  final String packageDirectory;
  final String target;
  final String minimumOsVersion;

  /// The bundle's `Info.plist` as Xcode writes it, as a binary property list: [built], the one that Swift Build wrote, with
  /// the corrections of `resourceBundleInfo`.
  Uint8List infoPlist({
    required Uint8List built,
    required List<int> deviceFamily,
    required SdkKeys sdk,
  }) => writePlistBinary(
    resourceBundleInfo(
      built: parsePlistBytes(built) as PlistMap,
      packageDirectory: packageDirectory,
      target: target,
      minimumOsVersion: minimumOsVersion,
      deviceFamily: deviceFamily,
      sdk: sdk,
    ),
  );
}

/// The inputs for each of [bundles] (folder names, such as `Demo_DemoTarget.bundle`), in the same order.
///
/// A bundle is named `<package name>_<target>.bundle`, where the package name is the `name` of its manifest: not its
/// folder or its identity. Underscores in either name make the name ambiguous to read, so a bundle is matched to the
/// package and target whose own name it is, among [packages]. It needs exactly one match, and its package must declare an
/// iOS version (`declaredIosTarget`). Anything else throws a [FormatException] that names the bundle: a bundle that no
/// package explains, two that could be it, or a package with no iOS platform, for which Xcode's choice is not measured.
List<ResourceBundleInput> resourceBundleInputs({
  required Iterable<String> bundles,
  required List<SwiftPackage> packages,
}) {
  final byBundle = <String, List<(SwiftPackage, String)>>{};
  for (final package in packages) {
    final Object? manifest;
    try {
      manifest = jsonDecode(package.dump);
    } on FormatException catch (e) {
      throw FormatException(
        '${package.directoryName}: the output of dump-package is not JSON (${e.message})',
      );
    }
    if (manifest case {
      'name': final String name,
      'targets': final List<Object?> targets,
    }) {
      for (final target in targets) {
        if (target case {'name': final String targetName}) {
          (byBundle['${name}_$targetName.bundle'] ??= []).add((
            package,
            targetName,
          ));
        }
      }
    } else {
      throw FormatException(
        '${package.directoryName}: the output of dump-package has no name and targets',
      );
    }
  }
  return [
    for (final bundle in bundles)
      () {
        final found = byBundle[bundle] ?? const [];
        if (found.isEmpty) {
          throw FormatException(
            '$bundle: none of the ${packages.length} packages has a target that makes a bundle of that name',
          );
        }
        if (found.length > 1) {
          throw FormatException(
            '$bundle: ${found.length} packages could have made it (${found.map((f) => f.$1.directoryName).join(', ')})',
          );
        }
        final (package, target) = found.single;
        final minimum = declaredIosTarget(package.dump);
        if (minimum == null) {
          throw FormatException(
            '$bundle: ${package.directoryName} declares no iOS platform, and what Xcode builds such a package for is not measured',
          );
        }
        return ResourceBundleInput(
          bundle: bundle,
          packageDirectory: package.directoryName,
          target: target,
          minimumOsVersion: minimum,
        );
      }(),
  ];
}

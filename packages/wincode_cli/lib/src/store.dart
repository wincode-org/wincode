import 'dart:io';
import 'dart:typed_data';

import 'package:wincode_core/wincode_core.dart';

import 'config.dart';
import 'failure.dart';
import 'preflight.dart';

/// The findings of `wincode doctor --store` (ADR-0017, section 2) for [config]'s app: the store rules of
/// `wincode_core` on the IPA in its output folder, with the build manifest beside it and the app's project.
///
/// - **The IPA** is [ipa] when given (`build --lane pc` checks the one it made), else `signed.ipa` when there is one,
///   else `unsigned.ipa`.
/// - **The manifest** is `build-manifest.json` in the same folder, when there is one.
///   `catalog-manifest.json` is read beside it: a build whose app catalog the catalog compiler made has one (ADR-0018).
/// - **The project** is the `ios` folder beside `wincode.yaml`, read with the app's configuration (`Release-<flavor>`);
///   when it is not there or cannot be read, the rules that compare with it skip, and one line says so.
/// - **The words** the path-leak check looks for are the user's and the PC's names. A word list comes with the build
///   command.
///
/// Each rule's observations become findings named `store-<rule>`. A pass is a PASS, a warning a WARN, a failure a FAIL
/// (exit code 1), and a check that did not run an INFO that says why. Nothing is sent and nothing is changed.
List<Finding> storeFindings(
  WincodeConfig config, {
  required Map<String, String> environment,
  File? ipa,
}) {
  final output = config.output.path;
  final sep = Platform.pathSeparator;
  if (ipa == null) {
    final signed = File('$output${sep}signed.ipa');
    final unsigned = File('$output${sep}unsigned.ipa');
    ipa = signed.existsSync() ? signed : unsigned;
  }
  if (!ipa.existsSync()) {
    return [
      Finding.fail(
        'store-ipa',
        const WincodeException(
          ExitCode.failed,
          'store-ipa',
          'there is no unsigned.ipa or signed.ipa in the output folder',
          why: 'doctor --store checks the IPA of the app, and nothing has made one there.',
          next: 'run wincode build, or set output: in wincode.yaml to the folder that holds the IPA.',
        ),
      ),
    ];
  }

  final findings = <Finding>[];
  BuildManifest? manifest;
  final manifestFile = File('$output${sep}build-manifest.json');
  if (manifestFile.existsSync()) {
    try {
      manifest = BuildManifest.parse(manifestFile.readAsStringSync());
    } on FormatException catch (e) {
      findings.add(
        Finding.fail(
          'store-build-manifest',
          WincodeException(
            ExitCode.failed,
            'store-build-manifest',
            'build-manifest.json cannot be read: ${e.message}',
            why: 'the manifest names the producer of every file, and a file with none is not accepted.',
            next: 'build the IPA again.',
          ),
        ),
      );
    }
  }

  final catalogManifest = File('$output${sep}catalog-manifest.json');
  final project = _project(config, findings);
  final words = pcLeakWords(
    windowsUser: environment['USERNAME'] ?? environment['USER'],
    machineName: Platform.localHostname,
  );

  final ZipArchive zip;
  try {
    zip = ZipArchive.open(ipa);
  } on FormatException catch (e) {
    return [
      ...findings,
      Finding.fail(
        'store-ipa',
        WincodeException(
          ExitCode.failed,
          'store-ipa',
          'the IPA cannot be read: ${e.message}',
        ),
      ),
    ];
  }
  try {
    for (final f in checkStore(
      zip,
      manifest: manifest,
      catalogManifest: catalogManifest.existsSync()
          ? catalogManifest.readAsBytesSync()
          : null,
      project: project,
      leakWords: words,
    )) {
      findings.add(_finding(f));
    }
  } finally {
    zip.close();
  }
  return findings;
}

Finding _finding(StoreFinding f) {
  final check = 'store-${f.rule}';
  WincodeException problem() =>
      WincodeException(ExitCode.failed, check, f.message);
  return switch (f.status) {
    StoreStatus.pass => Finding.pass(check, f.message),
    StoreStatus.skip => Finding.info(check, f.message),
    StoreStatus.warn => Finding.warn(check, problem()),
    StoreStatus.fail => Finding.fail(check, problem()),
  };
}

/// The build settings of the app's Xcode project in the folder [ios], with a version that is not the build's.
BuildSettings projectSettings(WincodeConfig config, Directory ios) =>
    resolveBuildSettings(
      iosDir: ios,
      configuration: config.configuration,
      generated: flutterGeneratedSettings(buildName: '1.0.0', buildNumber: '1'),
    );

/// What the project says, for the rules that compare with it: null, and an INFO line in [findings], when the folder is
/// missing or cannot be read.
StoreProject? _project(WincodeConfig config, List<Finding> findings) {
  final ios = Directory(
    '${config.file.parent.path}${Platform.pathSeparator}ios',
  );
  Finding skipped(String why) => Finding.info(
    'store-project',
    '$why, so the rules that compare the build with the project are skipped',
  );
  if (!ios.existsSync()) {
    findings.add(skipped('there is no ios folder beside wincode.yaml'));
    return null;
  }
  try {
    final projectText = File('${ios.path}/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    final settings = projectSettings(config, ios);
    final plist = settings['INFOPLIST_FILE'];
    final template = plist == null || plist.isEmpty
        ? null
        : parsePlist(File('${ios.path}/$plist').readAsStringSync()) as PlistMap;
    final privacy = readResourcesPhase(
      projectText,
      settings,
    ).where((e) => e.kind == ResourceKind.privacyManifest).firstOrNull;
    return StoreProject(
      infoPlist: template,
      declarations: template == null
          ? null
          : _declarations(ios, template, settings, config, findings),
      privacyManifest: privacy == null
          ? null
          : Uint8List.fromList(
              File('${ios.path}/${privacy.path}').readAsBytesSync(),
            ),
    );
  } on Object catch (e) {
    findings.add(
      skipped(
        'the ios folder could not be read (${e is FormatException ? e.message : e.runtimeType})',
      ),
    );
    return null;
  }
}

/// What the project declares to iOS, with the build settings put in: null, and an INFO line in [findings], when it
/// cannot be known, such as when a value names a variable that no build setting defines.
ProjectDeclarations? _declarations(
  Directory ios,
  PlistMap infoPlist,
  BuildSettings settings,
  WincodeConfig config,
  List<Finding> findings,
) {
  try {
    final file = settings['CODE_SIGN_ENTITLEMENTS'];
    final entitlements = file == null || file.isEmpty
        ? const <String, Object?>{}
        : parsePlist(File('${ios.path}/$file').readAsStringSync()) as PlistMap;
    return projectDeclarations(
      infoPlist: infoPlist,
      entitlements: entitlements,
      settings: settings,
      teamId: config.teamId,
    );
  } on Object catch (e) {
    findings.add(
      Finding.info(
        'store-project',
        "the project's declarations could not be read (${e is FormatException ? e.message : e.runtimeType}), so "
            'they are not compared with the build',
      ),
    );
    return null;
  }
}

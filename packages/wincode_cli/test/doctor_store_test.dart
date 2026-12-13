import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_asc/testing.dart';
import 'package:wincode_cli/wincode_cli.dart';
import 'package:wincode_core/wincode_core.dart';

import '../../wincode_core/test/macho_builder.dart';
import 'private.dart';

/// `wincode doctor --store` (ADR-0017, section 2): the store rules of `wincode_core` on the IPA in the output folder.
void main() {
  late Directory temp;
  late String home;
  final sep = Platform.pathSeparator;
  const issuer = '00000000-0000-4000-8000-000000000001';
  final throwaway = ThrowawayKey();

  setUp(() {
    temp = Directory.systemTemp.createTempSync('wincode_store_');
    home = '${temp.path}${sep}home';
    Directory(home).createSync();
    final folder = privateFolders(
      Directory('$home$sep.wincode${sep}keys${sep}team-one')
        ..createSync(recursive: true),
      temp,
    );
    private(
      File('${folder.path}${sep}AuthKey_ABCDE12345.p8')
        ..writeAsStringSync(throwaway.pem()),
    );
    File('${folder.path}${sep}issuer-id').writeAsStringSync('$issuer\n');
    File('${temp.path}${sep}wincode.yaml').writeAsStringSync(
      'apps:\n  demo:\n    bundle_id: com.example.demo\n    team_id: TEAM000001\n    credentials: team-one\n',
    );
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Directory output() =>
      Directory('${temp.path}${sep}build${sep}wincode${sep}demo')
        ..createSync(recursive: true);

  Uint8List text(String s) => Uint8List.fromList(utf8.encode(s));

  /// An IPA that the store rules accept, written by `assembleApp`; [info] changes the app's `Info.plist`.
  BuildManifest ipa(
    String name, {
    void Function(PlistMap info)? info,
    List<AppPart> more = const [],
  }) {
    final plist = <String, Object?>{
      'CFBundleExecutable': 'Runner',
      'CFBundleIdentifier': 'com.example.demo',
      'CFBundleShortVersionString': '1.0.0',
      'CFBundleVersion': '1',
      'CFBundlePackageType': 'APPL',
      'MinimumOSVersion': '15.0',
      'DTSDKName': 'iphoneos27.0',
      'DTPlatformName': 'iphoneos',
      'DTPlatformVersion': '27.0',
      'DTSDKBuild': '27A1',
      'UIDeviceFamily': [1],
      'CFBundleIcons': {
        'CFBundlePrimaryIcon': {
          'CFBundleIconFiles': ['AppIcon60x60'],
          'CFBundleIconName': 'AppIcon',
        },
      },
      'UILaunchScreen': {'UIColorName': 'Launch'},
      'ITSAppUsesNonExemptEncryption': false,
    };
    info?.call(plist);
    AppPart one(String path, Uint8List data, Producer producer) =>
        AppPart.bytes(path, data, producer: producer, from: 'test');
    return assembleApp(
      parts: [
        one(
          'Runner',
          withLibraries(
            [('/usr/lib/libSystem.B.dylib', 0xC)],
            minOS: '15.0',
            sdk: '27.0',
            rpaths: ['/usr/lib/swift', '@executable_path/Frameworks'],
          ),
          Producer.runner,
        ),
        one('Info.plist', text(writePlist(plist)), Producer.infoPlist),
        one('Assets.car', text('catalog'), Producer.assetCatalogJob),
        one('AppIcon60x60@2x.png', text('png'), Producer.assetCatalogJob),
        ...more,
      ],
      ipa: File('${output().path}$sep$name'),
    );
  }

  Future<(int, String, String)> doctor(List<String> args) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runWincode(
      ['--config', '${temp.path}${sep}wincode.yaml', 'doctor', ...args],
      out,
      err,
      environment: {'USERPROFILE': home, 'HOME': home},
    );
    return (code, '$out', '$err');
  }

  test('a store-ready IPA passes, and each rule says what it found', () async {
    ipa('unsigned.ipa');
    final (code, out, err) = await doctor(['--store']);
    expect(code, 0, reason: out + err);
    for (final line in [
      'PASS  built with the iOS 27.0 SDK',
      'PASS  MinimumOSVersion 15.0, the same as the executable',
      'PASS  CFBundleIconName AppIcon, its icon files and Assets.car are in the bundle',
      'PASS  UILaunchScreen, no storyboard key',
      'PASS  one app, its executable',
      'PASS  no home folder, mounted drive or drive path outside the build folder',
    ]) {
      expect(out, contains(line));
    }
    expect(out, contains('wincode doctor: passed'));
  });

  test('without --store nothing of the IPA is checked', () async {
    ipa('unsigned.ipa');
    final (code, out, _) = await doctor([]);
    expect(code, 0);
    expect(out, isNot(contains('MinimumOSVersion')));
    expect(out, isNot(contains('Mach-O')));
  });

  test('no IPA is a failure that says what to do', () async {
    final (code, out, _) = await doctor(['--store']);
    expect(code, 1);
    expect(out, contains('FAIL  there is no unsigned.ipa or signed.ipa'));
    expect(out, contains('next: run wincode build'));
    expect(out, contains('there is no unsigned.ipa or signed.ipa'));
  });

  test('a rule that fails fails the command, and names the rule', () async {
    ipa('unsigned.ipa', info: (info) => info.remove('UILaunchScreen'));
    final (code, out, _) = await doctor(['--store']);
    expect(code, 1);
    expect(out, contains('FAIL  the Info.plist has no UILaunchScreen'));
    expect(out, contains('1 check failed'));
  });

  test('a warning does not fail the command', () async {
    ipa(
      'unsigned.ipa',
      info: (info) => info.remove('ITSAppUsesNonExemptEncryption'),
    );
    final (code, out, _) = await doctor(['--store']);
    expect(code, 0);
    expect(
      out,
      contains('WARN  ITSAppUsesNonExemptEncryption is not declared'),
    );
    expect(out, contains('passed, with 1 warning'));
  });

  test('a check that did not run is INFO with its reason', () async {
    ipa('unsigned.ipa');
    final (_, out, _) = await doctor(['--store']);
    expect(
      out,
      contains(
        'INFO  a build number above the last upload is checked by wincode preflight',
      ),
    );
  });

  test('signed.ipa is the one that is checked when it exists', () async {
    ipa('unsigned.ipa');
    ipa(
      'signed.ipa',
      more: [
        AppPart.bytes(
          'embedded.mobileprovision',
          text('p'),
          producer: Producer.rootFile,
          from: 'test',
        ),
      ],
    );
    final (_, out, _) = await doctor(['--store']);
    expect(out, contains('this IPA is signed'));
  });

  test('build-manifest.json beside the IPA is checked against it', () async {
    final manifest = ipa('unsigned.ipa');
    File('${output().path}${sep}build-manifest.json')
        .writeAsStringSync(manifest.toJson());
    var (code, out, _) = await doctor(['--store']);
    expect(code, 0, reason: out);
    expect(out, contains('has a producer in the manifest'));

    File('${output().path}${sep}build-manifest.json')
        .writeAsStringSync('not json');
    (code, out, _) = await doctor(['--store']);
    expect(code, 1);
    expect(out, contains('build-manifest.json cannot be read'));
  });

  test('a manifest that does not list a file of the IPA fails', () async {
    final manifest = ipa('unsigned.ipa');
    final short = BuildManifest(
      files: [
        for (final f in manifest.files)
          if (f.path != 'PkgInfo' && f.path != 'AppIcon60x60@2x.png') f,
      ],
    );
    File('${output().path}${sep}build-manifest.json')
        .writeAsStringSync(short.toJson());
    final (code, out, _) = await doctor(['--store']);
    expect(code, 1);
    expect(
      out,
      contains('AppIcon60x60@2x.png has no producer in the build manifest'),
    );
  });

  test('without an ios folder the comparisons with the project are skipped, with one line', () async {
    ipa('unsigned.ipa');
    final (_, out, _) = await doctor(['--store']);
    expect(out, contains('there is no ios folder beside wincode.yaml'));
  });

  test(
    'an ios folder that cannot be read is one INFO line and no crash',
    () async {
      ipa('unsigned.ipa');
      Directory('${temp.path}${sep}ios').createSync();
      final (code, out, _) = await doctor(['--store']);
      expect(code, 0, reason: out);
      expect(out, contains('the ios folder could not be read'));
    },
  );

  test('--json carries the store checks', () async {
    ipa('unsigned.ipa', info: (info) => info.remove('UILaunchScreen'));
    final (code, out, _) = await doctor(['--store', '--json']);
    expect(code, 1);
    final report = jsonDecode(out) as Map<String, Object?>;
    final checks = (report['checks']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final failed = checks
        .where((c) => c['status'] == 'FAIL')
        .map((c) => c['check']);
    expect(failed, contains('store-launch-screen'));
    expect(checks.map((c) => c['check']), contains('store-sdk'));
  });

  test('--store is not for the binary checks', () async {
    final (code, _, err) = await doctor([
      '--store',
      '--binary',
      'x',
      '--sdk',
      'y',
    ]);
    expect(code, 64);
    expect(err, contains('--sign, --build and --store check the setup'));
  });

  test('a file that is not an IPA is a failure, not a crash', () async {
    File('${output().path}${sep}unsigned.ipa').writeAsStringSync('not a zip');
    final (code, out, _) = await doctor(['--store']);
    expect(code, 1);
    expect(out, contains('the IPA cannot be read'));
  });
}

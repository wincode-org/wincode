import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_asc/testing.dart';
import 'package:wincode_asc/wincode_asc.dart';
import 'package:wincode_cli/src/preflight.dart' show Finding;
import 'package:wincode_cli/wincode_cli.dart';
import 'package:wincode_core/testing.dart';
import 'package:wincode_core/wincode_core.dart'
    show
        PlistMap,
        ZipArchive,
        parsePlist,
        readCertificate,
        PcBuildFolders,
        runProcess,
        writePlistBinary;

import '../../wincode_core/test/fake_sdk.dart' show writeWslSdk;
import '../../wincode_core/test/macho_builder.dart';
import 'fake_actions.dart';
import 'fake_github.dart';
import 'fake_wsl.dart';
import 'own_process.dart';
import 'private.dart';

/// `wincode ship` (ADR-0019), against a fake App Store Connect, a fake GitHub, a fake zsign and, in the pc lane, a fake
/// build: what runs in which order, and what a failure of each step leaves undone. The steps' own behaviour is tested
/// with their own commands.
const _bundleId = 'org.example.demo';
const _team = 'TEAM000000';
const _keyId = 'ABCDE12345';
const _uuid = '00000000-0000-0000-0000-0000000000a1';
const _token = 'github_pat_FAKE0123456789abcdefghijklmnopqrstuv';
final _expires = DateTime.utc(2027, 9, 1);
final _signKey = TestRsaKey();
final _certificate = testCertificate(_signKey, notAfter: _expires);

Uint8List _executable({String? installName}) => withLibraries(
  [
    if (installName != null) (installName, 0xD),
    ('/usr/lib/libSystem.B.dylib', 0xC),
  ],
  minOS: '15.0',
  sdk: '27.0',
  rpaths: ['/usr/lib/swift', '@executable_path/Frameworks'],
);

/// The Xcode project of the public sample, which the app has.
const _sampleIos = '../../samples/plugins_demo/ios';

/// The app that a build makes of it: one that the store rules accept, version 2.3.0.
Uint8List _unsigned({String build = '57', bool launchScreen = true}) => zipOf({
  'Payload/Runner.app/Info.plist': writePlistBinary({
    'CFBundleExecutable': 'Runner',
    'CFBundleIdentifier': _bundleId,
    'CFBundleShortVersionString': '2.3.0',
    'CFBundleVersion': build,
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
    if (launchScreen) 'UILaunchScreen': {'UIColorName': 'Launch'},
    'ITSAppUsesNonExemptEncryption': false,
    'CFBundleURLTypes':
        (parsePlist(File('$_sampleIos/Runner/Info.plist').readAsStringSync())!
            as PlistMap)['CFBundleURLTypes'],
  }),
  'Payload/Runner.app/PrivacyInfo.xcprivacy': File(
    '$_sampleIos/Runner/PrivacyInfo.xcprivacy',
  ).readAsBytesSync(),
  'Payload/Runner.app/Runner': _executable(),
  'Payload/Runner.app/Frameworks/Flutter.framework/Info.plist':
      writePlistBinary({
        'CFBundleIdentifier': 'io.flutter.flutter',
        'CFBundleExecutable': 'Flutter',
        'MinimumOSVersion': '15.0',
      }),
  'Payload/Runner.app/Frameworks/Flutter.framework/Flutter': _executable(
    installName: '@rpath/Flutter.framework/Flutter',
  ),
  'Payload/Runner.app/Assets.car': utf8.encode('catalog'),
  'Payload/Runner.app/AppIcon60x60@2x.png': utf8.encode('png'),
});

/// zsign as `sign` sees it, with no WSL2: it signs what it is given, or fails.
class _FakeZsign extends ZsignRunner {
  _FakeZsign(this.happened) : super(environment: const {}, runTool: runProcess);

  final List<String> happened;
  var pinned = true;
  var signs = true;
  var readsProfile = true;

  /// When set, the paths go through this WSL2, whose `wslpath` is an old one.
  FakeWsl? wsl;

  WslZsignRunner _through(FakeWsl wsl) =>
      WslZsignRunner(environment: const {}, runTool: wsl.run);

  @override
  String get where => 'in a test';

  @override
  Future<String> requirePinned({void Function(String line)? log}) async =>
      pinned
      ? 'zsign'
      : throw const WincodeException(
          ExitCode.unavailable,
          'zsign-missing',
          'zsign is not installed in a test',
        );

  @override
  Future<String?> translate(
    String path, {
    void Function(String line)? log,
  }) async => switch (wsl) {
    final wsl? => await _through(wsl).translate(path),
    null => path,
  };

  @override
  Future<bool> canRead(String path, {void Function(String line)? log}) async =>
      switch (wsl) {
        final wsl? => await _through(wsl).canRead(path),
        null => readsProfile || !path.endsWith('.mobileprovision'),
      };

  @override
  WincodeException keyUnreachable(String source, String? reference) =>
      throw UnsupportedError('every key can be read');

  @override
  ZsignCommand command(
    String zsign,
    List<String> arguments, {
    required String cd,
  }) => (executable: zsign, arguments: arguments, workingDirectory: cd);

  @override
  Future<List<Finding>> setupFindings(
    WincodeConfig app, {
    required Redactor redactor,
    void Function(String line)? log,
  }) => throw UnsupportedError('ship does not run doctor --sign');

  @override
  Future<ZsignOutcome> run(
    ZsignCommand command, {
    required Directory work,
  }) async {
    happened.add('zsign');
    if (!signs) {
      return (end: ZsignEnd.failed, exitCode: 1, said: ['no'], errors: ['no']);
    }
    String host(String path) => wsl?.toHost(path) ?? path;
    String value(String flag) =>
        host(command.arguments[command.arguments.indexOf(flag) + 1]);
    final zip = ZipArchive.open(File(host(command.arguments.last)));
    final files = {for (final n in zip.names) n: zip.read(n)};
    zip.close();
    File(value('-o')).writeAsBytesSync(
      zipOf(
        signTestIpa(
          files,
          teamId: _team,
          entitlements:
              parsePlist(File(value('-e')).readAsStringSync())! as PlistMap,
          key: _signKey,
          certificate: _certificate,
          profile: File(value('-m')).readAsBytesSync(),
        ),
      ),
    );
    return (
      end: ZsignEnd.ok,
      exitCode: 0,
      said: const <String>[],
      errors: const <String>[],
    );
  }
}

void main() {
  late Directory root;
  late Directory temp;
  late File config;
  late ThrowawayKey ascKey;
  late FakeAppStoreConnect apple;
  late FakeAppStoreConnect store;
  late FakeGithub github;
  late FakeGithub storage;
  late FakeActions actions;
  late _FakeZsign zsign;
  late DateTime now;
  late Map<String, String> environment;

  /// What `git status` says of the project, and whether WSL2 has a gen_snapshot for the engine of the app's Flutter.
  late String gitStatus;
  late bool genSnapshot;

  /// What happened, in order: each request to App Store Connect (`GET /v1/apps`), each part sent to the upload store
  /// (`part`), `build` for a build on the PC, `dispatch` for one on GitHub, and `zsign`.
  late List<String> happened;

  // What a test changes.
  late List<String> builds;
  late bool listCertificate;
  late FakeAnswer? createUpload;
  late String processing;
  late String testFlight;
  late Uint8List made;
  late List<Finding> Function() pcFindings;
  final sent = <int>[];
  final numbers = <String?>[];

  String inside(Directory folder, String name) =>
      '${folder.path}${Platform.pathSeparator}$name';
  Directory output() => Directory(inside(temp, 'build'));
  File signed() => File(inside(output(), 'signed.ipa'));

  Map<String, Object?> data(
    String type,
    String id, [
    Map<String, Object?> attributes = const {},
  ]) => {
    'data': {'type': type, 'id': id, 'attributes': attributes},
  };

  FakeAnswer appStoreConnect(FakeRequest r) {
    happened.add('${r.method} ${r.path}');
    return switch ('${r.method} ${r.path}') {
      'GET /v1/apps' => FakeAnswer.page([
        fakeResource('apps', '1000000001', {'bundleId': _bundleId}),
      ]),
      'GET /v1/apps/1000000001/builds' => FakeAnswer.page([
        for (final (i, version) in builds.indexed)
          fakeResource('builds', 'build-$i', {
            'version': version,
            'processingState': 'VALID',
          }),
      ]),
      'GET /v1/bundleIds' => FakeAnswer.page([
        fakeResource('bundleIds', 'BUNDLEID01', {
          'identifier': _bundleId,
          'platform': 'IOS',
        }),
      ]),
      'GET /v1/bundleIds/BUNDLEID01/profiles' => FakeAnswer.page([
        fakeResource('profiles', 'profile-1', {
          'profileType': 'IOS_APP_STORE',
          'profileState': 'ACTIVE',
          'uuid': _uuid,
          'expirationDate': _expires.toIso8601String(),
        }),
      ]),
      'GET /v1/certificates' => FakeAnswer.page([
        if (listCertificate)
          fakeResource('certificates', 'CERT000001', {
            'serialNumber': readCertificate(_certificate).serialHex,
            'certificateType': 'DISTRIBUTION',
            'expirationDate': _expires.toIso8601String(),
          }),
      ]),
      'POST /v1/buildUploads' =>
        createUpload ??
            FakeAnswer(data('buildUploads', 'UPLOAD0001'), status: 201),
      'POST /v1/buildUploadFiles' => FakeAnswer(
        data('buildUploadFiles', 'FILE000001', {
          'uploadOperations': [
            {
              'method': 'PUT',
              'url': '${store.uri}/part?sig=SECRETSIGNATURE',
              'partNumber': 1,
              'offset': 0,
              'length': signed().lengthSync(),
              'requestHeaders': <Object?>[],
            },
          ],
        }),
        status: 201,
      ),
      'PATCH /v1/buildUploadFiles/FILE000001' => FakeAnswer(
        data('buildUploadFiles', 'FILE000001'),
      ),
      'GET /v1/buildUploads/UPLOAD0001' => FakeAnswer({
        ...data('buildUploads', 'UPLOAD0001', {
          'state': {'state': 'COMPLETE'},
        }),
        'included': [
          {
            'type': 'builds',
            'id': 'BUILD00001',
            'attributes': {'processingState': processing},
          },
        ],
      }),
      'GET /v1/builds/BUILD00001/buildBetaDetail' => FakeAnswer(
        data('buildBetaDetails', 'BUILD00001', {
          'internalBuildState': testFlight,
        }),
      ),
      _ => FakeAnswer.error(404, 'NOT_FOUND'),
    };
  }

  setUp(() async {
    root = Directory.systemTemp.createTempSync('wincode_ship_');
    temp = Directory(inside(Directory(inside(root, 'team')), 'app'))
      ..createSync(recursive: true);
    now = DateTime.utc(2026, 11, 15, 12);
    happened = [];
    builds = ['55', '56'];
    listCertificate = true;
    createUpload = null;
    processing = 'VALID';
    testFlight = 'READY_FOR_BETA_TESTING';
    made = _unsigned();
    pcFindings = () => [const Finding.pass('pc-build', 'unsigned.ipa made')];
    sent.clear();
    numbers.clear();
    gitStatus = '';
    genSnapshot = true;

    ascKey = ThrowawayKey();
    final keys = private(Directory(inside(temp, 'keys'))..createSync());
    private(
      File(inside(keys, 'AuthKey_$_keyId.p8'))..writeAsStringSync(ascKey.pem()),
    );
    File(inside(keys, 'issuer-id'))
        .writeAsStringSync('00000000-0000-4000-8000-000000000001\n');
    final distKey = private(
      File(inside(keys, 'dist.key'))..writeAsStringSync(_signKey.pem()),
    );
    File(inside(temp, 'App_Store.mobileprovision')).writeAsBytesSync(
      profileOf({
        ...appStoreProfile(
          teamId: _team,
          bundleId: _bundleId,
          expires: _expires,
          uuid: _uuid,
        ),
        'DeveloperCertificates': [_certificate],
      }),
    );
    File(inside(temp, 'pubspec.yaml'))
        .writeAsStringSync('name: demo\nversion: 2.3.0+57\n');
    config = File(inside(temp, 'wincode.yaml'))
      ..writeAsStringSync(
        [
          'bundle_id: $_bundleId',
          'team_id: $_team',
          'profile: App_Store.mobileprovision',
          'workflow: example-org/example-app/.github/workflows/wincode-ios.yml@main',
          'flutter_version: 3.47.7',
          'min_xcode_version: "26.0"',
          'output: build',
          '',
        ].join('\n'),
      );
    final flutter = Directory(inside(temp, 'flutter'));
    void write(String path, String text) => File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write(
      '${flutter.path}/bin/cache/flutter.version.json',
      '{"frameworkVersion": "3.47.7"}',
    );
    write('${flutter.path}/bin/internal/engine.version', 'e' * 40);
    write('${flutter.path}/bin/cache/dart-sdk/version', '3.13.4');
    write('${flutter.path}/LICENSE', 'Copyright\nAll rights reserved.\n');
    for (final f in Directory(_sampleIos).listSync(recursive: true)) {
      if (f is File) {
        final to = File(
          '${temp.path}/ios${f.path.substring(_sampleIos.length)}',
        )..parent.createSync(recursive: true);
        f.copySync(to.path);
      }
    }
    writeWslSdk('${temp.path}/wsl');
    environment = {
      'WINCODE_ASC_KEY_DIR': keys.path,
      'WINCODE_DIST_KEY': distKey.path,
      'FLUTTER_ROOT': flutter.path,
      'GH_TOKEN': _token,
    };

    zsign = _FakeZsign(happened);
    apple = await FakeAppStoreConnect.start(
      appStoreConnect,
      key: ascKey,
      now: () => now,
    );
    store = await FakeAppStoreConnect.start((r) {
      happened.add('part');
      sent.addAll(r.body);
      return const FakeAnswer.raw('');
    });
    final repo = FakeRepo();
    actions = FakeActions(repo, now: () => now);
    storage = await FakeGithub.start((_) => GhAnswer.bytes(actions.zip!));
    actions.storage = storage.uri;
    github = await FakeGithub.start((r) {
      if (r.method == 'POST') happened.add('dispatch');
      return actions.handle(r) ?? repo(r);
    }, token: _token);
  });

  tearDown(() async {
    await apple.close();
    await store.close();
    await github.close();
    await storage.close();
    root.deleteSync(recursive: true);
  });

  /// Runs `wincode [command] [args]` against the fakes. Each of [answers] is a line typed at the terminal.
  Future<(int, String, String)> wincode(
    List<String> args, {
    String command = 'ship',
    bool terminal = false,
    List<String> answers = const [],
    bool unreadable = false,
    bool defaultConfig = false,
    Duration pollInterval = const Duration(milliseconds: 1),
  }) async {
    actions.zip = zipOf({
      'unsigned.ipa': made,
      'unsigned.ipa.sha256': utf8.encode('${sha256Hex(made)}  unsigned.ipa\n'),
    });
    final out = StringBuffer();
    final err = StringBuffer();
    final lines = [...answers];
    Future<void> pause(Duration d) async {
      now = now.add(d);
      await Future<void>.delayed(Duration.zero);
    }

    final code = await runWincode(
      [
        command,
        if (!defaultConfig) ...['--config', config.path],
        ...args,
      ],
      out,
      err,
      environment: environment,
      clock: () => now,
      platform: 'windows',
      terminal: terminal,
      answer: () async => unreadable
          ? throw const StdinException('no terminal')
          : lines.isEmpty
          ? null
          : lines.removeAt(0),
      readLine: () => lines.isEmpty ? null : lines.removeAt(0),
      sleep: pause,
      interrupts: () => const Stream.empty(),
      pollInterval: pollInterval,
      zsign: zsign,
      run: (e, a, {workingDirectory}) async => e != 'git'
          ? await runProcess(e, a, workingDirectory: workingDirectory)
          : a.contains('status')
          ? ProcessResult(0, 0, gitStatus, '')
          : a.contains('rev-parse')
          ? ProcessResult(0, 0, 'c' * 40, '')
          : ProcessResult(0, a.contains('ls-files') ? 0 : 1, '', ''),
      wsl: (e, a, {workingDirectory}) async => ProcessResult(
        0,
        e == 'test' && !genSnapshot ? 1 : 0,
        '${temp.path}/wsl\nUbuntu-test\nu\n',
        '',
      ),
      pcFolders: PcBuildFolders(
        windows: Directory(inside(temp, 'win')),
        linux: '${temp.path}/linux',
        distribution: '',
      ),
      pcBuild:
          (
            app, {
            required buildName,
            required buildNumber,
            required environment,
            required progress,
            host = runProcess,
          }) async {
            happened.add('build');
            numbers.add(buildNumber);
            final findings = pcFindings();
            if (findings.every((f) => f.status != 'FAIL')) {
              File(inside(output(), 'unsigned.ipa'))
                ..parent.createSync(recursive: true)
                ..writeAsBytesSync(made);
            }
            return findings;
          },
      connect: (token, log) => HttpAscClient(
        api: apple.uri,
        token: token,
        log: log,
        timeout: const Duration(seconds: 5),
        retryDelays: const [Duration(milliseconds: 1)],
        partRetryDelays: const [Duration(milliseconds: 1)],
      ),
      connectGithub: (token, log) => HttpGithubClient(
        api: github.uri,
        token: token,
        log: log,
        timeout: const Duration(seconds: 5),
        retryDelays: const [Duration(milliseconds: 1)],
        sleep: pause,
        clock: () => now,
      ),
    );
    final printed = '$out$err';
    printOnFailure('wincode $command ${args.join(' ')}: $code\n$printed');
    for (final secret in [
      _keyId,
      _token,
      'SECRETSIGNATURE',
      ?environment['WINCODE_ASC_KEY_DIR'],
      ?environment['WINCODE_DIST_KEY'],
    ]) {
      expect(printed, isNot(contains(secret)), reason: 'a secret was printed');
    }
    return (code, '$out', '$err');
  }

  /// The writes to Apple, and the parts of the file.
  Iterable<String> uploads() => happened.where(
    (h) => h == 'part' || !h.startsWith('GET') && h.contains('/v1/'),
  );

  group('the steps', () {
    test('the pc lane: every check first, then build, sign and upload of that build', () async {
      final (code, _, _) = await wincode(['--lane', 'pc', '--yes']);
      expect(code, 0);
      expect(
        happened.where((h) => const {'build', 'zsign', 'part'}.contains(h)),
        ['build', 'zsign', 'part'],
      );
      expect(happened.take(happened.indexOf('build')), [
        'GET /v1/apps',
        'GET /v1/apps/1000000001/builds',
        'GET /v1/bundleIds',
        'GET /v1/bundleIds/BUNDLEID01/profiles',
        'GET /v1/certificates',
      ]);
      expect(sent, signed().readAsBytesSync());
    });

    for (final (what, breaks, says) in <(String, void Function(), String)>[
      (
        'a build number that is used',
        () => builds = ['57'],
        'build 57 is not higher than 57',
      ),
      (
        'a certificate that Apple does not list',
        () => listCertificate = false,
        'App Store Connect does not list the certificate',
      ),
      (
        'no profile',
        () => File(inside(temp, 'App_Store.mobileprovision')).deleteSync(),
        'the profile in wincode.yaml cannot be read',
      ),
      (
        'no zsign',
        () => zsign.pinned = false,
        'zsign is not installed in a test',
      ),
      (
        'a profile that zsign cannot read',
        () => zsign.readsProfile = false,
        'zsign in a test cannot read the profile',
      ),
      (
        'another Flutter SDK',
        () => environment['FLUTTER_ROOT'] = temp.path,
        'and flutter_version is 3.47.7',
      ),
    ]) {
      test(
        '$what is found before the build, and nothing is built or uploaded',
        () async {
          breaks();
          final (code, out, _) = await wincode(['--lane', 'pc', '--yes']);
          expect(code, isNot(0));
          expect(out, contains(says));
          expect(out, contains('wincode ship: stopped at step 1 of 5, checks'));
          expect(happened, isNot(contains('build')));
          expect(uploads(), isEmpty);
        },
      );
    }

    void write(String path, String text) => File(inside(temp, path))
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    const catalog = 'ios/Runner/Assets.xcassets';
    const dark =
        '{"colors":[{"idiom":"universal","appearances":[]}],"info":{"author":"xcode","version":1}}';

    // What the pc lane refuses, and can know without building anything: --dry-run must say it too.
    for (final (what, breaks, says) in <(String, void Function(), String)>[
      (
        'a Flutter SDK with Windows line ends',
        () =>
            File('${environment['FLUTTER_ROOT']}/LICENSE')
                .writeAsStringSync('Copyright\r\nAll rights reserved.\r\n'),
        'has Windows line endings (CRLF)',
      ),
      (
        'a change that is not committed',
        () => gitStatus = ' M lib/main.dart\n',
        '1 tracked file(s) of the app differ from the commit',
      ),
      (
        'no gen_snapshot for the Flutter release',
        () => genSnapshot = false,
        'winCode has no gen_snapshot for engine eeeeeeeeee',
      ),
      (
        'no Xcode project',
        () => Directory('${temp.path}/ios').deleteSync(recursive: true),
        'project.pbxproj cannot be read or written',
      ),
      (
        'a changed Main.storyboard',
        () => write(
          'ios/Runner/Base.lproj/Main.storyboard',
          '<viewController customClass="Mine" sceneMemberID="viewController"/>',
        ),
        'so the app would lose the view controller Mine',
      ),
      (
        "a catalog that is out of the compiler's scope",
        () => write('$catalog/Dark.colorset/Contents.json', dark),
        'out of scope for the catalog compiler: ',
      ),
      (
        'a probable mistake in such a catalog',
        () {
          write('$catalog/Dark.colorset/Contents.json', dark);
          write('$catalog/Broken.imageset/Contents.json', '{"images": [,]}');
        },
        "WARN  probably a mistake in the app's asset catalog: ",
      ),
    ]) {
      for (final option in ['--yes', '--dry-run']) {
        test('$what is found by the checks with $option', () async {
          breaks();
          final (code, out, _) = await wincode(['--lane', 'pc', option]);
          expect(code, isNot(0));
          expect(out, contains(says));
          expect(out, contains('wincode ship: stopped at step 1 of 5, checks'));
          expect(happened, isNot(contains('build')));
          expect(uploads(), isEmpty);
        });
      }
    }

    test('the cloud Mac lane is the default, as for build: the run is dispatched after the checks, and its IPA is uploaded', () async {
      final (code, out, _) = await wincode(['--yes']);
      expect(code, 0);
      expect(
        happened.where(
          (h) => const {'build', 'dispatch', 'zsign', 'part'}.contains(h),
        ),
        ['dispatch', 'zsign', 'part'],
      );
      expect(
        happened.indexOf('GET /v1/certificates'),
        lessThan(happened.indexOf('dispatch')),
      );
      expect(sent, signed().readAsBytesSync());
      expect(out, isNot(contains('the build number was not compared')));
    });

    test('the store rules are the pc lane\'s: an Xcode build that launches with a storyboard is uploaded, as Apple takes it', () async {
      made = _unsigned(launchScreen: false);
      final (code, out, _) = await wincode(['--yes']);
      expect(code, 0);
      expect(
        out,
        contains(
          'INFO  not run: the store rules describe what the pc lane builds',
        ),
      );
      expect(happened, contains('part'));
    });

    test(
      'lane: in wincode.yaml chooses the lane, and --lane wins over it',
      () async {
        config.writeAsStringSync('lane: pc\n', mode: FileMode.append);
        expect((await wincode(['--yes'])).$1, 0);
        expect(happened, contains('build'));
        expect(happened, isNot(contains('dispatch')));
        happened.clear();
        expect((await wincode(['--yes', '--lane', 'mac'])).$1, 0);
        expect(happened, contains('dispatch'));
        expect(happened, isNot(contains('build')));
      },
    );

    test(
      'the build number that was checked is the one that is built',
      () async {
        made = _unsigned(build: '58');
        final (code, _, _) = await wincode([
          '--lane',
          'pc',
          '--yes',
          '--build-number',
          '58',
        ]);
        expect(code, 0);
        expect((await wincode(['--lane', 'pc', '--yes'])).$1, 0);
        expect(numbers, [
          '58',
          '57',
        ], reason: "without the option, pubspec.yaml's");
      },
    );
  });

  group('an older signed.ipa is never uploaded', () {
    setUp(() {
      signed()
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('an older one');
    });

    for (final (step, breaks) in <(String, void Function())>[
      (
        '2 of 5, build',
        () => pcFindings = () => [
          Finding.fail(
            'pc-build',
            const WincodeException(ExitCode.failed, 'pc-build', 'no'),
          ),
        ],
      ),
      ('3 of 5, sign', () => zsign.signs = false),
    ]) {
      test('when step $step fails', () async {
        breaks();
        final (code, out, _) = await wincode(['--lane', 'pc', '--yes']);
        expect(code, 1);
        expect(out, contains('wincode ship: stopped at step $step'));
        expect(uploads(), isEmpty);
        expect(signed().readAsStringSync(), 'an older one');
      });
    }

    test('nor is an IPA that breaks a store rule', () async {
      made = _unsigned(launchScreen: false);
      final (code, out, _) = await wincode(['--lane', 'pc', '--yes']);
      expect(code, 1);
      expect(out, contains('FAIL  the Info.plist has no UILaunchScreen'));
      expect(out, contains('wincode ship: stopped at step 4 of 5, store'));
      expect(uploads(), isEmpty);
    });
  });

  group('the confirmation', () {
    test('without --yes, a run that cannot ask is refused (64) before any request or build', () async {
      for (final (args, ci, terminal) in [
        (<String>[], false, false),
        (<String>['--json'], false, true),
        (<String>['--events'], false, true),
        (<String>[], true, true),
      ]) {
        if (ci) environment['CI'] = 'true';
        final (code, out, err) = await wincode([
          '--lane',
          'pc',
          ...args,
        ], terminal: terminal);
        expect(code, 64, reason: '$args');
        expect(
          err,
          contains(
            'wincode ship: ship needs your confirmation, and cannot ask here',
          ),
        );
        if (args.isNotEmpty) {
          final last =
              jsonDecode(const LineSplitter().convert(out).last) as Map;
          expect((last['error'] as Map)['id'], 'confirmation-required');
        }
        expect(happened, isEmpty, reason: '$args');
      }
    });

    test('at a terminal, it shows what will be sent, and the name of the app starts the upload', () async {
      final (code, out, _) = await wincode(
        ['--lane', 'pc'],
        terminal: true,
        answers: [_bundleId],
      );
      expect(code, 0);
      expect(
        out,
        stringContainsInOrder([
          'Upload plan:',
          'version:  2.3.0, build 57',
          'To upload this build, type the name of the app ($_bundleId): ',
          'part 1 sent',
        ]),
      );
      expect(sent, signed().readAsBytesSync());
    });

    test(
      'any other answer uploads nothing, and says how to upload what was built',
      () async {
        final (code, out, _) = await wincode(
          ['--lane', 'pc'],
          terminal: true,
          answers: ['yes'],
        );
        expect(code, 1);
        expect(uploads(), isEmpty);
        expect(out, contains('wincode ship: stopped at step 5 of 5, upload'));
        expect(
          out,
          contains('next: run wincode upload --config ${config.path}'),
        );
      },
    );

    test('in the cloud Mac lane, one terminal answers both questions: the run, then the upload', () async {
      final (code, out, _) = await wincode(
        [],
        terminal: true,
        answers: ['y', _bundleId],
      );
      expect(code, 0);
      expect(
        out,
        stringContainsInOrder([
          'Start this build on GitHub?',
          'To upload this build, type the name of the app',
        ]),
      );
      expect(happened, containsAllInOrder(['dispatch', 'zsign', 'part']));
    });
  });

  group('the export compliance answer', () {
    const warning =
        'WARN  ios/Runner/Info.plist has no ITSAppUsesNonExemptEncryption';
    File plist() => File('${temp.path}/ios/Runner/Info.plist');

    /// Takes the sample's own declaration out of the app, or puts [value] in its place.
    void declare(String? value) {
      final key = RegExp(
        r'\s*<key>ITSAppUsesNonExemptEncryption</key>\s*<(true|false)/>',
      );
      final text = plist().readAsStringSync();
      expect(key.hasMatch(text), isTrue);
      plist().writeAsStringSync(
        text.replaceFirst(
          key,
          value == null
              ? ''
              : '\n\t<key>ITSAppUsesNonExemptEncryption</key>\n\t$value',
        ),
      );
    }

    for (final args in [
      ['--lane', 'pc', '--dry-run'],
      ['--lane', 'pc', '--yes'],
      ['--dry-run'],
      ['--yes'],
    ]) {
      test(
        'no key in Info.plist: step 1 of ship ${args.join(' ')} warns, with both ways to answer',
        () async {
          declare(null);
          final (code, out, _) = await wincode(args);
          expect(code, 0);
          final checks = out.substring(0, out.indexOf('== 2 of 5'));
          expect(
            checks,
            stringContainsInOrder([
              warning,
              'answer for each build in App Store Connect',
              'or add the key',
              'to ios/Runner/Info.plist and commit it',
              'https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations',
            ]),
          );
        },
      );
    }

    for (final value in ['<true/>', '<false/>']) {
      test('$value in Info.plist: no warning', () async {
        declare(value);
        final (code, out, _) = await wincode(['--lane', 'pc', '--dry-run']);
        expect(code, 0);
        expect(out, isNot(contains(warning)));
      });
    }

    test('a value that is no answer is as none', () async {
      declare('<string>NO</string>');
      final (_, out, _) = await wincode(['--lane', 'pc', '--dry-run']);
      expect(out, contains(warning));
    });

    test(
      'is missing after the upload: the last line does not say only "passed"',
      () async {
        testFlight = 'MISSING_EXPORT_COMPLIANCE';
        final (code, out, _) = await wincode(['--lane', 'pc', '--yes']);
        expect(code, 0);
        expect(
          out,
          endsWith(
            'wincode ship: passed, all 5 steps. The build is not in TestFlight yet: answer the export compliance question first (above)\n',
          ),
        );
      },
    );

    test('with --json, the object of the upload step has it', () async {
      testFlight = 'MISSING_EXPORT_COMPLIANCE';
      final (code, out, _) = await wincode(['--lane', 'pc', '--yes', '--json']);
      expect(code, 0);
      final steps =
          (jsonDecode(out) as Map<String, Object?>)['steps']! as List<Object?>;
      expect(steps.last, containsPair('exportComplianceMissing', true));
    });
  });

  group('after a failure, ship says what to run next', () {
    late String options;
    setUp(() => options = ' --config ${config.path}');

    Future<String> next(List<String> args, {int code = 1}) async {
      final (got, out, _) = await wincode(['--yes', ...args]);
      expect(got, code);
      return const LineSplitter().convert(out).last;
    }

    test('a check: the same ship again', () async {
      builds = ['57'];
      expect(
        await next(['--lane', 'pc', '--build-name', '2.3.1']),
        '  next: fix what failed above, then run wincode ship$options --lane pc --build-name 2.3.1',
      );
    });

    test('a signing: sign, then upload, with no second build', () async {
      zsign.signs = false;
      expect(
        await next(['--lane', 'pc']),
        '  next: fix what failed above, then run wincode sign$options, then wincode upload$options. The build is in '
        'the output folder, and does not have to be made again.',
      );
    });

    test('a run on GitHub that failed: ship again', () async {
      actions.timeline = failing();
      expect(
        await next([]),
        '  next: fix what failed above, then run wincode ship$options',
      );
    });

    test('a run on GitHub that still goes when the wait ends (75): collect that run', () async {
      actions.timeline = [const RunState('in_progress', polls: 1000)];
      // The waits advance the test's clock: an hour is twelve reads.
      final (code, out, _) = await wincode([
        '--yes',
      ], pollInterval: const Duration(minutes: 5));
      expect(code, 75);
      expect(
        out,
        contains(
          RegExp(
            r'next: run wincode build .* --run \d+, then wincode sign .*, then wincode upload ',
          ),
        ),
      );
      expect(uploads(), isEmpty);
    });

    test('a processing that Apple failed (65): a higher number, and never the same upload', () async {
      processing = 'INVALID';
      final line = await next(['--lane', 'pc'], code: 65);
      expect(line, contains('raise the build number above 57'));
      expect(line, isNot(contains('wincode upload')));
    });

    test(
      'an upload that got no clear answer: look in App Store Connect first',
      () async {
        createUpload = FakeAnswer.error(503, 'UNAVAILABLE');
        final line = await next(['--lane', 'pc'], code: 69);
        expect(
          line,
          contains(
            'look at the builds of the app in App Store Connect before uploading again',
          ),
        );
        expect(line, isNot(contains('wincode upload')));
      },
    );

    test('a terminal that cannot be read when upload asks: the build is kept, and upload is the next command', () async {
      final (code, out, _) = await wincode(
        ['--lane', 'pc'],
        terminal: true,
        unreadable: true,
      );
      expect(code, 64);
      expect(uploads(), isEmpty);
      expect(out, contains('wincode ship: stopped at step 5 of 5, upload'));
      expect(out, contains('next: run wincode upload$options to upload'));
    });
  });

  group('for programs', () {
    test('--json: one object with the object of each step', () async {
      final (code, out, _) = await wincode(['--lane', 'pc', '--yes', '--json']);
      expect(code, 0);
      final json = jsonDecode(out) as Map<String, Object?>;
      expect(json, containsPair('command', 'ship'));
      expect(json, containsPair('app', null));
      expect(json, containsPair('lane', 'pc'));
      expect(json, containsPair('ok', true));
      expect(json, containsPair('exitCode', 0));
      final steps = (json['steps']! as List).cast<Map<String, Object?>>();
      expect(
        [for (final s in steps) (s['step'], s['command'], s['ok'])],
        [
          ('checks', 'ship', true),
          ('build', 'build', true),
          ('sign', 'sign', true),
          ('store', 'doctor', true),
          ('upload', 'upload', true),
        ],
      );
      expect(steps.last['plan'], containsPair('build', '57'));
    });

    test(
      '--json of a failure: the step, its error and the next command',
      () async {
        zsign.signs = false;
        final (code, out, _) = await wincode([
          '--lane',
          'pc',
          '--yes',
          '--json',
        ]);
        expect(code, 1);
        final json = jsonDecode(out) as Map<String, Object?>;
        expect(json, containsPair('ok', false));
        expect(json, containsPair('exitCode', 1));
        expect(json, containsPair('stoppedAt', 'sign'));
        expect(json['next'], contains('run wincode sign'));
        expect(json['error'], containsPair('id', 'zsign-failed'));
        expect(json['steps'], hasLength(3));
      },
    );

    test('--events: the events of every step, each check once, and one result at the end', () async {
      for (final lane in ['pc', 'mac']) {
        final (code, out, _) = await wincode([
          '--lane',
          lane,
          '--yes',
          '--events',
        ]);
        expect(code, 0);
        final events = [
          for (final line in const LineSplitter().convert(out))
            jsonDecode(line) as Map<String, Object?>,
        ];
        expect(events.where((e) => e['event'] == 'result'), [events.last]);
        expect(events.last, containsPair('command', 'ship'));
        final steps = (events.last['steps']! as List)
            .cast<Map<String, Object?>>();
        final checks = [
          for (final s in steps)
            for (final c in (s['checks']! as List).cast<Map<String, Object?>>())
              c['check'],
        ];
        expect(
          [
            for (final e in events)
              if (e['event'] == 'check') e['id'],
          ],
          checks,
          reason: lane,
        );
        expect(
          [for (final e in events) e['event']],
          containsAllInOrder([
            if (lane == 'mac') 'dispatched',
            'signing',
            'upload',
            'processing',
          ]),
        );
      }
    });
  });

  testInFolder(
    'with the default wincode.yaml, a profile at ../../x is read in the checks and signs the build',
    () async {
      zsign.wsl = FakeWsl();
      final (checked, dry, _) = await wincode([
        '--lane',
        'pc',
        '--dry-run',
      ], defaultConfig: true);
      expect(checked, 0);
      expect(
        dry,
        contains('PASS  zsign in a test can read the profile in wincode.yaml'),
      );
      final (code, _, _) = await wincode([
        '--lane',
        'pc',
        '--yes',
      ], defaultConfig: true);
      expect(code, 0);
      expect(signed().existsSync(), isTrue);
    },
    file: 'test/ship_test.dart',
    folder: () {
      final away = Directory(inside(root, 'x'))..createSync();
      File(inside(temp, 'App_Store.mobileprovision'))
          .renameSync(inside(away, 'App_Store.mobileprovision'));
      config.writeAsStringSync(
        config.readAsStringSync().replaceFirst(
          'profile: ',
          'profile: ../../x/',
        ),
      );
      return temp;
    },
  );

  group('--dry-run', () {
    test('in the pc lane, a profile that zsign cannot read stops the checks, by name', () async {
      zsign.readsProfile = false;
      final (code, out, _) = await wincode(['--lane', 'pc', '--dry-run']);
      expect(code, 78);
      expect(
        out,
        contains(
          'FAIL  zsign in a test cannot read the profile ${inside(temp, 'App_Store.mobileprovision')}',
        ),
      );
      expect(out, contains('stopped at step 1 of 5, checks'));
      expect(happened, isEmpty);
    });

    test('in the pc lane: this PC is checked, and nothing is sent, built, signed or written', () async {
      final (code, out, _) = await wincode(['--lane', 'pc', '--dry-run']);
      expect(code, 0);
      expect(happened, isEmpty);
      expect(output().existsSync(), isFalse);
      expect(
        out,
        stringContainsInOrder([
          '== 1 of 5: checks ==',
          'PASS  the profile in wincode.yaml is an App Store profile',
          'PASS  the distribution key of WINCODE_DIST_KEY',
          'PASS  the app\'s executable gets 4 entitlements',
          'GET https://api.appstoreconnect.apple.com/v1/apps?filter[bundleId]=$_bundleId',
          '== 2 of 5: build ==',
          'version 2.3.0, build 57',
          '== 3 of 5: sign ==',
          'would run: <zsign>',
          '== 4 of 5: store ==',
          '== 5 of 5: upload ==',
          'dry run: nothing was sent, built, signed or uploaded',
        ]),
      );
    });

    test('in the cloud Mac lane: the dispatch is printed, and GitHub is not asked anything', () async {
      final (code, out, _) = await wincode(['--dry-run']);
      expect(code, 0);
      expect(happened, isEmpty);
      expect(github.requests, isEmpty);
      expect(out, contains('actions/workflows/wincode-ios.yml/dispatches'));
      expect(out, contains('would run: <zsign>'));
    });

    test('a key that is missing on this PC fails it', () async {
      environment.remove('WINCODE_DIST_KEY');
      final (code, out, _) = await wincode(['--lane', 'pc', '--dry-run']);
      expect(code, 78);
      expect(out, contains('FAIL  WINCODE_DIST_KEY is not set'));
      expect(out, contains(RegExp(r'then run wincode ship .* --dry-run')));
      expect(happened, isEmpty);
    });

    test('with --json, the object says that it was a dry run', () async {
      final (code, out, _) = await wincode([
        '--lane',
        'pc',
        '--dry-run',
        '--json',
      ]);
      expect(code, 0);
      final json = jsonDecode(out) as Map<String, Object?>;
      expect(json, containsPair('dryRun', true));
      expect(json['steps'], hasLength(5));
    });
  });

  group('the command line', () {
    test('--all is refused: ship writes', () async {
      final (code, _, err) = await wincode(['--all', '--yes']);
      expect(code, 64);
      expect(err, contains('--all is not allowed for ship'));
      expect(happened, isEmpty);
    });

    test('--events and --json together, and the options of the other lane, are usage errors', () async {
      for (final args in [
        ['--events', '--json'],
        ['--lane', 'pc', '--ref', 'main'],
        ['--lane', 'pc', '--allow-public'],
        ['signed.ipa'],
      ]) {
        final (code, _, _) = await wincode(['--yes', ...args]);
        expect(code, 64, reason: '$args');
        expect(happened, isEmpty, reason: '$args');
      }
    });

    test('--redact hides the IDs in every step, and the config file in the next command', () async {
      zsign.signs = false;
      final (_, out, err) = await wincode([
        '--lane',
        'pc',
        '--yes',
        '--redact',
      ]);
      for (final id in [_bundleId, _team, temp.path]) {
        expect('$out$err', isNot(contains(id)));
      }
      expect(out, contains('wincode sign --config <wincode.yaml>'));
    });
  });
}

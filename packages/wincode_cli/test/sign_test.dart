import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_asc/testing.dart';
import 'package:wincode_asc/wincode_asc.dart';
import 'package:wincode_cli/wincode_cli.dart';
import 'package:wincode_core/testing.dart';
import 'package:wincode_core/wincode_core.dart'
    show
        PlistMap,
        ZipArchive,
        digestsOfFile,
        parsePlist,
        readCertificate,
        readProvisioningProfile,
        writePlist,
        writePlistBinary;

import 'fake_wsl.dart';
import 'own_process.dart';
import 'private.dart';

final _now = DateTime.utc(2026, 11, 11, 12);
final _expires = _now.add(const Duration(days: 300));
const _team = 'TEAM000000';
const _bundleId = 'com.example.app';
const _distro = FakeWsl.distro;
const _home = FakeWsl.home;
final _hash = FakeWsl.hash;

/// [path] as a path relative to the current folder, or null when they are on different drives.
String? _relativeToCurrent(String path) {
  List<String> segments(String p) => [
    for (final s in File(p).absolute.uri.pathSegments)
      if (s.isNotEmpty) s,
  ];
  final from = segments(Directory.current.path);
  final to = segments(path);
  if (from.isNotEmpty &&
      to.isNotEmpty &&
      Platform.isWindows &&
      from.first != to.first) {
    return null;
  }
  var same = 0;
  while (same < from.length && same < to.length && from[same] == to[same]) {
    same++;
  }
  return [
    ...List.filled(from.length - same, '..'),
    ...to.skip(same),
  ].join(Platform.pathSeparator);
}

/// The unsigned app of [bundleId], as the reference workflow packs it.
Map<String, List<int>> _unsigned({
  String bundleId = _bundleId,
  bool extension = false,
}) => {
  'Payload/': [],
  'Payload/Runner.app/': [],
  'Payload/Runner.app/Info.plist': writePlistBinary({
    'CFBundleIdentifier': bundleId,
    'CFBundleExecutable': 'Runner',
    'CFBundleShortVersionString': '1.0',
    'CFBundleVersion': '14',
  }),
  'Payload/Runner.app/Runner': [
    ...executable(signed: false),
    ...List.filled(5000, 7),
  ],
  'Payload/Runner.app/Frameworks/App.framework/Info.plist': writePlistBinary({
    'CFBundleIdentifier': 'io.flutter.flutter.app',
    'CFBundleExecutable': 'App',
  }),
  'Payload/Runner.app/Frameworks/App.framework/App': executable(signed: false),
  'Payload/Runner.app/Frameworks/Flutter.framework/Info.plist':
      writePlistBinary({
        'CFBundleIdentifier': 'io.flutter.flutter',
        'CFBundleExecutable': 'Flutter',
      }),
  'Payload/Runner.app/Frameworks/Flutter.framework/Flutter': executable(
    signed: false,
  ),
  if (extension)
    'Payload/Runner.app/PlugIns/Share.appex/Share': executable(signed: false),
};

/// The profile of [bundleId] for [team], listing [certificates], allowing [entitlements] besides the usual ones.
Uint8List _profile(
  List<Uint8List> certificates, {
  String team = _team,
  String bundleId = _bundleId,
  PlistMap? entitlements,
}) {
  final plist = appStoreProfile(
    teamId: team,
    bundleId: bundleId,
    expires: _expires,
  );
  return profileOf({
    ...plist,
    'DeveloperCertificates': certificates,
    'Entitlements': {...plist['Entitlements']! as PlistMap, ...?entitlements},
  });
}

/// The contents of [file], a zip archive, by name.
Map<String, List<int>> _unzip(File file) {
  final zip = ZipArchive.open(file);
  try {
    return {
      for (final n in zip.names) n: n.endsWith('/') ? <int>[] : zip.read(n),
    };
  } finally {
    zip.close();
  }
}

/// Fails the test if App Store Connect is asked anything: only the tests of its own group allow it.
AscClient _noAppStoreConnect(
  String Function() token,
  void Function(String)? log,
) => throw StateError('App Store Connect was asked');

/// How the fake zsign behaves.
enum _Zsign { signs, fails, hangs, garbage, grows }

/// A process that the test drives: it says lines, writes files and ends when the test or [kill] says.
class _FakeProcess implements Process {
  final _out = StreamController<List<int>>();
  final _err = StreamController<List<int>>();
  final _exit = Completer<int>();
  var killed = false;

  @override
  Stream<List<int>> get stdout => _out.stream;

  @override
  Stream<List<int>> get stderr => _err.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  IOSink get stdin => throw UnsupportedError('zsign reads no input');

  @override
  int get pid => 4242;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    finish(-9);
    return true;
  }

  void say(String line) => write('$line\n');

  void write(String text) => _out.add(utf8.encode(text));

  void finish(int code) {
    if (!_exit.isCompleted) {
      unawaited(_out.close());
      unawaited(_err.close());
      _exit.complete(code);
    }
  }
}

void main() {
  late Directory temp;
  late Directory app;
  late File config;
  late File distKey;
  late File profile;
  late Directory state;
  late FakeWsl wsl;
  late List<List<String>> started;
  late List<_FakeProcess> processes;
  late _Zsign behaviour;

  /// What a zsign that fails prints: a red line, whose reset code comes after its line end.
  late String failure;
  late ZsignRunner runner;
  late Map<String, String> environment;
  late TestRsaKey key;
  late Uint8List certificate;

  // How zsign was started: through wsl.exe (the default) or, on Linux, directly.
  var direct = false;
  late List<String> executables;
  late List<String?> workingDirectories;
  late List<int> folderModes;
  late int keyCopies;
  Object? startFails;

  String inside(Directory folder, String name) =>
      '${folder.path}${Platform.pathSeparator}$name';
  Directory output() => Directory(inside(app, 'build'));
  File signed() => File(inside(output(), 'signed.ipa'));

  /// What is left of the signing in the output folder: nothing but the IPAs.
  List<String> leftovers() => [
    for (final e in output().listSync())
      e.uri.pathSegments.where((s) => s.isNotEmpty).last,
  ]..removeWhere((n) => n == 'unsigned.ipa' || n == 'signed.ipa');

  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) async {
    if (startFails != null) {
      throw startFails!;
    }
    if (!direct) {
      expect(executable, 'wsl.exe');
    }
    started.add(arguments);
    executables.add(executable);
    workingDirectories.add(workingDirectory);
    if (workingDirectory != null && !Platform.isWindows) {
      folderModes.add(FileStat.statSync(workingDirectory).mode & 0x1ff);
    }
    final process = _FakeProcess();
    processes.add(process);
    final command = direct
        ? arguments
        : arguments.sublist(arguments.indexOf('--exec') + 1);
    String host(String flag) {
      final path = command[command.indexOf(flag) + 1];
      return direct ? path : wsl.toHost(path);
    }

    // The key is read in place: no file of the signing holds it.
    for (final f in Directory(
      host('-t'),
    ).parent.listSync(recursive: true).whereType<File>()) {
      if (f.path.endsWith('.ipa') || f.path.endsWith('.mobileprovision')) {
        continue;
      }
      try {
        if (f.readAsStringSync().contains('PRIVATE KEY')) {
          keyCopies++;
        }
      } on FormatException {
        // A binary file.
      }
    }
    final out = File(host('-o'));
    switch (behaviour) {
      case _Zsign.signs:
        final entitlements =
            parsePlist(File(host('-e')).readAsStringSync())! as PlistMap;
        final pem = File(host('-c')).readAsStringSync();
        final der = base64.decode(
          pem.split('\n').where((l) => !l.startsWith('-----')).join(),
        );
        out.writeAsBytesSync(
          zipOf(
            signTestIpa(
              _unzip(File(direct ? command.last : wsl.toHost(command.last))),
              teamId: _team,
              entitlements: entitlements,
              key: key,
              certificate: der,
              profile: File(host('-m')).readAsBytesSync(),
            ),
          ),
        );
        process
          ..say('>>> Signing:  ${command.last}')
          ..say('>>> Done.')
          ..finish(0);
      case _Zsign.fails:
        out.writeAsBytesSync([1, 2, 3]);
        process
          ..write(failure)
          ..finish(255);
      case _Zsign.hangs:
        out.writeAsBytesSync([1, 2, 3]);
      case _Zsign.garbage:
        out.writeAsStringSync('this is not a zip archive');
        process.finish(0);
      case _Zsign.grows:
        File('${host('-t')}${Platform.pathSeparator}copy')
            .writeAsBytesSync(Uint8List(4096));
    }
    return process;
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('wincode_sign_');
    key = TestRsaKey();
    certificate = testCertificate(key, notAfter: _expires);
    app = Directory(inside(temp, 'app'))..createSync();
    config = File(inside(app, 'wincode.yaml'))
      ..writeAsStringSync(
        'bundle_id: $_bundleId\nteam_id: $_team\nprofile: App_Store.mobileprovision\noutput: build\n',
      );
    profile = File(inside(app, 'App_Store.mobileprovision'))
      ..writeAsBytesSync(_profile([certificate]));
    output().createSync();
    File(inside(output(), 'unsigned.ipa')).writeAsBytesSync(zipOf(_unsigned()));
    final keys = private(Directory(inside(temp, 'keys'))..createSync());
    distKey = private(
      File(inside(keys, 'dist.key'))..writeAsStringSync(key.pem()),
    );
    state = Directory(inside(temp, 'state'));
    wsl = FakeWsl();
    started = [];
    processes = [];
    executables = [];
    workingDirectories = [];
    folderModes = [];
    keyCopies = 0;
    startFails = null;
    direct = false;
    behaviour = _Zsign.signs;
    failure = "\x1b[31m>>> Can't find provision file!\n\x1b[0m";
    environment = {
      'WINCODE_DIST_KEY': distKey.path,
      distroVariable: _distro,
      'LOCALAPPDATA': state.path,
    };
    runner = WslZsignRunner(
      environment: environment,
      runTool: wsl.run,
      start: start,
      poll: const Duration(milliseconds: 5),
      timeout: const Duration(milliseconds: 400),
      limit: 1024 * 1024,
    );
    // What wincode doctor --sign records the first time it finds zsign.
    zsignStateFile(environment)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'zsign': {
            _distro: {'path': zsignPath(_home), 'sha256': _hash},
          },
        }),
      );
  });

  tearDown(() => temp.deleteSync(recursive: true));

  /// Runs wincode with [args] and checks that neither the key nor where it lies was printed.
  Future<(int, String, String)> wincode(
    List<String> args, {
    AscConnect connect = _noAppStoreConnect,
    String configPath = '',
    bool defaultConfig = false,
  }) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runWincode(
      [
        args.first,
        if (!defaultConfig) ...[
          '--config',
          configPath.isEmpty ? config.path : configPath,
        ],
        ...args.skip(1),
      ],
      out,
      err,
      environment: environment,
      clock: () => _now,
      connect: connect,
      run: wsl.run,
      zsign: runner,
    );
    final printed = '$out$err';
    for (final secret in [
      distKey.path,
      wsl.toWsl(distKey.path),
      key.pem().split('\n')[1],
    ]) {
      expect(
        printed,
        isNot(contains(secret)),
        reason: 'the key or its path was printed',
      );
    }
    return (code, '$out', '$err');
  }

  String errorId(String json) =>
      ((jsonDecode(json) as Map<String, Object?>)['error']!
              as Map<String, Object?>)['id']!
          as String;

  group(
    'entitlements, as the spike\'s sign.py builds them (its self-test)',
    () {
      final allowed = {
        'application-identifier': '$_team.org.example.app',
        'get-task-allow': false,
        'com.apple.developer.team-identifier': _team,
        'beta-reports-active': true,
        'keychain-access-groups': ['$_team.*', 'com.apple.token'],
      };
      final siwa = {
        'com.apple.developer.applesignin': ['Default'],
      };
      ({PlistMap want, List<({String key, String problem})> problems}) build(
        PlistMap entitlements, [
        PlistMap extra = const {},
      ]) {
        final plist = appStoreProfile(
          teamId: _team,
          bundleId: 'org.example.app',
          expires: _expires,
        );
        return signingEntitlements(
          readProvisioningProfile(
            profileOf({...plist, 'Entitlements': entitlements}),
          ),
          'org.example.app',
          extra,
        );
      }

      test('the four keys of ADR-0011 rule 6, built from the profile', () {
        final (:want, :problems) = build(allowed);
        expect(problems, isEmpty);
        expect(
          writePlist(want),
          writePlist({
            'application-identifier': '$_team.org.example.app',
            'com.apple.developer.team-identifier': _team,
            'get-task-allow': false,
            'keychain-access-groups': ['$_team.org.example.app'],
          }),
        );
      });

      test('permits: wildcards, lists and types as Python compares them', () {
        expect(permits('$_team.*', 'OTHER00000.org.example.app'), isFalse);
        expect(
          permits(['$_team.org.example.app'], ['$_team.org.example.other']),
          isFalse,
        );
        expect(permits(false, 0), isFalse);
        expect(permits(true, false), isFalse);
        expect(permits('a', 'ab'), isFalse);
        expect(permits('$_team.*', '$_team.org.example.app'), isTrue);
        expect(
          permits(['$_team.*', 'com.apple.token'], ['$_team.org.example.app']),
          isTrue,
        );
      });

      for (final change in [
        {'get-task-allow': true},
        {
          'keychain-access-groups': ['OTHER00000.*'],
        },
        {'application-identifier': '$_team.org.example.other'},
      ]) {
        test(
          'a profile that does not allow ${change.keys.single} is refused',
          () {
            expect(build({...allowed, ...change}).problems, isNotEmpty);
          },
        );
      }

      test("the app's own entitlements are signed when allowed, and never replace the four", () {
        final (:want, :problems) = build(
          {...allowed, ...siwa},
          {...siwa, 'get-task-allow': true},
        );
        expect(problems, isEmpty);
        expect(want['com.apple.developer.applesignin'], ['Default']);
        expect(want['get-task-allow'], isFalse);
        expect(build(allowed, siwa).problems.map((p) => p.problem), [
          'the profile does not allow com.apple.developer.applesignin',
        ]);
        expect(
          build({...allowed}..remove('keychain-access-groups')).problems
              .map((p) => p.problem),
          ['the profile does not allow keychain-access-groups'],
        );
        expect(
          build({...allowed, 'get-task-allow': true}).problems
              .map((p) => p.problem),
          ['the profile does not allow this get-task-allow'],
        );
      });
    },
  );

  group('a Windows path in WSL2, whose wslpath counts "." as a folder', () {
    for (final (path, expected) in [
      (r'C:\work\team\app\x.p', 'C:/work/team/app/x.p'),
      (r'C:\work\team\app\..\x.p', 'C:/work/team/x.p'),
      (r'C:\work\team\app\.\..\x.p', 'C:/work/team/x.p'),
      (r'C:\work\team\app\..\.\..\x.p', 'C:/work/x.p'),
      (r'C:\work\team\app\.\../..\../y/x.p', 'C:/y/x.p'),
      (r'C:/work\\team/./../x.p', 'C:/work/x.p'),
      (r'C:\work\..\..\..\x.p', 'C:/x.p'),
      (r'C:\..\x.p', 'C:/x.p'),
      (r'C:\', 'C:'),
    ]) {
      test('$path is $expected', () async {
        expect(
          await Wsl(environment, wsl.run).translate(path),
          '${FakeWsl.prefix}/$expected',
        );
      });
    }

    test('a UNC path is still refused, with dots too', () async {
      for (final path in [
        r'\\server\share\x.p',
        r'\\server\share\.\..\x.p',
        '//server/share/x.p',
      ]) {
        expect(await Wsl(environment, wsl.run).translate(path), isNull);
      }
      expect(wsl.commands, isEmpty);
    });
  });

  group('wincode sign', () {
    testInFolder(
      'with the default wincode.yaml, a profile at ../../x reaches zsign',
      () async {
        final (code, out, err) = await wincode([
          'sign',
          '--offline',
        ], defaultConfig: true);
        expect(code, 0, reason: '$out$err');
        final command = started.single;
        expect(
          command[command.indexOf('-m') + 1],
          wsl.toWsl(profile.absolute.path),
        );
        expect(signed().existsSync(), isTrue);
      },
      file: 'test/sign_test.dart',
      folder: () {
        // app is C:\...\team\app, and the profile C:\...\x\App_Store.mobileprovision.
        app = Directory(inside(temp, r'team\app'))..createSync(recursive: true);
        output().createSync();
        File(inside(output(), 'unsigned.ipa'))
            .writeAsBytesSync(zipOf(_unsigned()));
        profile = File(
          inside(
            Directory(inside(temp, 'x'))..createSync(),
            'App_Store.mobileprovision',
          ),
        )..writeAsBytesSync(_profile([certificate]));
        File(inside(app, 'wincode.yaml')).writeAsStringSync(
          'bundle_id: $_bundleId\nteam_id: $_team\nprofile: ../../x/App_Store.mobileprovision\noutput: build\n',
        );
        return app;
      },
    );

    test('signs in a temporary folder, checks every signature, then keeps signed.ipa', () async {
      final (code, out, err) = await wincode(['sign', '--offline']);
      expect(code, 0, reason: '$out$err');
      expect(signed().existsSync(), isTrue);
      expect(leftovers(), isEmpty);
      expect(
        out,
        contains(
          'PASS  every signature checks out: 3 Mach-O files and 3 bundles',
        ),
      );
      expect(
        out,
        contains('PASS  the IPA holds $_bundleId, version 1.0, build 14'),
      );
      expect(out, contains('PASS  wrote ${signed().path}'));

      // zsign got paths only, all translated by wslpath, through wsl.exe --exec in the chosen distribution.
      final arguments = started.single;
      expect(arguments.take(2), ['-d', _distro]);
      expect(arguments, contains('--exec'));
      final command = arguments.sublist(arguments.indexOf('--exec') + 1);
      expect(command.first, zsignPath(_home));
      expect(command, isNot(contains('-p')));
      expect(command[command.indexOf('-k') + 1], wsl.toWsl(distKey.path));
      for (final flag in ['-k', '-c', '-m', '-e', '-o']) {
        expect(
          command[command.indexOf(flag) + 1],
          startsWith('${FakeWsl.prefix}/'),
          reason: flag,
        );
      }
      expect(
        command.last,
        wsl.toWsl(File(inside(output(), 'unsigned.ipa')).path),
      );
      expect(arguments.join(' '), isNot(contains('PRIVATE KEY')));
      // Nothing was written inside WSL2: every command that wincode ran there only reads.
      for (final c in wsl.commands.where((c) => c.contains('--exec'))) {
        expect(
          c.sublist(c.indexOf('--exec') + 1).first,
          isIn(['printenv', 'wslpath', 'test', 'sha256sum', zsignPath(_home)]),
        );
      }

      // The result passes --verify-only, which needs no WSL2 and no private key: the certificate comes from the
      // signature.
      final before = wsl.commands.length;
      environment.remove('WINCODE_DIST_KEY');
      distKey.deleteSync();
      final (verified, verifyOut, _) = await wincode([
        'sign',
        '--verify-only',
        '--offline',
      ]);
      expect(verified, 0, reason: verifyOut);
      expect(wsl.commands.length, before);
      expect(verifyOut, isNot(contains('distribution key')));
      expect(
        verifyOut,
        contains(
          "PASS  the IPA's signing certificate in the profile is an Apple Distribution certificate of team $_team",
        ),
      );
      expect(
        verifyOut,
        contains(
          'WARN  App Store Connect was not asked whether the certificate is still valid (--offline)',
        ),
      );
    });

    test('the report under --redact is test/goldens/sign.txt (UPDATE_GOLDENS=1 rewrites it)', () async {
      final (code, out, _) = await wincode(['sign', '--offline', '--redact']);
      expect(code, 0);
      for (final hidden in [_bundleId, _team, temp.path]) {
        expect(out, isNot(contains(hidden)));
      }
      final golden = File('test/goldens/sign.txt');
      if (Platform.environment['UPDATE_GOLDENS'] != null) {
        golden.writeAsStringSync(out.replaceAll(r'\', '/'));
      }
      expect(
        out.replaceAll(r'\', '/'),
        golden.readAsStringSync().replaceAll('\r\n', '\n'),
      );
    });

    for (final (how, id, said) in [
      (
        _Zsign.fails,
        'zsign-failed',
        "zsign said: >>> Can't find provision file!\n",
      ),
      (_Zsign.hangs, 'zsign-timeout', 'zsign printed nothing.'),
      (_Zsign.garbage, 'signature-invalid', ''),
      (_Zsign.grows, 'zsign-too-big', ''),
    ]) {
      test(
        'when zsign ${how.name}, it fails with $id and leaves nothing behind',
        () async {
          behaviour = how;
          if (how == _Zsign.grows) {
            runner = WslZsignRunner(
              environment: environment,
              runTool: wsl.run,
              start: start,
              poll: const Duration(milliseconds: 5),
              limit: 1024,
            );
          }
          final (code, out, err) = await wincode([
            'sign',
            '--offline',
            '--json',
          ]);
          expect(code, 1, reason: err);
          expect(errorId(out), id);
          expect(err, contains(said));
          expect(signed().existsSync(), isFalse);
          expect(leftovers(), isEmpty);
          if (how == _Zsign.hangs || how == _Zsign.grows) {
            expect(processes.single.killed, isTrue);
          }
        },
      );
    }

    test('what zsign says after the cause is shown too, but not its lines that are no errors', () async {
      behaviour = _Zsign.fails;
      failure =
          '>>> Signing:\t/in.ipa \n\x1b[32m>>> Unzip OK! (0.100s, 100000us)\n\x1b[0m'
          '\x1b[31m>>> Build CMS signature failed!\n\x1b[0m'
          '\x1b[31m>>> Signed Failed! (0.012s, 12000us)\n\x1b[0m>>> Done. (0.200s, 200000us)\n';
      final (code, out, _) = await wincode(['sign', '--offline']);
      expect(code, 1);
      expect(
        out,
        contains(
          'zsign said: >>> Build CMS signature failed! >>> Signed Failed! (0.012s, 12000us)\n',
        ),
      );
    });

    test('an error of something else than zsign, which has no colour, is its last line', () async {
      behaviour = _Zsign.fails;
      failure = 'zsign: error while loading shared libraries: libssl.so.3\n';
      expect(
        (await wincode(['sign', '--offline'])).$2,
        contains('zsign said: ${failure.trim()}\n'),
      );
    });

    test(
      'nothing that zsign prints keeps its colour codes, with --verbose too',
      () async {
        behaviour = _Zsign.fails;
        final (_, out, err) = await wincode(['sign', '--offline', '--verbose']);
        expect(err, contains(">>> Can't find provision file!\n"));
        expect('$out$err', isNot(contains('\x1b')));
      },
    );

    test(
      'an earlier signed.ipa is replaced only by one that passed the checks',
      () async {
        signed().writeAsStringSync('earlier');
        behaviour = _Zsign.fails;
        expect((await wincode(['sign', '--offline'])).$1, 1);
        expect(signed().readAsStringSync(), 'earlier');
        behaviour = _Zsign.signs;
        expect((await wincode(['sign', '--offline'])).$1, 0);
        expect(signed().readAsBytesSync().take(2), [0x50, 0x4B]);
      },
    );

    test('--dry-run checks everything that needs neither App Store Connect nor WSL2 and starts nothing', () async {
      final (code, out, _) = await wincode(['sign', '--dry-run']);
      expect(code, 0);
      expect(
        out,
        contains(
          'would run: wsl.exe -d $_distro --cd <temporary folder> --exec <zsign> -k <distribution key>',
        ),
      );
      expect(started, isEmpty);
      expect(wsl.commands, isEmpty);
    });

    test('--all is refused: sign writes', () async {
      final (code, _, err) = await wincode(['sign', '--all']);
      expect(code, 64);
      expect(err, contains('--all'));
    });

    group('stops before zsign', () {
      Future<String> fails(
        int code, {
        List<String> args = const ['--offline'],
      }) async {
        final (got, out, err) = await wincode(['sign', ...args, '--json']);
        expect(got, code, reason: err);
        expect(started, isEmpty);
        expect(leftovers(), isEmpty);
        return errorId(out);
      }

      test('an encrypted key, a .p12 and a key of another kind', () async {
        distKey.writeAsStringSync(pemOf('ENCRYPTED PRIVATE KEY', [0x30, 0]));
        expect(await fails(78), 'key-encrypted');
        distKey.writeAsBytesSync([0x30, 3, 0x02, 1, 3]);
        expect(await fails(78), 'key-encrypted');
        distKey.writeAsStringSync(pemOf('EC PRIVATE KEY', [0x30, 0]));
        expect(await fails(1), 'key-not-rsa');
        distKey.writeAsStringSync('garbage');
        expect(await fails(78), 'key-invalid');
      });

      test('WINCODE_DIST_KEY unset or naming no file', () async {
        environment.remove('WINCODE_DIST_KEY');
        expect(await fails(78), 'dist-key-missing');
        environment['WINCODE_DIST_KEY'] = inside(temp, 'none.key');
        expect(await fails(78), 'dist-key-missing');
      });

      test('a key whose certificate the profile does not list', () async {
        distKey.writeAsStringSync(TestRsaKey().pem());
        expect(await fails(1), 'certificate-not-in-profile');
      });

      for (final (what, made, id) in [
        (
          'expired',
          () => testCertificate(
            key,
            notAfter: _now.subtract(const Duration(days: 1)),
          ),
          'certificate-expired',
        ),
        (
          'of another team',
          () => testCertificate(
            key,
            notAfter: _expires,
            organizationalUnit: 'OTHER00000',
          ),
          'certificate-team-mismatch',
        ),
        (
          'not for distribution',
          () => testCertificate(
            key,
            notAfter: _expires,
            commonName: 'Apple Development: Example',
          ),
          'certificate-not-distribution',
        ),
      ]) {
        test('a certificate $what', () async {
          profile.writeAsBytesSync(_profile([made()]));
          expect(await fails(1), id);
        });
      }

      test('an entitlement that the profile does not allow', () async {
        final entitlements = File(inside(app, 'Runner.entitlements'))
          ..writeAsStringSync(
            writePlist({
              'com.apple.developer.applesignin': ['Default'],
            }),
          );
        config.writeAsStringSync(
          '${config.readAsStringSync()}entitlements: ${entitlements.path}\n',
        );
        expect(await fails(1), 'entitlement-not-allowed');
      });

      test('an app extension', () async {
        File(inside(output(), 'unsigned.ipa'))
            .writeAsBytesSync(zipOf(_unsigned(extension: true)));
        expect(await fails(1), 'extensions-unsupported');
      });

      test('an IPA of another app', () async {
        File(inside(output(), 'unsigned.ipa'))
            .writeAsBytesSync(zipOf(_unsigned(bundleId: 'com.example.other')));
        expect(await fails(1), 'bundle-id-mismatch');
      });

      test('a key that WSL2 cannot read', () async {
        wsl.translates = (path) => path != distKey.path;
        expect(await fails(78), 'dist-key-unreachable');
      });

      for (final (what, hide) in <(String, void Function())>[
        ('read', () => wsl.reads = (path) => path != wsl.toWsl(profile.path)),
        ('reach', () => wsl.translates = (path) => path != profile.path),
      ]) {
        test(
          'a profile that WSL2 cannot $what, named, with what to do',
          () async {
            hide();
            final (code, out, err) = await wincode([
              'sign',
              '--offline',
              '--json',
            ]);
            expect(code, 78, reason: err);
            expect(started, isEmpty);
            expect(leftovers(), isEmpty);
            final error =
                (jsonDecode(out) as Map<String, Object?>)['error']!
                    as Map<String, Object?>;
            expect(error['id'], 'profile-unreachable');
            expect(
              error['what'],
              'zsign in $_distro cannot read the profile ${profile.path}',
            );
            expect(error['next'], contains('local drive'));
            expect(error['next'], contains('profile in wincode.yaml'));

            final (_, hidden, _) = await wincode([
              'sign',
              '--offline',
              '--redact',
            ]);
            expect(hidden, contains('cannot read the profile <profile>'));
            expect(hidden, isNot(contains(wsl.toWsl(temp.path))));
          },
        );
      }

      test('a key on the WSL2 disk, refused before anything reads it, with where it belongs', () async {
        for (final path in [
          r'\\wsl.localhost\Ubuntu-24.04\home\me\.keys\dist.key',
          r'\\WSL$\Ubuntu\home\me\dist.key',
        ]) {
          environment['WINCODE_DIST_KEY'] = path;
          final (code, out, err) = await wincode([
            'sign',
            '--offline',
            '--json',
          ]);
          expect(code, 78, reason: err);
          final error =
              (jsonDecode(out) as Map<String, Object?>)['error']!
                  as Map<String, Object?>;
          expect(error['id'], 'dist-key-unreachable');
          expect(
            error['what'],
            'WINCODE_DIST_KEY puts the distribution key inside WSL2',
          );
          expect(error['why'], contains('ADR-0014'));
          expect(error['why'], contains('snapshots'));
          expect(error['next'], contains(r'%USERPROFILE%\.wincode\dist.key'));
          expect(error['next'], contains('wincode doctor --sign'));
          expect('$out$err', isNot(contains(r'home\me')));
          // Refused from the path alone: nothing ran in WSL2, and zsign did not start.
          expect(started, isEmpty);
          expect(wsl.commands, isEmpty);
        }
      });

      test('no zsign, an unrecorded one, a changed one, no WSL2', () async {
        wsl.zsignVersion = null;
        expect(await fails(69), 'zsign-missing');
        wsl.zsignVersion = 'version: 1.8.0';
        expect(await fails(1), 'zsign-changed');
        wsl
          ..zsignVersion = 'version: 1.9.0'
          ..zsignHash = 'b' * 64;
        expect(await fails(1), 'zsign-changed');
        zsignStateFile(environment).deleteSync();
        expect(await fails(1), 'zsign-unverified');
        wsl.installed = false;
        expect(await fails(69), 'wsl-missing');
      });
    });

    group(
      'asks App Store Connect about the certificate (GET /v1/certificates)',
      () {
        late Directory ascKeys;
        late ThrowawayKey ascKey;
        FakeAppStoreConnect? apple;

        setUp(() {
          ascKey = ThrowawayKey();
          ascKeys = private(Directory(inside(temp, 'asc'))..createSync());
          private(
            File(inside(ascKeys, 'AuthKey_ABCDE12345.p8'))
              ..writeAsStringSync(ascKey.pem()),
          );
          File(inside(ascKeys, 'issuer-id'))
              .writeAsStringSync('00000000-0000-0000-0000-000000000001\n');
          environment['WINCODE_ASC_KEY_DIR'] = ascKeys.path;
        });

        tearDown(() async => apple?.close());

        Future<(int, String)> signAgainst(
          List<Map<String, Object?>> certificates, {
          List<String> args = const ['sign', '--json'],
        }) async {
          final server = apple = await FakeAppStoreConnect.start(
            (request) => request.path == '/v1/certificates'
                ? FakeAnswer.page(certificates)
                : FakeAnswer.error(404, 'NOT_FOUND'),
            key: ascKey,
            now: () => _now,
          );
          final (code, out, _) = await wincode(
            args,
            connect: (token, log) =>
                HttpAscClient(api: server.uri, token: token, log: log),
          );
          expect(server.requests.map((r) => '${r.method} ${r.path}'), [
            'GET /v1/certificates',
          ]);
          return (code, out);
        }

        Map<String, Object?> listed(
          String type,
          DateTime expires, {
          String? serial,
        }) => fakeResource('certificates', 'CERT000001', {
          // App Store Connect may write the serial number with leading zeros and in lower case.
          'serialNumber':
              serial ??
              '00${readCertificate(certificate).serialHex.toLowerCase()}',
          'certificateType': type,
          'expirationDate':
              '${expires.toIso8601String().substring(0, 19)}.000+0000',
        });

        test('a listed distribution certificate passes', () async {
          final (code, out) = await signAgainst([
            listed('DISTRIBUTION', _expires),
          ]);
          expect(code, 0, reason: out);
        });

        for (final (what, certificates, id) in [
          (
            'not listed',
            () => <Map<String, Object?>>[],
            'certificate-not-in-asc',
          ),
          (
            'listed as a development certificate',
            () => [listed('IOS_DEVELOPMENT', _expires)],
            'certificate-not-distribution',
          ),
          (
            'expired there',
            () => [
              listed('DISTRIBUTION', _now.subtract(const Duration(days: 1))),
            ],
            'certificate-expired',
          ),
        ]) {
          test('a certificate $what fails before zsign', () async {
            final (code, out) = await signAgainst(certificates());
            expect(code, 1);
            expect(errorId(out), id);
            expect(started, isEmpty);
          });
        }

        test('--verify-only asks about the certificate that signed the IPA, without the key', () async {
          expect((await wincode(['sign', '--offline'])).$1, 0);
          environment.remove('WINCODE_DIST_KEY');
          const verify = ['sign', '--verify-only', '--json'];
          final (code, out) = await signAgainst([
            listed('DISTRIBUTION', _expires),
          ], args: verify);
          expect(code, 0, reason: out);
          await apple?.close();
          final (notListed, json) = await signAgainst([], args: verify);
          expect(notListed, 1);
          expect(errorId(json), 'certificate-not-in-asc');
        });
      },
    );

    group('a file of apps', () {
      late Directory root;

      setUp(() {
        root = private(Directory(inside(temp, 'keys-root'))..createSync());
        for (final reference in ['team-one', 'team-two']) {
          private(Directory(inside(root, reference))..createSync());
        }
        private(
          File(inside(Directory(inside(root, 'team-one')), 'dist.key'))
            ..writeAsStringSync(key.pem()),
        );
        private(
          File(inside(Directory(inside(root, 'team-two')), 'dist.key'))
            ..writeAsStringSync('not this one'),
        );
        environment
          ..remove('WINCODE_DIST_KEY')
          ..['WINCODE_KEYS_DIR'] = root.path;
        config.writeAsStringSync(
          'apps:\n'
          '  alpha:\n    bundle_id: $_bundleId\n    team_id: $_team\n    credentials: team-one\n'
          '    profile: App_Store.mobileprovision\n    output: build\n'
          '  beta:\n    bundle_id: com.example.beta\n    team_id: TEAM000002\n    credentials: team-two\n'
          '    profile: Beta.mobileprovision\n    output: build-beta\n',
        );
        File(inside(app, 'Beta.mobileprovision')).writeAsBytesSync(
          _profile(
            [certificate],
            team: 'TEAM000002',
            bundleId: 'com.example.beta',
          ),
        );
        final betaOutput = Directory(inside(app, 'build-beta'))..createSync();
        File(inside(betaOutput, 'unsigned.ipa'))
            .writeAsBytesSync(zipOf(_unsigned(bundleId: 'com.example.beta')));
      });

      test("each app signs with the key of its own credentials", () async {
        final (alpha, out, err) = await wincode([
          'sign',
          '--app',
          'alpha',
          '--offline',
        ]);
        expect(alpha, 0, reason: '$out$err');
        expect(
          started.single[started.single.indexOf('-k') + 1],
          wsl.toWsl(inside(Directory(inside(root, 'team-one')), 'dist.key')),
        );
        final (beta, json, _) = await wincode([
          'sign',
          '--app',
          'beta',
          '--offline',
          '--json',
        ]);
        expect(beta, 78);
        expect(errorId(json), 'key-invalid');
      });

      test('without --app, sign does not choose', () async {
        expect((await wincode(['sign', '--offline'])).$1, 64);
      });

      test('a key on the WSL2 disk gets the folder of its own reference as where it belongs', () async {
        Future<Map<String, Object?>> error() async {
          final (code, out, _) = await wincode([
            'sign',
            '--app',
            'alpha',
            '--offline',
            '--json',
          ]);
          expect(code, 78);
          return (jsonDecode(out) as Map<String, Object?>)['error']!
              as Map<String, Object?>;
        }

        environment['WINCODE_DIST_KEY_TEAM_ONE'] =
            r'\\wsl.localhost\Ubuntu-24.04\home\me\dist.key';
        var e = await error();
        expect(e['id'], 'dist-key-unreachable');
        expect(
          e['what'],
          'WINCODE_DIST_KEY_TEAM_ONE puts the distribution key inside WSL2',
        );
        expect(
          e['next'],
          startsWith(
            r'move the key to %WINCODE_KEYS_DIR%\team-one\dist.key and unset WINCODE_DIST_KEY_TEAM_ONE.',
          ),
        );
        environment
          ..remove('WINCODE_DIST_KEY_TEAM_ONE')
          ..['WINCODE_KEYS_DIR'] = r'\\wsl$\Ubuntu-24.04\home\me\keys';
        e = await error();
        expect(
          e['what'],
          'WINCODE_KEYS_DIR puts the distribution key inside WSL2',
        );
        expect(e['next'], contains(r'%USERPROFILE%\.wincode\keys'));
        expect(e['next'], contains(r'team-one\dist.key'));
        expect(started, isEmpty);
      });
    });

    test('--verify-only finds a changed IPA and says why', () async {
      expect((await wincode(['sign', '--offline'])).$1, 0);
      final files = _unzip(signed())
        ..['Payload/Runner.app/Frameworks/App.framework/App'] = executable(
          signed: false,
        );
      signed().writeAsBytesSync(zipOf(files));
      final (code, out, _) = await wincode([
        'sign',
        '--verify-only',
        '--offline',
        '--json',
      ]);
      expect(code, 1);
      expect(errorId(out), 'signature-invalid');
    });

    test('--verify-only fails when the engine keeps the signature it was published with (ADR-0017, decision 5)', () async {
      const engine = 'Payload/Runner.app/Frameworks/Flutter.framework/Flutter';
      final (signedCode, signedOut, _) = await wincode(['sign', '--offline']);
      expect(signedCode, 0);
      expect(
        signedOut,
        contains(
          "PASS  the engine Flutter.framework is signed for team $_team by the certificate checked above, not Google's",
        ),
      );
      final publisher = TestRsaKey();
      final published = signTestIpa(
        _unsigned(),
        teamId: 'OTHER00000',
        entitlements: {},
        key: publisher,
        certificate: testCertificate(
          publisher,
          commonName: 'Apple Development: Other (OTHER00000)',
          organizationalUnit: 'OTHER00000',
          notAfter: _expires,
        ),
        profile: const [],
      )[engine]!;
      signed().writeAsBytesSync(zipOf(_unzip(signed())..[engine] = published));
      final (code, out, _) = await wincode([
        'sign',
        '--verify-only',
        '--offline',
      ]);
      expect(code, 1);
      expect(
        out,
        contains(
          'FAIL  the engine Flutter.framework is signed for team OTHER00000 by a certificate of team OTHER00000, '
          'not for team $_team by the chosen certificate',
        ),
      );
      expect(out, isNot(contains('PASS  the engine')));
    });

    test('--verify-only refuses an IPA signed with a certificate that the profile does not list', () async {
      expect((await wincode(['sign', '--offline'])).$1, 0);
      profile.writeAsBytesSync(
        _profile([testCertificate(TestRsaKey(), notAfter: _expires)]),
      );
      final (code, out, _) = await wincode([
        'sign',
        '--verify-only',
        '--offline',
        '--json',
      ]);
      expect(code, 1);
      expect(errorId(out), 'certificate-not-in-profile');
    });
  });

  group('--events (ADR-0015, section 9)', () {
    List<Map<String, Object?>> lines(String out) => [
      for (final l in const LineSplitter().convert(out))
        jsonDecode(l) as Map<String, Object?>,
    ];

    test('signing writes its checks and the two signing events in order, and ends with the object of --json', () async {
      final (code, out, err) = await wincode(['sign', '--offline', '--events']);
      expect(code, 0, reason: '$out$err');
      final events = lines(out);
      final names = [
        for (final e in events)
          e['event'] == 'signing' ? 'signing:${e['status']}' : '${e['event']}',
      ];
      final started = names.indexOf('signing:started');
      final ended = names.indexOf('signing:ended');
      expect(started, greaterThan(0));
      expect(ended, started + 1);
      expect(names.take(started), everyElement('check'));
      expect(names.sublist(ended + 1, names.length - 1), everyElement('check'));
      expect(names.last, 'result');
      expect(events[ended], containsPair('end', 'ok'));
      expect(events[started].containsKey('end'), isFalse);
      // The inputs were checked before zsign ran, and the signatures were read back after.
      final ids = [
        for (final e in events)
          if (e['event'] == 'check') e['id'],
      ];
      expect(ids.indexOf('code-signature'), greaterThan(ended - 1));
      expect(
        events.first,
        allOf(
          containsPair('event', 'check'),
          containsPair('time', '2026-11-11T12:00:00Z'),
          containsPair('app', null),
        ),
      );
      // Text for people went to stderr, and stdout holds JSON lines only.
      expect(err, contains('PASS'));
      expect(out, isNot(contains('PASS  ')));

      final (_, json, _) = await wincode(['sign', '--offline', '--json']);
      expect(Map.of(events.last)..remove('event'), jsonDecode(json));
    });

    test(
      '--verify-only writes check events only, and the result says verifyOnly',
      () async {
        await wincode(['sign', '--offline']);
        final (code, out, err) = await wincode([
          'sign',
          '--verify-only',
          '--offline',
          '--events',
        ]);
        expect(code, 0, reason: '$out$err');
        final events = lines(out);
        expect(events.map((e) => e['event']).toSet(), {'check', 'result'});
        expect(events.last['verifyOnly'], isTrue);
      },
    );

    test('a check that fails is a check event, no signing starts, and the result has the error', () async {
      File(inside(output(), 'unsigned.ipa')).deleteSync();
      final (code, out, _) = await wincode(['sign', '--offline', '--events']);
      expect(code, 1);
      final events = lines(out);
      expect(events.map((e) => e['event']), isNot(contains('signing')));
      expect(events.where((e) => e['status'] == 'FAIL'), isNotEmpty);
      expect(events.last['event'], 'result');
      expect(events.last['ok'], isFalse);
      expect(events.last['exitCode'], 1);
    });

    test('--events and --json together are a usage error', () async {
      final (code, out, err) = await wincode(['sign', '--events', '--json']);
      expect(code, 64, reason: err);
      expect(errorId(out), 'usage');
      expect(err, contains('--events and --json cannot be given together'));
      expect(started, isEmpty, reason: 'zsign was not started');
    });

    test('a command that does not take --events says so', () async {
      final (code, _, err) = await wincode(['preflight', '--events']);
      expect(code, 64);
      expect(err, contains('--events'));
    });
  });

  group('wincode doctor --sign', () {
    Future<(int, String)> doctor() async {
      final (code, out, err) = await wincode(['doctor', '--sign']);
      return (code, '$out$err');
    }

    test(
      'records the SHA-256 of zsign the first time, then checks it',
      () async {
        zsignStateFile(environment).deleteSync();
        var (_, out) = await doctor();
        expect(
          out,
          contains(
            'PASS  zsign 1.9.0 is built; its SHA-256 aaaaaaaaaaaa... is now recorded in',
          ),
        );
        expect(out, contains('PASS  $_distro is a WSL 2 distribution'));
        expect(
          out,
          contains(
            'PASS  the distribution key of WINCODE_DIST_KEY is where zsign in WSL2 can read it',
          ),
        );
        // The distribution where zsign checked out is now this PC's, once.
        expect(
          out,
          contains(
            "INFO  $_distro is now recorded as this PC's WSL2 distribution in",
          ),
        );
        expect(recordedWslDistribution(environment), _distro);
        (_, out) = await doctor();
        expect(out, isNot(contains('is now recorded as this PC')));
        expect(out, contains('PASS  zsign 1.9.0 has the SHA-256 recorded in'));
        wsl.zsignHash = 'b' * 64;
        (_, out) = await doctor();
        expect(
          out,
          contains('FAIL  the zsign in WSL2 is not the one winCode pins'),
        );
      },
    );

    test(
      'prints the build commands when zsign is missing, and runs none of them',
      () async {
        wsl.zsignVersion = null;
        final (code, out) = await doctor();
        expect(code, isNot(0));
        expect(out, contains('FAIL  zsign is not installed in $_distro'));
        expect(out, contains('sha256sum -c -'));
        expect(
          out,
          contains(
            'make -C zsign-$zsignCommit/build/linux VERSION=$zsignVersion',
          ),
        );
        expect(
          wsl.commands.any(
            (c) =>
                c.contains('make') || c.contains('curl') || c.contains('sudo'),
          ),
          isFalse,
        );
      },
    );

    test(
      'WSL 1, a distribution that does not exist, and no WSL2 at all',
      () async {
        wsl.version = 1;
        expect((await doctor()).$2, contains('FAIL  $_distro runs on WSL 1'));
        wsl.version = 2;
        environment[distroVariable] = 'Missing-1';
        expect(
          (await doctor()).$2,
          contains('FAIL  WSL2 has no distribution named Missing-1'),
        );
        wsl.installed = false;
        expect(
          (await doctor()).$2,
          contains('FAIL  wsl.exe cannot be started: WSL2 is not installed'),
        );
      },
    );

    test('a key that WSL2 cannot read, and no key at all', () async {
      wsl.translates = (path) => path != distKey.path;
      expect(
        (await doctor()).$2,
        contains(
          'FAIL  the distribution key of WINCODE_DIST_KEY lies where WSL2 cannot read it',
        ),
      );
      environment['WINCODE_DIST_KEY'] =
          r'\\wsl.localhost\Ubuntu-24.04\home\me\dist.key';
      final (code, out) = await doctor();
      expect(code, 78);
      expect(
        out,
        contains(
          'FAIL  WINCODE_DIST_KEY puts the distribution key inside WSL2',
        ),
      );
      expect(out, contains(r'%USERPROFILE%\.wincode\dist.key'));
      expect(out, isNot(contains(r'home\me')));
      environment.remove('WINCODE_DIST_KEY');
      expect(
        (await doctor()).$2,
        contains('FAIL  WINCODE_DIST_KEY is not set'),
      );
    });

    test('--sign has no --dry-run', () async {
      final (code, _, _) = await wincode(['doctor', '--sign', '--dry-run']);
      expect(code, 64);
    });
  });

  group('on Linux, zsign runs directly (ADR-0013, section 11)', () {
    late File binary;
    late Directory data;

    ZsignRunner nativeRunner() => NativeZsignRunner(
      environment: environment,
      runTool: (executable, arguments, {workingDirectory}) async =>
          executable == binary.path &&
              binary.existsSync() &&
              arguments.join(' ') == '-v'
          ? ProcessResult(0, 0, 'version: $zsignVersion\n', '')
          : wsl.run(executable, arguments, workingDirectory: workingDirectory),
      start: start,
      poll: const Duration(milliseconds: 5),
      timeout: const Duration(milliseconds: 400),
      limit: 1024 * 1024,
    );

    /// What `wincode doctor --sign` records the first time it finds zsign.
    Future<void> recordBinary() async {
      zsignStateFile(environment)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'zsign': {
              nativeStateKey: {
                'path': binary.path,
                'sha256': (await digestsOfFile(binary)).sha256,
              },
            },
          }),
        );
    }

    setUp(() async {
      direct = true;
      data = Directory(inside(temp, 'data'));
      environment = {
        'WINCODE_DIST_KEY': distKey.path,
        'XDG_DATA_HOME': data.path,
      };
      binary = File(nativeZsignPath(environment))
        ..createSync(recursive: true)
        ..writeAsStringSync('the bytes of a zsign');
      await recordBinary();
      runner = nativeRunner();
    });

    test('signs with the pinned binary, an argument list and no WSL2, and keeps signed.ipa', () async {
      final (code, out, err) = await wincode(['sign', '--offline']);
      expect(code, 0, reason: '$out$err');
      expect(signed().existsSync(), isTrue);
      expect(leftovers(), isEmpty);
      expect(
        out,
        contains(
          'PASS  zsign $zsignVersion (${zsignCommit.substring(0, 8)}) on this machine, with the SHA-256 that doctor recorded',
        ),
      );
      expect(
        out,
        contains(
          'PASS  every signature checks out: 3 Mach-O files and 3 bundles',
        ),
      );
      // Started once, as the binary itself: an argument list for the operating system, not text for a shell.
      expect(executables, [binary.path]);
      expect(wsl.commands, isEmpty);
      final command = started.single;
      expect(command, isNot(contains('-p')));
      expect(command, isNot(contains('--password')));
      expect(command.any((a) => a.startsWith('-p')), isFalse);
      // The key path is the one that was given, not translated, and the files are the host's own.
      expect(command[command.indexOf('-k') + 1], distKey.absolute.path);
      expect(command[command.indexOf('-m') + 1], profile.absolute.path);
      expect(
        command.last,
        File(inside(output(), 'unsigned.ipa')).absolute.path,
      );
      for (final flag in ['-c', '-e', '-o', '-t']) {
        expect(
          command[command.indexOf(flag) + 1],
          startsWith(output().absolute.path),
          reason: flag,
        );
      }
      expect(workingDirectories.single, startsWith(output().absolute.path));
      expect(workingDirectories.single, contains('.wincode-sign-'));
      // Read in place: no file of the signing holds the key, and nothing printed does.
      expect(keyCopies, 0);
      expect(started.join(' '), isNot(contains('PRIVATE KEY')));
    });

    test(
      'from a relative --config, every path that zsign gets is still absolute',
      () async {
        // The output folder of a config that is named relatively is a relative path, and zsign works in another folder.
        final relative = _relativeToCurrent(config.path);
        if (relative == null) {
          markTestSkipped('the temporary folder is on another drive');
          return;
        }
        final (code, out, err) = await wincode([
          'sign',
          '--offline',
        ], configPath: relative);
        expect(code, 0, reason: '$out$err');
        final command = started.single;
        for (final flag in ['-k', '-c', '-m', '-e', '-t', '-o']) {
          final path = command[command.indexOf(flag) + 1];
          expect(File(path).isAbsolute, isTrue, reason: '$flag $path');
        }
        expect(File(command.last).isAbsolute, isTrue);
        expect(File(workingDirectories.single!).isAbsolute, isTrue);
        expect(signed().existsSync(), isTrue);
        expect(leftovers(), isEmpty);
      },
    );

    test('works in a private temporary folder, which is mode 0700 while zsign runs', () async {
      expect((await wincode(['sign', '--offline'])).$1, 0);
      expect(folderModes, [448]); // 0700
    }, skip: Platform.isWindows ? 'the mode is a POSIX one' : null);

    test(
      'the result passes --verify-only, which needs no zsign at all',
      () async {
        expect((await wincode(['sign', '--offline'])).$1, 0);
        binary.deleteSync();
        environment.remove('WINCODE_DIST_KEY');
        distKey.deleteSync();
        final (code, out, _) = await wincode([
          'sign',
          '--verify-only',
          '--offline',
        ]);
        expect(code, 0, reason: out);
      },
    );

    for (final (how, id) in [
      (_Zsign.fails, 'zsign-failed'),
      (_Zsign.hangs, 'zsign-timeout'),
      (_Zsign.grows, 'zsign-too-big'),
      (_Zsign.garbage, 'signature-invalid'),
    ]) {
      test(
        'when zsign ${how.name}, it fails with $id and removes its temporary folder',
        () async {
          behaviour = how;
          if (how == _Zsign.grows) {
            runner = NativeZsignRunner(
              environment: environment,
              runTool: (executable, arguments, {workingDirectory}) async =>
                  executable == binary.path && binary.existsSync()
                  ? ProcessResult(0, 0, 'version: $zsignVersion\n', '')
                  : wsl.run(
                      executable,
                      arguments,
                      workingDirectory: workingDirectory,
                    ),
              start: start,
              poll: const Duration(milliseconds: 5),
              limit: 1024,
            );
          }
          final (code, out, err) = await wincode([
            'sign',
            '--offline',
            '--json',
          ]);
          expect(code, 1, reason: '$out$err');
          expect(errorId(out), id);
          expect(signed().existsSync(), isFalse);
          expect(leftovers(), isEmpty);
          if (how == _Zsign.hangs || how == _Zsign.grows) {
            expect(processes.single.killed, isTrue);
          }
        },
      );
    }

    test('removes its temporary folder when zsign cannot be started, or starting it is a bug', () async {
      startFails = const ProcessException('zsign', [], 'Exec format error');
      var (code, out, err) = await wincode(['sign', '--offline', '--json']);
      expect(code, 1, reason: '$out$err');
      expect(errorId(out), 'zsign-failed');
      expect(err, contains('zsign could not be started'));
      expect(leftovers(), isEmpty);

      startFails = StateError('a bug');
      (code, out, err) = await wincode(['sign', '--offline', '--json']);
      expect(code, 70, reason: '$out$err');
      expect(errorId(out), 'internal');
      expect(leftovers(), isEmpty);
      expect(signed().existsSync(), isFalse);
    });

    test('runs only the binary whose SHA-256 was recorded, and starts nothing otherwise', () async {
      Future<String> fails(int code) async {
        final (c, out, _) = await wincode(['sign', '--offline', '--json']);
        expect(c, code, reason: out);
        expect(started, isEmpty);
        expect(leftovers(), isEmpty);
        return errorId(out);
      }

      binary.writeAsStringSync('another binary');
      expect(await fails(1), 'zsign-changed');
      await recordBinary();
      zsignStateFile(environment).deleteSync();
      expect(await fails(1), 'zsign-unverified');
      binary.deleteSync();
      expect(await fails(69), 'zsign-missing');
    });

    test('--dry-run prints the command it would run, and runs nothing', () async {
      final (code, out, _) = await wincode(['sign', '--dry-run']);
      expect(code, 0, reason: out);
      expect(
        out,
        contains(
          'INFO  would run: <zsign> -k <distribution key> -c <certificate from the profile> -m ${profile.path} '
          '-e <entitlements> -t <temporary folder> -z 9 -o <temporary folder>${Platform.pathSeparator}signed.ipa ',
        ),
      );
      expect(
        out,
        contains(', in <temporary folder>; then check the signatures'),
      );
      expect(started, isEmpty);
      expect(wsl.commands, isEmpty);
      expect(leftovers(), isEmpty);
    });

    test('a distribution key that other users can read is refused (78) before zsign is looked for', () async {
      Process.runSync('chmod', ['644', distKey.path]);
      final (code, out, err) = await wincode(['sign', '--offline', '--json']);
      expect(code, 78, reason: '$out$err');
      expect(errorId(out), 'keys-permissions');
      expect(
        err,
        contains(
          'the file that WINCODE_DIST_KEY names can be reached by other users (mode 0644)',
        ),
      );
      expect(err, contains(r'run: chmod 600 "$WINCODE_DIST_KEY"'));
      expect(started, isEmpty);
      expect(leftovers(), isEmpty);
    }, skip: Platform.isWindows ? 'the check is for POSIX systems' : null);

    group('on another system', () {
      Future<(int, String, String)> runOn(
        String platform,
        List<String> args,
      ) async {
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await runWincode(
          [args.first, '--config', config.path, ...args.skip(1)],
          out,
          err,
          environment: environment,
          clock: () => _now,
          connect: _noAppStoreConnect,
          run: wsl.run,
          platform: platform,
        );
        return (code, '$out', '$err');
      }

      test('macOS is refused with platform-unsupported (69), and nothing is started or left behind', () async {
        final (code, out, err) = await runOn('macos', [
          'sign',
          '--offline',
          '--json',
        ]);
        expect(code, 69, reason: '$out$err');
        expect(errorId(out), 'platform-unsupported');
        expect(err, contains('wincode sign does not run on macos'));
        expect(started, isEmpty);
        expect(leftovers(), isEmpty);
        expect(signed().existsSync(), isFalse);
      });

      test('and so is --dry-run, where it would print the command', () async {
        final (code, out, _) = await runOn('macos', ['sign', '--dry-run']);
        expect(code, 69, reason: out);
        expect(out, contains('FAIL  wincode sign does not run on macos'));
      });

      test('--verify-only needs no runner, so it works there', () async {
        expect((await wincode(['sign', '--offline'])).$1, 0);
        final (code, out, _) = await runOn('macos', [
          'sign',
          '--verify-only',
          '--offline',
        ]);
        expect(code, 0, reason: out);
      });
    });
  });

  test('winCode pins the zsign that xtool pins, and CI builds that one', () {
    final resolved = jsonDecode(
      File('../../third_party/xtool/Package.resolved').readAsStringSync(),
    ) as Map<String, Object?>;
    final pins = [
      for (final p in resolved['pins']! as List<Object?>)
        p! as Map<String, Object?>,
    ];
    final state =
        pins.singleWhere((p) => p['identity'] == 'zsign')['state']!
            as Map<String, Object?>;
    expect((state['revision'], state['version']), (zsignCommit, zsignVersion));
    final workflow = File('../../.github/workflows/dart.yml')
        .readAsStringSync();
    expect(workflow, contains('ZSIGN_COMMIT: $zsignCommit'));
    expect(workflow, contains('ZSIGN_SHA256: $zsignSourceSha256'));
    expect(workflow, contains('VERSION=$zsignVersion'));
  });

  test('parseWslList reads the UTF-16 list of wsl.exe -l -v', () {
    final text = '  NAME   STATE   VERSION\r\n* Ubuntu-24.04   Running   2\r\n  Legacy   Stopped   1\r\n'
        .split('')
        .map((c) => '$c\u0000')
        .join();
    expect(parseWslList(text).map((d) => (d.name, d.version, d.isDefault)), [
      ('Ubuntu-24.04', 2, true),
      ('Legacy', 1, false),
    ]);
  });
}

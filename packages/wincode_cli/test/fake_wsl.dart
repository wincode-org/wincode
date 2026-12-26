import 'dart:io';

import 'package:wincode_cli/wincode_cli.dart';
import 'package:wincode_core/wincode_core.dart' show runProcess;

/// WSL2 as the tests see it: one distribution, [distro], that reaches the host's files under `/mnt/host`.
class FakeWsl {
  static const distro = 'Ubuntu-test';
  static const home = '/home/me';
  static final hash = 'a' * 64;

  final commands = <List<String>>[];
  var installed = true;
  var version = 2;
  String? zsignVersion = 'version: 1.9.0';
  var zsignHash = hash;
  bool Function(String path) translates = (_) => true;
  bool Function(String path) reads = (_) => true;

  static const prefix = '/mnt/host';

  String toWsl(String host) =>
      '$prefix/${host.replaceAll(r'\', '/').replaceFirst(RegExp('^/'), '')}';

  String toHost(String wsl) {
    final rest = wsl.substring(prefix.length + 1);
    return Platform.isWindows ? rest.replaceAll('/', r'\') : '/$rest';
  }

  /// What `wslpath -u` of WSL 2.7 answers for [path], null when it refuses: `.` counts as a folder that `..` removes, so
  /// `app\.\..` is still `app` (microsoft/WSL pull request 42311), and a `..` above the drive is an error.
  static String? _wslpath(String path) {
    final found = <String>[];
    for (final part in path.split(RegExp(r'[\\/]+'))) {
      if (part == '..') {
        if (found.length < 2) return null;
        found.removeLast();
      } else if (part.isNotEmpty) {
        found.add(part);
      }
    }
    return [prefix, ...found.where((p) => p != '.')].join('/');
  }

  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) async {
    if (executable != 'wsl.exe') {
      return runProcess(
        executable,
        arguments,
        workingDirectory: workingDirectory,
      );
    }
    if (!installed) {
      throw const ProcessException(
        'wsl.exe',
        [],
        'The system cannot find the file specified.',
      );
    }
    commands.add(arguments);
    ProcessResult result(int code, [String out = '']) =>
        ProcessResult(0, code, out, '');
    if (arguments case ['-l', '-v']) {
      // wsl.exe writes this list in UTF-16, which a single-byte decoder leaves with a NUL after each character.
      return result(
        0,
        [
          '  NAME              STATE           VERSION',
          '* $distro       Running         $version',
          '  docker-desktop    Stopped         2',
          '',
        ].join('\r\n').split('').map((c) => '$c\u0000').join(),
      );
    }
    final command = arguments.sublist(arguments.indexOf('--exec') + 1);
    return switch (command) {
      ['printenv', 'HOME'] => result(0, '$home\n'),
      [final zsign, '-v'] when zsign == zsignPath(home) =>
        zsignVersion == null ? result(127) : result(0, '$zsignVersion\n'),
      ['sha256sum', _] => result(0, '$zsignHash  ${command[1]}\n'),
      ['wslpath', '-u', final path] => switch (translates(path)
          ? _wslpath(path)
          : null) {
        final found? => result(0, '$found\n'),
        null => result(1),
      },
      ['test', '-r', final path] => result(
        reads(path) && File(toHost(path)).existsSync() ? 0 : 1,
      ),
      _ => result(127),
    };
  }
}

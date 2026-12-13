import 'dart:convert';
import 'dart:io';

import 'process.dart';

/// The path inside WSL2 of a Windows path: `C:\Users\me\app` becomes `/mnt/c/Users/me/app`, and a path in a WSL2
/// distribution as Windows reads it, `\\wsl.localhost\Ubuntu\var\tmp\build` (or `\\wsl$\...`), becomes
/// `/var/tmp/build`. A path that is already a Linux path (it starts with `/`) is returned as it is.
String toWslPath(String path) {
  final unc = RegExp(
    r'^[\\/]{2}wsl(?:\.localhost|\$)[\\/][^\\/]+(.*)$',
    caseSensitive: false,
  ).firstMatch(path);
  if (unc != null) {
    final rest = unc[1]!.replaceAll(r'\', '/').replaceFirst(RegExp(r'/+$'), '');
    return rest.isEmpty ? '/' : rest;
  }
  if (path.startsWith('/')) {
    return path;
  }
  final match = RegExp(r'^([A-Za-z]):[\\/]*(.*)$').firstMatch(path);
  if (match == null) {
    throw FormatException('not an absolute Windows path: $path');
  }
  return '/mnt/${match.group(1)!.toLowerCase()}/${match.group(2)!.replaceAll(r'\', '/')}'
      .replaceFirst(RegExp(r'/$'), '');
}

/// A [RunProcess] that runs every command inside the WSL2 distribution [distro] (the default one when null), with
/// `wsl.exe -d distro --cd folder --exec command`. The arguments must already be Linux paths. `--exec` hands them to the
/// program exactly as given, with no shell between: `wsl.exe -- command` would join them into one line for the default
/// shell, which expands `$` and drops quotes.
RunProcess wslRunner(String? distro) =>
    (executable, arguments, {workingDirectory}) => Process.run(
      'wsl.exe',
      [
        if (distro != null) ...['-d', distro],
        if (workingDirectory != null) ...['--cd', toWslPath(workingDirectory)],
        '--exec',
        executable,
        ...arguments,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
